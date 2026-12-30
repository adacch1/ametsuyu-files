import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import '../data/preferences_store.dart';

/// A version on GitHub that is newer than this app.
typedef AppRelease = ({String version, String news, int size});

enum UpdateStep { check, download, install }

/// Whether the last question to GitHub is a day old. If somebody sets the clock
/// back, the app asks again.
bool isUpdateCheckDue(int asked, int now) =>
    asked > now || now - asked >= const Duration(days: 1).inMilliseconds;

/// Finds new versions of the app on GitHub, and installs them after a tap.
///
/// `Release.kt` talks to GitHub and Android. It also checks each download.
class Updates extends ChangeNotifier {
  Updates(this._prefs, {required this.transfers}) {
    _channel.setMethodCallHandler((call) async {
      if (step != UpdateStep.download) return;
      progress = call.arguments as double;
      notifyListeners();
    });
    transfers.addListener(_onTransfers);
    _lifecycle;
    unawaited(loaded.then((_) => _daily()));
  }

  static const _channel = MethodChannel('net.ametsuyu.files/updates');

  final PreferencesStore _prefs;

  /// How many transfers run or wait. An update would stop them.
  final ValueListenable<int> transfers;

  late final _lifecycle = AppLifecycleListener(onResume: _daily);

  /// Ends when [version] and [release] are there.
  late final Future<void> loaded = _load();

  /// The version of this app.
  String version = '';

  /// Whether this app replaced an older version.
  bool _updated = false;

  AppRelease? release;
  UpdateStep? step;

  /// The part of the download that is there, from 0 to 1.
  double progress = 0;

  /// Why the last step failed.
  String? problem;

  /// Counts the steps, so that a canceled one can't change anything later.
  int _turn = 0;

  DateTime? get checkedAt => _prefs.updateChecked == 0
      ? null
      : DateTime.fromMillisecondsSinceEpoch(_prefs.updateChecked);

  bool get daily => _prefs.updateDaily;

  Future<void> setDaily(bool value) async {
    await _prefs.setUpdateDaily(value);
    notifyListeners();
    await _daily();
  }

  Future<void> _load() async {
    try {
      final app = await _channel.invokeMapMethod<String, Object?>('app');
      version = app?['version'] as String? ?? '';
      _updated = app?['updated'] == true;
      // The answer of GitHub stays, so the update is still there after a
      // restart.
      release = await _offer();
    } on MissingPluginException {
      return;
    } on PlatformException {
      // The last release on GitHub had no file for this app.
    }
    notifyListeners();
  }

  Future<AppRelease?> _offer() async {
    final answer = _prefs.updateAnswer;
    if (answer == null) return null;
    final offer =
        await _channel.invokeMapMethod<String, Object?>('offer', answer);
    return offer == null
        ? null
        : (
            version: offer['version']! as String,
            news: offer['news']! as String,
            size: offer['size']! as int,
          );
  }

  /// Asks GitHub once a day. If it fails, nobody needs to know.
  Future<void> _daily() async {
    final now = DateTime.now().millisecondsSinceEpoch;
    if (version.isNotEmpty &&
        daily &&
        isUpdateCheckDue(_prefs.updateAsked, now)) {
      await check(quiet: true);
    }
  }

  Future<void> check({bool quiet = false}) =>
      _run(UpdateStep.check, quiet: quiet, (isCurrent) async {
        try {
          await _ask(isCurrent);
        } on PlatformException catch (error) {
          // A phone without a connection asks again as soon as it can.
          if (error.code != 'offline') await _prefs.setUpdateAsked();
          rethrow;
        }
      });

  /// The answer counts, even if the release has no file for this app.
  Future<void> _ask(bool Function() isCurrent) async {
    final answer = await _channel.invokeMethod<String>('ask');
    await _prefs.setUpdateAnswer(answer!);
    AppRelease? offer;
    try {
      offer = await _offer();
    } finally {
      if (isCurrent()) {
        release = offer;
        notifyListeners();
      }
    }
  }

  /// Downloads the update, checks it, and hands it to Android. Android ends the
  /// app before it installs the update, so only a failure or a cancel returns.
  Future<void> start() => _run(UpdateStep.download, (isCurrent) async {
        try {
          await _ask(isCurrent);
        } on PlatformException {
          // Somebody can have replaced the release since the last check. If
          // GitHub doesn't answer, the stored answer has to do. The download
          // tells what is wrong with an answer.
        }
        if (!isCurrent()) return;
        await _channel.invokeMethod<void>('download', _prefs.updateAnswer);
        // A transfer can start during the download. The page tells what to do.
        if (!isCurrent() || transfers.value > 0) return;
        step = UpdateStep.install;
        notifyListeners();
        await _channel.invokeMethod<void>('install');
      });

  /// Android can ask for a while, and a transfer can start in the meantime.
  void _onTransfers() {
    if (step == UpdateStep.install && transfers.value > 0) unawaited(cancel());
  }

  Future<void> cancel() async {
    _turn++;
    step = null;
    notifyListeners();
    await _channel.invokeMethod<void>('cancel');
  }

  Future<void> _run(
      UpdateStep next, Future<void> Function(bool Function() isCurrent) action,
      {bool quiet = false}) async {
    if (step != null) return;
    final turn = ++_turn;
    bool isCurrent() => turn == _turn;
    step = next;
    progress = 0;
    problem = null;
    notifyListeners();
    String? failure;
    try {
      await action(isCurrent);
    } on PlatformException catch (error) {
      if (!quiet) failure = error.message;
    }
    if (!isCurrent()) return;
    step = null;
    problem = failure;
    notifyListeners();
  }

  Future<bool> get isMetered async =>
      await _channel.invokeMethod<bool>('metered') ?? true;

  /// Opens a web page, or returns false if no app can do it.
  Future<bool> browse(String page) async =>
      await _channel.invokeMethod<bool>('browse', page) ?? false;

  /// Whether this version still has to show its news. Nobody needs them after
  /// the first installation.
  bool get hasUnreadNews =>
      _updated && version.isNotEmpty && _prefs.newsSeen != version;

  Future<void> markNewsRead() => _prefs.setNewsSeen(version);

  /// The news of this version from the changelog.
  Future<String> news() async => changelogOf(
      version, await rootBundle.loadString('CHANGELOG.md', cache: false));

  @override
  void dispose() {
    _turn++;
    _channel.setMethodCallHandler(null);
    transfers.removeListener(_onTransfers);
    _lifecycle.dispose();
    super.dispose();
  }
}

/// The section of [version] in a [changelog].
String changelogOf(String version, String changelog) {
  final start = changelog.indexOf('## $version\n');
  if (start < 0) return '';
  final text = changelog.substring(changelog.indexOf('\n', start));
  final end = text.indexOf('\n## ');
  return (end < 0 ? text : text.substring(0, end)).trim();
}
