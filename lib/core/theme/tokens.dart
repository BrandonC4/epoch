import 'package:cupertino_ui/cupertino_ui.dart' show CupertinoPageTransitionsBuilder;
import 'package:material_ui/material_ui.dart';

/// The palette. Names describe role; the brand names are in the comments.
abstract final class Tone {
  static const ground = Color(0xFF111416); // Obsidian
  static const raised = Color(0xFF1C2225); // Graphite
  static const pressed = Color(0xFF20272A);
  static const line = Color(0xFF262D31);

  static const text = Color(0xFFE8E6DD); // Lunar
  static const textSoft = Color(0xFFA3AAA8); // 7.7:1
  static const textFaint = Color(0xFF7F8887); // 5.0:1

  static const accent = Color(0xFF92B4A5); // Celestial: growth, progress, selection
  static const attention = Color(0xFFC6A574); // Solar: something needs a decision
  static const loss = Color(0xFFCF9484); // Clay: declines and destructive actions
  static const like = Color(0xFFE0767B); // Ember: likes only
}

abstract final class Space {
  static const xs = 4.0;
  static const s = 8.0;
  static const m = 12.0;
  static const l = 16.0;
  static const xl = 24.0;
  static const xxl = 32.0;

  /// Horizontal page margin.
  static const page = 16.0;

  /// Long-form content stops growing here on tablets.
  static const maxContent = 640.0;
}

abstract final class Motion {
  static const quick = Duration(milliseconds: 160);
  static const settle = Duration(milliseconds: 320);
  static const reveal = Duration(milliseconds: 1400);
  static const curve = Curves.easeOutCubic;

  static Duration of(BuildContext context, Duration d) =>
      MediaQuery.disableAnimationsOf(context) ? Duration.zero : d;
}

const _tabular = [FontFeature.tabularFigures()];

abstract final class Type {
  static TextStyle _s(double size, double weight, double height, double spacing, [Color color = Tone.text]) =>
      TextStyle(
        fontFamily: 'Manrope',
        fontSize: size,
        height: height,
        letterSpacing: spacing,
        color: color,
        fontWeight: FontWeight.values[(weight ~/ 100) - 1],
        fontVariations: [FontVariation('wght', weight)],
        fontFeatures: _tabular,
      );

  static final figure = _s(34, 700, 1.1, -1.0);
  static final display = _s(26, 700, 1.2, -0.6);
  static final title = _s(20, 700, 1.25, -0.35);
  static final heading = _s(17, 700, 1.3, -0.25);
  static final body = _s(15.5, 450, 1.38, -0.05);
  static final row = _s(15.5, 550, 1.35, -0.05);
  static final small = _s(14, 450, 1.38, 0, Tone.textSoft);
  static final smallStrong = _s(14, 650, 1.38, 0);
  static final caption = _s(13, 450, 1.35, 0, Tone.textFaint);
}

ThemeData buildTheme() {
  const scheme = ColorScheme.dark(
    surface: Tone.ground,
    onSurface: Tone.text,
    primary: Tone.text,
    onPrimary: Tone.ground,
    secondary: Tone.accent,
    onSecondary: Tone.ground,
    error: Tone.loss,
    onError: Tone.ground,
    outline: Tone.line,
    surfaceContainerHighest: Tone.raised,
  );
  return ThemeData(
    useMaterial3: true,
    colorScheme: scheme,
    fontFamily: 'Manrope',
    scaffoldBackgroundColor: Tone.ground,
    splashFactory: NoSplash.splashFactory,
    highlightColor: Tone.pressed,
    dividerTheme: const DividerThemeData(color: Tone.line, thickness: 0.5, space: 0.5),
    textSelectionTheme: TextSelectionThemeData(
      cursorColor: Tone.accent,
      selectionColor: Tone.accent.withValues(alpha: 0.3),
      selectionHandleColor: Tone.accent,
    ),
    appBarTheme: AppBarTheme(
      backgroundColor: Tone.ground,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleSpacing: 4,
      titleTextStyle: Type.heading,
      iconTheme: const IconThemeData(color: Tone.text, size: 22),
    ),
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: Tone.raised,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(12))),
    ),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: Tone.text,
      contentTextStyle: Type.smallStrong.copyWith(color: Tone.ground),
      behavior: SnackBarBehavior.floating,
      elevation: 0,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Tone.ground : Tone.textSoft),
      trackColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Tone.accent : Tone.raised),
      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? Tone.accent : Tone.line),
    ),
    pageTransitionsTheme: const PageTransitionsTheme(builders: {
      TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
      TargetPlatform.android: PredictiveBackPageTransitionsBuilder(),
    }),
  );
}
