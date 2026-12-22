import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';

class Partner {
  const Partner({required this.uid, required this.name, this.photo});
  final String uid;
  final String name;
  final String? photo;
}

class Pairing {
  const Pairing({required this.id, required this.partner, this.since});
  final String id;
  final Partner partner;
  final DateTime? since;
}

/// A problem we can show to the user as-is.
class PairingError implements Exception {
  const PairingError(this.message);
  final String message;
  @override
  String toString() => message;
}

class PairingRepository {
  PairingRepository(this._db);
  final FirebaseFirestore _db;

  // No 0/O or 1/I/L: easy to read out loud and type
  static const _alphabet = 'ABCDEFGHJKMNPQRSTUVWXYZ23456789';
  static const codeLifetime = Duration(minutes: 10);
  final _random = Random.secure();

  CollectionReference<Map<String, dynamic>> get _codes =>
      _db.collection('pairCodes');
  CollectionReference<Map<String, dynamic>> get _pairs =>
      _db.collection('pairs');

  String _newCode() => List.generate(
    6,
    (_) => _alphabet[_random.nextInt(_alphabet.length)],
  ).join();

  /// Creates an invite code for [me] to share. Returns the code.
  Future<String> createCode(User me) async {
    for (var attempt = 0; attempt < 5; attempt++) {
      final code = _newCode();
      try {
        await _codes.doc(code).set({
          'owner': me.uid,
          'name': me.displayName ?? 'Someone',
          'photo': me.photoURL,
          'createdAt': FieldValue.serverTimestamp(),
        });
        return code;
      } on FirebaseException catch (e) {
        // Code already taken → rules refuse the overwrite → try another one
        if (e.code != 'permission-denied') rethrow;
      }
    }
    throw const PairingError('Couldn\'t create a code. Try again.');
  }

  Future<void> cancelCode(String code) => _codes.doc(code).delete();

  /// Links [me] with whoever made [rawCode].
  Future<void> redeem(String rawCode, User me) async {
    final code = rawCode.trim().toUpperCase();
    if (code.length != 6) throw const PairingError('Codes have 6 characters.');

    final snap = await _codes.doc(code).get();
    final d = snap.data();
    if (d == null) {
      throw const PairingError(
        'That code doesn\'t exist. Check it and try again.',
      );
    }

    final owner = d['owner'] as String;
    if (owner == me.uid) {
      throw const PairingError(
        'That\'s your own code. Share it with your partner instead.',
      );
    }
    final created = (d['createdAt'] as Timestamp?)?.toDate();
    if (created == null || DateTime.now().difference(created) > codeLifetime) {
      throw const PairingError('That code has expired. Ask for a new one.');
    }

    final members = [owner, me.uid]..sort();
    // One batch: create the pair AND use up the code, together or not at all
    final batch = _db.batch()
      ..set(_pairs.doc(members.join('_')), {
        'members': members,
        'profiles': {
          owner: {'name': d['name'], 'photo': d['photo']},
          me.uid: {'name': me.displayName ?? 'Someone', 'photo': me.photoURL},
        },
        'code': code,
        'createdAt': FieldValue.serverTimestamp(),
      })
      ..delete(_codes.doc(code));

    try {
      await batch.commit();
    } on FirebaseException catch (e) {
      if (e.code == 'permission-denied') {
        throw const PairingError(
          'Couldn\'t link. The code may have just expired, or you\'re already linked.',
        );
      }
      rethrow;
    }
  }

  /// Your current pairing, live. null = not linked.
  Stream<Pairing?> watch(String myUid) => _pairs
      .where('members', arrayContains: myUid)
      .limit(1)
      .snapshots()
      .map((s) {
        if (s.docs.isEmpty) return null;
        final doc = s.docs.first;
        final d = doc.data();
        final other = (d['members'] as List).cast<String>().firstWhere(
          (u) => u != myUid,
        );
        final p = ((d['profiles'] as Map?)?[other] as Map?) ?? const {};
        return Pairing(
          id: doc.id,
          partner: Partner(
            uid: other,
            name: (p['name'] as String?) ?? 'Partner',
            photo: p['photo'] as String?,
          ),
          since: (d['createdAt'] as Timestamp?)?.toDate(),
        );
      });

  Future<void> unpair(String pairId) => _pairs.doc(pairId).delete();
}
