/// The goal preference score — the `F` term of the ranking.
///
/// The spec §13.4: `F`（偏好符合度）＝既有偏好符合度與**目標偏好分數**取較高者；
/// 目標偏好分數由該 goal 的 `preference.kind` 對餐點數值做同向正規化
///（值越符合方向則分數越高）.
///
/// The preference **never** changes a traffic light: it only re-orders the
/// results (a dish with less sodium moves up when 「少鹽」 is picked).
library;



import '../models/models.dart';
import '../scoring/meal_scorer.dart';
import 'goal_profiles.dart';
import 'user_goals.dart';

/// The value scale of one preference kind over the whole dish population.
///
/// The values are turned into their **rank** in the population (the number of
/// dishes with a smaller value).  The rank is used instead of a linear
/// min–max map because the nutrition values are extremely skewed (the sodium
/// of the dishes runs from 0.6 mg to 12409 mg): a linear map would push every
/// ordinary dish into the same corner and the preference would say nothing.
class PreferenceScale {
  /// The values of the population, sorted (ascending).
  final List<double> sortedValues;

  /// Creates a [PreferenceScale].
  const PreferenceScale(this.sortedValues);

  /// The number of dishes of the population.
  int get length => sortedValues.length;

  /// The normalised value of [value] (0..1, the higher the better).
  ///
  /// The lowest value of the population gets 0 and the highest one 1; a
  /// value that occurs several times gets the rank of the first one.
  double normalise(double value) {
    if (sortedValues.length <= 1) return 0.5;
    var below = 0;
    for (final other in sortedValues) {
      if (other < value) {
        below++;
      } else {
        break;
      }
    }
    return below / (sortedValues.length - 1);
  }
}

/// Scores the dishes against the goals the user picked.
class GoalPreferenceScorer {
  /// The picked goals that carry a preference.
  final List<GoalProfile> profiles;

  /// The value range of every preference kind over the dish population.
  final Map<GoalPreferenceKind, PreferenceScale> scales;

  /// Creates a [GoalPreferenceScorer].
  const GoalPreferenceScorer({required this.profiles, required this.scales});

  /// True when no picked goal carries a preference (the `F` term stays the
  /// canonical one).
  bool get isEmpty => profiles.isEmpty;

  /// Builds the scorer of the picked goals.
  ///
  /// The ranges are computed over **the whole population** of the data
  /// package, so the same dish always gets the same score.
  factory GoalPreferenceScorer.forGoals({
    required UserGoals goals,
    required GoalProfiles goalProfiles,
    required List<Meal> meals,
    required MealScorer mealScorer,
  }) {
    final picked = <GoalProfile>[];
    for (final id in goals.orderedIds) {
      final profile = goalProfiles.goals[id];
      if (profile == null) continue;
      if (profile.preference == null) continue;
      picked.add(profile);
    }

    final values = <GoalPreferenceKind, List<double>>{};
    for (final meal in meals) {
      for (final profile in picked) {
        final value = valueOf(profile.preference!.kind, meal, mealScorer);
        if (value == null) continue;
        values.putIfAbsent(profile.preference!.kind, () => <double>[]).add(value);
      }
    }

    final scales = <GoalPreferenceKind, PreferenceScale>{};
    values.forEach((kind, list) {
      if (list.isEmpty) return;
      final sorted = List<double>.of(list)..sort();
      scales[kind] = PreferenceScale(sorted);
    });

    return GoalPreferenceScorer(profiles: picked, scales: scales);
  }

  /// The value of one kind for one dish (`null` when it cannot be computed).
  static double? valueOf(
    GoalPreferenceKind kind,
    Meal meal,
    MealScorer mealScorer,
  ) =>
      switch (kind) {
        GoalPreferenceKind.oilG => mealScorer.inferCookingMethod(meal).oilG,
        GoalPreferenceKind.sodiumMg => meal.nutrition.sodiumMg,
        GoalPreferenceKind.kcal => meal.nutrition.kcal,
        GoalPreferenceKind.fatDensity => meal.nutrition.kcal <= 0
            ? null
            : meal.nutrition.fatG / meal.nutrition.kcal,
      };

  /// The goal preference score of one dish (0..1, the higher the better).
  ///
  /// When several goals carry a preference the **highest** score is used —
  /// a dish that satisfies one goal well is not punished for the others.
  double? scoreOf(Meal meal, MealScorer mealScorer) {
    if (profiles.isEmpty) return null;
    double? best;
    for (final profile in profiles) {
      final preference = profile.preference!;
      final scale = scales[preference.kind];
      if (scale == null) continue;
      final value = valueOf(preference.kind, meal, mealScorer);
      if (value == null) continue;
      final normalised = scale.normalise(value);
      final score = switch (preference.direction) {
        GoalPreferenceDirection.lower => 1.0 - normalised,
      };
      if (best == null || score > best) best = score;
    }
    return best;
  }
}
