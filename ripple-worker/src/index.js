// Ripple's server, on Cloudflare Workers.
//
//   POST /turn     → TURN relay credentials for Listen Together (Premium)
//   POST /status   → this account's Premium (or its partner's)
//   POST /redeem   → redeem a promo code  { "code": "CSE2026" }
//   POST /push/register    → remember this phone's push address  { token }
//   POST /push/unregister  → forget it (sign-out)                { token }
//   POST /push/invite      → wake the partner: "X wants to listen together"
//   POST /push/cancel      → take the invite back
//   POST /account/delete   → delete the account and everything stored about it
//   POST /admin/codes         → create a promo code      (needs ADMIN_TOKEN)
//   POST /admin/codes/list    → list all promo codes     (needs ADMIN_TOKEN)
//   POST /admin/codes/delete  → delete one code or all   (needs ADMIN_TOKEN)
//   POST /admin/premium/revoke → end someone's Premium   (needs ADMIN_TOKEN)
//   POST /admin/cleanup       → run the hourly clean-up now (needs ADMIN_TOKEN)
//
// Every hour (see [triggers] in wrangler.toml) it also deletes what phones
// left behind: expired invite codes, and Jams and sessions that never ended.
//
// Every user request carries the app's Firebase ID token, checked against
// Google's signature. The app is public, so all decisions happen HERE:
// Premium and promo codes live in Firestore collections that the app
// can't read or write (no Firestore rule allows it); only this Worker can,
// with its own service account.
//
// Firestore:
//   premium/{uid}                       { until: timestamp, source: string }
//   promoCodes/{CODE}                   { days, maxUses, uses, expiresAt, createdAt }
//   promoCodes/{CODE}/redemptions/{uid} { at: timestamp }
//   redeemAttempts/{uid}                { count, since: timestamp }  (wrong codes, per hour)
//   pushTokens/{uid}                    { tokens: [string], lastInvite: timestamp }
//   sessions/{pairId}                   { host, createdAt, … }  (the app's)
//   pairs/{uidA_uidB}                   { members: [uidA, uidB], … }  (the app's)
//
// Secrets (npx wrangler secret put NAME):
//   TURN_KEY_ID, TURN_KEY_API_TOKEN   – Cloudflare TURN key
//   FIREBASE_SERVICE_ACCOUNT          – the service account's JSON key (whole file)
//   ADMIN_TOKEN                       – long random string, for creating codes
//   ALLOWED_UIDS (optional)           – always allowed, comma-separated (you two)

import { createRemoteJWKSet, importPKCS8, jwtVerify, SignJWT } from 'jose';

const firebaseKeys = createRemoteJWKSet(
  new URL('https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'),
);

const CREDENTIAL_TTL = 6 * 60 * 60; // relay passwords last 6 hours
const DAY_MS = 24 * 60 * 60 * 1000;

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    if (request.method !== 'POST') return json({ message: 'not found' }, 404);
    try {
      switch (pathname) {
        case '/turn':
          return await withUser(request, env, turnCredentials);
        case '/status':
          return await withUser(request, env, async (uid) => json(await access(uid, env)));
        case '/redeem':
          return await withUser(request, env, redeem);
        case '/push/register':
          return await withUser(request, env, pushRegister);
        case '/push/unregister':
          return await withUser(request, env, pushUnregister);
        case '/push/invite':
          return await withUser(request, env, pushInvite);
        case '/push/cancel':
          return await withUser(request, env, pushCancel);
        case '/account/delete':
          return await withUser(request, env, deleteAccount);
        case '/admin/codes':
          return await asAdmin(request, env, createCode);
        case '/admin/codes/list':
          return await asAdmin(request, env, listCodes);
        case '/admin/codes/delete':
          return await asAdmin(request, env, deleteCodes);
        case '/admin/premium/revoke':
          return await asAdmin(request, env, revokePremium);
        case '/admin/cleanup':
          return await asAdmin(request, env, async () => json(await cleanUp(env)));
        default:
          return json({ message: 'not found' }, 404);
      }
    } catch (e) {
      console.log('Error:', e.stack ?? e.message);
      return json({ message: 'Something went wrong. Try again.' }, 500);
    }
  },

  // The hourly clean-up.
  async scheduled(_event, env) {
    await cleanUp(env);
  },
};

// ---------------------------------------------------------------- users

async function withUser(request, env, handler) {
  const claims = await signedInUser(request, env);
  if (!claims) return json({ message: 'Sign in first.' }, 401);
  return handler(claims.sub, env, request, claims);
}

/** The ID token's claims (sub = user id, name, …) if valid, else null. */
async function signedInUser(request, env) {
  const auth = request.headers.get('Authorization') ?? '';
  if (!auth.startsWith('Bearer ')) return null;
  try {
    const { payload } = await jwtVerify(auth.slice(7), firebaseKeys, {
      issuer: `https://securetoken.google.com/${env.FIREBASE_PROJECT_ID}`,
      audience: env.FIREBASE_PROJECT_ID,
    });
    return payload.sub ? payload : null;
  } catch (e) {
    console.log('Bad token:', e.message);
    return null;
  }
}

// ---------------------------------------------------------------- Premium

/**
 * Does this account get the relay? Yes if it's on ALLOWED_UIDS, has its
 * own Premium, or its linked partner has Premium (one covers both).
 */
async function access(uid, env) {
  if (allowList(env).includes(uid)) return { active: true, via: 'allowlist', until: null };

  const now = Date.now();
  const mine = await premiumUntil(uid, env);
  if (mine > now) return { active: true, via: 'you', until: new Date(mine).toISOString() };

  const partner = await partnerOf(uid, env);
  if (partner) {
    if (allowList(env).includes(partner)) return { active: true, via: 'partner', until: null };
    const theirs = await premiumUntil(partner, env);
    if (theirs > now) return { active: true, via: 'partner', until: new Date(theirs).toISOString() };
  }
  return { active: false, via: null, until: mine > 0 ? new Date(mine).toISOString() : null };
}

function allowList(env) {
  return (env.ALLOWED_UIDS ?? '').split(',').map((s) => s.trim()).filter(Boolean);
}

/** Premium end time in ms (0 if none). */
async function premiumUntil(uid, env, transaction) {
  const doc = await getDoc(env, `premium/${uid}`, transaction);
  return doc ? timeOf(doc.fields?.until) : 0;
}

async function partnerOf(uid, env) {
  return (await pairOf(uid, env))?.partner ?? null;
}

/** { pairId, partner } for this user's link, or null. */
async function pairOf(uid, env) {
  const rows = await firestore(env, ':runQuery', {
    structuredQuery: {
      from: [{ collectionId: 'pairs' }],
      where: {
        fieldFilter: {
          field: { fieldPath: 'members' },
          op: 'ARRAY_CONTAINS',
          value: { stringValue: uid },
        },
      },
      limit: 1,
    },
  });
  const doc = rows.find((r) => r.document)?.document;
  if (!doc) return null;
  const members = doc.fields?.members?.arrayValue?.values ?? [];
  const partner = members.map((v) => v.stringValue).find((m) => m && m !== uid);
  return partner ? { pairId: doc.name.split('/').pop(), partner } : null;
}

// ---------------------------------------------------------------- relay

async function turnCredentials(uid, env) {
  const a = await access(uid, env);
  if (!a.active) return json({ message: 'Long-distance mode needs Premium.' }, 403);

  const res = await fetch(
    `https://rtc.live.cloudflare.com/v1/turn/keys/${env.TURN_KEY_ID}/credentials/generate-ice-servers`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${env.TURN_KEY_API_TOKEN}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ ttl: CREDENTIAL_TTL }),
    },
  );
  if (!res.ok) {
    console.log('TURN API error', res.status, await res.text());
    return json({ message: 'Relay unavailable.' }, 502);
  }
  const data = await res.json();
  return json({ iceServers: data.iceServers, ttl: CREDENTIAL_TTL });
}

// ---------------------------------------------------------------- push

const TOKEN_PATTERN = /^[A-Za-z0-9:_\-]{20,400}$/;
const MAX_TOKENS = 5; // phones per account
const INVITE_GAP_MS = 15 * 1000; // at most one invite push every 15 s
const SESSION_FRESH_MS = 2 * 60 * 1000; // the session must have just started

async function pushRegister(uid, env, request) {
  const { token } = await request.json().catch(() => ({}));
  if (!TOKEN_PATTERN.test(token ?? '')) return json({ message: 'bad token' }, 400);
  const doc = await getDoc(env, `pushTokens/${uid}`);
  const old = (doc?.fields?.tokens?.arrayValue?.values ?? []).map((v) => v.stringValue);
  // Newest last; keep the most recent few phones.
  const tokens = [...old.filter((t) => t !== token), token].slice(-MAX_TOKENS);
  await firestore(env, ':commit', {
    writes: [{
      update: {
        name: `${docRoot(env)}/pushTokens/${uid}`,
        fields: { tokens: { arrayValue: { values: tokens.map((t) => ({ stringValue: t })) } } },
      },
      updateMask: { fieldPaths: ['tokens'] },
    }],
  });
  return json({ ok: true });
}

async function pushUnregister(uid, env, request) {
  const { token } = await request.json().catch(() => ({}));
  if (!TOKEN_PATTERN.test(token ?? '')) return json({ message: 'bad token' }, 400);
  await removeTokens(env, uid, [token]);
  return json({ ok: true });
}

async function removeTokens(env, uid, tokens) {
  if (!tokens.length) return;
  await firestore(env, ':commit', {
    writes: [{
      transform: {
        document: `${docRoot(env)}/pushTokens/${uid}`,
        fieldTransforms: [{
          fieldPath: 'tokens',
          removeAllFromArray: { values: tokens.map((t) => ({ stringValue: t })) },
        }],
      },
    }],
  });
}

/**
 * "X wants to listen together". Only if the caller is linked, has JUST
 * started a session as its host, and hasn't sent one in the last 15 s.
 */
async function pushInvite(uid, env, _request, claims) {
  const pair = await pairOf(uid, env);
  if (!pair) {
    console.log(`Invite from ${uid}: not linked`);
    return json({ message: 'Not linked.' }, 403);
  }

  const session = await getDoc(env, `sessions/${pair.pairId}`);
  const host = session?.fields?.host?.stringValue;
  const created = timeOf(session?.fields?.createdAt);
  if (host !== uid || Date.now() - created > SESSION_FRESH_MS) {
    console.log(`Invite from ${uid}: no fresh session (host=${host}, age=${Date.now() - created} ms)`);
    return json({ message: 'No session to invite to.' }, 409);
  }

  // Throttle on the sender's own record.
  const mine = await getDoc(env, `pushTokens/${uid}`);
  if (Date.now() - timeOf(mine?.fields?.lastInvite) < INVITE_GAP_MS) {
    console.log(`Invite from ${uid}: skipped, sent one less than 15 s ago`);
    return json({ ok: true, skipped: 'too soon' });
  }
  await firestore(env, ':commit', {
    writes: [{
      update: {
        name: `${docRoot(env)}/pushTokens/${uid}`,
        fields: { lastInvite: { timestampValue: new Date().toISOString() } },
      },
      updateMask: { fieldPaths: ['lastInvite'] },
    }],
  });

  const name = String(claims.name ?? 'Your partner').slice(0, 60);
  // ("from" is reserved by Firebase in data messages, hence "sender".)
  const sent = await pushTo(env, pair.partner, { type: 'invite', sender: name, pairId: pair.pairId });
  console.log(`Invite ${uid} → ${pair.partner}: pushed to ${sent} phone(s)`);
  return json({ ok: true, sent });
}

async function pushCancel(uid, env) {
  const pair = await pairOf(uid, env);
  if (!pair) return json({ message: 'Not linked.' }, 403);
  const sent = await pushTo(env, pair.partner, { type: 'invite_cancel', pairId: pair.pairId });
  return json({ ok: true, sent });
}

/** Sends a data message to every phone of [uid]; drops dead addresses. */
async function pushTo(env, uid, data) {
  const doc = await getDoc(env, `pushTokens/${uid}`);
  const tokens = (doc?.fields?.tokens?.arrayValue?.values ?? []).map((v) => v.stringValue);
  if (!tokens.length) console.log(`Push to ${uid}: no phones registered (Ripple not opened since the update?)`);
  const dead = [];
  let sent = 0;
  for (const token of tokens) {
    const res = await fetch(
      `https://fcm.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/messages:send`,
      {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${await googleToken(env)}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          message: {
            token,
            data,
            // High priority wakes a sleeping phone; an invite is stale after 10 min.
            android: { priority: 'HIGH', ttl: '600s', collapse_key: 'together' },
          },
        }),
      },
    );
    if (res.ok) {
      sent++;
      console.log(`FCM accepted ${data.type} for …${token.slice(-6)}`);
    } else {
      const text = await res.text();
      // The app was uninstalled or the address expired: forget it.
      console.log('FCM refused', res.status, text.slice(0, 300));
      // Only forget the address when FCM says the ADDRESS is bad, not
      // when something else in the message was wrong.
      const badAddress =
        res.status === 404 ||
        /UNREGISTERED/.test(text) ||
        (/INVALID_ARGUMENT/.test(text) && /registration token|message\.token/i.test(text));
      if (badAddress) dead.push(token);
    }
  }
  await removeTokens(env, uid, dead);
  return sent;
}

// ---------------------------------------------------------------- account

/**
 * Deletes everything stored about this user, then the sign-in account:
 * their link (for both people) and its session, invite codes they made,
 * Premium, wrong-code counter, push addresses and code redemptions.
 */
async function deleteAccount(uid, env) {
  const root = docRoot(env);
  const names = [
    `${root}/premium/${uid}`,
    `${root}/pushTokens/${uid}`,
    `${root}/redeemAttempts/${uid}`,
  ];

  const pair = await pairOf(uid, env);
  if (pair) {
    for (const sub of ['hostCandidates', 'guestCandidates']) {
      for (const d of await listDocs(env, `sessions/${pair.pairId}/${sub}`)) names.push(d.name);
    }
    names.push(`${root}/sessions/${pair.pairId}`, `${root}/pairs/${pair.pairId}`);
  }

  const codes = await firestore(env, ':runQuery', {
    structuredQuery: {
      from: [{ collectionId: 'pairCodes' }],
      where: { fieldFilter: { field: { fieldPath: 'owner' }, op: 'EQUAL', value: { stringValue: uid } } },
    },
  });
  for (const r of codes) if (r.document) names.push(r.document.name);

  for (const d of await listDocs(env, 'promoCodes')) names.push(`${d.name}/redemptions/${uid}`);

  for (let i = 0; i < names.length; i += 400) {
    await firestore(env, ':commit', { writes: names.slice(i, i + 400).map((n) => ({ delete: n })) });
  }

  // The Firebase sign-in account itself.
  const res = await fetch(
    `https://identitytoolkit.googleapis.com/v1/projects/${env.FIREBASE_PROJECT_ID}/accounts:delete`,
    {
      method: 'POST',
      headers: {
        Authorization: `Bearer ${await googleToken(env)}`,
        'Content-Type': 'application/json',
      },
      body: JSON.stringify({ localId: uid }),
    },
  );
  if (!res.ok) {
    console.log('Auth delete failed', res.status, (await res.text()).slice(0, 300));
    return json({ message: 'Your data was deleted, but the sign-in account could not be. Email rohan251@outlook.com.' }, 502);
  }
  console.log(`Deleted account ${uid} (${names.length} records)`);
  return json({ ok: true });
}

// ---------------------------------------------------------------- clean-up

const CODE_LIFE_MS = 15 * 60 * 1000; // invite codes work for 10 min, plus some slack
const LEFTOVER_MS = 24 * 60 * 60 * 1000; // no Jam or session runs this long

// Per run. The free plan allows 50 requests to other services per run;
// whatever is left over goes an hour later.
const MAX_CODES = 300;
const MAX_JAMS = 15;
const MAX_SESSIONS = 8;

/**
 * Deletes what phones left behind when Ripple was closed before it could
 * tidy up: names, photos and network addresses shouldn't stay.
 */
async function cleanUp(env) {
  const codes = await olderThan(env, 'pairCodes', CODE_LIFE_MS, MAX_CODES);
  if (codes.length) await deleteAll(env, codes.map((d) => d.name));

  // A Jam's guests and their addresses sit below it: Firestore keeps those
  // when only the Jam itself is deleted, so they go first.
  const jams = await olderThan(env, 'jams', LEFTOVER_MS, MAX_JAMS);
  let records = 0;
  for (const jam of jams) {
    const below = await everythingBelow(env, jam.name);
    await deleteAll(env, [...below, jam.name]);
    records += below.length;
  }

  // Sessions reuse one name per couple, so a new one may start this very
  // moment: only delete it if it's still the one we looked at.
  let sessions = 0;
  for (const s of await olderThan(env, 'sessions', LEFTOVER_MS, MAX_SESSIONS)) {
    const below = await everythingBelow(env, s.name);
    const res = await firestoreRaw(env, ':commit', {
      writes: [
        { delete: s.name, currentDocument: { updateTime: s.updateTime } },
        ...below.slice(0, 400).map((n) => ({ delete: n })),
      ],
    });
    if (res.ok) {
      sessions++;
      records += below.length;
    } else {
      console.log(`Clean-up: a session was left alone (${res.status}), it just changed`);
    }
  }

  const more = codes.length === MAX_CODES || jams.length === MAX_JAMS;
  console.log(
    `Clean-up: ${codes.length} invite codes, ${jams.length} Jams, ${sessions} sessions` +
      ` (${records} records inside)${more ? ', more next time' : ''}`,
  );
  return { inviteCodes: codes.length, jams: jams.length, sessions, recordsInside: records, more };
}

/** Documents of [collection] made longer than [age] ms ago (name, updateTime). */
async function olderThan(env, collection, age, limit) {
  const rows = await firestore(env, ':runQuery', {
    structuredQuery: {
      from: [{ collectionId: collection }],
      select: { fields: [{ fieldPath: '__name__' }] },
      where: {
        fieldFilter: {
          field: { fieldPath: 'createdAt' },
          op: 'LESS_THAN',
          value: { timestampValue: new Date(Date.now() - age).toISOString() },
        },
      },
      limit,
    },
  });
  return rows.filter((r) => r.document).map((r) => r.document);
}

/** The names of all documents below this one, at any depth. */
async function everythingBelow(env, name) {
  const path = name.slice(docRoot(env).length); // "/jams/ABC123"
  const rows = await firestore(env, `${path}:runQuery`, {
    structuredQuery: {
      from: [{ allDescendants: true }],
      select: { fields: [{ fieldPath: '__name__' }] },
      limit: 1000,
    },
  });
  return rows
    .map((r) => r.document?.name)
    .filter((n) => n && n.startsWith(`${name}/`));
}

async function deleteAll(env, names) {
  for (let i = 0; i < names.length; i += 400) {
    await firestore(env, ':commit', { writes: names.slice(i, i + 400).map((n) => ({ delete: n })) });
  }
}

// ---------------------------------------------------------------- promo codes

const CODE_PATTERN = /^[A-Z0-9-]{4,32}$/;

// Guessing protection: 5 wrong codes per account per hour.
const MAX_WRONG = 5;
const WRONG_WINDOW_MS = 60 * 60 * 1000;

async function redeem(uid, env, request) {
  const wait = await minutesBlocked(uid, env);
  if (wait > 0) {
    return json(
      { message: `Too many wrong codes. Try again in ${wait} minute${wait === 1 ? '' : 's'}.` },
      429,
    );
  }
  const res = await redeemCode(uid, env, request);
  // A wrong, expired, used-up or repeated code counts as a wrong try.
  if ([400, 404, 409, 410].includes(res.status)) await countWrong(uid, env);
  return res;
}

/** Minutes until this account may try again (0 = may try now). */
async function minutesBlocked(uid, env) {
  const doc = await getDoc(env, `redeemAttempts/${uid}`);
  if (!doc) return 0;
  const since = timeOf(doc.fields?.since);
  const count = Number(doc.fields?.count?.integerValue ?? 0);
  const left = since + WRONG_WINDOW_MS - Date.now();
  if (left <= 0 || count < MAX_WRONG) return 0;
  return Math.ceil(left / 60000);
}

async function countWrong(uid, env) {
  const name = `${docRoot(env)}/redeemAttempts/${uid}`;
  const doc = await getDoc(env, `redeemAttempts/${uid}`);
  const since = doc ? timeOf(doc.fields?.since) : 0;
  const fresh = Date.now() - since > WRONG_WINDOW_MS;
  await firestore(env, ':commit', {
    writes: [
      fresh
        ? {
            // First wrong try of a new hour: start counting again.
            update: {
              name,
              fields: {
                count: { integerValue: '1' },
                since: { timestampValue: new Date().toISOString() },
              },
            },
          }
        : {
            transform: {
              document: name,
              fieldTransforms: [{ fieldPath: 'count', increment: { integerValue: '1' } }],
            },
          },
    ],
  });
}

async function redeemCode(uid, env, request) {
  const body = await request.json().catch(() => ({}));
  const code = String(body.code ?? '').trim().toUpperCase();
  if (!CODE_PATTERN.test(code)) return json({ message: 'That doesn\'t look like a promo code.' }, 400);

  // Everything below is one Firestore transaction: two people redeeming
  // the last use at the same moment can't both get it.
  for (let attempt = 0; attempt < 3; attempt++) {
    const { transaction } = await firestore(env, ':beginTransaction', {});
    let committed = false;
    try {
    const promo = await getDoc(env, `promoCodes/${code}`, transaction);
    if (!promo) return json({ message: 'That code doesn\'t exist.' }, 404);

    const f = promo.fields ?? {};
    const days = Number(f.days?.integerValue ?? 0);
    const maxUses = Number(f.maxUses?.integerValue ?? 0);
    const uses = Number(f.uses?.integerValue ?? 0);
    const now = Date.now();
    if (timeOf(f.expiresAt) <= now) return json({ message: 'This code has expired.' }, 410);
    if (uses >= maxUses) return json({ message: 'This code has been used up.' }, 410);

    const used = await getDoc(env, `promoCodes/${code}/redemptions/${uid}`, transaction);
    if (used) return json({ message: 'You\'ve already used this code.' }, 409);

    // Adds to any Premium you still have left.
    const start = Math.max(now, await premiumUntil(uid, env, transaction));
    const until = new Date(start + days * DAY_MS);

    const root = docRoot(env);
    const res = await firestoreRaw(env, ':commit', {
      transaction,
      writes: [
        {
          transform: {
            document: `${root}/promoCodes/${code}`,
            fieldTransforms: [{ fieldPath: 'uses', increment: { integerValue: '1' } }],
          },
        },
        {
          update: {
            name: `${root}/promoCodes/${code}/redemptions/${uid}`,
            fields: { at: { timestampValue: new Date(now).toISOString() } },
          },
          currentDocument: { exists: false },
        },
        {
          update: {
            name: `${root}/premium/${uid}`,
            fields: {
              until: { timestampValue: until.toISOString() },
              source: { stringValue: `promo:${code}` },
            },
          },
        },
      ],
    });
    committed = true; // a commit (even a failed one) ends the transaction
    if (res.ok) {
      console.log(`Redeemed ${code} for ${uid}, until ${until.toISOString()}`);
      return json({ active: true, via: 'you', until: until.toISOString() });
    }
    if (res.status !== 409) {
      throw new Error(`commit ${res.status}: ${await res.text()}`);
    }
    // 409 = someone else touched the same code at the same moment: retry.
    } finally {
      // Refused (expired, used up…) or failed: release the read locks now,
      // so the code isn't blocked for everyone else.
      if (!committed) await firestoreRaw(env, ':rollback', { transaction }).catch(() => {});
    }
  }
  return json({ message: 'Busy right now. Try again.' }, 503);
}

/**
 * Create a promo code. Only with the ADMIN_TOKEN secret (see scripts/new-code.sh).
 * Body: { code, days, maxUses, expires: "2027-03-31" }
 */
async function createCode(env, b) {
  const code = String(b.code ?? '').trim().toUpperCase();
  const days = Number(b.days), maxUses = Number(b.maxUses);
  const expires = new Date(`${b.expires}T23:59:59+05:30`);
  if (!CODE_PATTERN.test(code)) return json({ message: 'code: 4-32 of A-Z, 0-9, -' }, 400);
  if (!(days >= 1 && days <= 366)) return json({ message: 'days: 1-366' }, 400);
  if (!(maxUses >= 1 && maxUses <= 10000)) return json({ message: 'maxUses: 1-10000' }, 400);
  if (isNaN(expires) || expires <= new Date()) return json({ message: 'expires: a future date, YYYY-MM-DD' }, 400);

  const res = await firestoreRaw(env, ':commit', {
    writes: [
      {
        update: {
          name: `${docRoot(env)}/promoCodes/${code}`,
          fields: {
            days: { integerValue: String(days) },
            maxUses: { integerValue: String(maxUses) },
            uses: { integerValue: '0' },
            expiresAt: { timestampValue: expires.toISOString() },
            createdAt: { timestampValue: new Date().toISOString() },
          },
        },
        currentDocument: { exists: false }, // never overwrite an existing code
      },
    ],
  });
  if (!res.ok) {
    const text = await res.text();
    if (/already.?exists/i.test(text) || res.status === 409) {
      return json({ message: `${code} already exists` }, 409);
    }
    throw new Error(`create code ${res.status}: ${text}`);
  }
  return json({ code, days, maxUses, expires: expires.toISOString() });
}

/** Runs an admin action only with the ADMIN_TOKEN secret. */
async function asAdmin(request, env, action) {
  const auth = request.headers.get('Authorization') ?? '';
  if (!env.ADMIN_TOKEN || !(await sameSecret(auth, `Bearer ${env.ADMIN_TOKEN}`))) {
    return json({ message: 'not found' }, 404); // don't reveal that this exists
  }
  const body = await request.json().catch(() => ({}));
  return action(env, body);
}

/** Every promo code with its use count. */
async function listCodes(env) {
  const docs = await listDocs(env, 'promoCodes');
  const codes = docs.map((d) => {
    const f = d.fields ?? {};
    return {
      code: d.name.split('/').pop(),
      days: Number(f.days?.integerValue ?? 0),
      uses: Number(f.uses?.integerValue ?? 0),
      maxUses: Number(f.maxUses?.integerValue ?? 0),
      expires: f.expiresAt?.timestampValue ?? null,
    };
  });
  return json({ count: codes.length, codes });
}

/**
 * Deletes { code: "X" } or { all: true }, with their redemption records.
 * Premium that people already got from a code is NOT taken back
 * (use /admin/premium/revoke for that).
 */
async function deleteCodes(env, b) {
  let codes;
  if (b.all === true) {
    codes = (await listDocs(env, 'promoCodes')).map((d) => d.name.split('/').pop());
  } else {
    const code = String(b.code ?? '').trim().toUpperCase();
    if (!CODE_PATTERN.test(code)) return json({ message: 'give { code } or { all: true }' }, 400);
    codes = [code];
  }
  const names = [];
  for (const code of codes) {
    for (const r of await listDocs(env, `promoCodes/${code}/redemptions`)) names.push(r.name);
    names.push(`${docRoot(env)}/promoCodes/${code}`);
  }
  for (let i = 0; i < names.length; i += 400) {
    await firestore(env, ':commit', { writes: names.slice(i, i + 400).map((n) => ({ delete: n })) });
  }
  return json({ deleted: codes });
}

/** Ends someone's Premium now: { uid }. */
async function revokePremium(env, b) {
  const uid = String(b.uid ?? '').trim();
  if (!/^[A-Za-z0-9]{10,128}$/.test(uid)) return json({ message: 'give { uid }' }, 400);
  await firestore(env, ':commit', { writes: [{ delete: `${docRoot(env)}/premium/${uid}` }] });
  return json({ revoked: uid });
}

/** All documents of a collection (up to a few thousand). */
async function listDocs(env, path) {
  const out = [];
  let pageToken = '';
  do {
    const url = new URL(`https://firestore.googleapis.com/v1/${docRoot(env)}/${path}`);
    url.searchParams.set('pageSize', '300');
    if (pageToken) url.searchParams.set('pageToken', pageToken);
    const res = await fetch(url, { headers: { Authorization: `Bearer ${await googleToken(env)}` } });
    if (res.status === 404) break;
    if (!res.ok) throw new Error(`list ${path} ${res.status}: ${await res.text()}`);
    const page = await res.json();
    out.push(...(page.documents ?? []));
    pageToken = page.nextPageToken ?? '';
  } while (pageToken && out.length < 10000);
  return out;
}

/** Compares two strings without leaking where they differ (timing). */
async function sameSecret(a, b) {
  const enc = new TextEncoder();
  const [ha, hb] = await Promise.all([
    crypto.subtle.digest('SHA-256', enc.encode(a)),
    crypto.subtle.digest('SHA-256', enc.encode(b)),
  ]);
  return crypto.subtle.timingSafeEqual(ha, hb);
}

// ---------------------------------------------------------------- Firestore (REST)

function docRoot(env) {
  return `projects/${env.FIREBASE_PROJECT_ID}/databases/(default)/documents`;
}

function timeOf(value) {
  return value?.timestampValue ? Date.parse(value.timestampValue) : 0;
}

/** A document's JSON, or null if it doesn't exist. */
async function getDoc(env, path, transaction) {
  const url = new URL(`https://firestore.googleapis.com/v1/${docRoot(env)}/${path}`);
  if (transaction) url.searchParams.set('transaction', transaction);
  const res = await fetch(url, { headers: { Authorization: `Bearer ${await googleToken(env)}` } });
  if (res.status === 404) return null;
  if (!res.ok) throw new Error(`get ${path} ${res.status}: ${await res.text()}`);
  return res.json();
}

async function firestoreRaw(env, action, body) {
  return fetch(`https://firestore.googleapis.com/v1/${docRoot(env)}${action}`, {
    method: 'POST',
    headers: {
      Authorization: `Bearer ${await googleToken(env)}`,
      'Content-Type': 'application/json',
    },
    body: JSON.stringify(body),
  });
}

async function firestore(env, action, body) {
  const res = await firestoreRaw(env, action, body);
  if (!res.ok) throw new Error(`${action} ${res.status}: ${await res.text()}`);
  return res.json();
}

// The service account's access token, reused until it's about to expire.
let cachedToken = null;

async function googleToken(env) {
  const now = Math.floor(Date.now() / 1000);
  if (cachedToken && cachedToken.exp - 60 > now) return cachedToken.token;

  const sa = JSON.parse(env.FIREBASE_SERVICE_ACCOUNT);
  const key = await importPKCS8(sa.private_key, 'RS256');
  const assertion = await new SignJWT({
    scope: [
      'https://www.googleapis.com/auth/datastore',
      'https://www.googleapis.com/auth/firebase.messaging',
      'https://www.googleapis.com/auth/identitytoolkit', // deleting accounts
    ].join(' '),
  })
    .setProtectedHeader({ alg: 'RS256', typ: 'JWT', kid: sa.private_key_id })
    .setIssuer(sa.client_email)
    .setSubject(sa.client_email)
    .setAudience('https://oauth2.googleapis.com/token')
    .setIssuedAt(now)
    .setExpirationTime(now + 3600)
    .sign(key);

  const res = await fetch('https://oauth2.googleapis.com/token', {
    method: 'POST',
    headers: { 'Content-Type': 'application/x-www-form-urlencoded' },
    body: new URLSearchParams({
      grant_type: 'urn:ietf:params:oauth:grant-type:jwt-bearer',
      assertion,
    }),
  });
  if (!res.ok) throw new Error(`Google token ${res.status}: ${await res.text()}`);
  const t = await res.json();
  cachedToken = { token: t.access_token, exp: now + t.expires_in };
  return t.access_token;
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}
