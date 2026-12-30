import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../l10n/app_localizations.dart';
import '../api/models.dart';
import '../auth/auth_controller.dart';
import '../updates/updates.dart';
import 'ametsuyu_theme.dart';

/// The soft shape around the mascot and the larger icons.
const cookie = StarBorder(
    points: 9, innerRadiusRatio: 0.86, pointRounding: 0.5, valleyRounding: 0.5);

/// Marks the way to an update with an orange dot. TalkBack reads the [name] of
/// the [child] first.
class UpdateDot extends StatelessWidget {
  const UpdateDot(
      {super.key, required this.size, this.name = '', required this.child});

  final double size;
  final String name;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final release = context.select((Updates? updates) => updates?.release);
    return Badge(
      isLabelVisible: release != null,
      backgroundColor: Hue.lantern.of(context).mark,
      smallSize: size,
      child: Semantics(
        label: release == null
            ? null
            : '$name\n${AppLocalizations.of(context).updateReady(release.version)}'
                .trim(),
        child: child,
      ),
    );
  }
}

/// Tells when the app asked GitHub the last time.
String checkedText(BuildContext context, DateTime? checked, DateTime now) {
  final loc = AppLocalizations.of(context);
  if (checked == null) return loc.updateNeverChecked;
  final dates = MaterialLocalizations.of(context);
  final time = dates.formatTimeOfDay(TimeOfDay.fromDateTime(checked),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context));
  if (DateUtils.isSameDay(checked, now)) return loc.updateCheckedToday(time);
  if (DateUtils.isSameDay(checked, DateUtils.addDaysToDate(now, -1))) {
    return loc.updateCheckedYesterday(time);
  }
  return loc.updateCheckedOn(dates.formatShortMonthDay(checked));
}

/// The version of the app and the mascot, in front of the rain.
class VersionHeader extends StatelessWidget {
  const VersionHeader({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final updates = context.watch<Updates>();
    final ink = Hue.sky.of(context).ink;
    final fonts = Theme.of(context).textTheme;
    final text = fonts.titleMedium!.copyWith(color: ink);
    return Row(children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(loc.settingsVersion, style: text),
            FittedBox(
              child: Text(
                updates.version,
                style: fonts.displayLarge!.copyWith(
                  color: ink,
                  fontSize: 80,
                  height: 1.2,
                  fontWeight: FontWeight.w500,
                  letterSpacing: -2,
                  fontVariations: const [FontVariation('ROND', 100)],
                ),
              ),
            ),
            Text(
                updates.step == UpdateStep.check
                    ? loc.updateLooking
                    : checkedText(context, updates.checkedAt, DateTime.now()),
                style: text),
          ],
        ),
      ),
      const SizedBox(width: 12),
      AmetsuyuAvatar(size: hasLargeText(context) ? 88 : 128, shape: cookie),
    ]);
  }
}

/// What you can do about updates: look for one, or install it.
class UpdateBlock extends StatelessWidget {
  const UpdateBlock({super.key});

  @override
  Widget build(BuildContext context) {
    final loc = AppLocalizations.of(context);
    final updates = context.watch<Updates>();
    final problem = updates.problem;
    final colors = Theme.of(context).colorScheme;
    return Column(spacing: 12, children: [
      if (problem != null)
        Card(
          color: colors.errorContainer,
          child: Semantics(
            liveRegion: true,
            child: ListTile(
              iconColor: colors.onErrorContainer,
              textColor: colors.onErrorContainer,
              leading: const Icon(Icons.error_outline_rounded),
              title: Text(problem),
            ),
          ),
        ),
      if (updates.release case final release?) _UpdateTile(updates, release),
      Card(
        semanticContainer: false,
        child: Column(children: [
          ListTile(
            leading: const Icon(Icons.refresh_rounded),
            title: Text(loc.updateCheck),
            subtitle: updates.step == UpdateStep.check
                ? Text(loc.updateLooking)
                : updates.release == null &&
                        updates.checkedAt != null &&
                        problem == null
                    ? Text(loc.updateUpToDate)
                    : null,
            onTap: updates.step == null ? updates.check : null,
          ),
          SwitchListTile(
            secondary: const Icon(Icons.event_repeat_rounded),
            title: Text(loc.updateDaily),
            subtitle: Text(loc.updateDailyHint),
            value: updates.daily,
            onChanged: updates.setDaily,
          ),
        ]),
      ),
    ]);
  }
}

/// The new version, and how far its installation is.
class _UpdateTile extends StatelessWidget {
  const _UpdateTile(this.updates, this.release);

  final Updates updates;
  final AppRelease release;

  Future<void> _start(BuildContext context) async {
    final loc = AppLocalizations.of(context);
    if (await updates.isMetered) {
      if (!context.mounted) return;
      final agreed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(loc.updateMobileDataTitle),
          content: Text(loc.updateMobileDataText(formatBytes(release.size))),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text(loc.actionCancel)),
            FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(loc.actionDownload)),
          ],
        ),
      );
      if (agreed != true) return;
    }
    await updates.start();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: updates.transfers,
        builder: (context, transfers, _) => _tile(context, transfers > 0),
      );

  Widget _tile(BuildContext context, bool waits) {
    final loc = AppLocalizations.of(context);
    final fonts = Theme.of(context).textTheme;
    final saved = context.read<AuthController>().hasSavedLogin;
    final tint = Hue.leaf.of(context);
    final (ground, icon) =
        isDark(context) ? (tint.mark, tint.track) : (Colors.white, tint.ink);
    final AppRelease(:version, :size) = release;
    final step = updates.step;
    final (title, text) = switch (step) {
      UpdateStep.download => (
          loc.updateDownloading(version),
          loc.updateProgress(
              formatBytes((size * updates.progress).round()), formatBytes(size))
        ),
      UpdateStep.install => (
          loc.updateInstalling(version),
          loc.updateInstallingHint
        ),
      _ => (
          loc.updateReady(version),
          waits
              ? loc.updateWaits
              : saved
                  ? loc.updateKeeps(formatBytes(size))
                  : loc.updateEndsSession(formatBytes(size))
        ),
    };
    final quiet = FilledButton.styleFrom(
        backgroundColor: tint.track,
        foregroundColor: tint.ink,
        padding: const EdgeInsets.symmetric(horizontal: 12));
    final start =
        waits || step != null ? null : () => unawaited(_start(context));
    return Card(
      color: tint.fill,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 16,
          children: [
            Row(spacing: 16, children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Semantics(
                      header: true,
                      child: Text(title,
                          style: fonts.titleLarge!.copyWith(color: tint.ink)),
                    ),
                    Text(text,
                        style: fonts.bodyMedium!.copyWith(color: tint.ink)),
                  ],
                ),
              ),
              CookieIcon(Icons.system_update_rounded, ground, icon, size: 56),
            ]),
            if (step == UpdateStep.download || step == UpdateStep.install) ...[
              LinearProgressIndicator(
                  value: step == UpdateStep.download ? updates.progress : null,
                  color: tint.ink,
                  backgroundColor: tint.track),
              FilledButton(
                  style: quiet,
                  onPressed: updates.cancel,
                  child: Text(loc.actionCancel)),
            ] else
              Pair(
                FilledButton(
                  style: quiet,
                  onPressed: () => showNews(context, version, release.news,
                      action: start == null ? loc.actionDone : loc.updateStart,
                      onAction: start),
                  child: Text(loc.news),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                      backgroundColor: tint.ink,
                      foregroundColor: tint.fill,
                      disabledBackgroundColor: tint.track,
                      disabledForegroundColor: tint.ink.withValues(alpha: 0.5),
                      padding: const EdgeInsets.symmetric(horizontal: 12)),
                  onPressed: start,
                  child: Text(loc.updateStart),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

bool hasLargeText(BuildContext context) =>
    MediaQuery.textScalerOf(context).scale(16) > 22;

/// Two widgets next to each other, or one over the other if the text is large.
class Pair extends StatelessWidget {
  const Pair(this.first, this.second, {super.key});

  final Widget first, second;

  @override
  Widget build(BuildContext context) => hasLargeText(context)
      ? Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 8,
          children: [first, second])
      : IntrinsicHeight(
          child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 8,
              children: [Expanded(child: first), Expanded(child: second)]),
        );
}

class CookieIcon extends StatelessWidget {
  const CookieIcon(this.icon, this.ground, this.ink,
      {super.key, this.size = 48});

  final IconData icon;
  final Color ground, ink;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: ShapeDecoration(shape: cookie, color: ground),
        child: Icon(icon, color: ink, size: size / 2),
      );
}

/// Shows what changed in [version]. The [news] are in Markdown. The button has
/// the text [action], and it only closes the sheet if it has no [onAction].
Future<void> showNews(BuildContext context, String version, String news,
        {required String action, VoidCallback? onAction}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _News(version, news, action, onAction),
    );

class _News extends StatefulWidget {
  const _News(this.version, this.news, this.action, this.onAction);

  final String version, news, action;
  final VoidCallback? onAction;

  @override
  State<_News> createState() => _NewsState();
}

class _NewsState extends State<_News> {
  static final _marks =
      RegExp(r'\*\*(.+?)\*\*|`(.+?)`|\[([^\]]+)\]\((https://[^)\s]+)\)');

  final _links = <String, TapGestureRecognizer>{};

  @override
  void dispose() {
    for (final link in _links.values) {
      link.dispose();
    }
    super.dispose();
  }

  TapGestureRecognizer _link(String url) => _links[url] ??=
      TapGestureRecognizer()..onTap = () => unawaited(openPage(context, url));

  /// Turns the Markdown marks in [text] into styles.
  TextSpan _marked(String text) {
    final spans = <InlineSpan>[];
    var at = 0;
    for (final mark in _marks.allMatches(text)) {
      final (bold, code, name, url) = (mark[1], mark[2], mark[3], mark[4]);
      spans.add(TextSpan(text: text.substring(at, mark.start)));
      spans.add(TextSpan(
        text: bold ?? code ?? name,
        style: url != null
            ? TextStyle(
                color: Theme.of(context).colorScheme.primary,
                decoration: TextDecoration.underline)
            : bold != null
                ? const TextStyle(fontWeight: FontWeight.w600)
                : null,
        recognizer: url == null ? null : _link(url),
      ));
      at = mark.end;
    }
    return TextSpan(children: [...spans, TextSpan(text: text.substring(at))]);
  }

  @override
  Widget build(BuildContext context) {
    final fonts = Theme.of(context).textTheme;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          spacing: 20,
          children: [
            Semantics(
              header: true,
              child: Text(AppLocalizations.of(context).newsOf(widget.version),
                  style: fonts.headlineSmall),
            ),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 12,
                  children: [
                    for (final line in newsLines(widget.news))
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        spacing: 12,
                        children: [
                          if (line.startsWith('- '))
                            Text('•',
                                style: fonts.bodyLarge!.copyWith(
                                    color: Hue.leaf.of(context).mark)),
                          Expanded(
                            child: Text.rich(
                                _marked(line.replaceFirst(RegExp('^- '), '')),
                                style: fonts.bodyLarge),
                          ),
                        ],
                      ),
                  ],
                ),
              ),
            ),
            FilledButton(
              onPressed: () {
                Navigator.pop(context);
                widget.onAction?.call();
              },
              child: Text(widget.action),
            ),
          ],
        ),
      ),
    );
  }
}

/// The paragraphs and the list items of [news]. The lines of a paragraph join.
List<String> newsLines(String news) => [
      for (final part
          in news.replaceAll('\r', '').split(RegExp(r'\n\s*\n|\n(?=- )')))
        if (part.trim().isNotEmpty)
          part.trim().replaceAll(RegExp(r'\s*\n\s*'), ' '),
    ];

/// Opens a web page in the browser.
Future<void> openPage(BuildContext context, String url) async {
  final messenger = ScaffoldMessenger.of(context);
  final failure = AppLocalizations.of(context).noBrowser;
  if (!await context.read<Updates>().browse(url)) {
    messenger.showSnackBar(SnackBar(content: Text(failure)));
  }
}
