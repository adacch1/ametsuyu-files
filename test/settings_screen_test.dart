import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:filebrowser_mobile/src/api/filebrowser_client.dart';
import 'package:filebrowser_mobile/src/api/models.dart';
import 'package:filebrowser_mobile/src/auth/auth_controller.dart';
import 'package:filebrowser_mobile/src/data/preferences_store.dart';
import 'package:filebrowser_mobile/src/transfers/transfer_service.dart';
import 'package:filebrowser_mobile/src/ui/browser_screen.dart';
import 'package:filebrowser_mobile/src/ui/settings_screen.dart';
import 'package:filebrowser_mobile/src/ui/update_views.dart';
import 'package:filebrowser_mobile/src/updates/updates.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fakes.dart';
import 'support/l10n.dart';
import 'support/mock_adapter.dart';
import 'support/native_updates.dart';

String _b64(Map<String, dynamic> m) =>
    base64Url.encode(utf8.encode(jsonEncode(m))).replaceAll('=', '');

String _jwt(int expEpoch) =>
    '${_b64({'alg': 'HS256'})}.${_b64({'exp': expEpoch})}.sig';

FileBrowserClient _client(MockAdapter adapter) =>
    FileBrowserClient(baseUrl: 'https://demo.example.com', adapter: adapter)
      ..adoptToken(_jwt(DateTime.now().millisecondsSinceEpoch ~/ 1000 + 3600));

class _Auth extends FakeAuth {
  _Auth(super.client, super.user, super.prefs, this.hasSavedLogin);

  @override
  final bool hasSavedLogin;
}

void main() {
  group('diskUsageAvailable (total=0 => unavailable)', () {
    test('non-directory total=0 is treated as unavailable', () {
      expect(diskUsageAvailable(FbUsage(total: 0, used: 0)), isFalse);
    });

    test('a real capacity is available', () {
      final u = FbUsage(total: 100, used: 40);
      expect(diskUsageAvailable(u), isTrue);
      // sanity: the fraction the bar binds to is well-defined and finite.
      expect(u.usedFraction, 0.4);
      expect(u.free, 60);
    });

    test('usedFraction is 0 (not NaN) when total is 0', () {
      expect(FbUsage(total: 0, used: 0).usedFraction, 0);
    });
  });

  group('tryLoadSettings (admin-only getSettings degrades gracefully)', () {
    test('a 403 from getSettings degrades to permissive defaults (no throw)',
        () async {
      final client =
          _client(MockAdapter((_) => MockAdapter.json({}, status: 403)));
      final caps = await tryLoadSettings(client);
      // getSettings swallows the admin-only 403 and yields permissive defaults.
      expect(caps, isNotNull);
      expect(caps!.signup, isFalse);
      expect(caps.name, '');
    });

    test('a network/other error collapses to null', () async {
      final client =
          _client(MockAdapter((_) => MockAdapter.json({}, status: 500)));
      expect(await tryLoadSettings(client), isNull);
    });

    test('a successful response is surfaced as caps', () async {
      final client = _client(MockAdapter((_) => MockAdapter.json({
            'auth': {
              'methods': {
                'password': {'signup': true},
              },
            },
            'frontend': {'name': 'My Files'},
          })));
      final caps = await tryLoadSettings(client);
      expect(caps, isNotNull);
      expect(caps!.name, 'My Files');
      expect(caps.signup, isTrue);
    });
  });

  group('updates', () {
    late NativeUpdates native;
    late ValueNotifier<int> transfers;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      native = NativeUpdates();
      transfers = ValueNotifier(0);
    });

    Future<void> open(WidgetTester tester,
        {bool saved = true, bool browser = false}) async {
      tester.view.physicalSize = const Size(411, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final prefs = await PreferencesStore.create();
      final client = _client(MockAdapter((request) => MockAdapter.json(
          request.uri.path.endsWith('/resources')
              ? {'path': '/', 'isDir': true, 'items': <Object>[]}
              : {})))
        ..setSource('files');
      final user = FbUser(username: 'sam', canCreate: true, canModify: true);
      await tester.pumpWidget(MultiProvider(
        providers: [
          Provider.value(value: prefs),
          Provider(
              create: (_) => TransferService(),
              dispose: (_, service) => service.dispose()),
          ChangeNotifierProvider<AuthController>(
              create: (_) => _Auth(client, user, prefs, saved)),
          ChangeNotifierProvider(
              create: (_) => Updates(prefs, transfers: transfers)),
        ],
        child: l10nWrap(browser
            ? const BrowserScreen()
            : SettingsScreen(client: client, user: user)),
      ));
      await tester.pumpAndSettle();
    }

    FilledButton button(WidgetTester tester, String name) =>
        tester.widget(find.widgetWithText(FilledButton, name));

    testWidgets('shows the version, and says when there is no newer one',
        (tester) async {
      native.latest = '1.4.0';
      await open(tester);
      expect(find.text('1.4.0'), findsOneWidget);
      expect(find.textContaining('Checked today at '), findsOneWidget);
      expect(find.text('Up to date'), findsOneWidget);
      native.latest = '1.5.0';
      // The row keeps to itself, although it shares a card with the switch.
      final row = tester.getSemantics(find.text('Check for updates')).rect;
      expect(row.height, lessThan(100));
      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      expect(find.text('Version 1.5.0 is ready'), findsOneWidget);
      expect(find.text('Up to date'), findsNothing);
    });

    testWidgets('tells when the last check was', (tester) async {
      late BuildContext context;
      await tester.pumpWidget(l10nWrap(Builder(builder: (inner) {
        context = inner;
        return const SizedBox();
      })));
      final now = DateTime(2026, 3, 1, 0, 5);
      String text(DateTime? checked) => checkedText(context, checked, now);
      expect(text(null), 'Not checked for updates yet');
      expect(text(DateTime(2026, 3, 1, 0, 1)), 'Checked today at 12:01 AM');
      expect(
          text(DateTime(2026, 2, 28, 23, 59)), 'Checked yesterday at 11:59 PM');
      expect(text(DateTime(2026, 2, 27, 9)), 'Checked on Feb 27');
    });

    testWidgets('is quiet about a failed daily check', (tester) async {
      native.latest = 'offline';
      await open(tester);
      expect(find.text('Not checked for updates yet'), findsOneWidget);
      expect(find.text('No answer.'), findsNothing);
    });

    testWidgets('shows why a check failed', (tester) async {
      native.latest = '1.4.0';
      await open(tester);
      expect(find.text('Up to date'), findsOneWidget);
      native.latest = 'offline';
      await tester.tap(find.text('Check for updates'));
      await tester.pumpAndSettle();
      expect(find.text('No answer.'), findsOneWidget);
      expect(find.text('Up to date'), findsNothing);
    });

    testWidgets('asks before it uses mobile data', (tester) async {
      native.metered = true;
      await open(tester);
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      expect(find.textContaining('The update has 25.0 MB'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(native.calls, isNot(contains('download')));
      await tester.tap(find.text('Update'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Download'));
      await tester.pump();
      expect(native.calls.last, 'download');
    });

    testWidgets('shows the download, and why the file is wrong',
        (tester) async {
      await open(tester);
      await tester.tap(find.text('Update'));
      await tester.pump();
      await native.progress(0.4);
      await tester.pump();
      expect(find.text('Downloading version 1.5.0'), findsOneWidget);
      expect(find.text('10.0 MB of 25.0 MB'), findsOneWidget);
      expect(find.text('Cancel'), findsOneWidget);
      native.failDownload();
      await tester.pumpAndSettle();
      expect(find.text(NativeUpdates.damaged), findsOneWidget);
      expect(button(tester, 'Update').enabled, isTrue);
    });

    testWidgets('waits for transfers', (tester) async {
      transfers.value = 2;
      await open(tester);
      expect(find.textContaining('finish or cancel them'), findsOneWidget);
      expect(button(tester, 'Update').enabled, isFalse);
      await tester.tap(find.widgetWithText(FilledButton, "What's new"));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(native.calls, isNot(contains('download')));
      transfers.value = 0;
      await tester.pump();
      expect(find.text('25.0 MB. Accounts and settings stay.'), findsOneWidget);
      expect(button(tester, 'Update').enabled, isTrue);
    });

    testWidgets('warns about a temporary session', (tester) async {
      await open(tester, saved: false);
      expect(find.textContaining('Remember me is off'), findsOneWidget);
    });

    testWidgets('shows what is new, and starts the update there',
        (tester) async {
      await open(tester);
      await tester.tap(find.widgetWithText(FilledButton, "What's new"));
      await tester.pumpAndSettle();
      expect(find.text("What's new in 1.5.0"), findsOneWidget);
      expect(
          find.text('Copy files faster.', findRichText: true), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Update').last);
      await tester.pump();
      expect(native.calls.last, 'download');
    });

    testWidgets('opens the pages about the app', (tester) async {
      await open(tester);
      await tester.tap(find.text('Privacy'));
      expect(native.page,
          'https://github.com/adacch1/ametsuyu-files/blob/v1.4.0/PRIVACY.md');
      await tester.tap(find.text('In version 1.4.0'));
      await tester.pumpAndSettle();
      expect(find.text("What's new in 1.4.0"), findsOneWidget);
      expect(find.textContaining('a bar that floats', findRichText: true),
          findsOneWidget);
      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Licenses'));
      await tester.pumpAndSettle();
      expect(find.byType(LicensePage), findsOneWidget);
    });

    testWidgets('a dot leads from the files to the update', (tester) async {
      await open(tester, browser: true);
      expect(find.bySemanticsLabel('More options\nVersion 1.5.0 is ready'),
          findsOneWidget);
      await tester.tap(find.byTooltip('More options'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Version 1.5.0 is ready'), findsOneWidget);
    });

    testWidgets('shows the news once after an update', (tester) async {
      native.updated = true;
      await open(tester, browser: true);
      expect(find.text("What's new in 1.4.0"), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await open(tester, browser: true);
      expect(find.text("What's new in 1.4.0"), findsNothing);
    });
  });
}
