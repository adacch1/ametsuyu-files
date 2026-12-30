import 'dart:async';

import 'package:filebrowser_mobile/src/data/preferences_store.dart';
import 'package:filebrowser_mobile/src/ui/update_views.dart';
import 'package:filebrowser_mobile/src/updates/updates.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/native_updates.dart';

void main() {
  late NativeUpdates native;
  late PreferencesStore prefs;
  late ValueNotifier<int> transfers;

  int hoursAgo(int hours) =>
      DateTime.now().subtract(Duration(hours: hours)).millisecondsSinceEpoch;

  Future<Updates> open([Map<String, Object> saved = const {}]) async {
    SharedPreferences.setMockInitialValues(saved);
    prefs = await PreferencesStore.create();
    transfers = ValueNotifier(0);
    final updates = Updates(prefs, transfers: transfers);
    addTearDown(updates.dispose);
    await pumpEventQueue();
    return updates;
  }

  int questions() => native.calls.where((call) => call == 'ask').length;

  Future<void> comeBack() async {
    final binding = TestWidgetsFlutterBinding.instance;
    binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await pumpEventQueue();
  }

  setUp(() => native = NativeUpdates());

  test('a day has to pass between two checks', () {
    const day = 24 * 60 * 60 * 1000;
    expect(isUpdateCheckDue(0, day), isTrue);
    expect(isUpdateCheckDue(5000, 5000 + day - 1), isFalse);
    expect(isUpdateCheckDue(5000, 5000 + day), isTrue);
    expect(isUpdateCheckDue(5000, 4999), isTrue, reason: 'clock set back');
  });

  test('asks GitHub at the start, and not again on the same day', () async {
    final updates = await open();
    expect(questions(), 1);
    expect(updates.release?.version, '1.5.0');
    expect(updates.checkedAt, isNotNull);
    await comeBack();
    expect(questions(), 1);
  });

  test('keeps the update after a restart without a new question', () async {
    final updates = await open({
      'update_answer': '1.5.0',
      'update_asked': hoursAgo(23),
      'update_checked': hoursAgo(23),
    });
    expect(questions(), 0);
    expect(updates.release?.version, '1.5.0');
  });

  test('offers no update that is installed already', () async {
    final updates =
        await open({'update_answer': '1.4.0', 'update_asked': hoursAgo(1)});
    expect(updates.release, isNull);
  });

  test('asks again after a day', () async {
    final updates = await open({'update_asked': hoursAgo(25)});
    expect(questions(), 1);
    expect(updates.problem, isNull);
  });

  test('without a connection, asks again as soon as you come back', () async {
    native.latest = 'offline';
    final updates = await open();
    expect(updates.problem, isNull, reason: 'nobody asked for this check');
    expect(updates.checkedAt, isNull);
    native.latest = '1.5.0';
    await comeBack();
    expect(questions(), 2);
    expect(updates.release?.version, '1.5.0');
  });

  test('an error of GitHub counts as the question of the day', () async {
    native.latest = 'update';
    final updates = await open();
    await comeBack();
    expect(questions(), 1);
    expect(updates.checkedAt, isNull);
  });

  test('the switch stops the daily check, but not the button', () async {
    final updates = await open({'update_daily': false});
    await comeBack();
    expect(questions(), 0);
    native.latest = 'update';
    await updates.check();
    expect(questions(), 1);
    expect(updates.problem, 'No answer.');
    expect(updates.step, isNull);
  });

  test('downloads and installs', () async {
    final updates = await open();
    final done = updates.start();
    await pumpEventQueue();
    expect(updates.step, UpdateStep.download);
    await native.progress(0.4);
    expect(updates.progress, 0.4);
    expect(native.calls, isNot(contains('install')));
    native.download.complete();
    await pumpEventQueue();
    expect(updates.step, UpdateStep.install);
    // Android asked, and the person said no.
    native.install.complete();
    await done;
    expect(updates.step, isNull);
    expect(updates.problem, isNull);
    expect(updates.release, isNotNull);
  });

  test('installs the version that GitHub has at the time of the tap', () async {
    final updates = await open();
    native.latest = '1.6.0';
    unawaited(updates.start());
    await pumpEventQueue();
    expect(native.downloaded, '1.6.0');
    expect(updates.release?.version, '1.6.0');
  });

  test('installs the last known version if GitHub does not answer', () async {
    for (final error in ['offline', 'update']) {
      native.latest = '1.5.0';
      native.downloaded = null;
      final updates = await open();
      native.latest = error;
      unawaited(updates.start());
      await pumpEventQueue();
      expect(native.downloaded, '1.5.0');
      expect(updates.problem, isNull);
    }
  });

  test('says when GitHub does not offer the update anymore', () async {
    final updates = await open();
    native.latest = '1.4.0';
    await updates.start();
    expect(updates.problem, NativeUpdates.withdrawn);
    expect(updates.release, isNull);
    expect(native.downloaded, isNull);
  });

  test('does not go back to an older release if the latest has no file',
      () async {
    final updates = await open();
    native.latest = NativeUpdates.noFile;
    await updates.start();
    expect(updates.problem, NativeUpdates.noFile);
    expect(updates.release, isNull);
    expect(native.downloaded, isNull);

    final later = await open({
      'update_answer': NativeUpdates.noFile,
      'update_asked': hoursAgo(1),
    });
    expect(later.version, '1.4.0');
    expect(later.release, isNull);
  });

  test('a cancel during the question to GitHub stops the download', () async {
    final updates = await open();
    unawaited(updates.start());
    await updates.cancel();
    await pumpEventQueue();
    expect(native.calls, isNot(contains('download')));
    expect(updates.step, isNull);
  });

  test('says which check of the download failed, and does not install',
      () async {
    final updates = await open();
    final done = updates.start();
    await pumpEventQueue();
    native.failDownload();
    await done;
    expect(updates.problem, NativeUpdates.damaged);
    expect(updates.step, isNull);
    expect(native.calls, isNot(contains('install')));
  });

  test('does not install after a transfer started', () async {
    final updates = await open();
    native.download.complete();
    transfers.value = 1;
    await updates.start();
    expect(native.calls, isNot(contains('install')));
    expect(updates.step, isNull);
  });

  test('a transfer stops an installation that Android asks about', () async {
    final updates = await open();
    native.download.complete();
    unawaited(updates.start());
    await pumpEventQueue();
    expect(updates.step, UpdateStep.install);
    transfers.value = 1;
    await pumpEventQueue();
    expect(native.calls.last, 'cancel');
    expect(updates.step, isNull);
  });

  test('a canceled download changes nothing later', () async {
    final updates = await open();
    final done = updates.start();
    await pumpEventQueue();
    await updates.cancel();
    expect(updates.step, isNull);
    native.failDownload();
    await done;
    expect(updates.problem, isNull);
    await native.progress(0.9);
    expect(updates.progress, 0);
  });

  test('has news once after an update, and none after an installation',
      () async {
    expect((await open()).hasUnreadNews, isFalse);
    native.updated = true;
    final updates = await open();
    expect(updates.hasUnreadNews, isTrue);
    await updates.markNewsRead();
    expect(updates.hasUnreadNews, isFalse);
    expect((await open({'news_seen': '1.3.0'})).hasUnreadNews, isTrue);
  });

  test('takes the news of one version from the changelog', () {
    const changelog = '# Changelog\n\n## 1.10.0\n\n- Ten.\n\n'
        '## 1.1.0\n\n- One.\n\nMore.\n\n## 1.0.0\n\n- Zero.\n';
    expect(changelogOf('1.1.0', changelog), '- One.\n\nMore.');
    expect(changelogOf('1.0.0', changelog), '- Zero.');
    expect(changelogOf('1.1', changelog), isEmpty);
  });

  test('joins the lines of a paragraph, and keeps list items apart', () {
    expect(newsLines('\r\n- One\r\n  more.\r\n- Two.\r\n\r\nLast\r\nline.\r\n'),
        ['- One more.', '- Two.', 'Last line.']);
    expect(newsLines(' \n '), isEmpty);
  });
}
