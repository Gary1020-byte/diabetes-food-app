// Dump the Dart scoring results as JSON so that the Python engine can be
// compared with them (`tool/verify_against_engine.py`).
//
//     dart run tool/score_dump.dart [output.json]
//
// The tool is **pure Dart** (no Flutter import): it reads the same asset
// files the app ships with and runs the same scoring code, so a difference
// against the Python engine is a real difference of the port — not a
// difference of the data.
import 'dart:convert';
import 'dart:io';

import 'package:nutriaccess/domain/clinical/clinical.dart';
import 'package:nutriaccess/domain/data/app_data_package.dart';
import 'package:nutriaccess/domain/geo/geo_index.dart';
import 'package:nutriaccess/domain/goals/goal_profiles.dart';
import 'package:nutriaccess/domain/goals/personal_weights.dart';
import 'package:nutriaccess/domain/goals/user_goals.dart';
import 'package:nutriaccess/domain/models/models.dart';
import 'package:nutriaccess/domain/nutrition/nutrition_lookup.dart';
import 'package:nutriaccess/domain/research/phfai_calculator.dart';
import 'package:nutriaccess/domain/scoring/meal_scorer.dart';
import 'package:nutriaccess/domain/scoring/restaurant_scorer.dart';
import 'package:nutriaccess/domain/scoring/scoring_config.dart';

Future<void> main(List<String> args) async {
  final root = Directory.current;
  final dataDir = Directory('${root.path}/assets/data');
  final configFile = File('${root.path}/assets/config/scoring_weights.yaml');
  final goalProfilesFile = File('${root.path}/assets/config/goal_profiles.yaml');

  if (!dataDir.existsSync() || !configFile.existsSync()) {
    stderr.writeln('the app assets are missing — run: python scripts/build_flutter_assets.py');
    exitCode = 2;
    return;
  }

  // The picked goals (``--goal less_salt`` …).  Without a goal the tool
  // scores with the canonical weights, exactly like the app does.
  final goalIds = <String>[];
  for (var i = 0; i < args.length; i++) {
    if (args[i] == '--goal' && i + 1 < args.length) {
      goalIds.add(args[i + 1]);
      i++;
    }
  }

  final config = ScoringConfig.load(configFile.readAsStringSync());
  PersonalWeightProfile? personal;
  if (goalIds.isNotEmpty) {
    if (!goalProfilesFile.existsSync()) {
      stderr.writeln('the goal configuration is missing — run: python scripts/build_flutter_assets.py');
      exitCode = 2;
      return;
    }
    personal = PersonalWeightProfile.compose(
      base: config.weights,
      goals: UserGoals(goalIds.toSet()),
      profiles: GoalProfiles.parse(goalProfilesFile.readAsStringSync()),
      now: DateTime.now(),
    );
  }
  final weights = personal?.weights ?? config.weights;

  Map<String, Object?> readJson(String name) =>
      jsonDecode(File('${dataDir.path}/$name').readAsStringSync()) as Map<String, Object?>;

  final package = AppDataPackage.fromMaps(
    restaurants: readJson('restaurants.json'),
    mealTemplates: readJson('meal_templates.json'),
    nutritionReference: readJson('nutrition_reference.json'),
    startPoints: readJson('start_points.json'),
    mealIngredients: readJson('meal_ingredients.json'),
    meta: readJson('meta.json'),
  );

  final nutrition = NutritionLookupFactory.create(package, config);
  final mealScorer = MealScorer(nutrition: nutrition, config: config);
  final restaurantScorer = RestaurantScorer(
    thresholds: config.lightThresholds,
    weightsVersion: config.version,
    weightsSource: config.source,
  );
  final geoIndex = GeoIndex(package.restaurants, package.meals);
  final hardConstraintEvaluator = HardConstraintEvaluator(
    clinical: config.clinical,
    ingredientNames: package.ingredientNames,
  );
  final phfaiCalculator = PhfaiCalculator(
    geoIndex: geoIndex,
    mealScorer: mealScorer,
    hardConstraintEvaluator: hardConstraintEvaluator,
    config: config,
  );

  // --- the dishes -------------------------------------------------------- //
  final meals = <Map<String, Object?>>[];
  for (final meal in package.meals) {
    final score = mealScorer.score(meal, weights);
    meals.add(<String, Object?>{
      'mealId': score.mealId,
      'mealNameZh': score.mealNameZh,
      'restaurantId': score.restaurantId,
      'compositeScore': score.compositeScore,
      'light': score.light.labelZh,
      'degraded': score.degraded,
      'missingDimensions': score.missingDimensions.map((d) => d.name).toList(),
      'dataSufficiency': score.dataSufficiency.wire,
      'dimensionScores': <String, Object?>{
        'carbs': score.scoreOf(Dimension.carbs),
        'sugar': score.scoreOf(Dimension.sugar),
        'fiber': score.scoreOf(Dimension.fiber),
        'gi': score.scoreOf(Dimension.gi),
        'cookingMethod': score.scoreOf(Dimension.cookingMethod),
      },
      'dimensionValues': <String, Object?>{
        'carbsG': score.dimensions.carbsG,
        'sugarG': score.dimensions.sugarG,
        'fiberG': score.dimensions.fiberG,
        'gi': score.dimensions.gi,
        'cookingMethod': score.dimensions.cookingMethod,
      },
      'dimensionProvenance': <String, Object?>{
        for (final entry in score.dimensionProvenance.entries)
          entry.key.name: <String, Object?>{
            'source': entry.value.source?.wire,
            'confidence': entry.value.confidence.wire,
          },
      },
      'coverageTier': score.coverageTier,
    });
  }

  // --- the restaurants --------------------------------------------------- //
  final restaurants = <Map<String, Object?>>[];
  for (final restaurant in package.restaurants) {
    final dishes = <DishScore>[];
    // The grouping rule of the engine: the templates linked to the restaurant
    // first, then the genre level templates of its genre — the **order**
    // matters, because the restaurant score is the mean of the dish scores
    // and the summation order decides the last digit of the rounding.
    for (final meal in package.meals) {
      if (meal.restaurantId == restaurant.restaurantId) {
        dishes.add(mealScorer.score(meal, weights));
      }
    }
    for (final meal in package.meals) {
      if (meal.restaurantId == null && meal.genre == restaurant.genre) {
        dishes.add(mealScorer.score(meal, weights));
      }
    }
    final score = restaurantScorer.overall(
      dishes,
      restaurantId: restaurant.restaurantId,
      restaurantNameZh: restaurant.nameZh,
    );
    restaurants.add(<String, Object?>{
      'restaurantId': score.restaurantId,
      'compositeScore': score.compositeScore,
      'light': score.light.labelZh,
      'suitableCount': score.suitableCount,
      'cautionCount': score.cautionCount,
      'eatLessCount': score.eatLessCount,
      'insufficientCount': score.insufficientCount,
      'dishCount': score.dishCount,
      'degraded': score.degraded,
    });
  }

  // --- the PHFAI --------------------------------------------------------- //
  final condition = UserCondition.v1Default(maxWalkM: config.phfai.radiusM.round());
  final phfai = <Map<String, Object?>>[];
  for (final origin in package.startPoints) {
    final result = phfaiCalculator.compute(condition, origin, personal: personal);
    phfai.add(<String, Object?>{
      'originId': result.originId,
      'status': result.status,
      'numerator': result.numerator,
      'denominator': result.denominator,
      'phfai': result.phfai,
      'coverage': result.coverage,
      'lowCoverage': result.lowCoverage,
      'gaps': <String, Object?>{
        for (final gap in result.gaps) gap.code: gap.value,
      },
      'coverageByDimension': result.coverageByDimension,
    });
  }

  final payload = <String, Object?>{
    'weightsVersion': weights.version,
    'weightsSource': weights.source,
    'goals': goalIds,
    'derivedAt': personal?.derivedAt.toIso8601String(),
    'mealCount': meals.length,
    'restaurantCount': restaurants.length,
    'meals': meals,
    'restaurants': restaurants,
    'phfai': phfai,
  };

  final text = const JsonEncoder.withIndent('  ').convert(payload);
  if (args.isNotEmpty) {
    File(args.first).writeAsStringSync('$text\n');
    stdout.writeln('wrote ${args.first}');
  } else {
    stdout.writeln(text);
  }
}

/// Builds the nutrition lookup from the data package and the configuration.
class NutritionLookupFactory {
  /// Creates the lookup used by the app (and by this tool).
  static NutritionLookup create(AppDataPackage package, ScoringConfig config) {
    return NutritionLookup(
      package.nutritionByKey,
      package.ingredientsByMeal,
      carbsBand: config.dimensionBands.carbs,
      addedSugarSources: config.nutrition.addedSugarSources.toSet(),
    );
  }
}
