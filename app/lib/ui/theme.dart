/// The NutriAccess AI design system.
///
/// The visual contract is Gary's Recipe Keeper design system
/// (`DESIGN.en.md`, 2026-11-29).  This file is the **single source of truth**
/// for the Flutter app's colours, type scale, spacing, radii, motion and
/// component themes; the Web demo line reads the same tokens from
/// `app/assets/design_tokens.css`.
///
/// Legacy API (`LightColors.*` and `buildAppTheme()`) is kept so that the
/// existing screens and widgets keep compiling unchanged — see the
/// compatibility table in `docs/design-system-recipe-keeper.md`.
///
/// The traffic light (適合 / 留意 / 少吃) is a **functional** colour: it is
/// never replaced by the decorative palette of the contract (§2.2).
library;

import 'package:material_ui/material_ui.dart';

import '../domain/scoring/light_level.dart';

/// The colour tokens of the design system (contract §2).
class DsColors {
  const DsColors._();

  /// `--bg` — the app wide warm off-white ground.
  static const Color bg = Color(0xFFFBF6EE);

  /// `--surface` — cards, sheets and rows.
  static const Color surface = Color(0xFFFFFFFF);

  /// `--fg` — headings and primary body text.
  static const Color fg = Color(0xFF1A1A1A);

  /// `--muted` — secondary notes and fine print (small text only).
  static const Color muted = Color(0xFF70706F);

  /// `--border` — dividers and input borders.
  static const Color border = Color(0xFFE6E3DD);

  /// `--border-strong` — switch off track, emphasised dividers.
  static const Color borderStrong = Color(0xFFD9D5CD);

  /// `--accent` — the single brand vermilion.
  static const Color accent = Color(0xFFE8622A);

  /// `--accent-soft` — vermilion hover / tinted ground.
  ///
  /// Derived as `oklch(from #e8622a calc(l*1.06) c h)` = `oklch(0.6966 0.1794
  /// 40.85)`.
  static const Color accentSoft = Color(0xFFF66F39);

  /// `--accent-deep` — vermilion pressed state and small text on vermilion.
  ///
  /// Derived as `oklch(from #e8622a calc(l*0.86) c h)` = `oklch(0.5653 0.1794
  /// 40.85)`.
  static const Color accentDeep = Color(0xFFC84400);

  /// `--surface-sunk` — the sunken ground of a bottom sheet.
  static const Color surfaceSunk = Color(0xFFF1EEE8);

  /// `--ink-soft` — secondary body text; the only text colour allowed on the
  /// sunken ground (`--muted` on `--surface-sunk` is 4.28:1 and fails AA).
  static const Color inkSoft = Color(0xFF4B4A48);

  /// `--good` — the switch "on" state; the only decorative green.
  static const Color good = Color(0xFF34A853);

  /// `--star` — star rating.
  static const Color star = Color(0xFFF6B82E);

  /// `--leaf` — decorative block.
  static const Color leaf = Color(0xFFB8F36B);

  /// `--apricot` — decorative block.
  static const Color apricot = Color(0xFFF6C36A);

  /// `--lilac` — decorative block.
  static const Color lilac = Color(0xFFA88BE5);

  /// `--sky` — decorative block.
  static const Color sky = Color(0xFF4F7FF2);

  /// `--coral` — decorative block.
  static const Color coral = Color(0xFFF18A91);

  /// `--map-tone` — the base tone of the map.
  static const Color mapTone = Color(0xFFE3D8CB);

  /// `--cta` — the black fill of the primary button (hover `#2a2a2a`,
  /// active `#000000`).
  static const Color cta = Color(0xFF111111);

  /// `--cta-hover` — the primary button hover fill.
  static const Color ctaHover = Color(0xFF2A2A2A);

  /// `--cta-active` — the primary button pressed fill.
  static const Color ctaActive = Color(0xFF000000);

  /// `--on-white` — the text colour on black or on a coloured fill.
  static const Color onWhite = Color(0xFFFFFFFF);
}

/// The traffic light colours — a **functional** semantic palette.
///
/// The contract's `--good` green (§2.2 "the only green") is the switch state;
/// the traffic light needs its own green, otherwise a "適合" badge and an
/// "on" switch would be indistinguishable.  This is a deliberate deviation
/// and it is documented in `docs/design-system-recipe-keeper.md`.
///
/// Every value passes AA as text on `--surface`, `--bg` and `--surface-sunk`.
class DsLight {
  const DsLight._();

  /// `--light-good` — 適合.
  static const Color good = Color(0xFF2E7D32);

  /// `--light-caution` — 留意.
  ///
  /// A darker amber than the decorative `--star`: the light badge prints its
  /// label in this colour, so it has to stay legible on white.
  static const Color caution = Color(0xFF9C5A00);

  /// `--light-avoid` — 少吃.
  static const Color avoid = Color(0xFFC62828);

  /// `--light-neutral` — 資料不足 / 權重待核定.
  static const Color neutral = Color(0xFF616161);

  /// The colour of a light level.
  static Color of(LightLevel level) => switch (level.kind) {
        LightLevelKind.suitable => good,
        LightLevelKind.caution => caution,
        LightLevelKind.eatLess => avoid,
        LightLevelKind.unknown => neutral,
        LightLevelKind.unresolved => neutral,
      };

  /// The icon of a light level.
  static IconData iconOf(LightLevel level) => switch (level.kind) {
        LightLevelKind.suitable => Icons.check_circle,
        LightLevelKind.caution => Icons.error,
        LightLevelKind.eatLess => Icons.cancel,
        LightLevelKind.unknown => Icons.help_outline,
        LightLevelKind.unresolved => Icons.pending_outlined,
      };
}

/// The legacy name of [DsLight].
///
/// Kept so that the existing screens and widgets compile unchanged; the
/// values now point at the design system tokens.
class LightColors {
  const LightColors._();

  /// The colour of 「適合」 — now [DsLight.good].
  static const Color suitable = DsLight.good;

  /// The colour of 「留意」 — now [DsLight.caution].
  static const Color caution = DsLight.caution;

  /// The colour of 「少吃」 — now [DsLight.avoid].
  static const Color eatLess = DsLight.avoid;

  /// The colour of 「資料不足」 and 「權重待核定」 — now [DsLight.neutral].
  static const Color neutral = DsLight.neutral;

  /// The colour of a light level — now [DsLight.of].
  static Color of(LightLevel level) => DsLight.of(level);

  /// The icon of a light level — now [DsLight.iconOf].
  static IconData iconOf(LightLevel level) => DsLight.iconOf(level);
}

/// The font families of the design system (contract §3).
class DsFonts {
  const DsFonts._();

  /// `Baloo 2` — display: headings, the CTA, numerals.
  static const String display = 'Baloo 2';

  /// `Nunito` — body: copy, notes, fine print.
  static const String body = 'Nunito';

  /// `Noto Sans TC` — the Chinese fallback of both stacks.
  static const String chinese = 'Noto Sans TC';

  /// The fallback stack of the display family.
  static const List<String> displayFallback = <String>[chinese, 'PingFang TC'];

  /// The fallback stack of the body family.
  static const List<String> bodyFallback = <String>[chinese, 'PingFang TC'];
}

/// The type scale of the design system (contract §3.1).
class DsType {
  const DsType._();

  /// `.h-display` — the hero display title (display 800 / 40 / 1.02).
  static const TextStyle hero = TextStyle(
    fontFamily: DsFonts.display,
    fontFamilyFallback: DsFonts.displayFallback,
    fontWeight: FontWeight.w800,
    fontSize: 40,
    height: 1.02,
  );

  /// `.gallery__title` — the page title (display 700 / 40 / 1.05).
  static const TextStyle pageTitle = TextStyle(
    fontFamily: DsFonts.display,
    fontFamilyFallback: DsFonts.displayFallback,
    fontWeight: FontWeight.w700,
    fontSize: 40,
    height: 1.05,
  );

  /// `.h-title` — the section heading (display 700 / 30 / 1.12).
  static const TextStyle sectionTitle = TextStyle(
    fontFamily: DsFonts.display,
    fontFamilyFallback: DsFonts.displayFallback,
    fontWeight: FontWeight.w700,
    fontSize: 30,
    height: 1.12,
  );

  /// `.badge-no` — a badge number (display 700 / 30 / 1).
  static const TextStyle badgeNumber = TextStyle(
    fontFamily: DsFonts.display,
    fontFamilyFallback: DsFonts.displayFallback,
    fontWeight: FontWeight.w700,
    fontSize: 30,
    height: 1,
  );

  /// `.cta` — the label of the primary button (display 700 / 18).
  static const TextStyle ctaLabel = TextStyle(
    fontFamily: DsFonts.display,
    fontFamilyFallback: DsFonts.displayFallback,
    fontWeight: FontWeight.w700,
    fontSize: 18,
  );

  /// `.sheet__title` — a sheet title (display 700 / 19).
  static const TextStyle sheetTitle = TextStyle(
    fontFamily: DsFonts.display,
    fontFamilyFallback: DsFonts.displayFallback,
    fontWeight: FontWeight.w700,
    fontSize: 19,
  );

  /// `.review__title` — a card title (display 700 / 16).
  static const TextStyle cardTitle = TextStyle(
    fontFamily: DsFonts.display,
    fontFamilyFallback: DsFonts.displayFallback,
    fontWeight: FontWeight.w700,
    fontSize: 16,
  );

  /// `.feature__text` — a feature row (display 700 / 15).
  static const TextStyle feature = TextStyle(
    fontFamily: DsFonts.display,
    fontFamilyFallback: DsFonts.displayFallback,
    fontWeight: FontWeight.w700,
    fontSize: 15,
  );

  /// `.trust` — a trust row (display 700 / 12 / letter spacing .04em).
  static const TextStyle trust = TextStyle(
    fontFamily: DsFonts.display,
    fontFamilyFallback: DsFonts.displayFallback,
    fontWeight: FontWeight.w700,
    fontSize: 12,
    letterSpacing: 0.04 * 12,
  );

  /// `.lead` — lead copy (body 400 / 15 / 1.5).
  static const TextStyle lead = TextStyle(
    fontFamily: DsFonts.body,
    fontFamilyFallback: DsFonts.bodyFallback,
    fontWeight: FontWeight.w400,
    fontSize: 15,
    height: 1.5,
  );

  /// `.review__body` — card body (body 400 / 12.5 / 1.55).
  static const TextStyle body = TextStyle(
    fontFamily: DsFonts.body,
    fontFamilyFallback: DsFonts.bodyFallback,
    fontWeight: FontWeight.w400,
    fontSize: 12.5,
    height: 1.55,
  );

  /// `.plan__sub` / `.store-dev` — a secondary note (body 400 / 11.5).
  static const TextStyle note = TextStyle(
    fontFamily: DsFonts.body,
    fontFamilyFallback: DsFonts.bodyFallback,
    fontWeight: FontWeight.w400,
    fontSize: 11.5,
    height: 1.55,
  );

  /// `.fineprint` / `.account` — legal small print (body 400 / 11 / 1.55).
  static const TextStyle fineprint = TextStyle(
    fontFamily: DsFonts.body,
    fontFamilyFallback: DsFonts.bodyFallback,
    fontWeight: FontWeight.w400,
    fontSize: 11,
    height: 1.55,
  );

  /// The body style in the emphasis weight (body 700).
  static const TextStyle bodyBold = TextStyle(
    fontFamily: DsFonts.body,
    fontFamilyFallback: DsFonts.bodyFallback,
    fontWeight: FontWeight.w700,
    fontSize: 15,
    height: 1.5,
  );
}

/// The spacing of the design system (contract §4).
class DsSpacing {
  const DsSpacing._();

  /// The side padding on both edges (22px).
  static const double side = 22;

  /// The top padding that clears the status bar (62px).
  static const double top = 62;

  /// The bottom padding that clears the footer action area (215px).
  static const double bottom = 215;

  /// The gap between two blocks of the same list.
  static const double gap = 16;

  /// The gap inside a card.
  static const double inset = 20;
}

/// The radius ladder of the design system (contract §4).
class DsRadii {
  const DsRadii._();

  /// `--r-lg` — containers outside the device frame.
  static const double lg = 28;

  /// `--r-md` — cards.
  static const double md = 20;

  /// `--r-sm` — badges and thumbnails.
  static const double sm = 14;

  /// `--r-pill` — pills; always 999.
  static const double pill = 999;

  /// The radius of a text field (the contract's input radius).
  static const double input = 22;

  /// The top corner of a bottom sheet.
  static const double sheetTop = 34;

  /// The bottom corner of a bottom sheet.
  static const double sheetBottom = 45;
}

/// The motion of the design system (contract §6).
class DsMotion {
  const DsMotion._();

  /// The one curve of the system: `cubic-bezier(0.23, 1, 0.32, 1)`.
  static const Curve curve = Cubic(0.23, 1, 0.32, 1);

  /// The enter duration (200–240ms).
  static const Duration enter = Duration(milliseconds: 220);

  /// The exit duration (140–180ms).
  static const Duration exit = Duration(milliseconds: 160);

  /// The duration of a sheet sliding up (320ms).
  static const Duration sheet = Duration(milliseconds: 320);

  /// The duration of the scrim fading in (240ms).
  static const Duration scrim = Duration(milliseconds: 240);
}

/// The shadows of the design system (contract §2.2 / §7).
class DsShadows {
  const DsShadows._();

  /// `--shadow-card` — `0 4px 14px -6px rgba(26,26,26,.14)`.
  static const List<BoxShadow> card = <BoxShadow>[
    BoxShadow(
      color: Color(0x241A1A1A),
      offset: Offset(0, 4),
      blurRadius: 14,
      spreadRadius: -6,
    ),
  ];

  /// `--shadow-float` — `0 18px 44px -14px rgba(26,26,26,.18)`.
  static const List<BoxShadow> float = <BoxShadow>[
    BoxShadow(
      color: Color(0x2E1A1A1A),
      offset: Offset(0, 18),
      blurRadius: 44,
      spreadRadius: -14,
    ),
  ];
}

/// The focus ring of the design system (contract §6).
class DsFocus {
  const DsFocus._();

  /// The 3px vermilion focus ring.
  static const double width = 3;

  /// The gap between the ring and the focused element.
  static const double offset = 2;

  /// The colour of the ring.
  static const Color color = DsColors.accent;

  /// The ring as a border side, for widgets that can draw one.
  static const BorderSide side = BorderSide(color: DsColors.accent, width: 3);
}

/// The button styles of the design system (contract §7).
class DsButtons {
  const DsButtons._();

  /// The height of the primary button.
  static const double primaryHeight = 58;

  /// The style of the primary button (`.cta`): black fill, white display
  /// 700/18 label, 999px radius, 58px tall.
  ///
  /// The hover fill is `#2a2a2a` and the pressed fill is `#000000`; the
  /// "moves up 1px" of the contract needs a custom button and is a rule for
  /// the screen wave.
  static ButtonStyle get primary => ButtonStyle(
        backgroundColor: WidgetStateProperty.resolveWith<Color>((Set<WidgetState> states) {
          if (states.contains(WidgetState.pressed)) {
            return DsColors.ctaActive;
          }
          if (states.contains(WidgetState.hovered)) {
            return DsColors.ctaHover;
          }
          return DsColors.cta;
        }),
        foregroundColor: const WidgetStatePropertyAll<Color>(DsColors.onWhite),
        textStyle: const WidgetStatePropertyAll<TextStyle>(DsType.ctaLabel),
        minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 58)),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(horizontal: 24),
        ),
        shape: const WidgetStatePropertyAll<OutlinedBorder>(
          StadiumBorder(side: BorderSide.none),
        ),
        elevation: const WidgetStatePropertyAll<double>(0),
        overlayColor: WidgetStateProperty.resolveWith<Color?>((Set<WidgetState> states) {
          if (states.contains(WidgetState.pressed)) {
            return DsColors.onWhite.withValues(alpha: 0.12);
          }
          return null;
        }),
      );

  /// The style of the secondary button — the contract does not define one, so
  /// this is this project's choice: the same geometry, a hairline border and
  /// the foreground colour.
  static ButtonStyle get secondary => ButtonStyle(
        backgroundColor: const WidgetStatePropertyAll<Color>(DsColors.surface),
        foregroundColor: const WidgetStatePropertyAll<Color>(DsColors.fg),
        textStyle: const WidgetStatePropertyAll<TextStyle>(DsType.bodyBold),
        minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 48)),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(horizontal: 20),
        ),
        shape: const WidgetStatePropertyAll<OutlinedBorder>(
          StadiumBorder(side: BorderSide(color: DsColors.border)),
        ),
        side: const WidgetStatePropertyAll<BorderSide>(BorderSide(color: DsColors.border)),
        elevation: const WidgetStatePropertyAll<double>(0),
      );

  /// The style of a quiet button.
  static ButtonStyle get quiet => ButtonStyle(
        foregroundColor: const WidgetStatePropertyAll<Color>(DsColors.accentDeep),
        textStyle: const WidgetStatePropertyAll<TextStyle>(DsType.feature),
        minimumSize: const WidgetStatePropertyAll<Size>(Size(0, 40)),
        padding: const WidgetStatePropertyAll<EdgeInsetsGeometry>(
          EdgeInsets.symmetric(horizontal: 12),
        ),
        shape: const WidgetStatePropertyAll<OutlinedBorder>(
          StadiumBorder(side: BorderSide.none),
        ),
        overlayColor: WidgetStateProperty.resolveWith<Color?>((Set<WidgetState> states) {
          if (states.contains(WidgetState.hovered)) {
            return DsColors.accent.withValues(alpha: 0.08);
          }
          return null;
        }),
      );
}

/// The card style of the design system (contract §7).
class DsCards {
  const DsCards._();

  /// The decoration of a card: white fill, `--r-md` radius, a hairline
  /// border and `--shadow-card`.
  ///
  /// Material's `Card` cannot paint an arbitrary `BoxShadow`, so the screen
  /// wave should use this decoration (or a `Material` with
  /// `elevation: 0` and this border).
  static BoxDecoration get decoration => BoxDecoration(
        color: DsColors.surface,
        borderRadius: BorderRadius.circular(DsRadii.md),
        border: Border.all(color: DsColors.border),
        boxShadow: DsShadows.card,
      );
}

/// The switch style of the design system (contract §6 / §7).
class DsSwitches {
  const DsSwitches._();

  /// The colour of the "off" track.
  static const Color off = DsColors.borderStrong;

  /// The colour of the "on" track.
  static const Color on = DsColors.good;

  /// The knob of the switch.
  static const Color knob = DsColors.onWhite;
}

/// The chip style of the design system (contract §4 / §7).
class DsChips {
  const DsChips._();

  /// The radius of a chip.
  static const double radius = DsRadii.sm;

  /// The radius of a pill badge.
  static const double pill = DsRadii.pill;
}

/// The input style of the design system (contract §7).
class DsInputs {
  const DsInputs._();

  /// The radius of a text field.
  static const double radius = DsRadii.input;

  /// The decoration of a text field: a hairline border and the 22px radius.
  static InputDecorationTheme get theme => const InputDecorationTheme(
        filled: true,
        fillColor: DsColors.surface,
        contentPadding: EdgeInsets.symmetric(horizontal: 16, vertical: 14),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(DsRadii.input)),
          borderSide: BorderSide(color: DsColors.border),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(DsRadii.input)),
          borderSide: BorderSide(color: DsColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.all(Radius.circular(DsRadii.input)),
          borderSide: BorderSide(color: DsColors.accent, width: 2),
        ),
        hintStyle: TextStyle(
          fontFamily: DsFonts.body,
          fontFamilyFallback: DsFonts.bodyFallback,
          color: DsColors.muted,
          fontSize: 15,
        ),
        labelStyle: TextStyle(
          fontFamily: DsFonts.body,
          fontFamilyFallback: DsFonts.bodyFallback,
          color: DsColors.inkSoft,
          fontSize: 13,
        ),
      );
}

/// The sheet style of the design system (contract §6 / §7).
class DsSheets {
  const DsSheets._();

  /// The colour of the scrim: `rgba(0,0,0,.46)`.
  static const Color scrim = Color(0x75000000);

  /// The maximum height of a sheet (78%).
  static const double maxHeightFactor = 0.78;

  /// The shape of a sheet: the sunken ground with the rounded top corners.
  static const RoundedRectangleBorder shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.vertical(
      top: Radius.circular(DsRadii.sheetTop),
      bottom: Radius.circular(DsRadii.sheetBottom),
    ),
  );
}

/// The text theme of the design system (contract §3.1).
TextTheme buildTextTheme() {
  return const TextTheme(
    displayLarge: DsType.hero,
    displayMedium: DsType.sectionTitle,
    displaySmall: DsType.sheetTitle,
    headlineMedium: DsType.cardTitle,
    headlineSmall: DsType.feature,
    titleLarge: DsType.ctaLabel,
    titleMedium: DsType.bodyBold,
    titleSmall: DsType.trust,
    bodyLarge: DsType.lead,
    bodyMedium: DsType.body,
    bodySmall: DsType.note,
    labelLarge: DsType.bodyBold,
    labelMedium: DsType.note,
    labelSmall: DsType.fineprint,
  );
}

/// The colour scheme of the design system.
ColorScheme buildColorScheme() {
  return const ColorScheme.light(
    primary: DsColors.cta,
    onPrimary: DsColors.onWhite,
    secondary: DsColors.accent,
    onSecondary: DsColors.onWhite,
    error: DsLight.avoid,
    onError: DsColors.onWhite,
    surface: DsColors.surface,
    onSurface: DsColors.fg,
    surfaceContainerLowest: DsColors.surface,
    surfaceContainerLow: DsColors.bg,
    surfaceContainer: DsColors.bg,
    surfaceContainerHigh: DsColors.surfaceSunk,
    surfaceContainerHighest: DsColors.surfaceSunk,
    onSurfaceVariant: DsColors.inkSoft,
    outline: DsColors.border,
    outlineVariant: DsColors.borderStrong,
  );
}

/// The theme of the app.
ThemeData buildAppTheme() {
  return ThemeData(
    useMaterial3: true,
    colorScheme: buildColorScheme(),
    textTheme: buildTextTheme(),
    scaffoldBackgroundColor: DsColors.bg,
    canvasColor: DsColors.bg,
    dividerColor: DsColors.border,
    focusColor: DsColors.accent.withValues(alpha: 0.12),
    hoverColor: DsColors.accent.withValues(alpha: 0.06),
    splashFactory: InkRipple.splashFactory,
    appBarTheme: const AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: DsColors.fg,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      scrolledUnderElevation: 0,
      centerTitle: false,
      titleTextStyle: DsType.cardTitle,
      iconTheme: IconThemeData(color: DsColors.fg, size: 22),
    ),
    cardTheme: CardThemeData(
      color: DsColors.surface,
      elevation: 0,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DsRadii.md),
        side: const BorderSide(color: DsColors.border),
      ),
    ),
    chipTheme: ChipThemeData(
      backgroundColor: DsColors.surface,
      selectedColor: DsColors.surfaceSunk,
      side: const BorderSide(color: DsColors.border),
      labelStyle: DsType.note,
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      shape: const StadiumBorder(),
    ),
    filledButtonTheme: FilledButtonThemeData(style: DsButtons.primary),
    outlinedButtonTheme: OutlinedButtonThemeData(style: DsButtons.secondary),
    textButtonTheme: TextButtonThemeData(style: DsButtons.quiet),
    iconButtonTheme: IconButtonThemeData(
      style: IconButton.styleFrom(foregroundColor: DsColors.fg),
    ),
    switchTheme: SwitchThemeData(
      thumbColor: const WidgetStatePropertyAll<Color>(DsSwitches.knob),
      trackColor: WidgetStateProperty.resolveWith<Color?>((Set<WidgetState> states) {
        if (states.contains(WidgetState.selected)) {
          return DsSwitches.on;
        }
        return DsSwitches.off;
      }),
      trackOutlineColor: const WidgetStatePropertyAll<Color>(Colors.transparent),
      materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
    ),
    inputDecorationTheme: DsInputs.theme,
    bottomSheetTheme: const BottomSheetThemeData(
      backgroundColor: DsColors.surfaceSunk,
      modalBackgroundColor: DsColors.surfaceSunk,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      modalElevation: 0,
      modalBarrierColor: DsSheets.scrim,
      showDragHandle: false,
      shape: DsSheets.shape,
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: DsColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DsRadii.md),
      ),
      titleTextStyle: DsType.cardTitle,
      contentTextStyle: DsType.body,
    ),
    listTileTheme: const ListTileThemeData(dense: true),
    dividerTheme: const DividerThemeData(
      color: DsColors.border,
      thickness: 1,
      space: 1,
    ),
    iconTheme: const IconThemeData(color: DsColors.fg, size: 22),
    snackBarTheme: SnackBarThemeData(
      backgroundColor: DsColors.fg,
      contentTextStyle: const TextStyle(
        fontFamily: DsFonts.body,
        fontFamilyFallback: DsFonts.bodyFallback,
        color: DsColors.onWhite,
        fontSize: 13,
      ),
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(DsRadii.sm),
      ),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(color: DsColors.accent),
    pageTransitionsTheme: const PageTransitionsTheme(
      builders: <TargetPlatform, PageTransitionsBuilder>{
        TargetPlatform.android: _DsPageTransitionsBuilder(),
        TargetPlatform.iOS: _DsPageTransitionsBuilder(),
        TargetPlatform.linux: _DsPageTransitionsBuilder(),
        TargetPlatform.macOS: _DsPageTransitionsBuilder(),
        TargetPlatform.windows: _DsPageTransitionsBuilder(),
      },
    ),
  );
}

/// The page transition of the app.
///
/// The contract does not define a page transition; this project chooses a
/// fade with a small lift, both on the one curve of the system.
class _DsPageTransitionsBuilder extends PageTransitionsBuilder {
  const _DsPageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    final Animation<double> curved =
        CurvedAnimation(parent: animation, curve: DsMotion.curve);
    return FadeTransition(
      opacity: curved,
      child: SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(0, 0.02),
          end: Offset.zero,
        ).animate(curved),
        child: child,
      ),
    );
  }
}
