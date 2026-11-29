/// The ranking model `S(u, m) = w_h·H + w_p·P + w_d·D + w_f·F + w_c·C`.
///
/// * **H** is taken directly from the traffic-light score (there is no second
///   nutrition score).
/// * **P** comes from the NTUFOOD price tier (a tier, **not** an amount).
/// * **D** uses a fixed reference radius, so changing the map filter does not
///   change a score.
/// * **F** is the preference match and **C** the data confidence (in V1 the
///   app has no preferences, so F is constant and every dish is `Estimated`).
///
/// The hard clinical constraints are applied **before** the ranking and can
/// never be offset by a high score.
library;

import '../clinical/clinical.dart';
import '../filter/filter_state.dart';
import '../geo/geo_index.dart';
import '../goals/goal_preference_scorer.dart';
import '../models/models.dart';
import '../scoring/meal_scorer.dart';
import '../scoring/restaurant_scorer.dart';
import '../scoring/scoring_config.dart';
import '../scoring/weights.dart';

/// One ranked restaurant.
class ScoredRestaurant {
  /// The restaurant.
  final Restaurant restaurant;

  /// The distance from the origin in metres.
  final double distanceM;

  /// The overall score of the restaurant.
  final RestaurantScore score;

  /// The best dish of the restaurant.
  final DishScore? topDish;

  /// The ranking score `S(u,m)`.
  final double sortScore;

  /// The terms of the ranking score.
  final Map<String, double> terms;

  /// The price tier that was used.
  final int? priceTier;

  /// True when at least one dish of the restaurant was removed by a hard
  /// constraint.
  final bool excludedByConstraints;

  /// Creates a [ScoredRestaurant].
  const ScoredRestaurant({
    required this.restaurant,
    required this.distanceM,
    required this.score,
    required this.topDish,
    required this.sortScore,
    required this.terms,
    required this.priceTier,
    required this.excludedByConstraints,
  });
}

/// The result of a recommendation run.
class RecommendationResult {
  /// The ranked restaurants.
  final List<ScoredRestaurant> restaurants;

  /// The score of every dish template.
  final List<DishScore> dishes;

  /// The number of candidates before the ranking.
  final int candidateCount;

  /// The number of restaurants removed by the filter or the hard constraints.
  final int excludedCount;

  /// The exclusion statistics.
  final Map<String, int> excludedReasons;

  /// The data coverage (`null` = 資料不足).
  final double? coverage;

  /// The configuration version.
  final String weightsVersion;

  /// The configuration source.
  final String weightsSource;

  /// True when at least one dish was scored with missing data.
  final bool degraded;

  /// Creates a [RecommendationResult].
  const RecommendationResult({
    required this.restaurants,
    required this.dishes,
    required this.candidateCount,
    required this.excludedCount,
    required this.excludedReasons,
    required this.coverage,
    required this.weightsVersion,
    required this.weightsSource,
    required this.degraded,
  });
}

/// Ranks the restaurants for a user.
class RecommendationEngine {
  /// The geographic index.
  final GeoIndex geoIndex;

  /// The dish scorer.
  final MealScorer mealScorer;

  /// The restaurant scorer.
  final RestaurantScorer restaurantScorer;

  /// The hard-constraint evaluator.
  final HardConstraintEvaluator hardConstraintEvaluator;

  /// The scoring configuration.
  final ScoringConfig config;

  /// The dish templates of the app.
  final List<Meal> meals;

  /// Creates a [RecommendationEngine].
  RecommendationEngine({
    required this.geoIndex,
    required this.mealScorer,
    required this.restaurantScorer,
    required this.hardConstraintEvaluator,
    required this.config,
    required this.meals,
  });

  /// The dish templates linked to a restaurant plus the genre level templates
  /// of its genre (the latter are **not** that restaurant's menu — the
  /// template scope of every result says so).
  List<Meal> mealsOfRestaurant(Restaurant restaurant) {
    final result = <Meal>[];
    for (final meal in meals) {
      if (meal.restaurantId == restaurant.restaurantId) {
        result.add(meal);
        continue;
      }
      if (meal.restaurantId == null && meal.genre == restaurant.genre) {
        result.add(meal);
      }
    }
    return result;
  }

  /// Runs the whole pipeline:
  ///
  /// 1. the geographic range query (the distance is a hard condition),
  /// 2. the filter (price tier, genre, traffic light),
  /// 3. the clinical hard constraints (**before** the ranking),
  /// 4. the ranking `S(u,m)`.
  RecommendationResult recommend({
    required LatLng origin,
    required FilterState filter,
    required UserCondition condition,
    Weights? personalWeights,
    GoalPreferenceScorer? goalPreferences,
    int limit = 200,
  }) {
    // The five light dimensions may use the personal weights; the ranking
    // weights stay the canonical ones (the spec §13.4 — one weight source
    // per layer, so there is never a second set of numbers).
    final activeWeights = personalWeights ?? config.weights;
    final within = geoIndex.withinRadius(origin, filter.distance.meters);
    final excludedReasons = <String, int>{
      'allergen': 0,
      'carb_cap': 0,
      'sodium_cap': 0,
      'price_tier': 0,
      'genre': 0,
      'light': 0,
      'insufficient': 0,
    };
    var excludedCount = 0;

    final allDishScores = <DishScore>[];
    for (final meal in meals) {
      allDishScores.add(mealScorer.score(meal, activeWeights));
    }
    final scoreById = <String, DishScore>{
      for (final score in allDishScores) score.mealId: score,
    };

    final scored = <ScoredRestaurant>[];
    for (final restaurant in within) {
      final distance = geoIndex.distanceMeters(origin, restaurant.position);
      final priceTier = restaurant.priceTier;

      // --- the filter is a hard condition -------------------------------- //
      if (!filter.genres.contains(restaurant.genre)) {
        excludedReasons['genre'] = (excludedReasons['genre'] ?? 0) + 1;
        excludedCount++;
        continue;
      }
      if (priceTier != null && !filter.priceTiers.contains(priceTier)) {
        excludedReasons['price_tier'] = (excludedReasons['price_tier'] ?? 0) + 1;
        excludedCount++;
        continue;
      }
      // F6: a restaurant without price data is never dropped because of the
      // price filter; the UI marks it as 「無價位資料」.

      // --- the clinical hard constraints -------------------------------- //
      final kept = <DishScore>[];
      final keptMeals = <Meal>[];
      var violated = false;
      for (final meal in mealsOfRestaurant(restaurant)) {
        final dish = scoreById[meal.mealId];
        if (dish == null) continue;
        final check = hardConstraintEvaluator.evaluate(condition, meal);
        if (check.isViolated) {
          violated = true;
          for (final item in check.checks) {
            if (item.isViolated) {
              excludedReasons[item.code] = (excludedReasons[item.code] ?? 0) + 1;
            }
          }
          continue;
        }
        kept.add(dish);
        keptMeals.add(meal);
      }

      final score = restaurantScorer.overall(
        kept,
        restaurantId: restaurant.restaurantId,
        restaurantNameZh: restaurant.nameZh,
        weightsVersion: activeWeights.version,
        weightsSource: activeWeights.source,
      );

      if (!filter.lightLevels.contains(score.light.kind)) {
        excludedReasons['light'] = (excludedReasons['light'] ?? 0) + 1;
        excludedCount++;
        continue;
      }

      final top = _topDish(kept);
      final topDish = top?.score;
      final terms = _terms(score, priceTier, distance, topDish, keptMeals, goalPreferences);
      final sortScore = _sortScore(terms);

      scored.add(ScoredRestaurant(
        restaurant: restaurant,
        distanceM: distance,
        score: score,
        topDish: topDish,
        sortScore: sortScore,
        terms: terms,
        priceTier: priceTier,
        excludedByConstraints: violated,
      ));
    }

    scored.sort((a, b) {
      final byScore = b.sortScore.compareTo(a.sortScore);
      if (byScore != 0) return byScore;
      final byDistance = a.distanceM.compareTo(b.distanceM);
      if (byDistance != 0) return byDistance;
      return a.restaurant.restaurantId.compareTo(b.restaurant.restaurantId);
    });

    final usable = allDishScores.where((score) => score.compositeScore != null).length;
    return RecommendationResult(
      restaurants: scored.take(limit).toList(),
      dishes: allDishScores,
      candidateCount: within.length,
      excludedCount: excludedCount,
      excludedReasons: excludedReasons,
      coverage: allDishScores.isEmpty ? null : usable / allDishScores.length,
      weightsVersion: activeWeights.version,
      weightsSource: activeWeights.source,
      degraded: allDishScores.any((score) => score.degraded),
    );
  }

  ({DishScore score, Meal meal})? _topDish(List<DishScore> dishes) {
    DishScore? best;
    Meal? bestMeal;
    for (final dish in dishes) {
      if (dish.compositeScore == null) continue;
      if (best == null || (dish.compositeScore ?? 0) > (best.compositeScore ?? 0)) {
        best = dish;
        bestMeal = meals.firstWhere(
          (meal) => meal.mealId == dish.mealId,
          orElse: () => throw StateError('dish ${dish.mealId} is not in the data package'),
        );
      }
    }
    if (best == null || bestMeal == null) return null;
    return (score: best, meal: bestMeal);
  }

  /// The terms of the ranking score.
  Map<String, double> _terms(
    RestaurantScore score,
    int? priceTier,
    double distanceM,
    DishScore? topDish,
    List<Meal> keptMeals,
    GoalPreferenceScorer? goalPreferences,
  ) {
    final terms = <String, double>{};
    final health = score.compositeScore;
    if (health != null) terms['H'] = health / 100.0;
    final price = priceTier == null ? null : config.sorting.priceTierToP[priceTier];
    if (price != null) terms['P'] = price;
    final reference = config.sorting.distanceReferenceM;
    terms['D'] = reference <= 0 ? 0 : (1.0 - distanceM / reference).clamp(0.0, 1.0);
    // F: the preference match.  V1 has no user preferences, so the canonical
    // value is the default; the **goal preference** (the spec §13.4) can only
    // raise it — a restaurant whose dishes fit the picked goal moves up, it is
    // never punished below the default.  The goal score of a restaurant is
    // the mean of the goal scores of its dishes (the same aggregation the
    // traffic light of a restaurant uses).
    var preference = config.sorting.preferenceDefaultScore;
    if (goalPreferences != null && keptMeals.isNotEmpty) {
      var total = 0.0;
      var counted = 0;
      for (final meal in keptMeals) {
        final goalScore = goalPreferences.scoreOf(meal, mealScorer);
        if (goalScore == null) continue;
        total += goalScore;
        counted++;
      }
      if (counted > 0) {
        final mean = total / counted;
        if (mean > preference) preference = mean;
      }
    }
    terms['F'] = preference;
    final confidence = config.sorting.confidenceToC[topDish?.confidence.wire ?? 'Unknown'];
    if (confidence != null) terms['C'] = confidence;
    return terms;
  }

  /// The ranking score `S(u,m)` (the terms are re-normalised).
  double _sortScore(Map<String, double> terms) {
    var weighted = 0.0;
    var weightTotal = 0.0;
    for (final entry in terms.entries) {
      final weight = config.sorting.weightOf(entry.key);
      weighted += weight * entry.value;
      weightTotal += weight;
    }
    if (weightTotal <= 0) return 0;
    return weighted / weightTotal;
  }
}
