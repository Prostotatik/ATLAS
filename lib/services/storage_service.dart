import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../models/hub.dart';
import '../models/hub_state_record.dart';

/// Persists ATLAS state in Firestore.
///
/// Collections:
///   `hubs`           — one doc per hub (docId = hub.id).
///   `state_records`  — one doc per analysis result (auto docId). Records
///                      older than [_cleanupHours] are garbage-collected
///                      opportunistically on each write.
///
/// Heavy photo payloads (`lastPhotoBase64`, `overlayPhotoBase64`) are
/// stripped on write so each hub doc stays comfortably under the
/// Firestore 1 MiB limit and writes stay cheap. Photos are regenerated
/// from the very next camera push, so losing them over a restart is a
/// non-issue in practice.
///
/// Security rules are wide-open by design
/// (`allow read, write: if true`) — see `firestore.rules`.
class StorageService {
  static const _hubsCol = 'hubs';
  static const _recordsCol = 'state_records';
  static const _cleanupHours = 24;

  FirebaseFirestore? _fs;
  bool _ready = false;

  bool get isReady => _ready;

  /// Invoked whenever a Firestore operation fails. Set this from
  /// [AppState] to surface the error as a visible notification instead
  /// of silently `debugPrint`-ing to the browser console (which is easy
  /// to miss and has been confused for "persistence isn't working").
  void Function(String op, Object error)? onError;

  void _report(String op, Object error) {
    debugPrint('[Storage] $op failed: $error');
    onError?.call(op, error);
  }

  Future<void> init() async {
    try {
      _fs = FirebaseFirestore.instanceFor(app: Firebase.app());
      _ready = true;
    } catch (e) {
      // Firebase wasn't initialized (missing .env keys). Leave the
      // service in "not ready" state; loadHubs/saveHubs will no-op so
      // the app can still run locally with in-memory state.
      debugPrint('[Storage] Firestore unavailable: $e');
      _ready = false;
    }
  }

  Future<List<Hub>> loadHubs() async {
    if (!_ready) return [];
    try {
      final snap = await _fs!.collection(_hubsCol).get();
      return snap.docs.map((d) => Hub.fromJson(d.data())).toList()
        ..sort((a, b) => a.id.compareTo(b.id));
    } catch (e) {
      _report('loadHubs', e);
      return [];
    }
  }

  /// Realtime feed of hub documents. AppState uses this to stay in sync
  /// with changes made from other clients / browser tabs.
  Stream<List<Hub>> watchHubs() {
    if (!_ready) return const Stream.empty();
    return _fs!.collection(_hubsCol).snapshots().map(
      (s) {
        return s.docs.map((d) => Hub.fromJson(d.data())).toList()
          ..sort((a, b) => a.id.compareTo(b.id));
      },
    ).handleError((Object e) => _report('watchHubs', e));
  }

  /// Writes every supplied hub and deletes any doc whose id isn't in the
  /// supplied list. Called after bulk edits where we don't know which
  /// doc changed (e.g. analysis updates).
  Future<void> saveHubs(List<Hub> hubs) async {
    if (!_ready) return;
    try {
      final batch = _fs!.batch();
      final existing = await _fs!.collection(_hubsCol).get();
      final liveIds = hubs.map((h) => h.id).toSet();
      for (final doc in existing.docs) {
        if (!liveIds.contains(doc.id)) batch.delete(doc.reference);
      }
      for (final hub in hubs) {
        batch.set(
          _fs!.collection(_hubsCol).doc(hub.id),
          _hubToFirestore(hub),
        );
      }
      await batch.commit();
    } catch (e) {
      _report('saveHubs', e);
    }
  }

  Future<void> deleteHub(String id) async {
    if (!_ready) return;
    try {
      await _fs!.collection(_hubsCol).doc(id).delete();
    } catch (e) {
      _report('deleteHub', e);
    }
  }

  Map<String, dynamic> _hubToFirestore(Hub hub) {
    final json = hub.toJson();
    // Strip heavy photo payloads to keep docs small & writes snappy.
    json.remove('lastPhotoBase64');
    json.remove('overlayPhotoBase64');
    return json;
  }

  Future<List<HubStateRecord>> loadStateRecords() async {
    if (!_ready) return [];
    try {
      final cutoff =
          DateTime.now().subtract(const Duration(hours: _cleanupHours));
      final snap = await _fs!
          .collection(_recordsCol)
          .where('timestamp', isGreaterThan: cutoff.toIso8601String())
          .orderBy('timestamp')
          .get();
      return snap.docs.map((d) => HubStateRecord.fromJson(d.data())).toList();
    } catch (e) {
      _report('loadStateRecords', e);
      return [];
    }
  }

  Future<void> saveStateRecord(HubStateRecord record) async {
    if (!_ready) return;
    try {
      await _fs!.collection(_recordsCol).add(record.toJson());
    } catch (e) {
      _report('saveStateRecord', e);
    }
    // Fire-and-forget cleanup of old records.
    unawaited(_cleanupOld());
  }

  Future<void> _cleanupOld() async {
    if (!_ready) return;
    try {
      final cutoff =
          DateTime.now().subtract(const Duration(hours: _cleanupHours));
      final snap = await _fs!
          .collection(_recordsCol)
          .where('timestamp', isLessThan: cutoff.toIso8601String())
          .limit(200)
          .get();
      if (snap.docs.isEmpty) return;
      final batch = _fs!.batch();
      for (final doc in snap.docs) {
        batch.delete(doc.reference);
      }
      await batch.commit();
    } catch (e) {
      _report('cleanup', e);
    }
  }

  Future<void> clearAll() async {
    if (!_ready) return;
    try {
      for (final col in [_hubsCol, _recordsCol]) {
        final snap = await _fs!.collection(col).get();
        final batch = _fs!.batch();
        for (final doc in snap.docs) {
          batch.delete(doc.reference);
        }
        await batch.commit();
      }
    } catch (e) {
      _report('clearAll', e);
    }
  }
}
