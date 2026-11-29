// The tests of the personalisation: the personal weights change the lights,
// the ranking and the PHFAI — and without a goal nothing changes at all.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nutriaccess/domain/clinical/clinical.dart';
import 'package:nutriaccess/domain/data/app_data_package.dart';
import 'package:nutriaccess/domain/filter/filter_state.dart';
import 'package:nutriaccess/domain/geo/geo_index.dart';
import 'package:nutriaccess/domain/goals/goal_preference_scorer.dart';
import 'package:nutriaccess/domain/goals/goal_profiles.dart';
import 'package:nutriaccess/domain/goals/local_store.dart';
import 'package:nutriaccess/domain/goals/personal_weights.dart';
import 'package:nutriaccess/domain/goals/user_goals.dart';
import 'package:nutriaccess/domain/nutrition/nutrition_lookup.dart';
import 'package:nutriaccess/domain/recommendation/recommendation_engine.dart';
import 'package:nutriaccess/domain/research/phfai_calculator.dart';
import 'package:nutriaccess/domain/scoring/meal_scorer.dart';
import 'package:nutriaccess/domain/scoring/restaurant_scorer.dart';
import 'package:nutriaccess/domain/scoring/scoring_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

ScoringConfig? _config;
GoalProfiles? _profiles;
AppDataPackage? _package;

ScoringConfig config() => _config ??= ScoringConfig.load(
      File('assets/config/scoring_weights.yaml').readAsStringSync(),
    );

GoalProfiles profiles() => _profiles ??= GoalProfiles.parse(
      File('assets/config/goal_profiles.yaml').readAsStringSync(),
    );

AppDataPackage data() => _package ??= AppDataPackage.fromMaps(
      restaurants: _read('restaurants.json'),
      mealTemplates: _read('meal_templates.json'),
      nutritionReference: _read('nutrition_reference.json'),
      startPoints: _read('start_points.json'),
      mealIngredients: _read('meal_ingredients.json'),
      meta: _read('meta.json'),
    );

Map<String, Object?> _read(String name) =>
    jsonDecode(File('assets/data/$name').readAsStringSync()) as Map<String, Object?>;

NutritionLookup lookup() => NutritionLookup(
      data().nutritionByKey,
      data().ingredientsByMeal,
      carbsBand: config().dimensionBands.carbs,
      addedSugarSources: config().nutrition.addedSugarSources.toSet(),
    );

MealScorer scorer() => MealScorer(nutrition: lookup(), config: config());

RecommendationEngine engine() => RecommendationEngine(
      geoIndex: GeoIndex(data().restaurants, data().meals),
      mealScorer: scorer(),
      restaurantScorer: RestaurantScorer(
        thresholds: config().lightThresholds,
        weightsVersion: config().version,
        weightsSource: config().source,
      ),
      hardConstraintEvaluator: HardConstraintEvaluator(
        clinical: config().clinical,
        ingredientNames: data().ingredientNames,
      ),
      config: config(),
      meals: data().meals,
    );

PhfaiCalculator phfai() => PhfaiCalculator(
      geoIndex: GeoIndex(data().restaurants, data().meals),
      mealScorer: scorer(),
      hardConstraintEvaluator: HardConstraintEvaluator(
        clinical: config().clinical,
        ingredientNames: data().ingredientNames,
      ),
      config: config(),
    );

FilterState filter() {
  final genres = <String>{
    for (final restaurant in data().restaurants) restaurant.genre,
  };
  return FilterState.initial(genres.toList());
}

UserCondition condition() => UserCondition.v1Default();

PersonalWeightProfile compose(UserGoals goals) => PersonalWeightProfile.compose(
      base: config().weights,
      goals: goals,
      profiles: profiles(),
      now: DateTime(2026, 11, 29),
    );

/// The ranking of the restaurants around the first start point.
RecommendationResult recommend({
  UserGoals goals = const UserGoals.empty(),
}) {
  final personal = compose(goals);
  final goalPreferences = goals.isEmpty
      ? null
      : GoalPreferenceScorer.forGoals(
          goals: goals,
          goalProfiles: profiles(),
          meals: data().meals,
          mealScorer: scorer(),
        );
  return engine().recommend(
    origin: data().startPoints.first.position,
    filter: filter(),
    condition: condition(),
    personalWeights: goals.isEmpty ? null : personal.weights,
    goalPreferences: goalPreferences,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('without a goal the result is the canonical one', () {
    test('the derived weights of an empty goal set are the canonical ones', () {
      final derived = compose(const UserGoals.empty());
      expect(derived.weights.carbs, config().weights.carbs);
      expect(derived.weights.sugar, config().weights.sugar);
      expect(derived.weights.fiber, config().weights.fiber);
      expect(derived.weights.gi, config().weights.gi);
      expect(derived.weights.cookingMethod, config().weights.cookingMethod);
    });

    test('the ranking is item by item the canonical ranking', () {
      final canonical = recommend();
      // the same run with the derived (identical) weights of an empty goal set
      final derived = compose(const UserGoals.empty());
      final personal = engine().recommend(
        origin: data().startPoints.first.position,
        filter: filter(),
        condition: condition(),
        personalWeights: derived.weights,
      );
      expect(personal.restaurants.length, canonical.restaurants.length);
      for (var i = 0; i < canonical.restaurants.length; i++) {
        final a = canonical.restaurants[i];
        final b = personal.restaurants[i];
        expect(b.restaurant.restaurantId, a.restaurant.restaurantId);
        expect(b.sortScore, a.sortScore);
        expect(b.score.light.labelZh, a.score.light.labelZh);
        expect(b.score.compositeScore, a.score.compositeScore);
      }
      for (var i = 0; i < canonical.dishes.length; i++) {
        expect(personal.dishes[i].compositeScore, canonical.dishes[i].compositeScore);
        expect(personal.dishes[i].light.labelZh, canonical.dishes[i].light.labelZh);
      }
    });

    test('the PHFAI is the canonical one', () {
      final canonical = phfai().compute(condition(), data().startPoints.first);
      final derived = compose(const UserGoals.empty());
      final personal = phfai().compute(
        condition(),
        data().startPoints.first,
        personal: derived,
      );
      expect(personal.numerator, canonical.numerator);
      expect(personal.denominator, canonical.denominator);
      expect(personal.phfai, canonical.phfai);
      expect(personal.status, canonical.status);
    });
  });

  group('the goal 「少鹽」 changes the result', () {
    final goals = const UserGoals(<String>{'less_salt'});

    test('the lights are computed with the personal weights', () {
      final canonical = recommend();
      final salted = recommend(goals: goals);
      var changed = 0;
      for (var i = 0; i < canonical.dishes.length; i++) {
        if (canonical.dishes[i].compositeScore != salted.dishes[i].compositeScore) changed++;
      }
      expect(changed, greaterThan(0), reason: 'the personal weights must change the lights');
      // the cooking method dimension carries the delta of the goal
      expect(compose(goals).weights.cookingMethod, isNot(config().weights.cookingMethod));
    });

    test('the restaurant with the higher sodium ranks lower', () {
      final canonical = recommend();
      final salted = recommend(goals: goals);
      final sodiumByMeal = <String, double>{
        for (final meal in data().meals) meal.mealId: meal.nutrition.sodiumMg,
      };

      int rankOf(RecommendationResult result, String restaurantId) =>
          result.restaurants.indexWhere(
            (item) => item.restaurant.restaurantId == restaurantId,
          );
      ScoredRestaurant of(RecommendationResult result, String restaurantId) =>
          result.restaurants.firstWhere(
            (item) => item.restaurant.restaurantId == restaurantId,
          );

      // the restaurant whose dishes have the most sodium and the one with the
      // least (the top dish of the restaurant is used)
      final bySodium = List<ScoredRestaurant>.of(canonical.restaurants)
        ..sort((a, b) {
          final sa = sodiumByMeal[a.topDish!.mealId] ?? 0;
          final sb = sodiumByMeal[b.topDish!.mealId] ?? 0;
          return sb.compareTo(sa);
        });
      final salty = bySodium.first;
      final light = bySodium.last;

      // the goal preference tells the two apart: the light one gets the
      // higher preference term, the salty one stays at the default
      expect(
        of(salted, light.restaurant.restaurantId).terms['F']!,
        greaterThan(of(salted, salty.restaurant.restaurantId).terms['F']!),
      );

      // the salty restaurant gains less from the goal than the light one
      final saltyGain = of(salted, salty.restaurant.restaurantId).sortScore -
          of(canonical, salty.restaurant.restaurantId).sortScore;
      final lightGain = of(salted, light.restaurant.restaurantId).sortScore -
          of(canonical, light.restaurant.restaurantId).sortScore;
      expect(saltyGain, lessThan(lightGain));

      // and the salty restaurant does not move up
      expect(
        rankOf(salted, salty.restaurant.restaurantId),
        greaterThanOrEqualTo(rankOf(canonical, salty.restaurant.restaurantId)),
      );

      // the ranking really changes
      var moved = 0;
      for (final item in canonical.restaurants) {
        if (rankOf(salted, item.restaurant.restaurantId) !=
            rankOf(canonical, item.restaurant.restaurantId)) {
          moved++;
        }
      }
      expect(moved, greaterThan(0));
    });

    test('the PHFAI numerator is no longer the denominator', () {
      final origin = data().startPoints.first;
      final canonical = phfai().compute(condition(), origin);
      final salted = phfai().compute(
        condition(),
        origin,
        personal: compose(goals),
      );
      expect(canonical.numerator, canonical.denominator);
      expect(salted.numerator, isNot(salted.denominator));
      expect(salted.numerator, lessThan(salted.denominator));
      expect(salted.phfai, isNotNull);
      expect(salted.phfai, lessThan(100.0));
      // the coverage and the five gaps are still there
      expect(salted.coverage, isNotNull);
      expect(salted.gaps.length, 5);
      expect(salted.gaps.map((gap) => gap.code).toList(),
          <String>['price', 'distance', 'choice', 'time', 'information']);
      // the time gap stays 「資料不足」 (there are no opening hours)
      expect(salted.gaps.firstWhere((gap) => gap.code == 'time').value, isNull);
      expect(salted.gaps.firstWhere((gap) => gap.code == 'time').note, contains('資料不足'));
    });

    test('a life circle with too few dishes still reports 資料不足', () {
      final small = data().startPoints.firstWhere((point) => point.id == 'ntumed');
      final salted = phfai().compute(
        condition(),
        small,
        personal: compose(goals),
      );
      expect(salted.status, 'insufficient_data');
      expect(salted.phfai, isNull);
      expect(salted.statusNote, contains('資料不足'));
    });
  });

  group('the data of the device', () {
    test('clearing the data brings the app back to the default', () async {
      SharedPreferences.setMockInitialValues(<String, Object>{});
      final store = PrefsLocalStore(await SharedPreferences.getInstance());
      await store.writeGoals(const UserGoals(<String>{'less_salt'}));
      await store.writePersonalWeights(compose(const UserGoals(<String>{'less_salt'})));
      await store.writeFavourites(<String>{'R001'});
      await store.writeRecentlyViewed(<String>['R001']);

      await store.clearAll();

      final restarted = PrefsLocalStore(await SharedPreferences.getInstance());
      expect((await restarted.readGoals()).isEmpty, isTrue);
      expect(await restarted.readPersonalWeights(), isNull);
      expect(await restarted.readFavourites(), isEmpty);
      expect(await restarted.readRecentlyViewed(), isEmpty);
      // the app then uses the canonical weights again
      final derived = compose(const UserGoals.empty());
      expect(derived.weights.carbs, config().weights.carbs);
      expect(derived.weights.cookingMethod, config().weights.cookingMethod);
    });
  });
}
