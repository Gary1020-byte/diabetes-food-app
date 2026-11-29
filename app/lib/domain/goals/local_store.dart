/// The **device side** storage of the app (no account, no cloud, no server).
///
/// The abstraction is the seam for the future database (the MVP document
/// specifies Drift／SQLite); the V1 minimal version writes the same data
/// through `shared_preferences` (key–value), so the UI does not have to
/// change when the storage moves to Drift.
///
/// Only four keys are written and **only** these four are deleted by
/// [clearAll]: nothing else on the device is touched.
library;

import 'package:shared_preferences/shared_preferences.dart';

import 'personal_weights.dart';
import 'user_goals.dart';

/// The local storage of the goals, the personal weights and the two lists.
abstract class LocalStore {
  /// The goals the user picked (an empty set when nothing is stored).
  Future<UserGoals> readGoals();

  /// Writes the goals.
  Future<void> writeGoals(UserGoals g);

  /// The derived personal weights (`null` when nothing is stored).
  Future<PersonalWeightProfile?> readPersonalWeights();

  /// Writes the derived personal weights.
  Future<void> writePersonalWeights(PersonalWeightProfile p);

  /// The ids of the favourite restaurants.
  Future<Set<String>> readFavourites();

  /// Writes the ids of the favourite restaurants.
  Future<void> writeFavourites(Set<String> ids);

  /// The ids of the recently seen restaurants (the newest first).
  Future<List<String>> readRecentlyViewed();

  /// Writes the ids of the recently seen restaurants.
  Future<void> writeRecentlyViewed(List<String> ids);

  /// Deletes **every** key of the app on this device (nothing else).
  Future<void> clearAll();
}

/// The [LocalStore] that writes through `shared_preferences`.
class PrefsLocalStore implements LocalStore {
  /// The key of the picked goals.
  static const String goalsKey = 'nutriaccess.goals';

  /// The key of the derived personal weights.
  static const String personalWeightsKey = 'nutriaccess.personal_weights';

  /// The key of the favourite restaurants.
  static const String favouritesKey = 'nutriaccess.favourites';

  /// The key of the recently seen restaurants.
  static const String recentlyViewedKey = 'nutriaccess.recently_viewed';

  /// The preferences the store writes into.
  final SharedPreferences prefs;

  /// Creates a [PrefsLocalStore].
  PrefsLocalStore(this.prefs);

  @override
  Future<UserGoals> readGoals() async =>
      UserGoals.decode(prefs.getString(goalsKey));

  @override
  Future<void> writeGoals(UserGoals g) async {
    await prefs.setString(goalsKey, g.encode());
  }

  @override
  Future<PersonalWeightProfile?> readPersonalWeights() async =>
      PersonalWeightProfile.decode(prefs.getString(personalWeightsKey));

  @override
  Future<void> writePersonalWeights(PersonalWeightProfile p) async {
    await prefs.setString(personalWeightsKey, p.encode());
  }

  @override
  Future<Set<String>> readFavourites() async =>
      <String>{...?prefs.getStringList(favouritesKey)};

  @override
  Future<void> writeFavourites(Set<String> ids) async {
    await prefs.setStringList(favouritesKey, ids.toList(growable: false));
  }

  @override
  Future<List<String>> readRecentlyViewed() async =>
      prefs.getStringList(recentlyViewedKey) ?? const <String>[];

  @override
  Future<void> writeRecentlyViewed(List<String> ids) async {
    await prefs.setStringList(recentlyViewedKey, ids);
  }

  @override
  Future<void> clearAll() async {
    await prefs.remove(goalsKey);
    await prefs.remove(personalWeightsKey);
    await prefs.remove(favouritesKey);
    await prefs.remove(recentlyViewedKey);
  }
}
