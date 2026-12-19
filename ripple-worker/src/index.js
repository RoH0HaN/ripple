// Ripple's server, on Cloudflare Workers.
//
// POST /turn → TURN relay credentials for Listen Together.
//   Only signed-in Ripple users get them: the app sends its Firebase ID
//   token, and we check Google's signature on it before answering.
//   The TURN key stays here as a secret, never inside the app.

import { createRemoteJWKSet, jwtVerify } from 'jose';

// Google's public keys for Firebase Auth ID tokens.
const firebaseKeys = createRemoteJWKSet(
  new URL('https://www.googleapis.com/service_accounts/v1/jwk/securetoken@system.gserviceaccount.com'),
);

const CREDENTIAL_TTL = 6 * 60 * 60; // 6 hours

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    if (url.pathname === '/turn' && request.method === 'POST') {
      return turnCredentials(request, env);
    }
    return json({ error: 'not found' }, 404);
  },
};

async function turnCredentials(request, env) {
  const uid = await signedInUser(request, env);
  if (!uid) return json({ error: 'sign in first' }, 401);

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
    return json({ error: 'relay unavailable' }, 502);
  }
  const data = await res.json();
  return json({ iceServers: data.iceServers, ttl: CREDENTIAL_TTL });
}

/** The Firebase user id if the request carries a valid ID token, else null. */
async function signedInUser(request, env) {
  const auth = request.headers.get('Authorization') ?? '';
  if (!auth.startsWith('Bearer ')) return null;
  try {
    const { payload } = await jwtVerify(auth.slice(7), firebaseKeys, {
      issuer: `https://securetoken.google.com/${env.FIREBASE_PROJECT_ID}`,
      audience: env.FIREBASE_PROJECT_ID,
    });
    return payload.sub ?? null;
  } catch (e) {
    console.log('Bad token:', e.message);
    return null;
  }
}

function json(body, status = 200) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });
}
