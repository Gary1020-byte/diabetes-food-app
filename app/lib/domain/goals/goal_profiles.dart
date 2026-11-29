/// The goal profiles — the mapping from a **life goal**（少油／少鹽／想減肥…）
/// to a weight delta and to a sorting preference.
///
/// The file `config/goal_profiles.yaml` is the single source of truth for
/// this mapping (the app reads the byte-identical copy in
/// `assets/config/goal_profiles.yaml`).  Nothing about the goals is
/// hard-coded here: this file only **reads** the configuration.
///
/// The goal layer is the *user* layer: it never contains a clinical limit
/// (no gram, no milligram) — the clinical limits stay in the research layer.
library;

import '../models/models.dart';
import '../util/yaml_mini.dart';

/// Thrown when the goal configuration is missing or incomplete.
class UnresolvedGoalProfiles implements Exception {
  /// Human readable explanation.
  final String message;

  /// Creates an [UnresolvedGoalProfiles].
  const UnresolvedGoalProfiles(this.message);

  @override
  String toString() => 'UnresolvedGoalProfiles: $message';
}

/// The value a goal preference is about.
enum GoalPreferenceKind {
  /// The amount of added oil of the dish (grams, inferred).
  oilG,

  /// The sodium of the dish (milligrams, estimated).
  sodiumMg,

  /// The energy of the dish (kcal, estimated).
  kcal,

  /// The fat density of the dish (grams per kcal, estimated).
  fatDensity;

  /// The key used in `config/goal_profiles.yaml`.
  String get wire => switch (this) {
        GoalPreferenceKind.oilG => 'oil_g',
        GoalPreferenceKind.sodiumMg => 'sodium_mg',
        GoalPreferenceKind.kcal => 'kcal',
        GoalPreferenceKind.fatDensity => 'fat_density',
      };

  /// Parses the key used in `config/goal_profiles.yaml`.
  static GoalPreferenceKind parse(String value) => switch (value) {
        'oil_g' => GoalPreferenceKind.oilG,
        'sodium_mg' => GoalPreferenceKind.sodiumMg,
        'kcal' => GoalPreferenceKind.kcal,
        'fat_density' => GoalPreferenceKind.fatDensity,
        _ => throw UnresolvedGoalProfiles(
            "unknown goal preference kind '$value'; allowed: oil_g, sodium_mg, kcal, fat_density",
          ),
      };
}

/// The direction of a goal preference (V1: only 「越低越好」).
enum GoalPreferenceDirection {
  /// A lower value matches the goal better.
  lower;

  /// The key used in `config/goal_profiles.yaml`.
  String get wire => switch (this) {
        GoalPreferenceDirection.lower => 'lower',
      };

  /// Parses the key used in `config/goal_profiles.yaml`.
  static GoalPreferenceDirection parse(String value) => switch (value) {
        'lower' => GoalPreferenceDirection.lower,
        _ => throw UnresolvedGoalProfiles(
            "unknown goal preference direction '$value'; allowed: lower",
          ),
      };
}

/// The sorting preference of one goal.
///
/// The preference is **not** a traffic-light dimension: it only re-orders the
/// results, it never changes a light (see the spec §13.4).
class GoalPreference {
  /// The value the preference is about.
  final GoalPreferenceKind kind;

  /// The direction of the preference.
  final GoalPreferenceDirection direction;

  /// Creates a [GoalPreference].
  const GoalPreference({required this.kind, required this.direction});

  /// A JSON friendly representation.
  Map<String, Object?> toJson() => <String, Object?>{
        'kind': kind.wire,
        'direction': direction.wire,
      };
}

/// One goal of the configuration file.
class GoalProfile {
  /// The id of the goal (e.g. `less_oil`).
  final String id;

  /// The label shown to the user (e.g. 「少油」).
  final String label;

  /// The one-line explanation shown to the user.
  final String description;

  /// The weight delta of the five light dimensions (may be empty).
  final Map<Dimension, double> weightDelta;

  /// The sorting preference of the goal (`null` = no preference).
  final GoalPreference? preference;

  /// Creates a [GoalProfile].
  const GoalProfile({
    required this.id,
    required this.label,
    required this.description,
    required this.weightDelta,
    required this.preference,
  });
}

/// The whole goal configuration.
class GoalProfiles {
  /// The configuration version (`goal-profiles-v1`).
  final String version;

  /// The configuration source（暫用值・尚未經營養師顧問核定）.
  final String source;

  /// The configuration date.
  final String updatedAt;

  /// The canonical weights file this mapping is based on.
  final String baseWeightsRef;

  /// Every goal of the configuration (in the order of the file).
  final Map<String, GoalProfile> goals;

  /// Creates a [GoalProfiles].
  const GoalProfiles({
    required this.version,
    required this.source,
    required this.updatedAt,
    required this.baseWeightsRef,
    required this.goals,
  });

  /// True when the configuration says the mapping is provisional.
  bool get isProvisional => source.contains('暫用值') || source.contains('待');

  /// The ids of every goal, in the order of the file.
  List<String> get goalIds => goals.keys.toList(growable: false);

  /// Parses the goal configuration from the YAML text.
  ///
  /// A missing field is a **hard error** — never a default: a goal without a
  /// label or without a known dimension would silently change the scoring.
  static GoalProfiles parse(String yamlText) {
    final Object? parsed;
    try {
      parsed = parseYaml(yamlText);
    } on YamlError catch (error) {
      throw UnresolvedGoalProfiles('cannot parse goal configuration: ${error.message}');
    }
    if (parsed is! Map) {
      throw UnresolvedGoalProfiles('goal configuration must be a mapping');
    }
    final root = _stringKeyed(parsed);
    final rawGoals = root['goals'];
    if (rawGoals is! Map) {
      throw UnresolvedGoalProfiles("missing required configuration section 'goals'");
    }

    final goals = <String, GoalProfile>{};
    rawGoals.forEach((key, value) {
      final id = key?.toString() ?? '';
      if (id.isEmpty) {
        throw UnresolvedGoalProfiles('a goal has an empty id');
      }
      if (value is! Map) {
        throw UnresolvedGoalProfiles("goal '$id' must be a mapping");
      }
      goals[id] = _parseGoal(id, _stringKeyed(value));
    });

    return GoalProfiles(
      version: _requireString(root, 'version'),
      source: _requireString(root, 'source'),
      updatedAt: _requireString(root, 'updated_at'),
      baseWeightsRef: _requireString(root, 'base_weights_ref'),
      goals: goals,
    );
  }

  static GoalProfile _parseGoal(String id, Map<String, Object?> map) {
    final delta = <Dimension, double>{};
    final rawDelta = map['weight_delta'];
    if (rawDelta != null) {
      if (rawDelta is! Map) {
        throw UnresolvedGoalProfiles("'weight_delta' of goal '$id' must be a mapping");
      }
      _stringKeyed(rawDelta).forEach((key, value) {
        final dimension = _dimensionOf(key);
        final amount = _doubleOf(value);
        if (amount == null) {
          throw UnresolvedGoalProfiles(
            "'weight_delta.$key' of goal '$id' is not a number",
          );
        }
        delta[dimension] = amount;
      });
    }

    GoalPreference? preference;
    final rawPreference = map['preference'];
    if (rawPreference != null) {
      if (rawPreference is! Map) {
        throw UnresolvedGoalProfiles("'preference' of goal '$id' must be a mapping");
      }
      final preferenceMap = _stringKeyed(rawPreference);
      final kind = preferenceMap['kind'];
      final direction = preferenceMap['direction'];
      if (kind == null || direction == null) {
        throw UnresolvedGoalProfiles(
          "'preference' of goal '$id' must define 'kind' and 'direction'",
        );
      }
      preference = GoalPreference(
        kind: GoalPreferenceKind.parse(kind.toString()),
        direction: GoalPreferenceDirection.parse(direction.toString()),
      );
    }

    return GoalProfile(
      id: id,
      label: _requireString(map, 'label'),
      description: _requireString(map, 'description'),
      weightDelta: delta,
      preference: preference,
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

/// Reads a required string field.
String _requireString(Map<String, Object?> map, String key) {
  final value = map[key];
  if (value == null) {
    throw UnresolvedGoalProfiles("missing required configuration field '$key'");
  }
  return value.toString();
}

/// Reads a number (`null` when the value is not a number).
double? _doubleOf(Object? value) {
  if (value is num) return value.toDouble();
  return double.tryParse(value?.toString() ?? '');
}

/// The dimension of a weight delta key.
Dimension _dimensionOf(String key) => switch (key) {
      'carbs' => Dimension.carbs,
      'sugar' => Dimension.sugar,
      'fiber' => Dimension.fiber,
      'gi' => Dimension.gi,
      'cooking_method' => Dimension.cookingMethod,
      _ => throw UnresolvedGoalProfiles(
          "unknown dimension '$key' in a weight delta; allowed: "
          'carbs, sugar, fiber, gi, cooking_method',
        ),
    };
