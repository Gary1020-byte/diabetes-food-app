/// The five-dimension scoring of one dish — a faithful port of the Python
/// engine (`src/nutriaccess/scoring.py`).
///
/// Rules that are **not** negotiable:
///
/// * `gi` is always `null` / 未知 — the project has no legitimate GI source,
///   so a GI value is never invented and never back-derived.
/// * when a dimension is missing the remaining weights are re-normalised and
///   the result is flagged `degraded`; a missing dimension is never
///   substituted by 0 or 1.
/// * every number carries a `source` and a `confidence`.
library;

import '../models/models.dart';
import '../nutrition/nutrition_lookup.dart';
import '../util/rounding.dart';
import 'light_level.dart';
import 'scoring_config.dart';
import 'weights.dart';

/// The dimensions that can be evaluated in V1 (GI is deliberately absent).
const List<Dimension> scorableDimensions = <Dimension>[
  Dimension.carbs,
  Dimension.sugar,
  Dimension.fiber,
  Dimension.cookingMethod,
];

/// The measured values of the five dimensions of a dish.
class DishDimensions {
  /// The estimated carbohydrate grams.
  final double? carbsG;

  /// The sugar-load proxy in grams.
  final double? sugarG;

  /// The estimated fibre grams.
  final double? fiberG;

  /// Always `null` in V1.
  final double? gi;

  /// The inferred cooking method (a label, not a number).
  final String? cookingMethod;

  /// Creates a [DishDimensions].
  const DishDimensions({
    required this.carbsG,
    required this.sugarG,
    required this.fiberG,
    required this.gi,
    required this.cookingMethod,
  });
}

/// The result of scoring one dish.
class DishScore {
  /// The dish id.
  final String mealId;

  /// The dish name.
  final String mealNameZh;

  /// The restaurant the template is linked to.
  final String? restaurantId;

  /// The measured dimension values.
  final DishDimensions dimensions;

  /// The estimated nutrition of the dish (kcal, macros, sodium).
  final NutritionValue nutrition;

  /// The sub-score of every dimension (0..1, higher is better).
  final Map<Dimension, double?> dimensionScores;

  /// The weighted total (0..100); `null` when the data is insufficient.
  final double? compositeScore;

  /// The traffic light (always with text).
  final LightLevel light;

  /// True when a dimension was dropped because of missing data.
  final bool degraded;

  /// The dimensions that were dropped.
  final Set<Dimension> missingDimensions;

  /// The data sufficiency of the dish.
  final DataSufficiency dataSufficiency;

  /// The provenance of every dimension.
  final Map<Dimension, DimensionProvenance> dimensionProvenance;

  /// The configuration version.
  final String weightsVersion;

  /// The configuration source.
  final String weightsSource;

  /// True when the configuration says the weights are provisional.
  final bool weightsProvisional;

  /// The user readable reasons.
  final List<String> reasons;

  /// The note for every dimension (used by the five bars of the UI).
  final Map<Dimension, String> dimensionNotes;

  /// The estimated carbohydrate range (grams).
  final NutritionRange carbRange;

  /// The estimated energy range (kcal).
  final NutritionRange kcalRange;

  /// The coverage tier (`core` / `genre`).
  final String coverageTier;

  /// The coverage label.
  final String coverageLabel;

  /// The confidence of the nutrition values.
  final Confidence confidence;

  /// The nutrition basis.
  final String nutritionBasis;

  /// The price tier of the template.
  final int? priceTier;

  /// The ingredient keys of the template.
  final List<String> ingredientKeys;

  /// `restaurant` or `genre_only`.
  final String templateScope;

  /// The provenance note of the template.
  final String provenanceNote;

  /// Creates a [DishScore].
  const DishScore({
    required this.mealId,
    required this.mealNameZh,
    required this.restaurantId,
    required this.dimensions,
    required this.nutrition,
    required this.dimensionScores,
    required this.compositeScore,
    required this.light,
    required this.degraded,
    required this.missingDimensions,
    required this.dataSufficiency,
    required this.dimensionProvenance,
    required this.weightsVersion,
    required this.weightsSource,
    required this.weightsProvisional,
    required this.reasons,
    required this.dimensionNotes,
    required this.carbRange,
    required this.kcalRange,
    required this.coverageTier,
    required this.coverageLabel,
    required this.confidence,
    required this.nutritionBasis,
    required this.priceTier,
    required this.ingredientKeys,
    required this.templateScope,
    required this.provenanceNote,
  });

  /// The sub-score of one dimension.
  double? scoreOf(Dimension dimension) => dimensionScores[dimension];

  /// The provenance of one dimension.
  DimensionProvenance? provenanceOf(Dimension dimension) => dimensionProvenance[dimension];

  /// The explanation shown under the traffic light.
  String get explanation => reasons.join('；');
}

/// Scores one dish with the five-dimension weighted model.
class MealScorer {
  /// The nutrition reference and the per-meal portions.
  final NutritionLookup nutrition;

  /// The scoring configuration (weights, thresholds, band tables, rules).
  final ScoringConfig config;

  /// Creates a [MealScorer].
  MealScorer({required this.nutrition, required this.config});

  /// The weights of the configuration.
  Weights get weights => config.weights;

  /// Scores one dish.
  ///
  /// When the weights or the thresholds are not resolved the composite score
  /// is `null` and the light is [LightLevel.unresolved] — no light is shown.
  DishScore score(Meal meal, Weights? overrideWeights) {
    final activeWeights = overrideWeights ?? config.weights;
    final bands = config.dimensionBands;

    final sugarG = nutrition.estAddedSugarG(meal.mealId);
    final cooking = inferCookingMethod(meal);

    final dimensionValues = <Dimension, double?>{
      Dimension.carbs: meal.nutrition.carbsG,
      Dimension.sugar: sugarG,
      Dimension.fiber: meal.nutrition.fiberG,
      Dimension.gi: null,
      Dimension.cookingMethod: null,
    };

    final dimensionScores = <Dimension, double?>{
      Dimension.carbs: _bandScore(bands.carbs, meal.nutrition.carbsG),
      Dimension.sugar: sugarG == null ? null : _bandScore(bands.sugar, sugarG),
      Dimension.fiber: _bandScore(bands.fiber, meal.nutrition.fiberG),
      Dimension.gi: null,
      Dimension.cookingMethod: _cookingScore(cooking.oilG, cooking.penalty, cooking.bonus),
    };

    final provenance = <Dimension, DimensionProvenance>{
      Dimension.carbs: DimensionProvenance(
        dimension: Dimension.carbs,
        source: NutritionSourceType.tfda,
        confidence: Confidence.estimated,
        note: '每100g 值取自 TFDA 食品營養成分資料集；份量為型別推論，非店家實際份量。',
      ),
      Dimension.sugar: DimensionProvenance(
        dimension: Dimension.sugar,
        source: NutritionSourceType.tfda,
        confidence: Confidence.estimated,
        note: config.nutrition.addedSugarNote,
      ),
      Dimension.fiber: DimensionProvenance(
        dimension: Dimension.fiber,
        source: NutritionSourceType.tfda,
        confidence: Confidence.estimated,
        note: '每100g 值取自 TFDA 食品營養成分資料集（部分食材來源未列 → 記 0，偏保守）；份量為型別推論。',
      ),
      Dimension.gi: DimensionProvenance(
        dimension: Dimension.gi,
        source: null,
        confidence: Confidence.unknown,
        note: '本專案沒有任何合法可引用的 GI 來源，GI 恆為未知，不得編造或由其他維度反推。',
      ),
      Dimension.cookingMethod: DimensionProvenance(
        dimension: Dimension.cookingMethod,
        source: NutritionSourceType.typeInferred,
        confidence: Confidence.estimated,
        note: '由成分清單推得（規則 ${cooking.ruleId}），屬分類層級估計（待確認覆蓋範圍），非店家揭露的工法。',
      ),
    };

    final available = <Dimension>{};
    for (final dimension in scorableDimensions) {
      if (dimensionScores[dimension] != null) available.add(dimension);
    }
    final missing = <Dimension>{};
    for (final dimension in Dimension.values) {
      if (!available.contains(dimension)) missing.add(dimension);
    }

    double? composite;
    var degraded = missing.isNotEmpty;
    var degradationReason = '';
    DataSufficiency dataSufficiency;
    LightLevel light;

    if (!config.canRenderTrafficLight || !activeWeights.isResolved) {
      dataSufficiency = DataSufficiency.insufficient;
      light = LightLevel.unresolved;
      degradationReason = '權重與門檻待營養師顧問核定，暫不顯示紅綠燈。';
    } else if (available.length < 2) {
      dataSufficiency = DataSufficiency.insufficient;
      light = LightLevel.insufficient;
      degradationReason = '可評估維度不足 2 個，無法計分。';
    } else {
      dataSufficiency = degraded ? DataSufficiency.partial : DataSufficiency.sufficient;
      final normalised = activeWeights.renormalized(available);
      final terms = <double>[];
      for (final dimension in scorableDimensions) {
        final score = dimensionScores[dimension];
        if (score == null || !normalised.containsKey(dimension)) continue;
        terms.add(normalised[dimension]! * score);
      }
      composite = roundLikePython(100.0 * sumLikePython(terms), 1);
      light = LightLevel.classify(composite, config.lightThresholds);
      if (degraded) {
        degradationReason =
            '缺少維度：${missing.map((d) => dimensionLabelsZh[d]).join('、')}；已以可評估維度重新正規化計分。';
      }
    }

    final reasons = _buildReasons(
      meal: meal,
      values: dimensionValues,
      cooking: cooking,
      missing: missing,
      degraded: degraded,
    );
    if (light.kind == LightLevelKind.unresolved || light.kind == LightLevelKind.unknown) {
      // No light may be shown: say why instead.
      reasons.insert(0, degradationReason);
    }

    final dimensionNotes = <Dimension, String>{
      Dimension.carbs: '每餐碳水約 ${_round1(meal.nutrition.carbsG)} g（推估值，非店家實際份量）',
      Dimension.sugar: sugarG == null
          ? '糖負荷資料不足'
          : '糖負荷代理值約 ${_round1(sugarG)} g（由 TFDA 每 100 g 碳水近似對應推得，非臨床添加糖標示）',
      Dimension.fiber: '膳食纖維約 ${_round1(meal.nutrition.fiberG)} g（推估值）',
      Dimension.gi: 'GI 資料不足，無法評估（本專案沒有合法可引用的 GI 來源）',
      Dimension.cookingMethod:
          '烹調方式推定為「${cooking.label}」（規則 ${cooking.ruleId}，分類層級估計，待確認覆蓋範圍）',
    };

    return DishScore(
      mealId: meal.mealId,
      mealNameZh: meal.mealNameZh,
      restaurantId: meal.restaurantId,
      dimensions: DishDimensions(
        carbsG: dimensionValues[Dimension.carbs],
        sugarG: dimensionValues[Dimension.sugar],
        fiberG: dimensionValues[Dimension.fiber],
        gi: null,
        cookingMethod: cooking.label,
      ),
      nutrition: meal.nutrition,
      dimensionScores: dimensionScores,
      compositeScore: composite,
      light: light,
      degraded: degraded,
      missingDimensions: missing,
      dataSufficiency: dataSufficiency,
      dimensionProvenance: provenance,
      // The version and the source of the weights that were **used**: with
      // the canonical weights they are the ones of the configuration file,
      // with the personal weights they carry the personal derivation.
      weightsVersion: activeWeights.version,
      weightsSource: activeWeights.source,
      weightsProvisional: activeWeights.isProvisional,
      reasons: reasons,
      dimensionNotes: dimensionNotes,
      carbRange: nutrition.range(
        meal.nutrition,
        meal.confidence,
      ),
      kcalRange: NutritionRange(
        lo: meal.nutrition.kcal,
        hi: meal.nutrition.kcal,
        relativeUncertainty: 0,
      ),
      coverageTier: config.coverage.tierOf(meal.genre),
      coverageLabel: config.coverage.labelOf(meal.genre),
      confidence: meal.confidence,
      nutritionBasis: meal.nutritionBasis,
      priceTier: meal.priceTier,
      ingredientKeys: meal.ingredientKeys,
      templateScope: meal.templateScope,
      provenanceNote: meal.provenanceNote,
    );
  }
  /// The sub-score of the carbohydrate dimension.
  double? carbScore(Meal meal) => _bandScore(config.dimensionBands.carbs, meal.nutrition.carbsG);

  /// The sub-score of the sugar dimension.
  double? sugarScore(Meal meal) {
    final sugar = nutrition.estAddedSugarG(meal.mealId);
    if (sugar == null) return null;
    return _bandScore(config.dimensionBands.sugar, sugar);
  }

  /// The sub-score of the fibre dimension.
  double? fiberScore(Meal meal) => _bandScore(config.dimensionBands.fiber, meal.nutrition.fiberG);

  /// The sub-score of the GI dimension — always `null` in V1.
  double? giScore(Meal meal) => null;

  /// The sub-score of the cooking-method dimension.
  double? cookingMethodScore(Meal meal) {
    final cooking = inferCookingMethod(meal);
    return _cookingScore(cooking.oilG, cooking.penalty, cooking.bonus);
  }

  /// The inferred cooking method of a dish.
  CookingInference inferCookingMethod(Meal meal) {
    final rules = config.cookingRules;
    final ingredients = nutrition.ingredientsByMeal[meal.mealId] ?? const <MealIngredient>[];
    final keys = ingredients.map((ingredient) => ingredient.ingredientKey).toSet();
    final oilIngredients = config.nutrition.oilIngredients.toSet();

    var oilG = 0.0;
    for (final ingredient in ingredients) {
      if (oilIngredients.contains(ingredient.ingredientKey)) oilG += ingredient.grams;
    }

    var label = '其他';
    var ruleId = 'default';
    for (final rule in rules.rules) {
      if (rule.excludeIngredients.any(keys.contains)) continue;
      final byIngredient = rule.ingredients.any(keys.contains);
      final byName = rule.nameKeywords.any(meal.mealNameZh.contains);
      if (byIngredient || byName) {
        label = rule.label;
        ruleId = rule.id;
        break;
      }
    }

    return CookingInference(
      label: label,
      ruleId: ruleId,
      oilG: oilG,
      penalty: rules.methodPenalties[label] ?? 0.0,
      bonus: rules.methodBonuses[label] ?? 0.0,
    );
  }

  /// The sub-score of one dimension (band table + cooking rules).
  double? _bandScore(BandSpec? band, double value) {
    if (band == null) return null;
    return band.score(value);
  }

  /// The cooking-method sub-score (oil penalty + method penalty − bonus).
  double? _cookingScore(double oilG, double penalty, double bonus) {
    final rules = config.cookingRules;
    final effective = (oilG - rules.oilFreeThresholdG) < 0 ? 0.0 : oilG - rules.oilFreeThresholdG;
    final oilPenalty = rules.oilPenaltyPerG * effective;
    final capped = oilPenalty > rules.oilPenaltyMax ? rules.oilPenaltyMax : oilPenalty;
    final score = 1.0 - capped - penalty + bonus;
    final rounded = roundLikePython(score, 4);
    return rounded < 0.0 ? 0.0 : (rounded > 1.0 ? 1.0 : rounded);
  }

  /// The user readable reasons of a dish.
  List<String> _buildReasons({
    required Meal meal,
    required Map<Dimension, double?> values,
    required CookingInference cooking,
    required Set<Dimension> missing,
    required bool degraded,
  }) {
    final reasons = <String>[];
    final carbs = values[Dimension.carbs];
    if (carbs != null) {
      reasons.add('每餐醣類約 ${carbs.round()} g（推估值，非店家實際份量）');
    }
    final sugar = values[Dimension.sugar];
    if (sugar != null) {
      reasons.add('糖負荷代理值約 ${sugar.round()} g（由 TFDA 每 100 g 碳水近似對應推得，非臨床添加糖標示）');
    }
    final fiber = values[Dimension.fiber];
    if (fiber != null) {
      reasons.add('膳食纖維約 ${_round1(fiber)} g（推估值）');
    }
    reasons.add('烹調方式推定為「${cooking.label}」（規則 ${cooking.ruleId}，分類層級估計，待確認覆蓋範圍）');
    if (missing.contains(Dimension.gi)) {
      reasons.add('GI 資料不足，此評分以可評估維度計算。');
    }
    reasons.add('份量與營養為推估值，非店家實際菜單。');
    return reasons;
  }
}

/// The result of the cooking-method inference.
class CookingInference {
  /// The Chinese label of the method.
  final String label;

  /// The id of the matched rule.
  final String ruleId;

  /// The inferred amount of added oil in grams.
  final double oilG;

  /// The penalty of the method.
  final double penalty;

  /// The bonus of the method.
  final double bonus;

  /// Creates a [CookingInference].
  const CookingInference({
    required this.label,
    required this.ruleId,
    required this.oilG,
    required this.penalty,
    required this.bonus,
  });
}

String _round1(double value) {
  final rounded = roundLikePython(value, 1);
  if (rounded == rounded.roundToDouble()) return rounded.round().toString();
  return rounded.toStringAsFixed(1);
}
