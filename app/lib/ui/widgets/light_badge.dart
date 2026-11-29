/// The traffic-light badge: a coloured icon **plus** the Chinese text —
/// never a bare colour.
///
/// The light colours are a **functional** palette (contract §2.2 + deviation
/// ① of `docs/design-system-recipe-keeper.md`): the decorative vermilion of
/// the brand never replaces them, and the ground of the badge is never the
/// brand colour either.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/scoring/light_level.dart';
import '../theme.dart';

/// The traffic light of a dish or a restaurant.
class LightBadge extends StatelessWidget {
  /// The light to show.
  final LightLevel light;

  /// The size of the badge.
  final double fontSize;

  /// Whether the badge shows a border.
  final bool bordered;

  /// Creates a [LightBadge].
  const LightBadge({
    super.key,
    required this.light,
    this.fontSize = 13,
    this.bordered = false,
  });

  @override
  Widget build(BuildContext context) {
    final Color color = DsLight.of(light);
    // The tinted ground of the bordered badge lowers the contrast of the
    // semantic colour (4.06–4.64:1), so the label of that variant is printed
    // in `--fg` (12.5–14.8:1) while the icon and the border keep the
    // semantic colour.  The plain variant has no ground, so the label can
    // carry the colour itself (4.77–6.19:1 on `--bg` / `--surface`).
    final Color labelColor = bordered ? DsColors.fg : color;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: bordered ? 8 : 6, vertical: 2),
      decoration: BoxDecoration(
        color: bordered ? color.withValues(alpha: 0.12) : Colors.transparent,
        border: bordered ? Border.all(color: color.withValues(alpha: 0.5)) : null,
        // `--r-sm` — the radius of a badge (contract §4).
        borderRadius: BorderRadius.circular(DsRadii.sm),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(DsLight.iconOf(light), size: fontSize + 2, color: color),
          const SizedBox(width: 3),
          Text(
            light.labelZh,
            style: DsType.trust.copyWith(
              color: labelColor,
              fontSize: fontSize,
            ),
          ),
        ],
      ),
    );
  }
}

/// A small coloured dot that carries the same meaning as the badge.
class LightDot extends StatelessWidget {
  /// The light to show.
  final LightLevel light;

  /// The diameter of the dot.
  final double size;

  /// Creates a [LightDot].
  const LightDot({super.key, required this.light, this.size = 12});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: DsLight.of(light),
        shape: BoxShape.circle,
      ),
    );
  }
}
