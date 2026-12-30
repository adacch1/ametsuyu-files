import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// Plays UpdateChannel.kt. The version of the app is 1.4.0.
class NativeUpdates {
  NativeUpdates() {
    _messenger.setMockMethodCallHandler(_channel, _answer);
    addTearDown(() => _messenger.setMockMethodCallHandler(_channel, null));
  }

  static const _channel = MethodChannel('net.ametsuyu.files/updates');
  static const damaged = 'The download is damaged. Try again.';
  static const withdrawn = "GitHub doesn't offer this update anymore.";
  static const noFile =
      'The latest release on GitHub has no file for this app.';

  final _messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;

  final calls = <String>[];
  String? page;
  bool updated = false;
  bool metered = false;

  /// The version on GitHub, [noFile], or the code of an error.
  String latest = '1.5.0';

  /// The version of the last download.
  String? downloaded;

  // A widget test has a clock of its own, so these start in the test.
  late final download = Completer<void>(), install = Completer<void>();

  void failDownload() => download
      .completeError(PlatformException(code: 'update', message: damaged));

  Future<Object?> _answer(MethodCall call) async {
    calls.add(call.method);
    if (call.arguments == noFile) {
      throw PlatformException(code: 'update', message: noFile);
    }
    switch (call.method) {
      case 'app':
        return {'version': '1.4.0', 'updated': updated};
      case 'ask':
        if (latest.contains('.')) return latest;
        throw PlatformException(code: latest, message: 'No answer.');
      case 'offer':
        if (call.arguments == '1.4.0') return null;
        return {
          'version': call.arguments,
          'news':
              '- Copy files **faster**.\r\n- Read the [guide](https://example.com/guide).',
          'size': 25 << 20,
        };
      case 'metered':
        return metered;
      case 'browse':
        page = call.arguments as String;
        return page!.startsWith('https://github.com/');
      case 'download':
        if (call.arguments == '1.4.0') {
          throw PlatformException(code: 'update', message: withdrawn);
        }
        downloaded = call.arguments as String;
        await download.future;
      case 'install':
        await install.future;
    }
    return null;
  }

  Future<void> progress(double part) => _messenger.handlePlatformMessage(
      _channel.name,
      _channel.codec.encodeMethodCall(MethodCall('progress', part)),
      (_) {});
}
