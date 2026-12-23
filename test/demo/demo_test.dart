// Copyright 2026 Pigs Can Fly Labs LLC
// SPDX-License-Identifier: Apache-2.0
//
// Demo mode and the ordinary app are the same app to the operating system: on
// one phone they share preferences, a keychain and folders. A demo used to add
// its made-up devices to the ordinary app's, offer the ordinary app's saved
// radio images, and save made-up ones among them, ready to be written to a
// real radio.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:liberated_bread_mobile/core/camera_stream_url.dart';
import 'package:liberated_bread_mobile/core/network_overrides.dart';
import 'package:liberated_bread_mobile/demo/demo.dart';
import 'package:liberated_bread_mobile/demo/demo_network.dart';
import 'package:liberated_bread_mobile/providers/adopt_provider.dart';
import 'package:liberated_bread_mobile/providers/classic_printer_provider.dart';
import 'package:liberated_bread_mobile/providers/radio_programmer_provider.dart';
import 'package:liberated_bread_mobile/providers/settings_store_provider.dart';
import 'package:liberated_bread_mobile/services/camera_video_player.dart';
import 'package:liberated_bread_mobile/services/in_memory_settings_store.dart';
import 'package:liberated_bread_mobile/services/radio_programmer.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../helpers/demo_mode.dart';

/// The ordinary app's folders, under one that is thrown away.
class _OrdinaryFolders extends PathProviderPlatform {
  final Directory root;

  _OrdinaryFolders(this.root);

  String _folder(String name) =>
      (Directory('${root.path}/$name')..createSync(recursive: true)).path;

  @override
  Future<String?> getTemporaryPath() async => _folder('temporary');
  @override
  Future<String?> getApplicationSupportPath() async => _folder('support');
  @override
  Future<String?> getApplicationDocumentsPath() async => _folder('documents');
  @override
  Future<String?> getApplicationCachePath() async => _folder('cache');
  @override
  Future<String?> getDownloadsPath() async => _folder('downloads');
}

void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('demo-test-');
    addTearDown(() => root.delete(recursive: true));
    demoModeForThisTest();
    PathProviderPlatform.instance = _OrdinaryFolders(root);
  });

  ProviderContainer startedDemo() {
    final container = ProviderContainer(overrides: startDemo());
    addTearDown(container.dispose);
    return container;
  }

  test('keeps its own preferences', () async {
    SharedPreferences.setMockInitialValues({'saved_devices': 'ordinary'});

    startDemo();
    final demo = await SharedPreferences.getInstance();
    expect(demo.getKeys(), isEmpty);
    await demo.setString('saved_devices', 'demo');

    SharedPreferences.resetStatic();
    final ordinary = await SharedPreferences.getInstance();
    expect(ordinary.getKeys(), {'saved_devices'});
    expect(ordinary.getString('saved_devices'), 'ordinary');
  });

  test('keeps its secrets in memory, where there is no keychain', () {
    expect(
      startedDemo().read(settingsStoreProvider),
      isA<InMemorySettingsStore>(),
    );
  });

  test('keeps its own folders, and they are there to write in', () async {
    final ordinary = [
      await getApplicationDocumentsDirectory(),
      await getApplicationSupportDirectory(),
      await getApplicationCacheDirectory(),
    ];
    final temporary = await getTemporaryDirectory();
    final downloads = await getDownloadsDirectory();

    startDemo();
    final demo = [
      await getApplicationDocumentsDirectory(),
      await getApplicationSupportDirectory(),
      await getApplicationCacheDirectory(),
    ];
    final paths = [for (final folder in demo) folder.path];
    expect(paths.toSet(), hasLength(3), reason: 'each its own');
    expect(paths, everyElement(contains('demo')));
    expect(paths, isNot(contains(anyOf([for (final o in ordinary) o.path]))));
    for (final folder in demo) {
      expect(folder.existsSync(), isTrue, reason: folder.path);
    }

    expect((await getTemporaryDirectory()).path, temporary.path);
    expect(
      (await getDownloadsDirectory())?.path,
      downloads?.path,
      reason: 'a file someone asked for goes where they will look for it',
    );
  });

  test('a made-up radio image is never offered for a real radio', () async {
    RadioCodeplug codeplug(int fill) => RadioCodeplug(
      modelId: 'uv-5r',
      image: Uint8List.fromList(List.generate(64, (i) => i ^ fill)),
      readAt: DateTime.utc(2026, 1, 1 + fill),
    );
    final ordinary = ProviderContainer();
    addTearDown(ordinary.dispose);
    final ordinaryStore = ordinary.read(codeplugBackupStoreProvider);
    await ordinaryStore.save(codeplug(1));

    final demoStore = startedDemo().read(codeplugBackupStoreProvider);
    expect(await demoStore.list(), isEmpty);
    await demoStore.save(codeplug(2));
    expect(await demoStore.list(), hasLength(1));

    PathProviderPlatform.instance = _OrdinaryFolders(root);
    final kept = await ordinaryStore.list();
    expect(
      [for (final backup in kept) backup.takenAt.toUtc()],
      [codeplug(1).readAt],
    );
  });

  test('has no way out but the simulated devices', () async {
    final container = startedDemo();
    expect(NetworkOverrides.global, isA<DemoNetwork>());
    expect(IOOverrides.current, same(NetworkOverrides.global));
    expect(HttpOverrides.current, isNotNull);

    expect(container.read(wifiNetworkScannerProvider).isSupported, isFalse);
    await expectLater(
      container.read(classicSppServiceProvider).pair('00:11:22:33:44:55'),
      throwsA(isA<Exception>().having((e) => '$e', 'message', notInDemoMode)),
    );

    // The phone's own video player, which fetches for itself.
    final video = container.read(cameraVideoSessionFactoryProvider)(
      Uri.parse('rtsp://203.0.113.7/live'),
      CameraStreamKind.rtsp,
    );
    await expectLater(video.start(), throwsA(isA<DemoNetworkException>()));
  });
}
