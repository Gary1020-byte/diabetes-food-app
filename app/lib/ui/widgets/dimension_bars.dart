/// The five-dimension bars of a dish (screen 3 of the MVP).
///
/// The GI row shows 「GI 資料不足」 and **no bar at all** — an empty bar would
/// be misread as a score of zero (rule G-3 of
/// `docs/architecture/03_scoring_and_phfai_rules.md`).
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/models/models.dart';
import '../../domain/scoring/meal_scorer.dart';

/// One dimension row: the label, the bar and the explanation.
class DimensionBar extends StatelessWidget {
  /// The dimension.
  final Dimension dimension;

  /// The sub-score (0..1) or `null` when the dimension cannot be evaluated.
  final double? score;

  /// The measured value.
  final String? value;

  /// The note of the dimension.
  final String note;

  /// Creates a [DimensionBar].
  const DimensionBar({
    super.key,
    required this.dimension,
    required this.score,
    required this.value,
    required this.note,
  });

  @override
  Widget build(BuildContext context) {
    final missing = score == null;
    final ratio = (score ?? 0).clamp(0.0, 1.0);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              SizedBox(
                width: 64,
                child: Text(
                  dimensionLabelsZh[dimension] ?? dimension.name,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                ),
              ),
              if (!missing)
                Expanded(
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(4),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 10,
                      backgroundColor: const Color(0xFFE8E8E8),
                      valueColor: AlwaysStoppedAnimation<Color>(_barColor(ratio)),
                    ),
                  ),
                ),
              if (missing)
                const Expanded(
                  child: Text(
                    '資料不足（不畫長度，避免被誤讀為 0 分）',
                    style: TextStyle(fontSize: 12, color: Colors.black45),
                  ),
                ),
              const SizedBox(width: 8),
              if (value != null)
                Text(
                  value!,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            note,
            style: const TextStyle(fontSize: 11, color: Colors.black54, height: 1.3),
          ),
        ],
      ),
    );
  }

  static Color _barColor(double ratio) {
    if (ratio >= 0.7) return const Color(0xFF2E7D32);
    if (ratio >= 0.45) return const Color(0xFFF9A825);
    return const Color(0xFFC62828);
  }
}

/// The five dimension bars of a dish.
class DishDimensionBars extends StatelessWidget {
  /// The score of the dish.
  final DishScore score;

  /// Creates a [DishDimensionBars].
  const DishDimensionBars({super.key, required this.score});

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        for (final dimension in Dimension.values)
          DimensionBar(
            dimension: dimension,
            score: score.scoreOf(dimension),
            value: _valueOf(dimension),
            note: score.dimensionNotes[dimension] ?? '',
          ),
      ],
    );
  }

  String? _valueOf(Dimension dimension) {
    switch (dimension) {
      case Dimension.carbs:
        final value = score.dimensions.carbsG;
        return value == null ? null : '約 ${value.round()} g';
      case Dimension.sugar:
        final value = score.dimensions.sugarG;
        return value == null ? null : '約 ${value.round()} g';
      case Dimension.fiber:
        final value = score.dimensions.fiberG;
        return value == null ? null : '約 ${value.toStringAsFixed(1)} g';
      case Dimension.gi:
        return null;
      case Dimension.cookingMethod:
        return score.dimensions.cookingMethod;
    }
  }
}
