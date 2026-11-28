// Unit tests of the scoring core (pure Dart, no widget tests needed).
//
// The tests read the **same assets the app ships with**, so they check the
// behaviour the user sees.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:nutriaccess/domain/clinical/clinical.dart';
import 'package:nutriaccess/domain/data/app_data_package.dart';
import 'package:nutriaccess/domain/filter/filter_state.dart';
import 'package:nutriaccess/domain/geo/geo_index.dart';
import 'package:nutriaccess/domain/models/models.dart';
import 'package:nutriaccess/domain/nutrition/nutrition_lookup.dart';
import 'package:nutriaccess/domain/scoring/light_level.dart';
import 'package:nutriaccess/domain/scoring/meal_scorer.dart';
import 'package:nutriaccess/domain/scoring/restaurant_scorer.dart';
import 'package:nutriaccess/domain/scoring/scoring_config.dart';
import 'package:nutriaccess/domain/util/rounding.dart';
import 'package:nutriaccess/domain/util/yaml_mini.dart';

ScoringConfig? _config;
AppDataPackage? _package;

ScoringConfig config() => _config ??= ScoringConfig.load(
      File('assets/config/scoring_weights.yaml').readAsStringSync(),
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

void main() {
  test('the configuration is loaded and marked as provisional', () {
    final weights = config().weights;
    expect(weights.version, 'scoring-v1-provisional-2026-11-29');
    expect(weights.source, '暫用值・待營養師顧問核定');
    expect(weights.isProvisional, isTrue);
    expect(weights.isResolved, isTrue);
    expect(config().canRenderTrafficLight, isTrue);
  });

  test('a missing configuration file is a hard error, never a default', () {
    expect(() => ScoringConfig.load('version: "x"'), throwsA(isA<Object>()));
    expect(() => ScoringConfig.load('not: yaml: at all'), throwsA(isA<Object>()));
    expect(() => ScoringConfig.load('weights:\n  carbs: 0.3\n'), throwsA(isA<Object>()));
  });

  test('roundLikePython reproduces the Python rounding rules', () {
    // The expected values are the ones Python's round() returns.
    expect(roundLikePython(0.125, 2), 0.12);
    expect(roundLikePython(0.135, 2), 0.14);
    expect(roundLikePython(58.45, 1), 58.5);
    expect(roundLikePython(58.55, 1), 58.5);
    expect(roundLikePython(87.8, 0), 88);
  });

  test('the YAML subset parser reads the canonical configuration', () {
    final parsed = parseYaml('a: 1\nb:\n  - x\n  - y\nc: [1, 2]\n');
    expect(parsed, isA<Map<String, Object?>>());
    final map = parsed! as Map<String, Object?>;
    expect(map['a'], 1);
    expect((map['b']! as List).length, 2);
    expect((map['c']! as List).length, 2);
  });

  test('the traffic light uses the configured thresholds and always a text', () {
    final thresholds = config().lightThresholds;
    expect(LightLevel.classify(70.0, thresholds).labelZh, '適合');
    expect(LightLevel.classify(69.9, thresholds).labelZh, '留意');
    expect(LightLevel.classify(45.0, thresholds).labelZh, '留意');
    expect(LightLevel.classify(44.9, thresholds).labelZh, '少吃');
    expect(LightLevel.classify(100.0, thresholds).colorToken, 'success');
    expect(LightLevel.classify(0, const LightThresholds(suitableAt: null, cautionAt: null)).kind,
        LightLevelKind.unresolved);
  });

  test('the data package has the expected content', () {
    expect(data().restaurants.length, 176);
    expect(data().meals.length, 93);
    expect(data().startPoints.length, 8);
    expect(data().nutritionByKey.length, 87);
  });

  test('GI is always unknown and every score is degraded', () {
    final scorer = MealScorer(nutrition: lookup(), config: config());
    for (final meal in data().meals) {
      final score = scorer.score(meal, config().weights);
      expect(score.scoreOf(Dimension.gi), isNull);
      expect(score.missingDimensions, contains(Dimension.gi));
      expect(score.degraded, isTrue);
      expect(score.compositeScore, isNotNull);
    }
  });

  test('the scores of the dishes are stable (a known value from the engine)', () {
    final scorer = MealScorer(nutrition: lookup(), config: config());
    final meal = data().meals.firstWhere((item) => item.mealId == 'M001');
    final score = scorer.score(meal, config().weights);
    expect(score.compositeScore, 58.5);
    expect(score.light.labelZh, '留意');
    expect(score.dimensions.cookingMethod, '滷');
  });

  test('a restaurant score is the mean of its usable dishes', () {
    final scorer = MealScorer(nutrition: lookup(), config: config());
    final restaurantScorer = RestaurantScorer(
      thresholds: config().lightThresholds,
      weightsVersion: config().version,
      weightsSource: config().source,
    );
    final restaurant = data().restaurants.firstWhere((item) => item.restaurantId == 'R003');
    final dishes = data()
        .meals
        .where((meal) =>
            meal.restaurantId == restaurant.restaurantId ||
            (meal.restaurantId == null && meal.genre == restaurant.genre))
        .map((meal) => scorer.score(meal, config().weights))
        .toList();
    final score = restaurantScorer.overall(dishes, restaurantId: restaurant.restaurantId);
    expect(score.dishCount, dishes.length);
    expect(score.compositeScore, isNotNull);
    expect(score.insufficientCount, 0);
  });

  test('the geo index computes the haversine distance', () {
    final index = GeoIndex(data().restaurants, data().meals);
    final a = const LatLng(25.014915, 121.533682);
    final b = const LatLng(25.023124, 121.542727);
    // The same value the Python engine computes (nutriaccess.accessibility).
    expect(index.distanceMeters(a, b), closeTo(1289.8953372148542, 1e-6));
    expect(index.distanceMeters(a, a), closeTo(0, 0.001));
  });

  test('the filter never becomes empty', () {
    final filter = FilterState.initial(<String>['Bento', 'Chinese']);
    expect(filter.copyWith(priceTiers: <int>{}).priceTiers, filter.priceTiers);
    expect(filter.copyWith(genres: <String>{}).genres, filter.genres);
    expect(filter.copyWith(lightLevels: <LightLevelKind>{}).lightLevels, filter.lightLevels);
  });

  test('a hard constraint excludes a dish and cannot be offset by a score', () {
    final evaluator = HardConstraintEvaluator(
      clinical: config().clinical,
      ingredientNames: data().ingredientNames,
    );
    final condition = UserCondition(
      id: 'test',
      labelZh: '測試',
      enabled: true,
      carbsLimitGPerMeal: 10,
      sodiumLimitMg: null,
      allergies: const <String>[],
      maxWalkM: null,
      budgetTwd: null,
      note: '',
    );
    final meal = data().meals.firstWhere((item) => item.mealId == 'M001');
    final check = evaluator.evaluate(condition, meal);
    expect(check.isViolated, isTrue);
    expect(check.checks.firstWhere((item) => item.code == 'carb_cap').status,
        ConstraintStatus.violated);
  });

  test('an unset clinical limit is 待確認, never "compliant"', () {
    final evaluator = HardConstraintEvaluator(
      clinical: config().clinical,
      ingredientNames: data().ingredientNames,
    );
    final condition = UserCondition.v1Default();
    final meal = data().meals.first;
    final check = evaluator.evaluate(condition, meal);
    expect(check.isViolated, isFalse);
    expect(check.status, ConstraintStatus.unknown);
    expect(check.pendingReasons, isNotEmpty);
  });
}
