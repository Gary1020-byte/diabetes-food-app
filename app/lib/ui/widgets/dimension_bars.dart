/// The five-dimension bars of a dish (screen 3 of the MVP).
///
/// The GI row shows 「GI 資料不足」 and **no bar at all** — an empty bar would
/// be misread as a score of zero (rule G-3 of
/// `docs/architecture/03_scoring_and_phfai_rules.md`).
///
/// The bars carry the **functional** light colours of the app (the same
/// semantic palette as the traffic light: 適合 / 留意 / 少吃), never the
/// decorative colours of the contract, and they carry nothing but the value.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/models/models.dart';
import '../../domain/scoring/meal_scorer.dart';
import '../theme.dart';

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
                  style: DsType.feature.copyWith(color: DsColors.fg),
                ),
              ),
              if (!missing)
                Expanded(
                  child: ClipRRect(
                    // A pill: the bars of the design system are rounded.
                    borderRadius: BorderRadius.circular(DsRadii.pill),
                    child: LinearProgressIndicator(
                      value: ratio,
                      minHeight: 10,
                      // `--border-strong` is the track colour of the system
                      // (the switch uses the same token for its off track).
                      backgroundColor: DsColors.borderStrong,
                      valueColor:
                          AlwaysStoppedAnimation<Color>(_barColor(ratio)),
                    ),
                  ),
                ),
              if (missing)
                Expanded(
                  child: Text(
                    '資料不足（不畫長度，避免被誤讀為 0 分）',
                    style: DsType.note.copyWith(color: DsColors.muted),
                  ),
                ),
              const SizedBox(width: 8),
              if (value != null)
                Text(
                  value!,
                  style: DsType.body.copyWith(color: DsColors.fg),
                ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            note,
            style: DsType.fineprint.copyWith(color: DsColors.muted),
          ),
        ],
      ),
    );
  }

  static Color _barColor(double ratio) {
    // The three steps of the app's own light scale (a score of a dimension
    // means the same thing as the light of a dish).
    if (ratio >= 0.7) return DsLight.good;
    if (ratio >= 0.45) return DsLight.caution;
    return DsLight.avoid;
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
