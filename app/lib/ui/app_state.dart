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
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/clinical/clinical.dart';
import '../domain/data/app_data_package.dart';
import '../domain/filter/filter_state.dart';
import '../domain/geo/geo_index.dart';
import '../domain/goals/goal_preference_scorer.dart';
import '../domain/goals/goal_profiles.dart';
import '../domain/goals/local_store.dart';
import '../domain/goals/personal_weights.dart';
import '../domain/goals/user_goals.dart';
import '../domain/models/models.dart';
import '../domain/nutrition/nutrition_lookup.dart';
import '../domain/recommendation/recommendation_engine.dart';
import '../domain/research/phfai_calculator.dart';
import '../domain/scoring/meal_scorer.dart';
import '../domain/scoring/restaurant_scorer.dart';
import '../domain/scoring/scoring_config.dart';
import '../domain/scoring/weights.dart';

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

  /// The goal profiles (loaded from the asset `config/goal_profiles.yaml`).
  late final GoalProfiles goalProfiles;

  /// The device side storage (the four keys of this app).
  LocalStore? store;

  /// The goals the user picked.
  UserGoals goals = const UserGoals.empty();

  /// The personal weights derived from [goals] (`null` = canonical weights).
  PersonalWeightProfile? personalProfile;

  /// True when the stored personal weights were derived with another version
  /// of the configuration and had to be derived again.
  bool personalWeightsStale = false;

  /// The weights the app scores with: the personal ones when the user picked
  /// a goal, the canonical ones otherwise.
  Weights get activeWeights => personalProfile?.weights ?? config.weights;

  /// The labels of the picked goals (in the order the user picked them).
  List<String> get goalLabels => <String>[
        for (final id in goals.orderedIds) goalProfiles.goals[id]?.label ?? id,
      ];

  /// The source line of the personal weights the user can read.
  String get personalSourceLabel => personalProfile == null
      ? '權重為暫用值・尚未經營養師顧問核定（尚未勾選任何目標，使用預設權重）'
      : '依你的勾選推導（${goalLabels.join('、')}）＋ 暫用值・尚未經營養師顧問核定';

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

  /// The favourites (stored on this device only).
  final Set<String> favourites = <String>{};

  /// The recently seen restaurants (stored on this device only).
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
      final goalProfilesText =
          await rootBundle.loadString('assets/config/goal_profiles.yaml');
      state.goalProfiles = GoalProfiles.parse(goalProfilesText);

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
      await state.loadLocalData();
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

  /// Reads the goals, the personal weights and the two lists from the device.
  ///
  /// Nothing is uploaded: the four keys stay on this phone.  When the stored
  /// personal weights were derived with another version of the configuration
  /// they are derived again (the versions are part of the output).
  Future<void> loadLocalData() async {
    final prefs = await SharedPreferences.getInstance();
    final localStore = PrefsLocalStore(prefs);
    store = localStore;

    final storedGoals = await localStore.readGoals();
    final storedProfile = await localStore.readPersonalWeights();
    goals = storedGoals;
    favourites
      ..clear()
      ..addAll(await localStore.readFavourites());
    recentlyViewed
      ..clear()
      ..addAll(await localStore.readRecentlyViewed());

    if (storedProfile != null &&
        (storedProfile.baseWeightsVersion != config.weights.version ||
            storedProfile.goalProfilesVersion != goalProfiles.version)) {
      personalWeightsStale = true;
    }
    await recompose();
  }

  /// Derives the personal weights from the picked goals and stores them.
  ///
  /// Without a goal the canonical weights are used (the app then behaves
  /// exactly like the research layer).
  Future<void> recompose() async {
    if (goals.isEmpty) {
      personalProfile = null;
      await store?.writePersonalWeights(_emptyProfile());
      return;
    }
    final profile = PersonalWeightProfile.compose(
      base: config.weights,
      goals: goals,
      profiles: goalProfiles,
      now: DateTime.now(),
    );
    personalProfile = profile;
    await store?.writeGoals(goals);
    await store?.writePersonalWeights(profile);
  }

  /// The canonical weights written as a profile (the empty goal set).
  PersonalWeightProfile _emptyProfile() => PersonalWeightProfile.compose(
        base: config.weights,
        goals: const UserGoals.empty(),
        profiles: goalProfiles,
        now: DateTime.now(),
      );

  /// Picks or unpicks a goal and recomputes everything at once.
  Future<void> toggleGoal(String goalId) async {
    goals = goals.toggle(goalId);
    await recompose();
    recompute();
  }

  /// Applies one of the one-tap presets and recomputes everything.
  Future<void> applyGoalPreset(Iterable<String> goalIds) async {
    goals = goals.withGoals(goalIds);
    await recompose();
    recompute();
  }

  /// Deletes everything this app stored on this device.
  Future<void> clearMyData() async {
    await store?.clearAll();
    goals = const UserGoals.empty();
    personalProfile = null;
    personalWeightsStale = false;
    favourites.clear();
    recentlyViewed.clear();
    recompute();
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
      personalWeights: personalProfile?.weights,
      goalPreferences: _goalPreferences(),
    );
    notifyListeners();
  }

  /// The goal preference scorer of the picked goals (`null` without a goal).
  GoalPreferenceScorer? _goalPreferences() {
    if (goals.isEmpty) return null;
    return GoalPreferenceScorer.forGoals(
      goals: goals,
      goalProfiles: goalProfiles,
      meals: data.meals,
      mealScorer: mealScorer,
    );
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

  /// Adds or removes a restaurant from the favourites.
  Future<void> toggleFavourite(String restaurantId) async {
    if (!favourites.remove(restaurantId)) {
      favourites.add(restaurantId);
    }
    await store?.writeFavourites(favourites);
    notifyListeners();
  }

  /// Remembers that a restaurant was opened.
  Future<void> markViewed(String restaurantId) async {
    recentlyViewed
      ..remove(restaurantId)
      ..insert(0, restaurantId);
    if (recentlyViewed.length > 20) recentlyViewed.removeLast();
    await store?.writeRecentlyViewed(recentlyViewed);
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
      dishes.add(mealScorer.score(meal, activeWeights));
    }
    dishes.sort((a, b) {
      final byScore = (b.compositeScore ?? -1).compareTo(a.compositeScore ?? -1);
      if (byScore != 0) return byScore;
      return a.mealNameZh.compareTo(b.mealNameZh);
    });
    return dishes;
  }
}
