/// The overall score of a restaurant — a faithful port of the Python engine
/// (`src/nutriaccess/scoring.py::score_restaurant`).
///
/// The averaging rule (the mean of the template dishes) is the one flagged as
/// **待確認** in `docs/MVP-範圍與UI設計.md`; the alternative (the best dish)
/// is kept in [RestaurantScorer.alternativeOverallByBestDish].
library;

import '../util/rounding.dart';
import 'light_level.dart';
import 'meal_scorer.dart';
import 'scoring_config.dart';

/// The overall score of one restaurant.
class RestaurantScore {
  /// The restaurant id.
  final String restaurantId;

  /// The restaurant name.
  final String? restaurantNameZh;

  /// The mean score (0..100); `null` when there is no usable dish.
  final double? compositeScore;

  /// The overall traffic light.
  final LightLevel light;

  /// The one-sentence summary (e.g. 「這家有 3 道綠燈」).
  final String summaryText;

  /// The number of suitable dishes.
  final int suitableCount;

  /// The number of dishes to eat with care.
  final int cautionCount;

  /// The number of dishes to eat less often.
  final int eatLessCount;

  /// The number of dishes without enough data.
  final int insufficientCount;

  /// The total number of dishes.
  final int dishCount;

  /// True when at least one dish was scored with missing data.
  final bool degraded;

  /// The share of dishes that were scored with missing data.
  final double degradedRatio;

  /// The configuration version.
  final String weightsVersion;

  /// The configuration source.
  final String weightsSource;

  /// Creates a [RestaurantScore].
  const RestaurantScore({
    required this.restaurantId,
    required this.restaurantNameZh,
    required this.compositeScore,
    required this.light,
    required this.summaryText,
    required this.suitableCount,
    required this.cautionCount,
    required this.eatLessCount,
    required this.insufficientCount,
    required this.dishCount,
    required this.degraded,
    required this.degradedRatio,
    required this.weightsVersion,
    required this.weightsSource,
  });
}

/// Averages the dish scores of one restaurant.
class RestaurantScorer {
  /// The traffic-light thresholds of the configuration.
  final LightThresholds thresholds;

  /// The configuration version.
  final String weightsVersion;

  /// The configuration source.
  final String weightsSource;

  /// Creates a [RestaurantScorer].
  RestaurantScorer({
    required this.thresholds,
    required this.weightsVersion,
    required this.weightsSource,
  });

  /// The mean of the usable dish scores.
  ///
  /// [weightsVersion] and [weightsSource] override the ones of the scorer
  /// (the personal weights carry their own version and source).
  RestaurantScore overall(
    List<DishScore> dishScores, {
    required String restaurantId,
    String? restaurantNameZh,
    String? weightsVersion,
    String? weightsSource,
  }) {
    final usable = dishScores.where((score) => score.compositeScore != null).toList();
    final insufficientCount = dishScores.length - usable.length;
    final degradedCount = usable.where((score) => score.degraded).length;
    final degradedRatio = usable.isEmpty ? 0.0 : degradedCount / usable.length;

    var suitable = 0;
    var caution = 0;
    var eatLess = 0;
    for (final score in usable) {
      switch (score.light.kind) {
        case LightLevelKind.suitable:
          suitable++;
        case LightLevelKind.caution:
          caution++;
        case LightLevelKind.eatLess:
          eatLess++;
        case LightLevelKind.unknown:
        case LightLevelKind.unresolved:
          break;
      }
    }

    double? composite;
    LightLevel light;
    if (usable.isNotEmpty) {
      var total = 0.0;
      for (final score in usable) {
        total += score.compositeScore!;
      }
      composite = roundLikePython(total / usable.length, 1);
      light = LightLevel.classify(composite, thresholds);
    } else {
      light = LightLevel.insufficient;
    }

    final String summary;
    if (composite == null) {
      summary = '店內無可用菜色資料，資料不足（不得輸出 0 或 100）。';
    } else {
      summary =
          '店內 ${usable.length} 道模板菜色平均分 ${composite.toStringAsFixed(1)}，'
          '其中 $suitable 道適合、$caution 道留意、$eatLess 道少吃'
          '（店內平均取法待確認）。';
    }

    return RestaurantScore(
      restaurantId: restaurantId,
      restaurantNameZh: restaurantNameZh,
      compositeScore: composite,
      light: light,
      summaryText: summary,
      suitableCount: suitable,
      cautionCount: caution,
      eatLessCount: eatLess,
      insufficientCount: insufficientCount,
      dishCount: dishScores.length,
      degraded: degradedCount > 0,
      degradedRatio: degradedRatio,
      weightsVersion: weightsVersion ?? this.weightsVersion,
      weightsSource: weightsSource ?? this.weightsSource,
    );
  }

  /// The alternative rule (待確認方案 B): the best dish of the restaurant.
  RestaurantScore alternativeOverallByBestDish(
    List<DishScore> dishScores, {
    required String restaurantId,
    String? restaurantNameZh,
  }) {
    final usable = dishScores.where((score) => score.compositeScore != null).toList();
    if (usable.isEmpty) {
      return overall(
        dishScores,
        restaurantId: restaurantId,
        restaurantNameZh: restaurantNameZh,
      );
    }
    usable.sort((a, b) => (b.compositeScore ?? 0).compareTo(a.compositeScore ?? 0));
    final best = usable.first;
    return RestaurantScore(
      restaurantId: restaurantId,
      restaurantNameZh: restaurantNameZh,
      compositeScore: best.compositeScore,
      light: best.light,
      summaryText: '店內最佳菜色：${best.mealNameZh}（${best.light.labelZh}）；'
          '此取法為待確認方案 B，V1 未採用。',
      suitableCount: usable.where((s) => s.light.kind == LightLevelKind.suitable).length,
      cautionCount: usable.where((s) => s.light.kind == LightLevelKind.caution).length,
      eatLessCount: usable.where((s) => s.light.kind == LightLevelKind.eatLess).length,
      insufficientCount: dishScores.length - usable.length,
      dishCount: dishScores.length,
      degraded: usable.any((score) => score.degraded),
      degradedRatio: usable.where((score) => score.degraded).length / usable.length,
      weightsVersion: weightsVersion,
      weightsSource: weightsSource,
    );
  }
}
