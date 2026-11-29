/// The personal weights — the weights of **this** user, derived from the goals
/// the user picked.
///
/// The derivation follows the spec §13.3 verbatim:
///
/// 1. clone the canonical weights,
/// 2. add the delta of every picked goal,
/// 3. normalise (the sum is 1.0; a weight that is still TBD does not count),
/// 4. build the source string, the versions and the derivation time.
///
/// The derived weights only ever change the **five light dimensions**; the
/// ranking weights stay the canonical ones (see the spec §13.4), so there is
/// exactly one weight source per layer.
library;

import 'dart:convert';

import '../models/models.dart';
import '../scoring/weights.dart';
import 'goal_profiles.dart';
import 'user_goals.dart';

/// The personal weights of one user.
class PersonalWeightProfile {
  /// The derived weights (normalised, the sum is 1.0).
  final Weights weights;

  /// The goals the weights were derived from.
  final Set<String> goalIds;

  /// The source of the weights（暫用值・尚未經營養師顧問核定）.
  final String source;

  /// When the weights were derived.
  final DateTime derivedAt;

  /// The version of the canonical weights the derivation started from.
  final String baseWeightsVersion;

  /// The version of the goal profiles the derivation used.
  final String goalProfilesVersion;

  /// Creates a [PersonalWeightProfile].
  const PersonalWeightProfile({
    required this.weights,
    required this.goalIds,
    required this.source,
    required this.derivedAt,
    required this.baseWeightsVersion,
    required this.goalProfilesVersion,
  });

  /// The version of the derived weights（`base+goal profiles`）.
  String get version => weights.version;

  /// The source line the UI shows（依你的勾選推導…＋暫用值・尚未經營養師顧問核定）.
  String get uiSource =>
      '依你的勾選推導（${goalIds.join('、')}）＋ 暫用值・尚未經營養師顧問核定';

  /// The version of the goal profiles the derivation used.
  String get provenanceNote =>
      '權重來源：$source（base=$baseWeightsVersion, goals=$goalProfilesVersion）';

  /// Derives the personal weights of one user.
  ///
  /// The four steps of the spec §13.3, verbatim.
  static PersonalWeightProfile compose({
    required Weights base,
    required UserGoals goals,
    required GoalProfiles profiles,
    required DateTime now,
  }) {
    // --- 1. clone the canonical weights --------------------------------- //
    final values = <Dimension, double?>{
      Dimension.carbs: base.carbs,
      Dimension.sugar: base.sugar,
      Dimension.fiber: base.fiber,
      Dimension.gi: base.gi,
      Dimension.cookingMethod: base.cookingMethod,
    };

    // --- 2. add the delta of every picked goal --------------------------- //
    for (final goalId in goals.orderedIds) {
      final profile = profiles.goals[goalId];
      // an unknown goal id is skipped (it cannot change any weight)
      if (profile == null) continue;
      for (final entry in profile.weightDelta.entries) {
        final current = values[entry.key];
        // a weight that is still TBD (null) is skipped — it is never guessed
        if (current == null) continue;
        values[entry.key] = current + entry.value;
      }
    }

    // --- 3. normalise: the sum of the known weights is 1.0 ---------------- //
    final total = values.values
        .whereType<double>()
        .fold<double>(0, (sum, value) => sum + value);
    if (total <= 0) {
      throw UnresolvedGoalProfiles(
        'the weights sum to $total; cannot normalise them',
      );
    }
    // When the sum is already 1.0 (within the floating point error) the
    // values are kept as they are: dividing them would change the canonical
    // weights by ~1e-16 and the canonical result would no longer be identical.
    final alreadyNormalised = (total - 1.0).abs() <= 1e-12;
    final normalised = <Dimension, double>{};
    for (final entry in values.entries) {
      final value = entry.value;
      if (value == null) continue;
      normalised[entry.key] = alreadyNormalised ? value : value / total;
    }

    // --- 4. the source, the versions and the time ------------------------ //
    final source =
        '個人化推導（依你的勾選：${goals.orderedIds.join('、')}）＋暫用值・待營養師顧問核定';
    final version = '${base.version}+${profiles.version}';

    return PersonalWeightProfile(
      weights: Weights(
        carbs: normalised[Dimension.carbs],
        sugar: normalised[Dimension.sugar],
        fiber: normalised[Dimension.fiber],
        gi: normalised[Dimension.gi],
        cookingMethod: normalised[Dimension.cookingMethod],
        version: version,
        source: source,
        updatedAt: now,
        description: '依使用者勾選的目標推導的個人權重；'
            '目標與權重的對應尚未經營養師顧問核定。',
      ),
      goalIds: Set<String>.unmodifiable(goals.goalIds),
      source: source,
      derivedAt: now,
      baseWeightsVersion: base.version,
      goalProfilesVersion: profiles.version,
    );
  }

  /// A JSON friendly representation (the shape written to the device).
  Map<String, Object?> toJson() => <String, Object?>{
        'version': weights.version,
        'source': source,
        'derivedAt': derivedAt.toIso8601String(),
        'baseWeightsVersion': baseWeightsVersion,
        'goalProfilesVersion': goalProfilesVersion,
        'goalIds': goalIds.toList(growable: false),
        'weights': <String, Object?>{
          'carbs': weights.carbs,
          'sugar': weights.sugar,
          'fiber': weights.fiber,
          'gi': weights.gi,
          'cookingMethod': weights.cookingMethod,
        },
      };

  /// Reads the representation written by [toJson].
  ///
  /// A broken or incomplete payload is `null` — the app then falls back to
  /// the canonical weights instead of guessing numbers.
  static PersonalWeightProfile? fromJson(Object? value) {
    if (value is! Map) return null;
    final map = <String, Object?>{};
    value.forEach((key, item) {
      map[key?.toString() ?? 'null'] = item;
    });
    final weights = map['weights'];
    if (weights is! Map) return null;
    final weightMap = <String, Object?>{};
    weights.forEach((key, item) {
      weightMap[key?.toString() ?? 'null'] = item;
    });
    double? number(String key) {
      final item = weightMap[key];
      if (item is num) return item.toDouble();
      return double.tryParse(item?.toString() ?? '');
    }

    final goalIds = map['goalIds'];
    final ids = goalIds is List
        ? <String>{for (final item in goalIds) if (item != null) item.toString()}
        : <String>{};
    final derivedAt = DateTime.tryParse(map['derivedAt']?.toString() ?? '');

    return PersonalWeightProfile(
      weights: Weights(
        carbs: number('carbs'),
        sugar: number('sugar'),
        fiber: number('fiber'),
        gi: number('gi'),
        cookingMethod: number('cookingMethod'),
        version: map['version']?.toString() ?? '',
        source: map['source']?.toString() ?? '',
        updatedAt: derivedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
        description: '依使用者勾選的目標推導的個人權重。',
      ),
      goalIds: Set<String>.unmodifiable(ids),
      source: map['source']?.toString() ?? '',
      derivedAt: derivedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
      baseWeightsVersion: map['baseWeightsVersion']?.toString() ?? '',
      goalProfilesVersion: map['goalProfilesVersion']?.toString() ?? '',
    );
  }

  /// Reads the representation written by [toJson] (a JSON string).
  static PersonalWeightProfile? decode(String? text) {
    if (text == null || text.isEmpty) return null;
    try {
      return fromJson(jsonDecode(text));
    } on FormatException {
      return null;
    }
  }

  /// The representation written by [toJson] (a JSON string).
  String encode() => jsonEncode(toJson());
}
