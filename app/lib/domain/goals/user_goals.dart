/// The goals the user picked — the **user layer** of the personalisation.
///
/// The set holds the goal ids of `config/goal_profiles.yaml`
/// (`less_oil`, `less_salt`, …).  The insertion order is kept so that the
/// source string of the derived weights and the UI always read the same way.
library;

import 'dart:convert';

/// The goals the user picked (an empty set = the canonical weights).
class UserGoals {
  /// The picked goal ids, in the order the user picked them.
  final Set<String> goalIds;

  /// Creates a [UserGoals] from a set of ids.
  const UserGoals(this.goalIds);

  /// No goal at all — the app then uses the canonical weights.
  const UserGoals.empty() : goalIds = const <String>{};

  /// True when nothing is picked.
  bool get isEmpty => goalIds.isEmpty;

  /// The number of picked goals.
  int get length => goalIds.length;

  /// The picked ids, in order.
  List<String> get orderedIds => goalIds.toList(growable: false);

  /// True when the goal [goalId] is picked.
  bool contains(String goalId) => goalIds.contains(goalId);

  /// Adds or removes [goalId] and returns the new set.
  UserGoals toggle(String goalId) {
    final next = <String>{...goalIds};
    if (!next.remove(goalId)) next.add(goalId);
    return UserGoals(next);
  }

  /// Replaces the picked goals with [ids] (keeping their order).
  UserGoals withGoals(Iterable<String> ids) => UserGoals(<String>{...ids});

  /// A JSON friendly representation (the order is kept).
  List<String> toJson() => orderedIds;

  /// Reads the representation written by [toJson].
  static UserGoals fromJson(Object? value) {
    if (value is! List) return const UserGoals.empty();
    return UserGoals(<String>{
      for (final item in value) if (item != null) item.toString(),
    });
  }

  /// Reads the representation written by [toJson] (a JSON string).
  static UserGoals decode(String? text) {
    if (text == null || text.isEmpty) return const UserGoals.empty();
    try {
      return fromJson(jsonDecode(text));
    } on FormatException {
      return const UserGoals.empty();
    }
  }

  /// The representation written by [toJson] (a JSON string).
  String encode() => jsonEncode(toJson());
}
