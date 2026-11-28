/// The filter conditions of the map and the list (screen 5 of the MVP).
///
/// The filter is a **hard condition**: what is filtered out does not appear on
/// the map or in the list, and it is unrelated to the ranking score.
library;

import '../scoring/light_level.dart';

/// The four distance steps of the filter slider.
enum DistanceRange {
  /// 500 metres.
  m500(500),

  /// 1 kilometre.
  m1000(1000),

  /// 2 kilometres.
  m2000(2000),

  /// 5 kilometres.
  m5000(5000);

  /// Creates a [DistanceRange].
  const DistanceRange(this.meters);

  /// The radius in metres.
  final int meters;

  /// The Chinese label.
  String get labelZh => meters < 1000 ? '$meters 公尺' : '${meters ~/ 1000} 公里';

  /// The default range (1 km).
  static const DistanceRange defaultRange = DistanceRange.m1000;

  /// The range of a radius in metres (`null` when it is not a step).
  static DistanceRange? fromMeters(int meters) {
    for (final range in DistanceRange.values) {
      if (range.meters == meters) return range;
    }
    return null;
  }
}

/// The filter state shared by the map and the list.
class FilterState {
  /// The maximum distance.
  final DistanceRange distance;

  /// The selected price tiers (1..5) — never empty.
  final Set<int> priceTiers;

  /// The selected genres — never empty.
  final Set<String> genres;

  /// The selected traffic lights — never empty.
  final Set<LightLevelKind> lightLevels;

  /// Creates a [FilterState].
  const FilterState({
    required this.distance,
    required this.priceTiers,
    required this.genres,
    required this.lightLevels,
  });

  /// The initial state: 1 km, every price tier, every genre, every light.
  static FilterState initial(List<String> allGenres) => FilterState(
        distance: DistanceRange.defaultRange,
        priceTiers: const <int>{1, 2, 3, 4, 5},
        genres: allGenres.toSet(),
        lightLevels: const <LightLevelKind>{
          LightLevelKind.suitable,
          LightLevelKind.caution,
          LightLevelKind.eatLess,
        },
      );

  /// Copies the state with the given fields replaced.
  FilterState copyWith({
    DistanceRange? distance,
    Set<int>? priceTiers,
    Set<String>? genres,
    Set<LightLevelKind>? lightLevels,
  }) {
    return FilterState(
      distance: distance ?? this.distance,
      priceTiers: priceTiers == null ? this.priceTiers : (priceTiers.isEmpty ? this.priceTiers : Set<int>.of(priceTiers)),
      genres: genres == null ? this.genres : (genres.isEmpty ? this.genres : Set<String>.of(genres)),
      lightLevels: lightLevels == null
          ? this.lightLevels
          : (lightLevels.isEmpty ? this.lightLevels : Set<LightLevelKind>.of(lightLevels)),
    );
  }

  /// A JSON friendly representation (written to the recommendation log).
  Map<String, Object?> toJson() => <String, Object?>{
        'distanceM': distance.meters,
        'priceTiers': (priceTiers.toList()..sort()),
        'genres': (genres.toList()..sort()),
        'lightLevels': lightLevels.map((level) => level.name).toList()..sort(),
      };
}
