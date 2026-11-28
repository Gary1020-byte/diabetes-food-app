/// The offline data package of the app.
///
/// The package is produced by the engine line (`scripts/export_app_data.py`)
/// and copied into the app assets by `scripts/build_flutter_assets.py`.  The
/// app **only consumes** it; it never calls the engine and never talks to a
/// server.
library;

import '../models/models.dart';

/// The parsed content of the offline data package.
class AppDataPackage {
  /// The 176 NTUFOOD restaurants.
  final List<Restaurant> restaurants;

  /// The 93 genre-inferred dish templates.
  final List<Meal> meals;

  /// The per-100 g nutrition reference (87 TFDA rows).
  final Map<String, NutritionReference> nutritionByKey;

  /// The ingredients of every dish template.
  final Map<String, List<MealIngredient>> ingredientsByMeal;

  /// The start points (the single source of the coordinates).
  final List<StartPoint> startPoints;

  /// The metadata of the package (manifest).
  final Map<String, Object?> meta;

  /// The schema version of the package.
  final String schemaVersion;

  /// Creates an [AppDataPackage].
  const AppDataPackage({
    required this.restaurants,
    required this.meals,
    required this.nutritionByKey,
    required this.ingredientsByMeal,
    required this.startPoints,
    required this.meta,
    required this.schemaVersion,
  });

  /// The Chinese names of the ingredients (by key).
  Map<String, String> get ingredientNames =>
      nutritionByKey.map((key, value) => MapEntry(key, value.nameZh));

  /// Parses the exported JSON documents.
  ///
  /// Every document is parsed defensively: a missing optional field falls back
  /// to a documented default, but a missing *required* field throws.
  factory AppDataPackage.fromMaps({
    required Map<String, Object?> restaurants,
    required Map<String, Object?> mealTemplates,
    required Map<String, Object?> nutritionReference,
    required Map<String, Object?> startPoints,
    required Map<String, Object?> mealIngredients,
    required Map<String, Object?> meta,
  }) {
    final restaurantItems = _items(restaurants, 'restaurants.json');
    final mealItems = _items(mealTemplates, 'meal_templates.json');
    final nutritionItems = _items(nutritionReference, 'nutrition_reference.json');
    final startPointItems = _items(startPoints, 'start_points.json');
    final ingredientItems = _items(mealIngredients, 'meal_ingredients.json');

    final parsedRestaurants = restaurantItems.map(_restaurantFromMap).toList();
    final nutrition = <String, NutritionReference>{};
    for (final item in nutritionItems) {
      final reference = _nutritionFromMap(item);
      nutrition[reference.ingredientKey] = reference;
    }

    final ingredients = <String, List<MealIngredient>>{};
    for (final item in ingredientItems) {
      final mealId = item['mealId']?.toString();
      if (mealId == null) continue;
      final raw = item['ingredients'];
      final list = <MealIngredient>[];
      if (raw is List) {
        for (final entry in raw) {
          if (entry is! Map) continue;
          final map = _stringKeyed(entry);
          list.add(MealIngredient(
            mealId: mealId,
            ingredientKey: map['ingredientKey']?.toString() ?? '',
            grams: _double(map['grams']),
            role: map['role']?.toString() ?? '',
            isAddedSugarSource: map['isAddedSugarSource'] == true,
            isDryWeight: map['isDryWeight'] == true,
          ));
        }
      }
      ingredients[mealId] = list;
    }

    final parsedMeals = mealItems.map((item) => _mealFromMap(item, ingredients)).toList();

    final parsedStartPoints = startPointItems.map((item) {
      return StartPoint(
        id: item['id']?.toString() ?? '',
        name: (item['nameZh'] ?? item['name'])?.toString() ?? '',
        lat: _double(item['lat']),
        lng: _double(item['lng']),
        derivationNote: (item['derivationNote'] ?? item['derivation_note'])?.toString() ?? '',
        nRestaurants: (item['nRestaurants'] is num) ? (item['nRestaurants'] as num).toInt() : 0,
      );
    }).toList();

    return AppDataPackage(
      restaurants: parsedRestaurants,
      meals: parsedMeals,
      nutritionByKey: nutrition,
      ingredientsByMeal: ingredients,
      startPoints: parsedStartPoints,
      meta: meta,
      schemaVersion: (meta['schemaVersion'] ?? 'unknown').toString(),
    );
  }
}

/// The items of an exported document.
List<Map<String, Object?>> _items(Map<String, Object?> document, String name) {
  final raw = document['items'];
  if (raw is! List) {
    throw FormatException('$name does not contain an "items" list');
  }
  return raw.whereType<Map>().map(_stringKeyed).toList();
}

/// Maps a JSON map to a map with string keys.
Map<String, Object?> _stringKeyed(Map<Object?, Object?> map) {
  final result = <String, Object?>{};
  map.forEach((key, value) {
    result[key?.toString() ?? 'null'] = value;
  });
  return result;
}

/// Reads a double (missing → 0).
double _double(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '') ?? 0;
}

/// Reads an optional double.
double? _doubleOrNull(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}

/// Reads an optional int.
int? _intOrNull(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toInt();
  return int.tryParse(value.toString());
}

/// Parses one restaurant.
Restaurant _restaurantFromMap(Map<String, Object?> map) {
  final position = map['position'];
  final coordinates = position is Map ? _stringKeyed(position) : <String, Object?>{};
  return Restaurant(
    restaurantId: map['restaurantId']?.toString() ?? '',
    nameZh: map['nameZh']?.toString() ?? '',
    area: map['area']?.toString() ?? '',
    genre: map['genre']?.toString() ?? '',
    genreZh: map['genreZh']?.toString() ?? '',
    priceTier: _intOrNull(map['priceTier']),
    position: LatLng(_double(coordinates['lat']), _double(coordinates['lng'])),
    templateScope: map['templateScope']?.toString() ?? 'restaurant',
    source: map['source']?.toString() ?? '',
    sourceUrl: map['sourceUrl']?.toString() ?? '',
    fetchedAt: map['fetchedAt']?.toString() ?? '',
    confidence: Confidence.parse(map['confidence']?.toString()),
    dataSufficiency: DataSufficiency.sufficient,
  );
}

/// Parses one nutrition reference row.
NutritionReference _nutritionFromMap(Map<String, Object?> map) {
  final per100g = map['per100g'];
  final values = per100g is Map ? _stringKeyed(per100g) : <String, Object?>{};
  return NutritionReference(
    ingredientKey: map['ingredientKey']?.toString() ?? '',
    nameZh: map['nameZh']?.toString() ?? '',
    category: map['category']?.toString() ?? '',
    per100g: NutritionValue(
      kcal: _double(values['kcal']),
      carbsG: _double(values['carbsG']),
      proteinG: _double(values['proteinG']),
      fatG: _double(values['fatG']),
      fiberG: _double(values['fiberG']),
      sodiumMg: _double(values['sodiumMg']),
    ),
    fdaSampleName: map['fdaSampleName']?.toString() ?? '',
    source: NutritionSourceType.parse(map['source']?.toString()),
    confidence: Confidence.parse(map['confidence']?.toString()),
    approximate: map['approximate'] == true,
    sourceUrl: map['sourceUrl']?.toString() ?? '',
  );
}

/// Parses one dish template.
Meal _mealFromMap(Map<String, Object?> map, Map<String, List<MealIngredient>> ingredients) {
  final portion = map['portionGrams'];
  final portions = portion is Map ? _stringKeyed(portion) : <String, Object?>{};
  final nutrition = map['nutrition'];
  final values = nutrition is Map ? _stringKeyed(nutrition) : <String, Object?>{};
  final mealId = map['mealId']?.toString() ?? '';
  final mealIngredients = ingredients[mealId] ?? const <MealIngredient>[];
  return Meal(
    mealId: mealId,
    restaurantId: map['restaurantId']?.toString(),
    restaurantNameZh: map['restaurantNameZh']?.toString(),
    genre: map['genre']?.toString() ?? '',
    genreZh: map['genreZh']?.toString() ?? '',
    mealNameZh: map['mealNameZh']?.toString() ?? '',
    stapleG: _double(portions['staple']),
    proteinG: _double(portions['protein']),
    vegG: _double(portions['veg']),
    sauceG: _double(portions['sauce']),
    nutrition: NutritionValue(
      kcal: _double(values['kcal']),
      carbsG: _double(values['carbsG']),
      proteinG: _double(values['proteinG']),
      fatG: _double(values['fatG']),
      fiberG: _double(values['fiberG']),
      sodiumMg: _double(values['sodiumMg']),
    ),
    ingredientKeys: mealIngredients.map((ingredient) => ingredient.ingredientKey).toList(),
    ingredients: mealIngredients,
    templateScope: map['templateScope']?.toString() ?? 'genre_only',
    coverageTier: map['coverageTier']?.toString() ?? 'genre',
    coverageLabel: map['coverageLabel']?.toString() ?? '',
    confidence: Confidence.parse(map['confidence']?.toString()),
    source: NutritionSourceType.parse(map['templateSource']?.toString()),
    nutritionBasis: values['basis']?.toString() ?? '',
    dataSufficiency: DataSufficiency.partial,
    provenanceNote: map['provenanceNote']?.toString() ?? '',
    priceTier: _intOrNull(map['priceTier']),
    engineCompositeScore: _doubleOrNull(map['compositeScore']),
    engineLight: map['light']?.toString(),
  );
}
