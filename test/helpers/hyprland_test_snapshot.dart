import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:remya_bar/features/hyprland/hyprland_backend.dart';

const testHyprlandWindow = HyprlandWindow(
  x: 0,
  y: 0,
  width: 800,
  height: 600,
  floating: false,
  stableId: '',
  address: '0xa',
  title: 'Report',
  appId: 'editor',
  workspaceAddress: '3',
  monitorName: 'DP-1',
);

const testHyprlandSlots = [
  HyprlandWorkspaceSlot(
    id: 1,
    name: '1',
    active: false,
    occupied: false,
    urgent: false,
    apps: [],
    windowCount: 0,
  ),
  HyprlandWorkspaceSlot(
    id: 2,
    name: '2',
    active: false,
    occupied: true,
    urgent: false,
    apps: ['other'],
    owner: 'DP-2',
    windowCount: 1,
  ),
  HyprlandWorkspaceSlot(
    id: 3,
    name: 'Writing',
    active: true,
    occupied: true,
    urgent: false,
    apps: ['editor'],
    owner: 'DP-1',
    windowCount: 1,
  ),
  HyprlandWorkspaceSlot(
    id: 4,
    name: '4',
    active: false,
    occupied: false,
    urgent: false,
    apps: [],
    windowCount: 0,
  ),
  HyprlandWorkspaceSlot(
    id: 5,
    name: '5',
    active: false,
    occupied: false,
    urgent: false,
    apps: [],
    windowCount: 0,
  ),
  HyprlandWorkspaceSlot(
    id: 6,
    name: '6',
    active: false,
    occupied: false,
    urgent: false,
    apps: [],
    windowCount: 0,
  ),
  HyprlandWorkspaceSlot(
    id: 7,
    name: '7',
    active: false,
    occupied: false,
    urgent: false,
    apps: [],
    windowCount: 0,
  ),
  HyprlandWorkspaceSlot(
    id: 8,
    name: '8',
    active: false,
    occupied: false,
    urgent: false,
    apps: [],
    windowCount: 0,
  ),
];

const testHyprlandSnapshot = HyprlandSnapshot(
  monitors: [
    HyprlandMonitor(
      width: 1920,
      height: 1080,
      scale: 1,
      fullscreen: false,
      name: 'DP-1',
      outputNumber: 1,
      x: 1920,
      y: 0,
      activeWorkspaceAddress: '3',
      currentWindow: testHyprlandWindow,
      workspaceSlots: testHyprlandSlots,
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
  workspaces: [
    HyprlandWorkspace(
      address: '1',
      name: '1',
      monitorName: 'DP-1',
      windowCount: 0,
      windows: [],
    ),
    HyprlandWorkspace(
      address: '2',
      name: '2',
      monitorName: 'DP-2',
      windowCount: 0,
      windows: [],
    ),
    HyprlandWorkspace(
      address: '3',
      name: 'Writing',
      monitorName: 'DP-1',
      windowCount: 1,
      windows: [testHyprlandWindow],
    ),
    HyprlandWorkspace(
      address: 'Notes',
      name: 'Notes',
      monitorName: 'DP-2',
      windowCount: 0,
      windows: [],
    ),
  ],
);

void registerEmptyIconMock() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const icons = MethodChannel('top.remya.bar/icons');
  setUp(
    () => binding.defaultBinaryMessenger.setMockMethodCallHandler(
      icons,
      (_) async => <String, String>{},
    ),
  );
  tearDown(
    () => binding.defaultBinaryMessenger.setMockMethodCallHandler(icons, null),
  );
}
