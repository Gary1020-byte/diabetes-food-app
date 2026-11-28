/// The data model of the offline NutriAccess AI data package.
///
/// The field names follow `docs/architecture/02_app_contracts.md` and the
/// exported package (`data/export/*.json` → `app/assets/data/*.json`).
/// This library is **pure Dart** (no Flutter import) so that the scoring core
/// can be unit tested and run from the command line.
library;

/// The five scoring dimensions in their canonical order.
enum Dimension {
  /// 每餐總碳水化合物克數.
  carbs,

  /// 添加糖負荷代理值.
  sugar,

  /// 每餐膳食纖維克數.
  fiber,

  /// 升糖指數 — 恆為 Unknown（V1 沒有合法來源）.
  gi,

  /// 烹調方式（油量／滷醬／濃湯／生食訊號）.
  cookingMethod,
}

/// The Chinese label of every dimension.
const Map<Dimension, String> dimensionLabelsZh = <Dimension, String>{
  Dimension.carbs: '碳水',
  Dimension.sugar: '糖',
  Dimension.fiber: '纖維',
  Dimension.gi: 'GI',
  Dimension.cookingMethod: '烹調方式',
};

/// The data sufficiency of a dish or of a restaurant.
enum DataSufficiency {
  /// Every dimension could be evaluated.
  sufficient,

  /// Some dimensions were dropped (V1: always, because GI is unknown).
  partial,

  /// Too little data to score at all.
  insufficient;

  /// The value used in the exported data package and in the Python engine.
  String get wire => switch (this) {
        DataSufficiency.sufficient => 'sufficient',
        DataSufficiency.partial => 'partial',
        DataSufficiency.insufficient => 'insufficient',
      };

  /// Parses the wire format.
  static DataSufficiency parse(String value) => switch (value) {
        'sufficient' => DataSufficiency.sufficient,
        'partial' => DataSufficiency.partial,
        _ => DataSufficiency.insufficient,
      };
}

/// The confidence of a nutrition value.
enum Confidence {
  /// 直接取自來源實測值.
  measured,

  /// 推估或近似對應.
  estimated,

  /// 來源未提供.
  unknown;

  /// The value used in the exported data package and in the Python engine.
  String get wire => switch (this) {
        Confidence.measured => 'Measured',
        Confidence.estimated => 'Estimated',
        Confidence.unknown => 'Unknown',
      };

  /// Parses the wire format.
  static Confidence parse(String? value) => switch (value) {
        'Measured' => Confidence.measured,
        'Estimated' => Confidence.estimated,
        _ => Confidence.unknown,
      };
}

/// The source of a nutrition value.
enum NutritionSourceType {
  /// 食藥署食品營養成分資料集.
  tfda,

  /// USDA (reserved for the future).
  usda,

  /// 依店家名稱與型別推論.
  typeInferred,

  /// 視覺模型（V1 不實作，僅保留擴充點）.
  modelDerived,

  /// 沒有任何來源（V1 只有 GI）.
  none;

  /// The value used in the exported data package and in the Python engine.
  String get wire => switch (this) {
        NutritionSourceType.tfda => 'TFDA',
        NutritionSourceType.usda => 'USDA',
        NutritionSourceType.typeInferred => 'type-inferred',
        NutritionSourceType.modelDerived => 'model-derived',
        NutritionSourceType.none => 'none',
      };

  /// Parses the wire format.
  static NutritionSourceType parse(String? value) => switch (value) {
        'TFDA' => NutritionSourceType.tfda,
        'USDA' => NutritionSourceType.usda,
        'type-inferred' => NutritionSourceType.typeInferred,
        'model-derived' => NutritionSourceType.modelDerived,
        _ => NutritionSourceType.none,
      };
}

/// Where one dimension's number comes from and how trustworthy it is.
class DimensionProvenance {
  /// The dimension this provenance belongs to.
  final Dimension dimension;

  /// The source of the value (`null` = no source at all, only GI in V1).
  final NutritionSourceType? source;

  /// The confidence of the value.
  final Confidence confidence;

  /// A note the user can read.
  final String note;

  /// The model reference (V1 is always `null`).
  final String? modelRef;

  /// Creates a [DimensionProvenance].
  const DimensionProvenance({
    required this.dimension,
    required this.source,
    required this.confidence,
    required this.note,
    this.modelRef,
  });

  /// The badge shown in the UI next to a number.
  String get badgeZh => switch ((source, confidence)) {
        (null, Confidence.unknown) => '資料不足',
        (_, Confidence.unknown) => '資料不足',
        (_, Confidence.estimated) => '推估值',
        (_, Confidence.measured) => '來源實測值',
      };
}

/// A WGS84 coordinate.
class LatLng {
  /// Latitude in degrees.
  final double lat;

  /// Longitude in degrees.
  final double lng;

  /// Creates a [LatLng].
  const LatLng(this.lat, this.lng);
}

/// The nutrition values of one ingredient (per 100 g) or of one dish.
class NutritionValue {
  /// Energy in kcal.
  final double kcal;

  /// Carbohydrates in g.
  final double carbsG;

  /// Protein in g.
  final double proteinG;

  /// Fat in g.
  final double fatG;

  /// Dietary fibre in g.
  final double fiberG;

  /// Sodium in mg.
  final double sodiumMg;

  /// Creates a [NutritionValue].
  const NutritionValue({
    required this.kcal,
    required this.carbsG,
    required this.proteinG,
    required this.fatG,
    required this.fiberG,
    required this.sodiumMg,
  });

  /// The neutral element (never used to mean "no data").
  static const NutritionValue zero = NutritionValue(
    kcal: 0,
    carbsG: 0,
    proteinG: 0,
    fatG: 0,
    fiberG: 0,
    sodiumMg: 0,
  );
}

/// One per-100 g reference row of the TFDA nutrition dataset.
class NutritionReference {
  /// Stable key (e.g. `rice_white`).
  final String ingredientKey;

  /// The Chinese name of the ingredient.
  final String nameZh;

  /// The category of the ingredient.
  final String category;

  /// The per-100 g values.
  final NutritionValue per100g;

  /// The FDA sample the row was matched to.
  final String fdaSampleName;

  /// The source of the values.
  final NutritionSourceType source;

  /// The confidence of the values.
  final Confidence confidence;

  /// True when the FDA sample only approximates the ingredient.
  final bool approximate;

  /// The source URL.
  final String sourceUrl;

  /// Creates a [NutritionReference].
  const NutritionReference({
    required this.ingredientKey,
    required this.nameZh,
    required this.category,
    required this.per100g,
    required this.fdaSampleName,
    required this.source,
    required this.confidence,
    required this.approximate,
    required this.sourceUrl,
  });
}

/// One ingredient of a dish template (inferred portion, in grams).
class MealIngredient {
  /// The dish this ingredient belongs to.
  final String mealId;

  /// The ingredient key.
  final String ingredientKey;

  /// The inferred portion in grams.
  final double grams;

  /// The role of the ingredient (`staple` / `protein` / `veg` / `sauce`).
  final String role;

  /// Whether the ingredient is an added-sugar source.
  final bool isAddedSugarSource;

  /// Whether the portion is a dry weight (the UI must say so).
  final bool isDryWeight;

  /// Creates a [MealIngredient].
  const MealIngredient({
    required this.mealId,
    required this.ingredientKey,
    required this.grams,
    required this.role,
    required this.isAddedSugarSource,
    required this.isDryWeight,
  });
}

/// A dish template inferred from a restaurant genre (never a real menu).
class Meal {
  /// Stable id (`M001`..`M093`).
  final String mealId;

  /// The restaurant this template is linked to (`null` = genre level).
  final String? restaurantId;

  /// The name of the linked restaurant.
  final String? restaurantNameZh;

  /// The genre code (e.g. `Bento`).
  final String genre;

  /// The Chinese genre name.
  final String genreZh;

  /// The dish name.
  final String mealNameZh;

  /// Staple grams.
  final double stapleG;

  /// Protein grams.
  final double proteinG;

  /// Vegetable grams.
  final double vegG;

  /// Sauce grams.
  final double sauceG;

  /// The estimated nutrition of the dish.
  final NutritionValue nutrition;

  /// The ingredient keys of the dish.
  final List<String> ingredientKeys;

  /// The ingredients of the dish with their inferred portions.
  final List<MealIngredient> ingredients;

  /// `restaurant` or `genre_only`.
  final String templateScope;

  /// `core` or `genre`.
  final String coverageTier;

  /// The coverage label shown in the UI.
  final String coverageLabel;

  /// The confidence of the nutrition values.
  final Confidence confidence;

  /// The source of the template.
  final NutritionSourceType source;

  /// The nutrition basis (`fda_per100g_scaling`).
  final String nutritionBasis;

  /// The data sufficiency.
  final DataSufficiency dataSufficiency;

  /// The provenance note (always says it is not a real menu).
  final String provenanceNote;

  /// The price tier (1..5, `null` = unknown upstream).
  final int? priceTier;

  /// The composite score the **engine** computed for this template (exported
  /// with the data package).  The app compares it with its own device-side
  /// computation — a mismatch means the two implementations have drifted.
  final double? engineCompositeScore;

  /// The traffic light the **engine** computed for this template.
  final String? engineLight;

  /// Creates a [Meal].
  const Meal({
    required this.mealId,
    required this.restaurantId,
    required this.restaurantNameZh,
    required this.genre,
    required this.genreZh,
    required this.mealNameZh,
    required this.stapleG,
    required this.proteinG,
    required this.vegG,
    required this.sauceG,
    required this.nutrition,
    required this.ingredientKeys,
    required this.ingredients,
    required this.templateScope,
    required this.coverageTier,
    required this.coverageLabel,
    required this.confidence,
    required this.source,
    required this.nutritionBasis,
    required this.dataSufficiency,
    required this.provenanceNote,
    required this.priceTier,
    this.engineCompositeScore,
    this.engineLight,
  });
}

/// One of the 176 NTUFOOD restaurants.
class Restaurant {
  /// Stable id (`R001`..`R176`).
  final String restaurantId;

  /// The restaurant name.
  final String nameZh;

  /// The area (公館／118 巷／…).
  final String area;

  /// The genre code.
  final String genre;

  /// The Chinese genre name.
  final String genreZh;

  /// The price tier (1..5, `null` = unknown upstream — **not** zero).
  final int? priceTier;

  /// The position of the restaurant.
  final LatLng position;

  /// `restaurant` or `genre_only`.
  final String templateScope;

  /// The source of the record.
  final String source;

  /// The source URL.
  final String sourceUrl;

  /// The fetch timestamp of the source.
  final String fetchedAt;

  /// The confidence of the record.
  final Confidence confidence;

  /// The data sufficiency of the record.
  final DataSufficiency dataSufficiency;

  /// Creates a [Restaurant].
  const Restaurant({
    required this.restaurantId,
    required this.nameZh,
    required this.area,
    required this.genre,
    required this.genreZh,
    required this.priceTier,
    required this.position,
    required this.templateScope,
    required this.source,
    required this.sourceUrl,
    required this.fetchedAt,
    required this.confidence,
    required this.dataSufficiency,
  });

  /// A link that opens the restaurant in Google Maps (user initiated only).
  String get googleMapsUrl =>
      'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(nameZh)}';
}

/// A start point (生活圈代表點) exported by the engine line.
class StartPoint {
  /// Stable key.
  final String id;

  /// The display name.
  final String name;

  /// Latitude in degrees.
  final double lat;

  /// Longitude in degrees.
  final double lng;

  /// How the coordinate was derived.
  final String derivationNote;

  /// The number of restaurants the point was derived from.
  final int nRestaurants;

  /// Creates a [StartPoint].
  const StartPoint({
    required this.id,
    required this.name,
    required this.lat,
    required this.lng,
    required this.derivationNote,
    required this.nRestaurants,
  });

  /// The position of the start point.
  LatLng get position => LatLng(lat, lng);
}
