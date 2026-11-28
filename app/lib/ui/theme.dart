/// The visual language of the traffic light and of the honesty notices.
///
/// The traffic light is always shown as **colour + text + icon** so that it
/// stays readable for colour-blind users and in greyscale screenshots.
library;

import 'package:material_ui/material_ui.dart';

import '../domain/scoring/light_level.dart';

/// The colours of the traffic light.
class LightColors {
  /// The colour of 「適合」.
  static const Color suitable = Color(0xFF2E7D32);

  /// The colour of 「留意」.
  static const Color caution = Color(0xFFF9A825);

  /// The colour of 「少吃」.
  static const Color eatLess = Color(0xFFC62828);

  /// The colour of 「資料不足」 and 「權重待核定」.
  static const Color neutral = Color(0xFF616161);

  /// The colour of a light level.
  static Color of(LightLevel level) => switch (level.kind) {
        LightLevelKind.suitable => suitable,
        LightLevelKind.caution => caution,
        LightLevelKind.eatLess => eatLess,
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

/// The theme of the app.
ThemeData buildAppTheme() {
  final scheme = ColorScheme.fromSeed(
    seedColor: const Color(0xFF2E7D32),
    brightness: Brightness.light,
  );
  return ThemeData(
    colorScheme: scheme,
    useMaterial3: true,
    appBarTheme: const AppBarTheme(centerTitle: false, elevation: 0),
    cardTheme: CardThemeData(
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: const BorderSide(color: Color(0xFFE0E0E0)),
      ),
    ),
    listTileTheme: const ListTileThemeData(dense: true),
  );
}
