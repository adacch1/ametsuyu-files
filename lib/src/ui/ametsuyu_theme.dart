import 'package:flutter/material.dart';

/// The parts of one hue. [ink] is readable on [track] and on [fill], and [mark]
/// is for small parts that stand out from the page.
class Tint {
  const Tint(this.track, this.fill, this.ink, this.mark);

  final Color track, fill, ink, mark;
}

/// The colors after the rain that all Ametsuyu apps share.
enum Hue {
  sky(
    Tint(Color(0xffdae6ff), Color(0xffb4cdff), Color(0xff112951),
        Color(0xff3d56bd)),
    Tint(Color(0xff26344f), Color(0xff3e5a8a), Color(0xffe1edff),
        Color(0xffa9cdfb)),
  ),
  hydrangea(
    Tint(Color(0xffeee7ff), Color(0xffcdbaff), Color(0xff2b1a5a),
        Color(0xff7c58ce)),
    Tint(Color(0xff2e2946), Color(0xff564889), Color(0xffebe3ff),
        Color(0xffcbbaff)),
  ),
  leaf(
    Tint(Color(0xffdaf5ea), Color(0xff90dbbe), Color(0xff06372a),
        Color(0xff149270)),
    Tint(Color(0xff1b3934), Color(0xff256553), Color(0xffd2f6e8),
        Color(0xff84dec0)),
  ),
  lantern(
    Tint(Color(0xffffefdb), Color(0xffffc587), Color(0xff482700),
        Color(0xffd56d0a)),
    Tint(Color(0xff46260c), Color(0xffa64e08), Color(0xffffebd6),
        Color(0xffffc180)),
  );

  const Hue(this._day, this._night);

  final Tint _day, _night;

  Tint of(BuildContext context) => isDark(context) ? _night : _day;

  /// The pill that marks a selected tab, and the color of its name.
  (Color, Color) pill(BuildContext context) {
    final tint = of(context);
    return isDark(context) ? (tint.mark, tint.track) : (tint.fill, tint.ink);
  }
}

bool isDark(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark;

/// The bar that floats over a page, and the color of its icons. The bar is
/// darker than a light page and lighter than a dark one.
(Color, Color) barColors(BuildContext context) => isDark(context)
    ? (const Color(0xff34486c), const Color(0xffb4c2dd))
    : (const Color(0xff222d43), const Color(0xffc5c9d6));

ThemeData ametsuyuTheme(Brightness brightness) {
  final dark = brightness == Brightness.dark;
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xff4765d2),
    brightness: brightness,
    primary: dark ? const Color(0xffa9cdfb) : const Color(0xff3d56bd),
    onPrimary: dark ? const Color(0xff102b52) : Colors.white,
    primaryContainer: dark ? const Color(0xff384f77) : const Color(0xffc8d9ff),
    onPrimaryContainer:
        dark ? const Color(0xffe1edff) : const Color(0xff112951),
    surface: dark ? const Color(0xff151e2e) : const Color(0xffedf3ff),
    onSurface: dark ? const Color(0xfff3f5ff) : const Color(0xff15182d),
    onSurfaceVariant: dark ? const Color(0xffbecbe1) : const Color(0xff48536b),
    surfaceContainerLowest: dark ? const Color(0xff111927) : Colors.white,
    surfaceContainerLow:
        dark ? const Color(0xff202d42) : const Color(0xfffbfcff),
    surfaceContainer: dark ? const Color(0xff23324b) : const Color(0xffe1ebff),
    surfaceContainerHigh:
        dark ? const Color(0xff293952) : const Color(0xffd9e6ff),
    surfaceContainerHighest:
        dark ? const Color(0xff31425e) : const Color(0xffd0dfff),
    inverseSurface: dark ? const Color(0xffedf3ff) : const Color(0xff222d43),
    onInverseSurface: dark ? const Color(0xff1b2436) : const Color(0xfff3f5ff),
    inversePrimary: dark ? const Color(0xff3d56bd) : const Color(0xffa9cdfb),
  );
  final base = ThemeData(colorScheme: scheme, fontFamily: 'Google Sans Flex');
  final title = base.textTheme.headlineLarge!.copyWith(
    fontWeight: FontWeight.w700,
    letterSpacing: -0.8,
    fontVariations: const [FontVariation('ROND', 56)],
  );
  final field = OutlineInputBorder(
    borderRadius: BorderRadius.circular(20),
    borderSide: BorderSide.none,
  );
  return base.copyWith(
    textTheme: base.textTheme.copyWith(
      headlineLarge: title,
      titleMedium:
          base.textTheme.titleMedium!.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: AppBarThemeData(
      backgroundColor: scheme.surface,
      scrolledUnderElevation: 0,
      titleTextStyle: title.copyWith(fontSize: 23, letterSpacing: -0.4),
      centerTitle: false,
    ),
    inputDecorationTheme: InputDecorationThemeData(
      filled: true,
      fillColor: scheme.surfaceContainerLow,
      border: field,
      focusedBorder: field.copyWith(
          borderSide: BorderSide(color: scheme.primary, width: 2)),
      errorBorder: field.copyWith(borderSide: BorderSide(color: scheme.error)),
      contentPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(minimumSize: const Size(64, 50)),
    ),
    floatingActionButtonTheme: FloatingActionButtonThemeData(
      backgroundColor: const Color(0xffa5c6ff),
      foregroundColor: const Color(0xff102550),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(21)),
      elevation: 2,
    ),
    bottomSheetTheme: BottomSheetThemeData(
      showDragHandle: true,
      backgroundColor: scheme.surfaceContainerLow,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(32)),
      ),
    ),
    cardTheme: CardThemeData(
      elevation: 0,
      color: scheme.surfaceContainerLow,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
    ),
    popupMenuTheme: PopupMenuThemeData(
      color: scheme.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
    ),
    snackBarTheme: SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      insetPadding: const EdgeInsets.fromLTRB(24, 5, 24, 12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    ),
    progressIndicatorTheme: ProgressIndicatorThemeData(
      linearTrackColor: scheme.surfaceContainerHighest,
      borderRadius: BorderRadius.circular(12),
      linearMinHeight: 8,
    ),
  );
}

class AmetsuyuAvatar extends StatelessWidget {
  const AmetsuyuAvatar(
      {super.key, this.size = 36, this.shape = const CircleBorder()});

  final double size;
  final ShapeBorder shape;

  @override
  Widget build(BuildContext context) => ClipPath.shape(
        shape: shape,
        child: Image.asset(
          'tool/brand/ic_launcher_playstore_512.png',
          width: size,
          height: size,
          cacheWidth: (size * MediaQuery.devicePixelRatioOf(context)).ceil(),
          excludeFromSemantics: true,
        ),
      );
}

class EmptyState extends StatelessWidget {
  const EmptyState(
      {super.key, required this.icon, required this.title, this.hint});

  final IconData icon;
  final String title;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          DecoratedBox(
            decoration: BoxDecoration(
              color: theme.colorScheme.primaryContainer,
              borderRadius: const BorderRadius.all(Radius.elliptical(40, 32)),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 28, vertical: 18),
              child: Icon(icon,
                  size: 40, color: theme.colorScheme.onPrimaryContainer),
            ),
          ),
          const SizedBox(height: 18),
          Text(title,
              textAlign: TextAlign.center, style: theme.textTheme.titleLarge),
          if (hint != null) ...[
            const SizedBox(height: 6),
            Text(hint!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium!
                    .copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ],
      ),
    );
  }
}
