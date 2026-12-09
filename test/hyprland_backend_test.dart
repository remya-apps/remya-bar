import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/features/hyprland/hyprland_backend.dart';

import 'helpers/hyprland_test_snapshot.dart';

void main() {
  registerEmptyIconMock();

  test(
    'shared Hyprland events refresh once and notify only the changed output',
    () async {
      final events = StreamController<HyprlandUpdate>(sync: true);
      final secondRead = Completer<void>();
      final changed = Completer<HyprlandSnapshot>();
      var subscriptions = 0;
      var reads = 0;
      final store = HyprlandStore(
        watch: () {
          subscriptions++;
          return events.stream;
        },
        readSnapshot: ({required slotCount}) async {
          if (++reads == 1) return testHyprlandSnapshot;
          secondRead.complete();
          return changed.future;
        },
      );
      final first = HyprlandBackend(outputName: 'DP-1', store: store);
      final second = HyprlandBackend(outputName: 'DP-2', store: store);
      addTearDown(() async {
        first.dispose();
        expect(events.hasListener, isTrue);
        second.dispose();
        expect(events.hasListener, isFalse);
        store.dispose();
        await events.close();
      });
      first.start();
      second.start();
      await store.setWorkspaceCount(8);
      expect(subscriptions, 1);
      expect(reads, 1);
      expect(first.output?.name, 'DP-1');
      expect(second.output?.name, 'DP-2');

      var firstChanges = 0;
      var secondChanges = 0;
      first.addListener(() => firstChanges++);
      second.addListener(() => secondChanges++);
      for (var i = 0; i < 20; i++) {
        events.add(
          const HyprlandUpdate(kind: 'event', name: 'fullscreen', data: '1'),
        );
      }
      await secondRead.future;
      changed.complete(
        HyprlandSnapshot(
          monitors: [
            for (final output in testHyprlandSnapshot.monitors)
              HyprlandMonitor(
                width: 1920,
                height: 1080,
                scale: 1,
                fullscreen: output.name == 'DP-2',
                name: output.name,
                outputNumber: output.outputNumber,
                x: output.x,
                y: output.y,
                activeWorkspaceAddress: output.activeWorkspaceAddress,
                specialWorkspaceAddress: output.specialWorkspaceAddress,
                specialWorkspaceName: output.specialWorkspaceName,
                currentWindow: output.currentWindow,
                workspaceSlots: [
                  for (final slot in output.workspaceSlots)
                    HyprlandWorkspaceSlot(
                      id: slot.id,
                      name: slot.name,
                      active: slot.active,
                      occupied: slot.occupied,
                      windowCount: slot.windowCount,
                      owner: slot.owner,
                      urgent: slot.urgent,
                      apps: [...slot.apps],
                    ),
                ],
              ),
          ],
          workspaces: testHyprlandSnapshot.workspaces,
        ),
      );
      await store.setWorkspaceCount(8);
      expect(reads, 2);
      expect(firstChanges, 0);
      expect(secondChanges, 1);
      expect(second.output?.fullscreen, isTrue);
      expect(store.snapshotReads, 2);
      expect(store.snapshotRevision, 2);
      expect(store.capturedAt, isNotNull);

      events.add(
        const HyprlandUpdate(kind: 'event', name: 'focusedmon', data: 'DP-2,2'),
      );
      expect(first.isFocused, isFalse);
      expect(second.isFocused, isTrue);
      expect(firstChanges, 0);
      expect(secondChanges, 2);
    },
  );

  test(
    'a snapshot from a disconnected Hyprland generation is discarded',
    () async {
      final events = StreamController<HyprlandUpdate>(sync: true);
      final completion = Completer<HyprlandSnapshot>();
      final store = HyprlandStore(
        watch: () => events.stream,
        readSnapshot: ({required slotCount}) => completion.future,
      )..start();
      final output = HyprlandBackend(outputName: 'DP-1', store: store);
      addTearDown(() async {
        output.dispose();
        store.dispose();
        await events.close();
      });

      events.add(
        const HyprlandUpdate(kind: 'disconnected', name: '', data: ''),
      );
      completion.complete(testHyprlandSnapshot);
      await store.setWorkspaceCount(8);
      expect(output.connected, isFalse);
      expect(output.output, isNull);
      expect(output.error, 'Hyprland unavailable');
    },
  );

  test('workspace count retries after a failed snapshot', () async {
    final counts = <int>[];
    final backend = HyprlandBackend(
      outputName: 'DP-1',
      readSnapshot: ({required slotCount}) async {
        counts.add(slotCount);
        if (counts.length == 1) throw StateError('Compositor unavailable');
        return testHyprlandSnapshot;
      },
    );
    addTearDown(backend.dispose);
    await backend.setWorkspaceCount(10);
    expect(backend.error, 'Hyprland unavailable');
    await backend.setWorkspaceCount(10);
    expect(backend.error, isNull);
    await backend.setWorkspaceCount(10);
    expect(counts, [10, 10]);
  });

  test('workspace snapshots publish only the latest count', () async {
    final counts = <int>[];
    final first = Completer<HyprlandSnapshot>();
    final entered = Completer<void>();
    final backend = HyprlandBackend(
      outputName: 'DP-1',
      readSnapshot: ({required slotCount}) async {
        counts.add(slotCount);
        if (counts.length == 1) {
          entered.complete();
          return first.future;
        }
        return testHyprlandSnapshot;
      },
    );
    addTearDown(backend.dispose);
    var changes = 0;
    backend.addListener(() => changes++);
    final eight = backend.setWorkspaceCount(8);
    await entered.future;
    final ten = backend.setWorkspaceCount(10);
    final six = backend.setWorkspaceCount(6);
    first.complete(testHyprlandSnapshot);
    await Future.wait([eight, ten, six]);
    expect(counts, [8, 6]);
    expect(changes, 1);
  });

  test('disposing drops a pending workspace snapshot', () async {
    final pending = Completer<HyprlandSnapshot>();
    final entered = Completer<void>();
    final backend = HyprlandBackend(
      outputName: 'DP-1',
      readSnapshot: ({required slotCount}) {
        entered.complete();
        return pending.future;
      },
    );
    final reading = backend.setWorkspaceCount(10);
    await entered.future;
    backend.dispose();
    pending.complete(testHyprlandSnapshot);
    await reading;
    expect(backend.connected, isFalse);
    expect(backend.output, isNull);
  });

  test('ambiguous output geometry does not select another monitor', () async {
    final backend = HyprlandBackend(
      outputX: 0,
      outputY: 0,
      readSnapshot: ({required slotCount}) async => const HyprlandSnapshot(
        monitors: [
          HyprlandMonitor(
            width: 1920,
            height: 1080,
            scale: 1,
            fullscreen: false,
            name: 'DP-1',
            outputNumber: 1,
            x: 0,
            y: 0,
            activeWorkspaceAddress: '1',
            workspaceSlots: [],
          ),
          HyprlandMonitor(
            width: 1920,
            height: 1080,
            scale: 1,
            fullscreen: false,
            name: 'DP-2',
            outputNumber: 2,
            x: 0,
            y: 0,
            activeWorkspaceAddress: '2',
            workspaceSlots: [],
          ),
        ],
        workspaces: [],
      ),
    );
    addTearDown(backend.dispose);
    await backend.refresh();
    expect(backend.output, isNull);
    expect(backend.error, 'Output unavailable');
  });

  test('geometry resolves own output and failed reads preserve its last valid state', () async {
    var fail = false;
    final backend = HyprlandBackend(
      outputX: 1920,
      outputY: 0,
      readSnapshot: ({required slotCount}) async {
        if (fail) throw StateError('Disconnected');
        return testHyprlandSnapshot;
      },
    );
    addTearDown(backend.dispose);
    await backend.refresh();
    expect(backend.output?.name, 'DP-1');
    expect(backend.workspaces.map((workspace) => workspace.address), [
      '1',
      '3',
    ]);
    expect(backend.currentWindow?.title, 'Report');
    fail = true;
    await backend.refresh();
    expect(backend.error, 'Hyprland unavailable');
    expect(backend.currentWindow, testHyprlandWindow);
    backend.updateOutput(x: 0, y: 0);
    expect(backend.output?.name, 'DP-2');
    expect(backend.currentWindow, isNull);
    backend.updateOutput(x: -500, y: 0);
    expect(backend.output, isNull);
    expect(backend.workspaces, isEmpty);
  });

  test(
    'concurrent refreshes coalesce without overlapping snapshot reads',
    () async {
      final firstRead = Completer<HyprlandSnapshot>();
      var reads = 0;
      var concurrent = 0;
      var maximum = 0;
      final backend = HyprlandBackend(
        outputName: 'DP-1',
        readSnapshot: ({required slotCount}) async {
          reads++;
          concurrent++;
          if (concurrent > maximum) maximum = concurrent;
          final snapshot = reads == 1
              ? await firstRead.future
              : testHyprlandSnapshot;
          concurrent--;
          return snapshot;
        },
      );
      addTearDown(backend.dispose);
      final initial = backend.refresh();
      final pending = [for (var i = 0; i < 20; i++) backend.refresh()];
      firstRead.complete(testHyprlandSnapshot);
      await Future.wait([initial, ...pending]);
      expect(reads, 2);
      expect(maximum, 1);
    },
  );

  test(
    'icon classes are looked up once and invalid native paths are ignored',
    () async {
      var lookups = 0;
      const icons = MethodChannel('top.remya.bar/icons');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(icons, (call) async {
            expect(call.method, 'lookup');
            expect(call.arguments, containsAll(['other', 'editor']));
            lookups++;
            return {
              'other': '/tmp/other.png',
              'editor': '/tmp/editor.svg',
              'unrequested': '/tmp/unrequested.png',
            };
          });
      final backend = HyprlandBackend(
        outputName: 'DP-1',
        readSnapshot: ({required slotCount}) async => testHyprlandSnapshot,
      );
      addTearDown(backend.dispose);
      await backend.refresh();
      await Future<void>.delayed(Duration.zero);
      await backend.refresh();
      await Future<void>.delayed(Duration.zero);
      expect(lookups, 1);
      expect(backend.iconPath('other'), '/tmp/other.png');
      expect(backend.iconPath('editor'), isNull);
      expect(backend.iconPath('unrequested'), isNull);
    },
  );
}
