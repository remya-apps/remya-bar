import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/features/media/remote_media_artwork.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'remote artwork follows the approved connection and shares cache',
    () async {
      final bytes = await File('assets/icons/media-artwork.png').readAsBytes();
      final requests = <String>[];
      final store = RemoteMediaArtwork(
        fetch: ({required url}) async {
          requests.add(url);
          return bytes;
        },
      );
      addTearDown(store.dispose);

      const first = (owner: 'bus:1.8', url: 'https://example.com/cover');
      const next = (owner: 'bus:1.8', url: 'https://example.com/next-cover');
      const replacement = (owner: 'bus:1.9', url: 'https://example.com/cover');

      Future<void> waitForCover(RemoteArtworkSource source) {
        final ready = Completer<void>();
        void observe() {
          if (store.image(source) != null) {
            store.removeListener(observe);
            ready.complete();
          }
        }

        store.addListener(observe);
        return ready.future;
      }

      store.synchronize(first, {first.owner});
      expect(store.needsApproval(first), isTrue);
      expect(requests, isEmpty);
      store.approve(replacement);
      expect(requests, isEmpty);

      final firstCover = waitForCover(first);
      store.approve(first);
      store.approve(first);
      expect(store.needsApproval(first), isFalse);
      await firstCover;
      final cachedCover = store.image(first);
      expect(store.image(first), same(cachedCover));

      final nextCover = waitForCover(next);
      store.synchronize(next, {first.owner});
      expect(store.needsApproval(next), isFalse);
      await nextCover;
      store.synchronize(first, {first.owner});
      expect(store.image(first), same(cachedCover));
      expect(requests, [first.url, next.url]);

      store.synchronize(replacement, {replacement.owner});
      expect(store.image(first), isNull);
      expect(store.image(replacement), isNull);
      expect(store.needsApproval(replacement), isTrue);
      expect(requests, [first.url, next.url]);
    },
  );

  test(
    'disconnect discards a previous grant even with the same owner',
    () async {
      const source = (owner: 'bus:1.8', url: 'https://example.com/cover');
      final startedAgain = Completer<void>();
      final pending = <Completer<Uint8List?>>[];
      final store = RemoteMediaArtwork(
        fetch: ({required url}) {
          final response = Completer<Uint8List?>();
          pending.add(response);
          if (pending.length == 2) startedAgain.complete();
          return response.future;
        },
      );
      addTearDown(store.dispose);

      store.synchronize(source, {source.owner});
      store.approve(source);
      expect(pending, isEmpty);
      store.addListener(() {});
      store.synchronize(null, {});
      store.synchronize(source, {source.owner});
      expect(store.needsApproval(source), isTrue);
      store.approve(source);
      pending[0].complete(null);
      await startedAgain.future;
      pending[1].complete(null);
      await Future<void>.delayed(Duration.zero);
      expect(pending, hasLength(2));
    },
  );
}
