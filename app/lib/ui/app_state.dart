/// The shared state of the app.
///
/// The app is **offline**: everything it shows comes from the bundled data
/// package and the bundled scoring configuration.  The state holds the filter
/// (shared by the map and the list), the origin, the search query, the user
/// condition and the two personal lists (favourites, recently seen).
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../domain/clinical/clinical.dart';
import '../domain/data/app_data_package.dart';
import '../domain/filter/filter_state.dart';
import '../domain/geo/geo_index.dart';
import '../domain/models/models.dart';
import '../domain/nutrition/nutrition_lookup.dart';
import '../domain/recommendation/recommendation_engine.dart';
import '../domain/research/phfai_calculator.dart';
import '../domain/scoring/meal_scorer.dart';
import '../domain/scoring/restaurant_scorer.dart';
import '../domain/scoring/scoring_config.dart';

/// The two ways of sorting the restaurant list.
enum RestaurantSort {
  /// The nearest first (the default).
  distance,

  /// The best score first.
  score,
}

/// The application state.
class AppState extends ChangeNotifier {
  /// The parsed data package.
  late final AppDataPackage data;

  /// The scoring configuration (loaded from the asset).
  late final ScoringConfig config;

  /// The dish scorer.
  late final MealScorer mealScorer;

  /// The restaurant scorer.
  late final RestaurantScorer restaurantScorer;

  /// The hard-constraint evaluator.
  late final HardConstraintEvaluator hardConstraintEvaluator;

  /// The geographic index.
  late final GeoIndex geoIndex;

  /// The recommendation engine.
  late final RecommendationEngine engine;

  /// The PHFAI calculator.
  late final PhfaiCalculator phfaiCalculator;

  /// The current filter (shared by the map and the list).
  FilterState filter = FilterState.initial(const <String>[]);

  /// The current origin (a start point of the data package).
  StartPoint origin = const StartPoint(
    id: 'gongguan',
    name: '公館',
    lat: 0,
    lng: 0,
    derivationNote: '',
    nRestaurants: 0,
  );

  /// The origin label (`null` = the device position).
  String? originLabel;

  /// The search query of the map.
  String searchQuery = '';

  /// The sort order of the list.
  RestaurantSort sort = RestaurantSort.distance;

  /// The user condition (V1: diabetes only).
  UserCondition condition = UserCondition.v1Default();

  /// The favourites (in memory only — V1 has no account and no cloud).
  final Set<String> favourites = <String>{};

  /// The recently seen restaurants (in memory only).
  final List<String> recentlyViewed = <String>[];

  /// The last recommendation result.
  RecommendationResult? result;

  /// The error message when the bootstrap failed.
  String? loadError;

  /// The number of dishes whose **device-side** score differs from the score
  /// the engine exported with the data package.  It must stay 0 — the check
  /// runs on the device, so a drift between the two implementations is caught
  /// in the hand, not only in the parity report.
  int selfCheckMismatches = 0;

  /// The number of dishes that were compared.
  int selfCheckTotal = 0;

  /// Every genre of the data package.
  List<String> get genres {
    final set = <String>{};
    for (final restaurant in data.restaurants) {
      set.add(restaurant.genre);
    }
    final sorted = set.toList()..sort();
    return sorted;
  }

  /// The genre labels (code → Chinese).
  Map<String, String> get genreLabels {
    final map = <String, String>{};
    for (final restaurant in data.restaurants) {
      map[restaurant.genre] = restaurant.genreZh;
    }
    return map;
  }

  /// Loads the bundled data package and the configuration.
  static Future<AppState> bootstrap() async {
    final state = AppState();
    try {
      final configText = await rootBundle.loadString('assets/config/scoring_weights.yaml');
      state.config = ScoringConfig.load(configText);

      final restaurants = await _loadJson('assets/data/restaurants.json');
      final meals = await _loadJson('assets/data/meal_templates.json');
      final nutrition = await _loadJson('assets/data/nutrition_reference.json');
      final startPoints = await _loadJson('assets/data/start_points.json');
      final ingredients = await _loadJson('assets/data/meal_ingredients.json');
      final meta = await _loadJson('assets/data/meta.json');

      state.data = AppDataPackage.fromMaps(
        restaurants: restaurants,
        mealTemplates: meals,
        nutritionReference: nutrition,
        startPoints: startPoints,
        mealIngredients: ingredients,
        meta: meta,
      );

      final lookup = NutritionLookup(
        state.data.nutritionByKey,
        state.data.ingredientsByMeal,
        carbsBand: state.config.dimensionBands.carbs,
        addedSugarSources: state.config.nutrition.addedSugarSources.toSet(),
      );
      state.mealScorer = MealScorer(nutrition: lookup, config: state.config);
      state.restaurantScorer = RestaurantScorer(
        thresholds: state.config.lightThresholds,
        weightsVersion: state.config.version,
        weightsSource: state.config.source,
      );
      state.geoIndex = GeoIndex(state.data.restaurants, state.data.meals);
      state.hardConstraintEvaluator = HardConstraintEvaluator(
        clinical: state.config.clinical,
        ingredientNames: state.data.ingredientNames,
      );
      state.engine = RecommendationEngine(
        geoIndex: state.geoIndex,
        mealScorer: state.mealScorer,
        restaurantScorer: state.restaurantScorer,
        hardConstraintEvaluator: state.hardConstraintEvaluator,
        config: state.config,
        meals: state.data.meals,
      );
      state.phfaiCalculator = PhfaiCalculator(
        geoIndex: state.geoIndex,
        mealScorer: state.mealScorer,
        hardConstraintEvaluator: state.hardConstraintEvaluator,
        config: state.config,
      );

      state.filter = FilterState.initial(state.genres);
      if (state.data.startPoints.isNotEmpty) {
        state.origin = state.data.startPoints.first;
        state.originLabel = state.origin.name;
      }
      state.runSelfCheck();
      state.recompute();
    } catch (error, stackTrace) {
      state.loadError = '$error';
      debugPrintStack(stackTrace: stackTrace, label: 'app bootstrap');
    }
    return state;
  }

  static Future<Map<String, Object?>> _loadJson(String asset) async {
    final text = await rootBundle.loadString(asset);
    return jsonDecode(text) as Map<String, Object?>;
  }

  /// The restaurants that pass the filter and the search query.
  List<ScoredRestaurant> get visibleRestaurants {
    final all = result?.restaurants ?? const <ScoredRestaurant>[];
    final query = searchQuery.trim();
    final filtered = query.isEmpty
        ? all
        : all.where((item) => item.restaurant.nameZh.contains(query)).toList();
    final sorted = List<ScoredRestaurant>.of(filtered);
    if (sort == RestaurantSort.distance) {
      sorted.sort((a, b) {
        final byDistance = a.distanceM.compareTo(b.distanceM);
        if (byDistance != 0) return byDistance;
        return a.restaurant.restaurantId.compareTo(b.restaurant.restaurantId);
      });
    } else {
      sorted.sort((a, b) {
        final byScore = b.sortScore.compareTo(a.sortScore);
        if (byScore != 0) return byScore;
        final byDistance = a.distanceM.compareTo(b.distanceM);
        if (byDistance != 0) return byDistance;
        return a.restaurant.restaurantId.compareTo(b.restaurant.restaurantId);
      });
    }
    return sorted;
  }

  /// Compares the device-side scores with the scores the engine exported.
  ///
  /// The data package carries the composite score and the traffic light the
  /// Python engine computed for every template; the app recomputes them on the
  /// device.  A difference means the two implementations drifted apart (for
  /// example after a change of the rounding rules) and the app says so.
  void runSelfCheck() {
    var mismatches = 0;
    var total = 0;
    for (final meal in data.meals) {
      final expected = meal.engineCompositeScore;
      if (expected == null) continue;
      total++;
      final score = mealScorer.score(meal, config.weights);
      final actual = score.compositeScore;
      final sameScore = actual != null && (actual - expected).abs() < 1e-9;
      final sameLight = score.light.labelZh == meal.engineLight;
      if (!sameScore || !sameLight) mismatches++;
    }
    selfCheckMismatches = mismatches;
    selfCheckTotal = total;
    if (mismatches > 0) {
      debugPrint(
        'NutriAccess self check: $mismatches of $total dishes differ from the '
        'engine values exported with the data package.',
      );
    }
  }

  /// Recomputes the recommendation result (the filter is a hard condition).
  void recompute() {
    if (!config.canRenderTrafficLight) {
      result = null;
      return;
    }
    result = engine.recommend(
      origin: origin.position,
      filter: filter,
      condition: condition,
    );
    notifyListeners();
  }

  /// Updates the filter and recomputes the result.
  void updateFilter(FilterState next) {
    filter = next;
    recompute();
  }

  /// Updates the origin and recomputes the result.
  void updateOrigin(StartPoint next, {String? label}) {
    origin = next;
    originLabel = label ?? next.name;
    recompute();
  }

  /// Updates the search query.
  void updateSearch(String query) {
    searchQuery = query;
    notifyListeners();
  }

  /// Updates the sort order.
  void updateSort(RestaurantSort next) {
    sort = next;
    notifyListeners();
  }

  /// Toggles the user condition (V1 has exactly one).
  void toggleCondition(bool enabled) {
    condition = UserCondition(
      id: condition.id,
      labelZh: condition.labelZh,
      enabled: enabled,
      carbsLimitGPerMeal: condition.carbsLimitGPerMeal,
      sodiumLimitMg: condition.sodiumLimitMg,
      allergies: condition.allergies,
      maxWalkM: condition.maxWalkM,
      budgetTwd: condition.budgetTwd,
      note: condition.note,
    );
    recompute();
  }

  /// Adds or removes a restaurant from the favourites.
  void toggleFavourite(String restaurantId) {
    if (!favourites.remove(restaurantId)) {
      favourites.add(restaurantId);
    }
    notifyListeners();
  }

  /// Remembers that a restaurant was opened.
  void markViewed(String restaurantId) {
    recentlyViewed
      ..remove(restaurantId)
      ..insert(0, restaurantId);
    if (recentlyViewed.length > 20) recentlyViewed.removeLast();
    notifyListeners();
  }

  /// The restaurant of an id.
  Restaurant? restaurantOf(String restaurantId) {
    for (final restaurant in data.restaurants) {
      if (restaurant.restaurantId == restaurantId) return restaurant;
    }
    return null;
  }

  /// The dishes of a restaurant, sorted by score (the best first).
  List<DishScore> dishesOf(Restaurant restaurant) {
    final dishes = <DishScore>[];
    for (final meal in data.meals) {
      final linked = meal.restaurantId == restaurant.restaurantId;
      final genreLevel = meal.restaurantId == null && meal.genre == restaurant.genre;
      if (!linked && !genreLevel) continue;
      dishes.add(mealScorer.score(meal, config.weights));
    }
    dishes.sort((a, b) {
      final byScore = (b.compositeScore ?? -1).compareTo(a.compositeScore ?? -1);
      if (byScore != 0) return byScore;
      return a.mealNameZh.compareTo(b.mealNameZh);
    });
    return dishes;
  }
}
