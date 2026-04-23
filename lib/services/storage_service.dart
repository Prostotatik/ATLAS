import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../models/hub.dart';
import '../models/hub_state_record.dart';
import '../models/traffic_link.dart';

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
  static const _linksCol = 'links';
  static const _recordsCol = 'state_records';
  static const _cleanupHours = 24;

  FirebaseFirestore? _fs;
  bool _ready = false;
  Future<void> _saveHubsChain = Future.value();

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
      final hubs = snap.docs.map((d) => Hub.fromJson(d.data())).toList()
        ..sort((a, b) => a.id.compareTo(b.id));
      final links = hubs.fold<int>(0, (sum, h) => sum + h.outgoingLinks.length);
      debugPrint('[Storage] loadHubs hubs=${hubs.length} links=$links');
      return hubs;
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

  Future<List<TrafficLink>> loadLinks() async {
    if (!_ready) return [];
    try {
      final snap = await _fs!.collection(_linksCol).get();
      final links = snap.docs
          .map((d) => TrafficLink.fromJson({...d.data(), 'id': d.id}))
          .toList();
      debugPrint('[Storage] loadLinks links=${links.length}');
      return links;
    } catch (e) {
      _report('loadLinks', e);
      return [];
    }
  }

  Stream<List<TrafficLink>> watchLinks() {
    if (!_ready) return const Stream.empty();
    return _fs!.collection(_linksCol).snapshots().map((s) {
      final links = s.docs
          .map((d) => TrafficLink.fromJson({...d.data(), 'id': d.id}))
          .toList();
      return links;
    }).handleError((Object e) => _report('watchLinks', e));
  }

  /// Writes every supplied hub and deletes any doc whose id isn't in the
  /// supplied list. Called after bulk edits where we don't know which
  /// doc changed (e.g. analysis updates).
  Future<void> saveHubs(List<Hub> hubs) async {
    if (!_ready) return;
    // Snapshot at call time; prevents later in-memory mutations from
    // changing what this queued write should persist.
    final payload = hubs.map((h) => Hub.fromJson(h.toJson())).toList();
    _saveHubsChain = _saveHubsChain.then((_) async {
      try {
        final links = payload.fold<int>(
          0,
          (sum, h) => sum + h.outgoingLinks.length,
        );
        debugPrint('[Storage] saveHubs start hubs=${payload.length} links=$links');
        final batch = _fs!.batch();
        final existing = await _fs!.collection(_hubsCol).get();
        final liveIds = payload.map((h) => h.id).toSet();
        for (final doc in existing.docs) {
          if (!liveIds.contains(doc.id)) batch.delete(doc.reference);
        }
        for (final hub in payload) {
          batch.set(
            _fs!.collection(_hubsCol).doc(hub.id),
            _hubToFirestore(hub),
            SetOptions(merge: true),
          );
        }
        await batch.commit();
        debugPrint('[Storage] saveHubs done hubs=${payload.length} links=$links');
      } catch (e) {
        _report('saveHubs', e);
      }
    });
    await _saveHubsChain;
  }

  /// Persists only the outgoing links field for a single hub.
  /// This avoids full-collection rewrites for link-only edits.
  Future<bool> saveHubOutgoingLinks(
    String hubId,
    List<TrafficLink> outgoingLinks,
  ) async {
    if (!_ready) return false;
    final payload = outgoingLinks
        .map((l) => Map<String, dynamic>.from(l.toJson()))
        .toList(growable: false);
    var ok = true;
    _saveHubsChain = _saveHubsChain.then((_) async {
      try {
        debugPrint(
          '[Storage] saveHubOutgoingLinks start hub=$hubId links=${payload.length}',
        );
        await _fs!.collection(_hubsCol).doc(hubId).set({
          'outgoingLinks': payload,
        }, SetOptions(merge: true));
        debugPrint(
          '[Storage] saveHubOutgoingLinks done hub=$hubId links=${payload.length}',
        );
      } catch (e) {
        ok = false;
        _report('saveHubOutgoingLinks', e);
      }
    });
    await _saveHubsChain;
    return ok;
  }

  Future<bool> upsertLink(TrafficLink link) async {
    if (!_ready) return false;
    var ok = true;
    _saveHubsChain = _saveHubsChain.then((_) async {
      try {
        debugPrint('[Storage] upsertLink start id=${link.id}');
        await _fs!.collection(_linksCol).doc(link.id).set(link.toJson());
        debugPrint('[Storage] upsertLink done id=${link.id}');
      } catch (e) {
        ok = false;
        _report('upsertLink', e);
      }
    });
    await _saveHubsChain;
    return ok;
  }

  Future<bool> deleteLink(String linkId) async {
    if (!_ready) return false;
    var ok = true;
    _saveHubsChain = _saveHubsChain.then((_) async {
      try {
        debugPrint('[Storage] deleteLink start id=$linkId');
        await _fs!.collection(_linksCol).doc(linkId).delete();
        debugPrint('[Storage] deleteLink done id=$linkId');
      } catch (e) {
        ok = false;
        _report('deleteLink', e);
      }
    });
    await _saveHubsChain;
    return ok;
  }

  Future<bool> deleteLinksForHub(String hubId) async {
    if (!_ready) return false;
    var ok = true;
    _saveHubsChain = _saveHubsChain.then((_) async {
      try {
        final fromSnap = await _fs!
            .collection(_linksCol)
            .where('fromHubId', isEqualTo: hubId)
            .get();
        final toSnap = await _fs!
            .collection(_linksCol)
            .where('toHubId', isEqualTo: hubId)
            .get();
        final refs = <DocumentReference<Map<String, dynamic>>>{
          ...fromSnap.docs.map((d) => d.reference),
          ...toSnap.docs.map((d) => d.reference),
        };
        if (refs.isEmpty) return;
        final batch = _fs!.batch();
        for (final ref in refs) {
          batch.delete(ref);
        }
        await batch.commit();
        debugPrint('[Storage] deleteLinksForHub hub=$hubId count=${refs.length}');
      } catch (e) {
        ok = false;
        _report('deleteLinksForHub', e);
      }
    });
    await _saveHubsChain;
    return ok;
  }

  Future<bool> deleteLinksForTrafficLight(String hubId, String tlId) async {
    if (!_ready) return false;
    var ok = true;
    _saveHubsChain = _saveHubsChain.then((_) async {
      try {
        final fromSnap = await _fs!
            .collection(_linksCol)
            .where('fromHubId', isEqualTo: hubId)
            .where('fromTrafficLightId', isEqualTo: tlId)
            .get();
        final toSnap = await _fs!
            .collection(_linksCol)
            .where('toHubId', isEqualTo: hubId)
            .where('toTrafficLightId', isEqualTo: tlId)
            .get();
        final refs = <DocumentReference<Map<String, dynamic>>>{
          ...fromSnap.docs.map((d) => d.reference),
          ...toSnap.docs.map((d) => d.reference),
        };
        if (refs.isEmpty) return;
        final batch = _fs!.batch();
        for (final ref in refs) {
          batch.delete(ref);
        }
        await batch.commit();
        debugPrint(
          '[Storage] deleteLinksForTrafficLight hub=$hubId tl=$tlId count=${refs.length}',
        );
      } catch (e) {
        ok = false;
        _report('deleteLinksForTrafficLight', e);
      }
    });
    await _saveHubsChain;
    return ok;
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
    // Link field is persisted via saveHubOutgoingLinks only to avoid
    // stale bulk writes wiping links during frequent hub updates.
    json.remove('outgoingLinks');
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
      for (final col in [_hubsCol, _linksCol, _recordsCol]) {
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
