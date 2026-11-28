/// The complete content of the single scoring configuration file.
///
/// Everything tunable — weights, thresholds, band tables, cooking rules,
/// conversion constants, the allergen map and the PHFAI parameters — lives in
/// `config/scoring_weights.yaml`.  This class only *reads* that file; it never
/// carries a default value of its own.
library;

import '../models/models.dart';
import '../util/yaml_mini.dart';
import 'weights.dart';

/// The traffic-light thresholds.
class LightThresholds {
  /// Scores at or above this value are 「適合」.
  final double? suitableAt;

  /// Scores at or above this value (and below [suitableAt]) are 「留意」.
  final double? cautionAt;

  /// Creates [LightThresholds].
  const LightThresholds({required this.suitableAt, required this.cautionAt});

  /// True when both thresholds are present.
  bool get isResolved => suitableAt != null && cautionAt != null;

  /// Parses the `light_thresholds` section.
  static LightThresholds parse(Map<String, Object?> section) {
    return LightThresholds(
      suitableAt: _optionalDouble(section['suitable_at']),
      cautionAt: _optionalDouble(section['caution_at']),
    );
  }
}

/// A piecewise-linear band table for one dimension.
class BandSpec {
  /// `lower_is_better` or `higher_is_better`.
  final String direction;

  /// The breakpoints: `[value, sub-score]` pairs sorted by value.
  final List<List<double>> points;

  /// Creates a [BandSpec].
  const BandSpec({required this.direction, required this.points});

  /// True when the table can be evaluated.
  bool get isResolved => points.isNotEmpty;

  /// The sub-score (0..1, higher is better) of [value].
  ///
  /// Values between two breakpoints are interpolated linearly, values outside
  /// the table take the value of the closest endpoint.
  double? score(double value) {
    if (points.isEmpty) return null;
    if (points.length == 1) return points.first[1];
    if (value <= points.first[0]) return points.first[1];
    if (value >= points.last[0]) return points.last[1];
    for (var i = 0; i < points.length - 1; i++) {
      final current = points[i];
      final next = points[i + 1];
      if (current[0] <= value && value <= next[0]) {
        if (next[0] == current[0]) return next[1];
        final ratio = (value - current[0]) / (next[0] - current[0]);
        return current[1] + ratio * (next[1] - current[1]);
      }
    }
    return points.last[1];
  }

  /// The interval of the table that contains [value] — used by the UI to show
  /// an *estimate range* without inventing an uncertainty constant.
  ({double lo, double hi})? intervalOf(double value) {
    if (points.isEmpty) return null;
    if (points.length == 1) return (lo: points.first[0], hi: points.first[0]);
    if (value <= points.first[0]) return (lo: points.first[0], hi: points.first[0]);
    for (var i = 0; i < points.length - 1; i++) {
      final current = points[i];
      final next = points[i + 1];
      if (current[0] <= value && value <= next[0]) {
        return (lo: current[0], hi: next[0]);
      }
    }
    return (lo: points.last[0], hi: points.last[0]);
  }
}

/// The band tables of the four scorable dimensions (GI is always empty).
class DimensionBands {
  /// The carbohydrate table.
  final BandSpec? carbs;

  /// The sugar table.
  final BandSpec? sugar;

  /// The fibre table.
  final BandSpec? fiber;

  /// The GI table — always empty in V1 (no legitimate GI source).
  final BandSpec? gi;

  /// Creates [DimensionBands].
  const DimensionBands({this.carbs, this.sugar, this.fiber, this.gi});

  /// The table of one dimension.
  BandSpec? bandOf(Dimension dimension) => switch (dimension) {
        Dimension.carbs => carbs,
        Dimension.sugar => sugar,
        Dimension.fiber => fiber,
        Dimension.gi => gi,
        Dimension.cookingMethod => null,
      };

  /// Parses the `dimension_bands` section.
  static DimensionBands parse(Map<String, Object?> section) {
    BandSpec? band(String name) {
      final raw = section[name];
      if (raw is! Map) return null;
      final map = _stringKeyed(raw);
      final points = <List<double>>[];
      final rawPoints = map['points'];
      if (rawPoints is List) {
        for (final point in rawPoints) {
          if (point is List && point.length >= 2) {
            points.add(<double>[_asDouble(point[0]), _asDouble(point[1])]);
          }
        }
      }
      return BandSpec(direction: (map['direction'] as String?) ?? '', points: points);
    }

    return DimensionBands(
      carbs: band('carbs'),
      sugar: band('sugar'),
      fiber: band('fiber'),
      gi: band('gi'),
    );
  }
}

/// One cooking-method rule.
class CookingRule {
  /// The rule id.
  final String id;

  /// The Chinese label of the method.
  final String label;

  /// Ingredient signals.
  final List<String> ingredients;

  /// Name keywords.
  final List<String> nameKeywords;

  /// Ingredients that exclude the rule.
  final List<String> excludeIngredients;

  /// Creates a [CookingRule].
  const CookingRule({
    required this.id,
    required this.label,
    required this.ingredients,
    required this.nameKeywords,
    required this.excludeIngredients,
  });

  /// Parses one rule of the `cooking_rules.rules` list.
  static CookingRule parse(Map<String, Object?> map) => CookingRule(
        id: (map['id'] as String?) ?? 'default',
        label: (map['label'] as String?) ?? '其他',
        ingredients: _stringList(map['ingredients']),
        nameKeywords: _stringList(map['name_keywords']),
        excludeIngredients: _stringList(map['exclude_ingredients']),
      );
}

/// The cooking-method rules and their penalties.
class CookingRules {
  /// The penalty per gram of added oil above the free threshold.
  final double oilPenaltyPerG;

  /// The maximum oil penalty.
  final double oilPenaltyMax;

  /// The amount of oil that is still considered free.
  final double oilFreeThresholdG;

  /// The penalty of every method.
  final Map<String, double> methodPenalties;

  /// The bonus of every method.
  final Map<String, double> methodBonuses;

  /// The ordered rule table (the first matching rule wins).
  final List<CookingRule> rules;

  /// Creates [CookingRules].
  const CookingRules({
    required this.oilPenaltyPerG,
    required this.oilPenaltyMax,
    required this.oilFreeThresholdG,
    required this.methodPenalties,
    required this.methodBonuses,
    required this.rules,
  });

  /// Parses the `cooking_rules` section.
  static CookingRules parse(Map<String, Object?> section) {
    final rules = <CookingRule>[];
    final rawRules = section['rules'];
    if (rawRules is List) {
      for (final rule in rawRules) {
        if (rule is Map) rules.add(CookingRule.parse(_stringKeyed(rule)));
      }
    }
    return CookingRules(
      oilPenaltyPerG: _asDouble(section['oil_penalty_per_g']),
      oilPenaltyMax: _asDouble(section['oil_penalty_max']),
      oilFreeThresholdG: _asDouble(section['oil_free_threshold_g']),
      methodPenalties: _doubleMap(section['method_penalties']),
      methodBonuses: _doubleMap(section['method_bonuses']),
      rules: rules,
    );
  }
}

/// The nutrition inference parameters.
class NutritionParams {
  /// The components whose carbohydrate counts as sugar.
  final List<String> addedSugarSources;

  /// The note about the sugar proxy (shown in the UI).
  final String addedSugarNote;

  /// The components that count as added oil.
  final List<String> oilIngredients;

  /// The components that count as broth.
  final List<String> brothIngredients;

  /// The components whose portion is a dry weight.
  final List<String> dryWeightIngredients;

  /// Creates [NutritionParams].
  const NutritionParams({
    required this.addedSugarSources,
    required this.addedSugarNote,
    required this.oilIngredients,
    required this.brothIngredients,
    required this.dryWeightIngredients,
  });

  /// Parses the `nutrition` section.
  static NutritionParams parse(Map<String, Object?> section) => NutritionParams(
        addedSugarSources: _stringList(section['added_sugar_sources']),
        addedSugarNote: (section['added_sugar_note'] as String?) ?? '',
        oilIngredients: _stringList(section['oil_ingredients']),
        brothIngredients: _stringList(section['broth_ingredients']),
        dryWeightIngredients: _stringList(section['dry_weight_ingredients']),
      );
}

/// The ranking parameters `S(u,m) = w_h·H + w_p·P + w_d·D + w_f·F + w_c·C`.
class SortingParams {
  /// The weight of the nutrition term.
  final double wH;

  /// The weight of the affordability term.
  final double wP;

  /// The weight of the distance term.
  final double wD;

  /// The weight of the preference term.
  final double wF;

  /// The weight of the data-confidence term.
  final double wC;

  /// The price tier → affordability table (`null` tier → dropped).
  final Map<int, double> priceTierToP;

  /// The note about the price tier assumption.
  final String priceTierNote;

  /// The fixed reference radius of the distance term.
  final double distanceReferenceM;

  /// The confidence → data-confidence table (`Unknown` → dropped).
  final Map<String, double?> confidenceToC;

  /// The score of a matched preference.
  final double preferenceMatchScore;

  /// The score of a dish without preference information.
  final double preferenceDefaultScore;

  /// The penalty of a disliked dish.
  final double dislikePenalty;

  /// The budget → maximum price tier table.
  final Map<int, int> budgetTwdToMaxPriceTier;

  /// The note about the budget assumption.
  final String budgetNote;

  /// Creates [SortingParams].
  const SortingParams({
    required this.wH,
    required this.wP,
    required this.wD,
    required this.wF,
    required this.wC,
    required this.priceTierToP,
    required this.priceTierNote,
    required this.distanceReferenceM,
    required this.confidenceToC,
    required this.preferenceMatchScore,
    required this.preferenceDefaultScore,
    required this.dislikePenalty,
    required this.budgetTwdToMaxPriceTier,
    required this.budgetNote,
  });

  /// The ranking weight of one term.
  double weightOf(String term) => switch (term) {
        'H' => wH,
        'P' => wP,
        'D' => wD,
        'F' => wF,
        'C' => wC,
        _ => 0,
      };

  /// Parses the `sorting` section.
  static SortingParams parse(Map<String, Object?> section) {
    final weights = section['w'];
    final weightMap = weights is Map ? _stringKeyed(weights) : <String, Object?>{};
    final priceTable = <int, double>{};
    final rawPrice = section['price_tier_to_p'];
    if (rawPrice is Map) {
      rawPrice.forEach((key, value) {
        final parsed = int.tryParse(key?.toString() ?? '');
        if (parsed != null && value is num) priceTable[parsed] = value.toDouble();
      });
    }
    final confidenceTable = <String, double?>{};
    final rawConfidence = section['confidence_to_c'];
    if (rawConfidence is Map) {
      rawConfidence.forEach((key, value) {
        confidenceTable[key?.toString() ?? 'null'] = value is num ? value.toDouble() : null;
      });
    }
    final budgetTable = <int, int>{};
    final rawBudget = section['budget_twd_to_max_price_tier'];
    if (rawBudget is Map) {
      rawBudget.forEach((key, value) {
        final budget = int.tryParse(key?.toString() ?? '');
        final tier = value is num ? value.toInt() : int.tryParse(value?.toString() ?? '');
        if (budget != null && tier != null) budgetTable[budget] = tier;
      });
    }
    return SortingParams(
      wH: _asDouble(weightMap['H']),
      wP: _asDouble(weightMap['P']),
      wD: _asDouble(weightMap['D']),
      wF: _asDouble(weightMap['F']),
      wC: _asDouble(weightMap['C']),
      priceTierToP: priceTable,
      priceTierNote: (section['price_tier_note'] as String?) ?? '',
      distanceReferenceM: _asDouble(section['distance_reference_m']),
      confidenceToC: confidenceTable,
      preferenceMatchScore: _asDouble(section['preference_match_score']),
      preferenceDefaultScore: _asDouble(section['preference_default_score']),
      dislikePenalty: _asDouble(section['dislike_penalty']),
      budgetTwdToMaxPriceTier: budgetTable,
      budgetNote: (section['budget_note'] as String?) ?? '',
    );
  }
}

/// The clinical hard constraints (the allergen map).
class ClinicalConstraints {
  /// The allergen → ingredient key table.
  final Map<String, List<String>> allergenMap;

  /// The note about the allergen handling.
  final String allergenNote;

  /// Creates [ClinicalConstraints].
  const ClinicalConstraints({required this.allergenMap, required this.allergenNote});

  /// Parses the `clinical` section.
  static ClinicalConstraints parse(Map<String, Object?> section) {
    final map = <String, List<String>>{};
    final raw = section['allergen_map'];
    if (raw is Map) {
      raw.forEach((key, value) {
        map[key?.toString() ?? ''] = _stringList(value);
      });
    }
    return ClinicalConstraints(
      allergenMap: map,
      allergenNote: (section['allergen_note'] as String?) ?? '',
    );
  }
}

/// The PHFAI parameters.
class PhfaiParams {
  /// The life-circle radius in metres.
  final double radiusM;

  /// The minimum number of collected dishes before a value is reported.
  final int minDenominator;

  /// The minimum coverage before a value may be used as evidence.
  final double minCoverage;

  /// The note about the radius.
  final String radiusNote;

  /// Creates [PhfaiParams].
  const PhfaiParams({
    required this.radiusM,
    required this.minDenominator,
    required this.minCoverage,
    required this.radiusNote,
  });

  /// Parses the `phfai` section.
  static PhfaiParams parse(Map<String, Object?> section) => PhfaiParams(
        radiusM: _asDouble(section['radius_m']),
        minDenominator: _asDouble(section['min_denominator']).round(),
        minCoverage: _asDouble(section['min_coverage']),
        radiusNote: (section['radius_note'] as String?) ?? '',
      );
}

/// The coverage tiers of the dish templates.
class CoverageTiers {
  /// The V1 core genres.
  final List<String> coreGenres;

  /// The label of the core tier.
  final String coreLabel;

  /// The label of the genre tier.
  final String genreLabel;

  /// Creates [CoverageTiers].
  const CoverageTiers({
    required this.coreGenres,
    required this.coreLabel,
    required this.genreLabel,
  });

  /// The tier of a genre (`core` or `genre`).
  String tierOf(String genre) => coreGenres.contains(genre) ? 'core' : 'genre';

  /// The label of a genre.
  String labelOf(String genre) => tierOf(genre) == 'core' ? coreLabel : genreLabel;

  /// Parses the `coverage` section.
  static CoverageTiers parse(Map<String, Object?> section) => CoverageTiers(
        coreGenres: _stringList(section['core_genres']),
        coreLabel: (section['core_label'] as String?) ?? '',
        genreLabel: (section['genre_label'] as String?) ?? '',
      );
}

/// The whole scoring configuration.
class ScoringConfig {
  /// The five weights and the metadata.
  final Weights weights;

  /// The traffic-light thresholds.
  final LightThresholds lightThresholds;

  /// The band tables.
  final DimensionBands dimensionBands;

  /// The cooking rules.
  final CookingRules cookingRules;

  /// The nutrition inference parameters.
  final NutritionParams nutrition;

  /// The ranking parameters.
  final SortingParams sorting;

  /// The clinical hard constraints.
  final ClinicalConstraints clinical;

  /// The PHFAI parameters.
  final PhfaiParams phfai;

  /// The coverage tiers.
  final CoverageTiers coverage;

  /// Creates a [ScoringConfig].
  const ScoringConfig({
    required this.weights,
    required this.lightThresholds,
    required this.dimensionBands,
    required this.cookingRules,
    required this.nutrition,
    required this.sorting,
    required this.clinical,
    required this.phfai,
    required this.coverage,
  });

  /// The configuration version.
  String get version => weights.version;

  /// The configuration source.
  String get source => weights.source;

  /// True when the app may show a traffic light at all.
  bool get canRenderTrafficLight => weights.isResolved && lightThresholds.isResolved;

  /// Parses the whole configuration from the YAML text.
  factory ScoringConfig.load(String yamlText) {
    final Object? parsed;
    try {
      parsed = parseYaml(yamlText);
    } on YamlError catch (error) {
      throw UnresolvedScoringConfig('cannot parse scoring configuration: ${error.message}');
    }
    if (parsed is! Map) {
      throw UnresolvedScoringConfig('scoring configuration must be a mapping');
    }
    final root = _stringKeyed(parsed);
    Map<String, Object?> section(String name) {
      final value = root[name];
      if (value is! Map) {
        throw UnresolvedScoringConfig("missing required configuration section '$name'");
      }
      return _stringKeyed(value);
    }

    return ScoringConfig(
      weights: Weights.load(yamlText),
      lightThresholds: LightThresholds.parse(section('light_thresholds')),
      dimensionBands: DimensionBands.parse(section('dimension_bands')),
      cookingRules: CookingRules.parse(section('cooking_rules')),
      nutrition: NutritionParams.parse(section('nutrition')),
      sorting: SortingParams.parse(section('sorting')),
      clinical: ClinicalConstraints.parse(section('clinical')),
      phfai: PhfaiParams.parse(section('phfai')),
      coverage: CoverageTiers.parse(section('coverage')),
    );
  }
}

/// Maps a YAML map to a map with string keys.
Map<String, Object?> _stringKeyed(Map<Object?, Object?> map) {
  final result = <String, Object?>{};
  map.forEach((key, value) {
    result[key?.toString() ?? 'null'] = value;
  });
  return result;
}

/// Reads a number (missing → a hard error).
double _asDouble(Object? value) {
  if (value is num) return value.toDouble();
  final parsed = double.tryParse(value?.toString() ?? '');
  if (parsed == null) {
    throw UnresolvedScoringConfig('configuration value "$value" is not a number');
  }
  return parsed;
}

/// Reads an optional number (`null` = TBD).
double? _optionalDouble(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}

/// Reads a list of strings.
List<String> _stringList(Object? value) {
  if (value is! List) return const <String>[];
  return value
      .map((item) => item?.toString() ?? '')
      .where((item) => item.isNotEmpty)
      .toList(growable: false);
}

/// Reads a map of strings to numbers.
Map<String, double> _doubleMap(Object? value) {
  final result = <String, double>{};
  if (value is! Map) return result;
  value.forEach((key, item) {
    if (item is num) result[key?.toString() ?? ''] = item.toDouble();
  });
  return result;
}
