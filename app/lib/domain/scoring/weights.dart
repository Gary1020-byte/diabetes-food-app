/// The five dimension weights, loaded from the canonical scoring configuration.
///
/// The configuration file (`config/scoring_weights.yaml`) is the **only**
/// source of tunable numbers.  No weight, threshold or conversion constant
/// may be hard-coded here; a missing file or a missing field is a hard error.
library;

import '../models/models.dart';
import '../util/rounding.dart';
import '../util/yaml_mini.dart';

/// Thrown when the scoring configuration is missing or incomplete.
class UnresolvedScoringConfig implements Exception {
  /// Human readable explanation.
  final String message;

  /// Creates an [UnresolvedScoringConfig].
  const UnresolvedScoringConfig(this.message);

  @override
  String toString() => 'UnresolvedScoringConfig: $message';
}

/// The five dimension weights plus the metadata of the configuration file.
class Weights {
  /// 每餐碳水（g）的權重.
  final double? carbs;

  /// 糖負荷代理值的權重.
  final double? sugar;

  /// 膳食纖維的權重.
  final double? fiber;

  /// 升糖指數的權重（V1 恆無資料來源，保留位置但**不參與計分**）.
  final double? gi;

  /// 烹調方式的權重.
  final double? cookingMethod;

  /// The configuration version (`weights_version` in every output).
  final String version;

  /// The configuration source (`weights_source` in every output).
  final String source;

  /// The configuration date.
  final DateTime updatedAt;

  /// The configuration description.
  final String description;

  /// Creates a [Weights].
  const Weights({
    required this.carbs,
    required this.sugar,
    required this.fiber,
    required this.gi,
    required this.cookingMethod,
    required this.version,
    required this.source,
    required this.updatedAt,
    required this.description,
  });

  /// Parses the weights from the YAML text of `config/scoring_weights.yaml`.
  ///
  /// A missing field is **not** replaced by a default: the corresponding
  /// weight becomes `null` (TBD) and [isResolved] becomes false.
  factory Weights.load(String yamlText) {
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
    final weights = root['weights'];
    if (weights is! Map) {
      throw UnresolvedScoringConfig("missing required configuration field 'weights'");
    }
    final weightMap = _stringKeyed(weights);
    return Weights(
      carbs: _optionalDouble(weightMap['carbs']),
      sugar: _optionalDouble(weightMap['sugar']),
      fiber: _optionalDouble(weightMap['fiber']),
      gi: _optionalDouble(weightMap['gi']),
      cookingMethod: _optionalDouble(weightMap['cooking_method']),
      version: _requireString(root, 'version'),
      source: _requireString(root, 'source'),
      updatedAt: DateTime.parse(_requireString(root, 'updated_at')),
      description: (root['description'] as String?) ?? '',
    );
  }

  /// True when the configuration says the weights are provisional.
  bool get isProvisional => source.contains('暫用值') || source.contains('待');

  /// True when all five weights are filled in.
  bool get isResolved =>
      carbs != null &&
      sugar != null &&
      fiber != null &&
      gi != null &&
      cookingMethod != null;

  /// The weight of one dimension (`null` when it is TBD).
  double? weightOf(Dimension dimension) => switch (dimension) {
        Dimension.carbs => carbs,
        Dimension.sugar => sugar,
        Dimension.fiber => fiber,
        Dimension.gi => gi,
        Dimension.cookingMethod => cookingMethod,
      };

  /// Re-normalises the weights over [available].
  ///
  /// Missing dimensions are dropped and the remaining weights are rescaled so
  /// that they sum to 1.  A missing dimension is never substituted by 0 or 1.
  Map<Dimension, double> renormalized(Set<Dimension> available) {
    final selected = <Dimension, double>{};
    for (final dimension in available) {
      final value = weightOf(dimension);
      if (value != null) selected[dimension] = value;
    }
    final total = sumLikePython(selected.values);
    if (total <= 0) {
      throw UnresolvedScoringConfig(
        'weights for ${selected.keys.map((d) => d.name).toList()} sum to $total; '
        'cannot renormalise',
      );
    }
    return selected.map((key, value) => MapEntry(key, value / total));
  }

  /// A JSON friendly representation.
  Map<String, Object?> toJson() => <String, Object?>{
        'version': version,
        'source': source,
        'updatedAt': updatedAt.toIso8601String(),
        'description': description,
        'weights': <String, Object?>{
          'carbs': carbs,
          'sugar': sugar,
          'fiber': fiber,
          'gi': gi,
          'cookingMethod': cookingMethod,
        },
        'isProvisional': isProvisional,
      };
}

/// Maps a YAML map to a map with string keys.
Map<String, Object?> _stringKeyed(Map<Object?, Object?> map) {
  final result = <String, Object?>{};
  map.forEach((key, value) {
    result[key?.toString() ?? 'null'] = value;
  });
  return result;
}

/// Reads a required string field.
String _requireString(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value == null) {
    throw UnresolvedScoringConfig("missing required configuration field '$key'");
  }
  return value.toString();
}

/// Reads an optional double field (`null` = TBD, never a default).
double? _optionalDouble(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toDouble();
  return double.tryParse(value.toString());
}
