import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../api/filebrowser_client.dart';
import '../api/models.dart';
import '../auth/auth_controller.dart';
import '../updates/updates.dart';
import 'ametsuyu_theme.dart';
import 'error_display.dart';
import 'shares_screen.dart';
import 'update_views.dart';

/// Whether disk-usage figures are meaningful. A source that is unindexed (or
/// reports no capacity) yields `total=0`, so a zero total means "unavailable"
/// rather than a full/empty disk. PURE — see `settings_screen_test.dart`.
bool diskUsageAvailable(FbUsage usage) => usage.total > 0;

/// Loads server settings, degrading to `null` instead of throwing.
///
/// `GET /api/settings` is admin-only and returns 403 for normal users;
/// any failure (403, network, parse) collapses to `null` so the settings page
/// can simply omit the server-info section. PURE-ish (no UI) — see
/// `settings_screen_test.dart`.
Future<FbServerCaps?> tryLoadSettings(FileBrowserClient client) async {
  try {
    return await client.getSettings();
  } catch (_) {
    return null;
  }
}

/// The settings page: the version of the app and its updates, the disk usage,
/// the signed-in user, the server, and the pages about the app.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.client,
    required this.user,
  });

  final FileBrowserClient client;
  final FbUser? user;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late Future<FbUsage?> _usage;
  late Future<FbServerCaps?> _settings;

  @override
  void initState() {
    super.initState();
    _load();
  }

  void _load() {
    _usage = widget.client.diskUsage();
    _settings = tryLoadSettings(widget.client);
  }

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final sky = Hue.sky.of(context);
    return Scaffold(
      extendBodyBehindAppBar: true,
      appBar: AppBar(
        title: Text(loc.settingsTitle, style: TextStyle(color: sky.ink)),
        foregroundColor: sky.ink,
        // The rain shows behind the title until the page moves under it.
        backgroundColor: WidgetStateColor.resolveWith((states) =>
            states.contains(WidgetState.scrolledUnder)
                ? sky.fill
                : sky.fill.withValues(alpha: 0)),
      ),
      body: Builder(builder: (context) {
        final insets = MediaQuery.paddingOf(context);
        final sides =
            EdgeInsets.only(left: 16 + insets.left, right: 16 + insets.right);
        return RefreshIndicator(
          edgeOffset: insets.top,
          onRefresh: () async => setState(_load),
          child: ListView(
            padding: EdgeInsets.only(bottom: 24 + insets.bottom),
            children: [
              _header(sky, insets.top, sides),
              for (final part in [
                const UpdateBlock(),
                _section(loc.statusSectionStorage),
                _usageCard(),
                _section(loc.statusSectionAccount),
                _userCard(),
                _section(loc.statusSectionServer),
                _serverCard(),
                _section(loc.aboutTitle),
                const _About(),
              ])
                Padding(padding: sides, child: part),
            ],
          ),
        );
      }),
    );
  }

  /// The sky over the page. The top of the page covers its end.
  Widget _header(Tint sky, double top, EdgeInsets sides) => ColoredBox(
        color: sky.fill,
        child: CustomPaint(
          painter: _Rain(sky.ink),
          child: Column(children: [
            Padding(
              padding: sides + EdgeInsets.fromLTRB(8, top + 4, 8, 20),
              child: const VersionHeader(),
            ),
            Container(
              height: 32,
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius:
                    const BorderRadius.vertical(top: Radius.circular(32)),
              ),
            ),
          ]),
        ),
      );

  Widget _section(String title) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 28, 16, 10),
        child: Semantics(
          header: true,
          child: Text(title,
              style: Theme.of(context)
                  .textTheme
                  .titleSmall
                  ?.copyWith(color: Hue.sky.of(context).ink)),
        ),
      );

  Widget _usageCard() {
    return FutureBuilder<FbUsage?>(
      future: _usage,
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return const Card(
            child: Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
          );
        }
        if (snap.hasError) {
          return Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: CopyableErrorView(
                message: snap.error.toString(),
                onRetry: () => setState(_load),
              ),
            ),
          );
        }
        final loc = AppLocalizations.of(context);
        final usage = snap.data;
        if (usage == null || !diskUsageAvailable(usage)) {
          return Card(
            child: ListTile(
              leading: const Icon(Icons.help_outline),
              title: Text(loc.statusDiskUsageUnavailable),
              subtitle: Text(loc.statusDiskUsageUnavailableHint),
            ),
          );
        }
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: usage.usedFraction,
                    minHeight: 10,
                  ),
                ),
                const SizedBox(height: 12),
                Text(loc.statusUsedOfTotal(usage.usedHuman, usage.totalHuman,
                    (usage.usedFraction * 100).toStringAsFixed(1))),
                const SizedBox(height: 4),
                Text(loc.statusFree(usage.freeHuman),
                    style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _userCard() {
    final loc = AppLocalizations.of(context);
    final auth = context.read<AuthController>();
    final user = widget.user;
    final perms = <String>[
      if (user?.canCreate ?? false) loc.statusPermCreate,
      if (user?.canModify ?? false) loc.statusPermModify,
    ];
    final alarm = Theme.of(context).colorScheme.error;
    void exitAccount({required bool forget}) {
      Navigator.of(context).popUntil((route) => route.isFirst);
      auth.signOut(forget: forget);
    }

    return Card(
      semanticContainer: false,
      child: Column(children: [
        ListTile(
          leading: const Icon(Icons.person_outline),
          title: Text(user?.username.isNotEmpty == true
              ? user!.username
              : loc.statusUnknownUser),
          subtitle: widget.client.isOpenCloud
              ? const Text('OpenCloud')
              : Text(perms.isEmpty
                  ? loc.statusReadOnly
                  : loc.statusPermissions(perms.join(', '))),
        ),
        ListTile(
          leading: const Icon(Icons.link),
          title: Text(loc.statusManageSharedLinks),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => SharesScreen(client: widget.client),
          )),
        ),
        if (auth.hasSavedLogin)
          ListTile(
            leading: const Icon(Icons.lock_outline),
            title: Text(user != null
                ? loc.lockWithUser(user.username)
                : loc.actionLock),
            onTap: () => exitAccount(forget: false),
          ),
        ListTile(
          iconColor: alarm,
          textColor: alarm,
          leading: const Icon(Icons.logout),
          title: Text(
              auth.hasSavedLogin ? loc.actionSignOutForget : loc.actionSignOut),
          onTap: () => exitAccount(forget: true),
        ),
      ]),
    );
  }

  Widget _serverCard() {
    return FutureBuilder<FbServerCaps?>(
      future: _settings,
      builder: (context, snap) {
        final loc = AppLocalizations.of(context);
        if (snap.connectionState == ConnectionState.waiting) {
          return Card(
            child: ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(loc.statusLoadingServerInfo),
            ),
          );
        }
        final caps = snap.data;
        if (caps == null) {
          return Card(
            child: ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(loc.statusServerInfoUnavailable),
              subtitle: Text(loc.statusRequiresAdmin),
            ),
          );
        }
        return Card(
          child: ListTile(
            leading: const Icon(Icons.dns_outlined),
            title: Text(caps.name.isEmpty ? loc.appTitle : caps.name),
            subtitle: widget.client.isOpenCloud
                ? null
                : Text(caps.signup
                    ? loc.statusSignupEnabled
                    : loc.statusSignupDisabled),
          ),
        );
      },
    );
  }
}

/// The pages about the app. The source code and the privacy policy are on
/// GitHub.
class _About extends StatelessWidget {
  const _About();

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final updates = context.read<Updates>();
    final version = context.select((Updates updates) => updates.version);
    const github = 'https://github.com/adacch1/ametsuyu-files';
    return Column(spacing: 8, children: [
      Pair(
        _tile(context, Hue.lantern, Icons.auto_awesome_outlined, loc.news,
            loc.aboutNewsHint(version), () async {
          final news = await updates.news();
          if (!context.mounted) return;
          await showNews(context, version, news, action: loc.actionDone);
        }),
        _tile(context, Hue.hydrangea, Icons.code_rounded, loc.aboutSource,
            loc.aboutSourceHint, () => openPage(context, github)),
      ),
      Pair(
        _tile(
            context,
            Hue.sky,
            Icons.lock_outline_rounded,
            loc.aboutPrivacy,
            loc.aboutPrivacyHint,
            () => openPage(context, '$github/blob/v$version/PRIVACY.md')),
        _tile(
            context,
            Hue.leaf,
            Icons.description_outlined,
            loc.aboutLicenses,
            loc.aboutLicensesHint,
            () => showLicensePage(
                context: context,
                applicationName: loc.appTitle,
                applicationVersion: version,
                applicationIcon: const Padding(
                    padding: EdgeInsets.all(16),
                    child: AmetsuyuAvatar(size: 72)))),
      ),
    ]);
  }

  Widget _tile(BuildContext context, Hue hue, IconData icon, String title,
      String hint, VoidCallback onTap) {
    final theme = Theme.of(context);
    final tint = hue.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CookieIcon(icon, tint.fill, tint.ink),
              const SizedBox(height: 16),
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 2),
              Text(hint,
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
            ],
          ),
        ),
      ),
    );
  }
}

/// The rain over Ametsuyu, in two layers.
class _Rain extends CustomPainter {
  const _Rain(this.ink);

  final Color ink;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    _shower(canvas, size, cell: 58, length: 12, lean: 0.3, width: 1, ink: 0.2);
    _shower(canvas, size,
        cell: 88, length: 26, lean: 0.4, width: 1.4, ink: 0.3);
  }

  void _shower(Canvas canvas, Size size,
      {required double cell,
      required double length,
      required double lean,
      required double width,
      required double ink}) {
    final paint = Paint()
      ..strokeWidth = width
      ..strokeCap = StrokeCap.round
      ..shader = LinearGradient(colors: [
        this.ink.withValues(alpha: ink / 6),
        this.ink.withValues(alpha: ink),
      ], stops: const [
        0.1,
        0.75
      ]).createShader(Offset.zero & size);
    for (var column = 0;
        column * cell < size.width + size.height * lean + cell;
        column++) {
      // Neighbors have different heights and lengths, so no pattern shows.
      final drop = length * (0.7 + column * 0.414 % 0.7);
      for (var y = (column * 0.618 % 1 - 1) * cell;
          y < size.height;
          y += cell) {
        final x = column * cell - y * lean;
        canvas.drawLine(Offset(x, y), Offset(x - drop * lean, y + drop), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_Rain old) => old.ink != ink;
}
