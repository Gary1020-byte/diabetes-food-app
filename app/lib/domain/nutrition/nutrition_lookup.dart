/// The nutrition lookup: per-100 g reference values, portion scaling and the
/// missing-data rules.
///
/// Hard rules (from `docs/architecture/02_app_contracts.md` §8):
///
/// * NL1 — a component that cannot be found returns `null`, **never** 0
///   (0 would be read as "this component has no nutrients").
/// * NL2 — `totalForMeal` returns `null` when any component is missing.
/// * NL4 — estimated values are shown as a range, never as a fake precise
///   number.
library;

import '../models/models.dart';
import '../scoring/scoring_config.dart';
import '../util/rounding.dart';
import 'nutrition_source.dart';

/// An estimate range (lo ≤ value ≤ hi).
class NutritionRange {
  /// The lower bound.
  final double lo;

  /// The upper bound.
  final double hi;

  /// The relative uncertainty of the range.
  final double relativeUncertainty;

  /// Creates a [NutritionRange].
  const NutritionRange({
    required this.lo,
    required this.hi,
    required this.relativeUncertainty,
  });

  /// True when the range actually has a width.
  bool get isRange => lo != hi;

  /// A one-line Chinese description.
  String describe(String unit) => isRange
      ? '${_trim(lo)}–${_trim(hi)} $unit'
      : '約 ${_trim(lo)} $unit';

  static String _trim(double value) {
    if (value == value.roundToDouble()) return value.round().toString();
    return value.toStringAsFixed(1);
  }
}

/// The per-100 g reference values and the per-meal ingredient portions.
class NutritionLookup {
  /// The reference values by ingredient key.
  final Map<String, NutritionReference> byKey;

  /// The ingredients of every dish.
  final Map<String, List<MealIngredient>> ingredientsByMeal;

  /// The additional nutrition sources (the visual one is never available).
  final List<NutritionSource> sources;

  /// The band table used to express an estimate as a range.
  final BandSpec? carbsBand;

  /// The ingredients whose carbohydrate counts as sugar.
  final Set<String> addedSugarSources;

  /// Creates a [NutritionLookup].
  NutritionLookup(
    this.byKey,
    this.ingredientsByMeal, {
    this.sources = const <NutritionSource>[],
    this.carbsBand,
    this.addedSugarSources = const <String>{},
  });

  /// The per-100 g values of an ingredient (`null` when unknown).
  NutritionValue? per100g(String ingredientKey) {
    final reference = byKey[ingredientKey];
    if (reference != null) return reference.per100g;
    for (final source in sources) {
      if (!source.isAvailable()) continue;
      final value = source.per100g(ingredientKey);
      if (value != null) return value;
    }
    return null;
  }

  /// The values of [grams] grams of an ingredient (`null` when unknown).
  NutritionValue? scale(String ingredientKey, double grams) {
    final base = per100g(ingredientKey);
    if (base == null) return null;
    final factor = grams / 100.0;
    return NutritionValue(
      kcal: base.kcal * factor,
      carbsG: base.carbsG * factor,
      proteinG: base.proteinG * factor,
      fatG: base.fatG * factor,
      fiberG: base.fiberG * factor,
      sodiumMg: base.sodiumMg * factor,
    );
  }

  /// The summed nutrition of a dish (`null` when a component is missing).
  NutritionValue? totalForMeal(String mealId) {
    final ingredients = ingredientsByMeal[mealId];
    if (ingredients == null || ingredients.isEmpty) return null;
    var kcal = 0.0;
    var carbs = 0.0;
    var protein = 0.0;
    var fat = 0.0;
    var fiber = 0.0;
    var sodium = 0.0;
    for (final ingredient in ingredients) {
      final value = scale(ingredient.ingredientKey, ingredient.grams);
      if (value == null) return null;
      kcal += value.kcal;
      carbs += value.carbsG;
      protein += value.proteinG;
      fat += value.fatG;
      fiber += value.fiberG;
      sodium += value.sodiumMg;
    }
    return NutritionValue(
      kcal: kcal,
      carbsG: carbs,
      proteinG: protein,
      fatG: fat,
      fiberG: fiber,
      sodiumMg: sodium,
    );
  }

  /// The components that could not be resolved for a dish.
  List<String> missingIngredientsFor(String mealId) {
    final ingredients = ingredientsByMeal[mealId];
    if (ingredients == null) return const <String>[];
    return ingredients
        .map((ingredient) => ingredient.ingredientKey)
        .where((key) => !byKey.containsKey(key))
        .toSet()
        .toList(growable: false);
  }

  /// The estimate range of the carbohydrate value of a dish.
  ///
  /// The width of the range is **not** an invented uncertainty: it is the
  /// interval of the scoring configuration's carbohydrate band table that
  /// contains the estimate, i.e. the app states honestly in which band of the
  /// configuration the estimate falls.
  NutritionRange range(NutritionValue value, Confidence confidence) {
    final band = carbsBand;
    if (confidence == Confidence.measured || band == null) {
      return NutritionRange(
        lo: value.carbsG,
        hi: value.carbsG,
        relativeUncertainty: 0,
      );
    }
    final interval = band.intervalOf(value.carbsG);
    if (interval == null) {
      return NutritionRange(
        lo: value.carbsG,
        hi: value.carbsG,
        relativeUncertainty: 0,
      );
    }
    final centre = (interval.lo + interval.hi) / 2;
    final uncertainty =
        centre > 0 ? (interval.hi - interval.lo) / (2 * centre) : 0.0;
    return NutritionRange(
      lo: interval.lo,
      hi: interval.hi,
      relativeUncertainty: uncertainty,
    );
  }

  /// The sugar-load proxy of a dish in grams (`null` when unknown).
  ///
  /// Only the components listed in `nutrition.added_sugar_sources` contribute
  /// their per-100 g carbohydrate.  The proxy is a **lower bound** for the
  /// seasonings and an over-estimate for the fruit — the configuration note
  /// says so and the UI shows it.
  double? estAddedSugarG(String mealId) {
    final ingredients = ingredientsByMeal[mealId];
    if (ingredients == null) return null;
    var total = 0.0;
    for (final ingredient in ingredients) {
      if (!addedSugarSources.contains(ingredient.ingredientKey)) continue;
      final reference = byKey[ingredient.ingredientKey];
      if (reference == null) continue;
      total += reference.per100g.carbsG * ingredient.grams / 100.0;
    }
    return roundLikePython(total, 2);
  }
}
