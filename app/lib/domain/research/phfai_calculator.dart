/// PHFAI — the Potential Healthy Food Access Index — and the five access gaps.
///
/// `PHFAI(u, x) = 100 × |A(u,x)| / |M(x)|`
///
/// * `|M(x)|` — the dish records collected inside the life circle of the
///   origin (a genre level template counts **once**, through the nearest
///   restaurant of the same genre).  It is **not** the number of restaurants.
/// * `|A(u,x)|` — the dishes that satisfy the clinical hard constraints *and*
///   the living conditions (price tier, walking distance, meal window).
///
/// When the data is insufficient the result is 「資料不足」 — never 0 and
/// never 100.  This is a faithful port of `src/nutriaccess/accessibility.py`.
library;

import '../clinical/clinical.dart';
import '../geo/geo_index.dart';
import '../goals/personal_weights.dart';
import '../models/models.dart';
import '../scoring/meal_scorer.dart';
import '../scoring/scoring_config.dart';
import '../scoring/weights.dart';
import '../util/rounding.dart';

/// One of the five access gaps.
class AccessGap {
  /// The code (`price` / `distance` / `choice` / `time` / `information`).
  final String code;

  /// The Chinese label.
  final String labelZh;

  /// The value (`null` when it cannot be computed).
  final double? value;

  /// The unit of the value.
  final String unit;

  /// Whether the gap could be computed at all.
  final bool computable;

  /// The note explaining the value (or why it is missing).
  final String note;

  /// Creates an [AccessGap].
  const AccessGap({
    required this.code,
    required this.labelZh,
    required this.value,
    required this.unit,
    required this.computable,
    required this.note,
  });
}

/// A dish inside the life circle of an origin.
class CircleCandidate {
  /// The dish.
  final Meal meal;

  /// The distance of the reference restaurant in metres.
  final double distanceM;

  /// The price tier (the dish's own, otherwise the restaurant's).
  final int? priceTier;

  /// `restaurant` or `genre_only`.
  final String templateScope;

  /// The id of the reference restaurant.
  final String? referenceRestaurantId;

  /// The name of the reference restaurant.
  final String? referenceRestaurantNameZh;

  /// Creates a [CircleCandidate].
  const CircleCandidate({
    required this.meal,
    required this.distanceM,
    required this.priceTier,
    required this.templateScope,
    required this.referenceRestaurantId,
    required this.referenceRestaurantNameZh,
  });
}

/// The PHFAI of one user at one origin.
class PhfaiResult {
  /// The id of the user condition.
  final String patientId;

  /// The id of the origin.
  final String originId;

  /// The name of the origin.
  final String originNameZh;

  /// `ok` or `insufficient_data`.
  final String status;

  /// `|A(u,x)|`.
  final int numerator;

  /// `|M(x)|`.
  final int denominator;

  /// The index itself (`null` when the data is insufficient).
  final double? phfai;

  /// The data coverage.
  final double? coverage;

  /// True when the coverage is below the configured minimum.
  final bool lowCoverage;

  /// The coverage of every dimension.
  final Map<String, double?> coverageByDimension;

  /// The five access gaps.
  final List<AccessGap> gaps;

  /// The exclusion statistics.
  final Map<String, int?> excludedByReason;

  /// The note explaining the status.
  final String statusNote;

  /// The configuration version.
  final String weightsVersion;

  /// The configuration source.
  final String weightsSource;

  /// Creates a [PhfaiResult].
  const PhfaiResult({
    required this.patientId,
    required this.originId,
    required this.originNameZh,
    required this.status,
    required this.numerator,
    required this.denominator,
    required this.phfai,
    required this.coverage,
    required this.lowCoverage,
    required this.coverageByDimension,
    required this.gaps,
    required this.excludedByReason,
    required this.statusNote,
    required this.weightsVersion,
    required this.weightsSource,
  });
}

/// Computes the PHFAI and the five access gaps.
class PhfaiCalculator {
  /// The geographic index.
  final GeoIndex geoIndex;

  /// The dish scorer.
  final MealScorer mealScorer;

  /// The hard-constraint evaluator.
  final HardConstraintEvaluator hardConstraintEvaluator;

  /// The scoring configuration.
  final ScoringConfig config;

  /// Creates a [PhfaiCalculator].
  PhfaiCalculator({
    required this.geoIndex,
    required this.mealScorer,
    required this.hardConstraintEvaluator,
    required this.config,
  });

  /// The dishes inside the life circle of [origin].
  List<CircleCandidate> circleCandidates(StartPoint origin) {
    final radius = config.phfai.radiusM;
    final within = <Restaurant>[];
    for (final restaurant in geoIndex.restaurants) {
      final distance = geoIndex.distanceMeters(origin.position, restaurant.position);
      if (distance <= radius) within.add(restaurant);
    }
    final nearestByGenre = <String, Restaurant>{};
    for (final restaurant in within) {
      final current = nearestByGenre[restaurant.genre];
      if (current == null ||
          geoIndex.distanceMeters(origin.position, restaurant.position) <
              geoIndex.distanceMeters(origin.position, current.position)) {
        nearestByGenre[restaurant.genre] = restaurant;
      }
    }

    final candidates = <CircleCandidate>[];
    for (final meal in geoIndex.meals) {
      final restaurantId = meal.restaurantId;
      if (restaurantId != null) {
        Restaurant? linked;
        double? distance;
        for (final restaurant in within) {
          if (restaurant.restaurantId == restaurantId) {
            linked = restaurant;
            distance = geoIndex.distanceMeters(origin.position, restaurant.position);
            break;
          }
        }
        if (linked == null || distance == null) continue;
        candidates.add(CircleCandidate(
          meal: meal,
          distanceM: distance,
          priceTier: meal.priceTier ?? linked.priceTier,
          templateScope: 'restaurant',
          referenceRestaurantId: linked.restaurantId,
          referenceRestaurantNameZh: linked.nameZh,
        ));
        continue;
      }
      final nearest = nearestByGenre[meal.genre];
      if (nearest == null) continue;
      candidates.add(CircleCandidate(
        meal: meal,
        distanceM: geoIndex.distanceMeters(origin.position, nearest.position),
        priceTier: meal.priceTier ?? nearest.priceTier,
        templateScope: 'genre_only',
        referenceRestaurantId: nearest.restaurantId,
        referenceRestaurantNameZh: nearest.nameZh,
      ));
    }

    candidates.sort((a, b) {
      final byDistance = a.distanceM.compareTo(b.distanceM);
      if (byDistance != 0) return byDistance;
      return a.meal.mealId.compareTo(b.meal.mealId);
    });
    return candidates;
  }

  /// The maximum price tier the budget of [condition] allows.
  int? maxPriceTier(UserCondition condition) {
    final budget = condition.budgetTwd;
    if (budget == null) return null;
    int? best;
    config.sorting.budgetTwdToMaxPriceTier.forEach((budgetValue, tier) {
      if (budget <= budgetValue) {
        final current = best;
        if (current == null || tier > current) best = tier;
      }
    });
    if (best == null && config.sorting.budgetTwdToMaxPriceTier.isNotEmpty) {
      best = config.sorting.budgetTwdToMaxPriceTier.values.reduce((a, b) => a > b ? a : b);
    }
    return best;
  }

  /// Splits the circle's dishes into the accessible set and the excluded ones.
  ({List<CircleCandidate> accessible, Map<String, int?> excluded, int excludedDishes})
      evaluateCandidates(
    UserCondition condition,
    List<CircleCandidate> candidates,
  ) {
    final maxTier = maxPriceTier(condition);
    final maxWalk = condition.maxWalkM;
    final kept = <CircleCandidate>[];
    final excluded = <String, int?>{
      'allergen': 0,
      'carb_cap': 0,
      'sodium_cap': 0,
      'price_tier': 0,
      'distance': 0,
      'meal_window': 0,
    };
    var excludedDishes = 0;

    for (final candidate in candidates) {
      final check = hardConstraintEvaluator.evaluate(condition, candidate.meal);
      if (check.isViolated) {
        for (final item in check.checks) {
          if (item.isViolated) {
            excluded[item.code] = (excluded[item.code] ?? 0) + 1;
          }
        }
        excludedDishes++;
        continue;
      }
      if (maxTier != null && candidate.priceTier != null && candidate.priceTier! > maxTier) {
        excluded['price_tier'] = (excluded['price_tier'] ?? 0) + 1;
        excludedDishes++;
        continue;
      }
      if (maxWalk != null && candidate.distanceM > maxWalk) {
        excluded['distance'] = (excluded['distance'] ?? 0) + 1;
        excludedDishes++;
        continue;
      }
      kept.add(candidate);
    }
    return (accessible: kept, excluded: excluded, excludedDishes: excludedDishes);
  }

  /// The five access gaps.
  List<AccessGap> gaps(
    UserCondition condition,
    StartPoint origin,
    List<CircleCandidate> candidates,
    List<CircleCandidate> accessible,
    Map<String, int?> excludedCounts, {
    Weights? personalWeights,
  }) {
    // --- price gap ------------------------------------------------------- //
    final accessibleTiers = accessible
        .map((candidate) => candidate.priceTier)
        .where((tier) => tier != null)
        .map((tier) => tier!.toDouble())
        .toList();
    final allTiers = candidates
        .map((candidate) => candidate.priceTier)
        .where((tier) => tier != null)
        .map((tier) => tier!.toDouble())
        .toList();
    double? priceGap;
    String priceNote;
    if (accessible.isNotEmpty &&
        candidates.isNotEmpty &&
        accessibleTiers.isNotEmpty &&
        allTiers.isNotEmpty) {
      priceGap = roundLikePython(_median(accessibleTiers) - _median(allTiers), 2);
      priceNote = '適切餐點與全部餐點的價位級距中位數差；以價位級距計（NTUFOOD price 為級距、非 TWD 金額）。';
    } else {
      priceNote = '資料不足：樣本不足，無法計算價位缺口。';
    }

    // --- distance gap ---------------------------------------------------- //
    double? distanceGap;
    String distanceNote;
    if (accessible.isNotEmpty && candidates.isNotEmpty) {
      final accessibleMean = _mean(accessible.map((c) => c.distanceM).toList());
      final allMean = _mean(candidates.map((c) => c.distanceM).toList());
      distanceGap = roundLikePython(accessibleMean - allMean, 1);
      final nearestAny = candidates
          .map((c) => c.distanceM)
          .reduce((a, b) => a < b ? a : b);
      final nearestOk = accessible.map((c) => c.distanceM).reduce((a, b) => a < b ? a : b);
      distanceNote = '適切餐點平均距離 − 全部餐點平均距離；'
          '最近適切餐點 ${nearestOk.toStringAsFixed(0)} m − 最近任何餐點 ${nearestAny.toStringAsFixed(0)} m = '
          '${(nearestOk - nearestAny).toStringAsFixed(0)} m。';
    } else {
      distanceNote = '資料不足：樣本不足，無法計算距離缺口。';
    }

    // --- choice gap ------------------------------------------------------ //
    final denominator = candidates.length;
    final numerator = accessible.length;
    double? choiceGap;
    String choiceNote;
    if (denominator > 0) {
      final phfaiValue = 100.0 * numerator / denominator;
      choiceGap = roundLikePython(100.0 - phfaiValue, 2);
      choiceNote = '100 − PHFAI = ${choiceGap.toStringAsFixed(2)}%；'
          '臨床／生活條件剔除：${_counts(excludedCounts)}（同一菜色可能同時命中多項）。';
    } else {
      choiceNote = '資料不足：生活圈內無餐點資料，無法計算選擇缺口。';
    }

    // --- time gap: there are no opening hours in V1 ---------------------- //
    const timeNote = '資料不足：NTUFOOD 沒有營業時間欄位，無法計算供應時間落差（coverage time = 0.0）。';

    // --- information gap ------------------------------------------------- //
    var sufficient = 0;
    for (final candidate in candidates) {
      final score = mealScorer.score(candidate.meal, personalWeights ?? config.weights);
      if (!score.degraded && score.dataSufficiency == DataSufficiency.sufficient) {
        sufficient++;
      }
    }
    double? informationGap;
    String informationNote;
    if (denominator > 0) {
      informationGap = roundLikePython(1.0 - sufficient / denominator, 4);
      informationNote = '1 − 可完整評估餐點比例；V1 因 GI 資料缺失，所有餐點皆為降級評分，'
          '故此缺口為 ${(informationGap * 100).toStringAsFixed(0)}%。';
    } else {
      informationNote = '資料不足：生活圈內無餐點資料。';
    }

    return <AccessGap>[
      AccessGap(
        code: 'price',
        labelZh: 'Price Gap',
        value: priceGap,
        unit: 'TWD(tier)',
        computable: priceGap != null,
        note: priceNote,
      ),
      AccessGap(
        code: 'distance',
        labelZh: 'Distance Gap',
        value: distanceGap,
        unit: 'm',
        computable: distanceGap != null,
        note: distanceNote,
      ),
      AccessGap(
        code: 'choice',
        labelZh: 'Choice Gap',
        value: choiceGap,
        unit: '%',
        computable: choiceGap != null,
        note: choiceNote,
      ),
      AccessGap(
        code: 'time',
        labelZh: 'Time Gap',
        value: null,
        unit: 'ratio',
        computable: false,
        note: timeNote,
      ),
      AccessGap(
        code: 'information',
        labelZh: 'Information Gap',
        value: informationGap,
        unit: 'ratio',
        computable: informationGap != null,
        note: informationNote,
      ),
    ];
  }

  /// Computes the PHFAI of [condition] at [origin].
  ///
  /// With the personal weights (the user picked a goal) the accessible set is
  /// reduced to the dishes whose **personal score is at least the median** of
  /// the scores of the life circle (the spec §13.4) — that is what makes the
  /// numerator smaller than the denominator.  Without a goal the definition
  /// of the research layer is kept unchanged (the canonical parity).
  PhfaiResult compute(
    UserCondition condition,
    StartPoint origin, {
    PersonalWeightProfile? personal,
  }) {
    final personalWeights = personal?.weights;
    final radius = config.phfai.radiusM;
    final minDenominator = config.phfai.minDenominator;
    final minCoverage = config.phfai.minCoverage;

    final candidates = circleCandidates(origin);
    final evaluation = evaluateCandidates(condition, candidates);
    final denominator = candidates.length;

    final scored = candidates
        .map((candidate) => mealScorer.score(candidate.meal, personalWeights ?? config.weights))
        .toList();

    // --- the personal median filter (only with the personal weights) ------ //
    var accessible = evaluation.accessible;
    var excluded = evaluation.excluded;
    var excludedDishes = evaluation.excludedDishes;
    var personalMedianNote = '';
    if (personal != null && personal.goalIds.isNotEmpty) {
      final scoresById = <String, double>{};
      for (var i = 0; i < candidates.length; i++) {
        final score = scored[i].compositeScore;
        if (score == null) continue;
        scoresById[candidates[i].meal.mealId] = score;
      }
      final values = scoresById.values.toList()..sort();
      final median = values.isEmpty ? 0.0 : _median(values);
      final kept = <CircleCandidate>[];
      for (final candidate in accessible) {
        final score = scoresById[candidate.meal.mealId];
        if (score != null && score >= median) {
          kept.add(candidate);
          continue;
        }
        excluded['personalized_score'] = (excluded['personalized_score'] ?? 0) + 1;
        excludedDishes++;
      }
      accessible = kept;
      personalMedianNote = ' 個人化規則：|A| 另取「個人化分數 ≥ 該生活圈分數中位數 $median」的餐點。';
    }

    final numerator = accessible.length;
    final gapList = gaps(
      condition,
      origin,
      candidates,
      accessible,
      excluded,
      personalWeights: personalWeights,
    );

    final withPrice = candidates.where((candidate) => candidate.priceTier != null).length;
    double? dimensionCoverage(bool Function(DishScore score) all) {
      if (scored.isEmpty) return 0;
      return scored.every(all) ? 1.0 : null;
    }

    final coverageByDimension = <String, double?>{
      'carbs': dimensionCoverage((score) => score.scoreOf(Dimension.carbs) != null),
      'sugar': dimensionCoverage((score) => score.scoreOf(Dimension.sugar) != null),
      'fiber': dimensionCoverage((score) => score.scoreOf(Dimension.fiber) != null),
      'gi': 0.0,
      'cooking': dimensionCoverage((score) => score.scoreOf(Dimension.cookingMethod) != null),
      'price': denominator > 0 ? roundLikePython(withPrice / denominator, 4) : 0.0,
      'distance': denominator > 0 ? 1.0 : 0.0,
      'time': 0.0,
    };

    final evaluable = scored.where((score) => score.dataSufficiency != DataSufficiency.insufficient).length;
    final coverage = denominator > 0 ? roundLikePython(evaluable / denominator, 4) : 0.0;

    String status;
    double? phfaiValue;
    String note;
    if (denominator == 0) {
      status = 'insufficient_data';
      note = '資料不足：${origin.name} 生活圈內（半徑 ${radius.toStringAsFixed(0)} m）沒有已收錄餐點。';
    } else if (denominator < minDenominator) {
      status = 'insufficient_data';
      note = '資料不足：生活圈內餐點樣本過少（|M|=$denominator < $minDenominator），'
          'PHFAI 會劇烈跳動，不輸出數值。';
    } else {
      status = 'ok';
      phfaiValue = roundLikePython(100.0 * numerator / denominator, 2);
      note =
          'PHFAI = 100 × |A| / |M| = 100 × $numerator / $denominator = ${phfaiValue.toStringAsFixed(2)}。'
          '$personalMedianNote';
    }

    final lowCoverage = coverage < minCoverage;
    if (lowCoverage && status == 'ok') {
      note += ' 資料覆蓋率 ${(coverage * 100).toStringAsFixed(0)}% 低於門檻 ${(minCoverage * 100).toStringAsFixed(0)}%，不得單獨作為主要證據。';
    }

    return PhfaiResult(
      patientId: condition.id,
      originId: origin.id,
      originNameZh: origin.name,
      status: status,
      numerator: numerator,
      denominator: denominator,
      phfai: phfaiValue,
      coverage: coverage,
      lowCoverage: lowCoverage,
      coverageByDimension: coverageByDimension,
      gaps: gapList,
      excludedByReason: <String, int?>{
        ...excluded,
        'excluded_dishes': excludedDishes,
      },
      statusNote: note,
      weightsVersion: (personalWeights ?? config.weights).version,
      weightsSource: (personalWeights ?? config.weights).source,
    );
  }
}

/// The median of a list of numbers (the average of the two middle values for
/// an even number of items, like Python's `statistics.median`).
double _median(List<double> values) {
  if (values.isEmpty) throw ArgumentError('median of an empty list');
  final sorted = List<double>.of(values)..sort();
  final middle = sorted.length ~/ 2;
  if (sorted.length.isOdd) return sorted[middle];
  return (sorted[middle - 1] + sorted[middle]) / 2;
}

/// The arithmetic mean.
double _mean(List<double> values) {
  if (values.isEmpty) throw ArgumentError('mean of an empty list');
  var total = 0.0;
  for (final value in values) {
    total += value;
  }
  return total / values.length;
}

/// Formats the exclusion counts like the Python engine does.
String _counts(Map<String, int?>? excludedCounts) {
  if (excludedCounts == null || excludedCounts.isEmpty) return '無';
  final parts = excludedCounts.entries
      .where((entry) => (entry.value ?? 0) != 0)
      .map((entry) => '${entry.key}=${entry.value}')
      .join('、');
  return parts.isEmpty ? '無' : parts;
}
