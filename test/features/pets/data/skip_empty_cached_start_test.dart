import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:furry_diary/features/pets/data/pet_repository.dart';
import 'package:mocktail/mocktail.dart';

class _Snap extends Mock implements QuerySnapshot<int> {}

class _Meta extends Mock implements SnapshotMetadata {}

QuerySnapshot<int> snap({required bool fromCache, required bool empty}) {
  final meta = _Meta();
  when(() => meta.isFromCache).thenReturn(fromCache);
  final s = _Snap();
  when(() => s.metadata).thenReturn(meta);
  when(() => s.docs).thenReturn(empty ? const [] : [_Doc()]);
  return s;
}

// ignore: subtype_of_sealed_class
class _Doc extends Mock implements QueryDocumentSnapshot<int> {}

void main() {
  test('holds an empty cached start until the server snapshot', () async {
    final source = StreamController<QuerySnapshot<int>>();
    final out = <QuerySnapshot<int>>[];
    skipEmptyCachedStart(source.stream).listen(out.add);

    final server = snap(fromCache: false, empty: false);
    source.add(snap(fromCache: true, empty: true));
    await pumpEventQueue();
    expect(out, isEmpty);

    source.add(server);
    await pumpEventQueue();
    expect(out, [server]);
    await source.close();
  });

  test('releases the empty cached start after the wait (offline)', () async {
    final source = StreamController<QuerySnapshot<int>>();
    final out = <QuerySnapshot<int>>[];
    skipEmptyCachedStart(source.stream, wait: const Duration(milliseconds: 20))
        .listen(out.add);

    final cached = snap(fromCache: true, empty: true);
    source.add(cached);
    await Future<void>.delayed(const Duration(milliseconds: 60));
    expect(out, [cached]);
    await source.close();
  });

  test('passes an empty cached snapshot once started', () async {
    final source = StreamController<QuerySnapshot<int>>();
    final out = <QuerySnapshot<int>>[];
    skipEmptyCachedStart(source.stream).listen(out.add);

    final first = snap(fromCache: true, empty: false);
    final emptied = snap(fromCache: true, empty: true);
    source
      ..add(first)
      ..add(emptied);
    await pumpEventQueue();
    expect(out, [first, emptied]);
    await source.close();
  });
}
