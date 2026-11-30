import 'dart:io';

import 'package:bett_box/common/common.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('checks the installed build for revision tags', () {
    bool hasUpdate(String tag, {bool isPrerelease = false}) =>
        AppUpdater.hasUpdate(
          tagName: tag,
          installedVersion: '1.20.2',
          installedBuildNumber: '2026112602',
          isPrerelease: isPrerelease,
        );

    expect(hasUpdate('v1.20.2+2026112603'), isTrue);
    expect(hasUpdate('v1.20.2+2026112602'), isFalse);
    expect(hasUpdate('v1.20.2+2026112601'), isFalse);
    expect(hasUpdate('v1.20.2+2026112602', isPrerelease: true), isFalse);
    expect(hasUpdate('v1.20.3+2026112701'), isTrue);
    expect(hasUpdate('v1.20.3'), isTrue);
    expect(hasUpdate('v1.20.2'), isFalse);
    expect(hasUpdate('v1.20.2', isPrerelease: true), isTrue);
  });

  test(
    'revision tags use the same remote asset but distinct local files',
    () async {
      const first = 'v1.20.2+2026112602';
      const second = 'v1.20.2+2026112603';
      final assetName = appUpdater.assetName('v1.20.2');
      expect(appUpdater.assetName(first), assetName);
      expect(appUpdater.assetName(second), assetName);
      expect(
        Uri.parse(appUpdater.releaseTagUrl(first)).pathSegments.last,
        first,
      );

      final temp = await Directory.systemTemp.createTemp('bettbox-updater-');
      const pathProvider = MethodChannel('plugins.flutter.io/path_provider');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(pathProvider, (_) async => temp.path);
      addTearDown(() async {
        messenger.setMockMethodCallHandler(pathProvider, null);
        await temp.delete(recursive: true);
      });

      final updateDir = await Directory(p.join(temp.path, 'update')).create();
      final firstFile = File(
        p.join(
          updateDir.path,
          assetName.replaceFirst('1.20.2', '1.20.2+2026112602'),
        ),
      );
      final secondFile = File(
        p.join(
          updateDir.path,
          assetName.replaceFirst('1.20.2', '1.20.2+2026112603'),
        ),
      );
      final legacyFile = File(p.join(updateDir.path, assetName));
      await firstFile.writeAsString('first');
      await secondFile.writeAsString('second');
      await legacyFile.writeAsString('legacy');

      expect(
        await (await appUpdater.findDownloaded(first))?.readAsString(),
        'first',
      );
      expect(
        await (await appUpdater.findDownloaded(second))?.readAsString(),
        'second',
      );

      await appUpdater.removeVersion('1.20.2', '2026112602');
      expect(await appUpdater.findDownloaded(first), isNull);
      expect(await appUpdater.findDownloaded('v1.20.2'), isNull);
      expect(await appUpdater.findDownloaded(second), isNotNull);
    },
  );
}
