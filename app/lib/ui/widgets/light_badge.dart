/// The traffic-light badge: a coloured dot **plus** the Chinese text
/// (plus an icon) — never a bare colour.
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
    final color = LightColors.of(light);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: bordered ? 8 : 6, vertical: 2),
      decoration: BoxDecoration(
        color: bordered ? color.withValues(alpha: 0.12) : Colors.transparent,
        border: bordered ? Border.all(color: color.withValues(alpha: 0.5)) : null,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          Icon(LightColors.iconOf(light), size: fontSize + 2, color: color),
          const SizedBox(width: 3),
          Text(
            light.labelZh,
            style: TextStyle(
              color: color,
              fontSize: fontSize,
              fontWeight: FontWeight.w700,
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
        color: LightColors.of(light),
        shape: BoxShape.circle,
      ),
    );
  }
}
