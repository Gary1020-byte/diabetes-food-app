/// The geographic index: distances, radius queries and the life circle.
///
/// V1 has 176 restaurants and 93 dish templates, so a linear scan is enough —
/// no spatial index is needed.
library;

import 'dart:math' as math;

import '../models/models.dart';

/// The mean earth radius used by the haversine formula.
const double earthRadiusM = 6371008.8;

/// Distances and radius queries over the collected restaurants and dishes.
class GeoIndex {
  /// All restaurants.
  final List<Restaurant> restaurants;

  /// All dish templates.
  final List<Meal> meals;

  /// Creates a [GeoIndex].
  GeoIndex(this.restaurants, this.meals);

  /// The haversine distance between two points (metres).
  double distanceMeters(LatLng a, LatLng b) {
    final phi1 = a.lat * math.pi / 180;
    final phi2 = b.lat * math.pi / 180;
    final dPhi = phi2 - phi1;
    final dLambda = (b.lng - a.lng) * math.pi / 180;
    final sinHalfPhi = math.sin(dPhi / 2);
    final sinHalfLambda = math.sin(dLambda / 2);
    final h = sinHalfPhi * sinHalfPhi + math.cos(phi1) * math.cos(phi2) * sinHalfLambda * sinHalfLambda;
    return 2 * earthRadiusM * math.asin(math.sqrt(h));
  }

  /// The restaurants within [radiusMeters] of [origin], nearest first.
  List<Restaurant> withinRadius(LatLng origin, int radiusMeters) {
    final result = <Restaurant>[];
    for (final restaurant in restaurants) {
      if (distanceMeters(origin, restaurant.position) <= radiusMeters) {
        result.add(restaurant);
      }
    }
    result.sort((a, b) {
      final byDistance = distanceMeters(origin, a.position).compareTo(distanceMeters(origin, b.position));
      return byDistance != 0 ? byDistance : a.restaurantId.compareTo(b.restaurantId);
    });
    return result;
  }

  /// The [k] nearest restaurants of [origin].
  List<Restaurant> nearest(LatLng origin, int k) {
    final sorted = List<Restaurant>.of(restaurants)
      ..sort((a, b) {
        final byDistance = distanceMeters(origin, a.position).compareTo(distanceMeters(origin, b.position));
        return byDistance != 0 ? byDistance : a.restaurantId.compareTo(b.restaurantId);
      });
    return sorted.take(k).toList();
  }

  /// The dish templates that are collected inside the life circle of [origin].
  ///
  /// A dish linked to a restaurant counts when that restaurant is inside the
  /// circle; a genre level template counts **once**, through the nearest
  /// restaurant of the same genre.
  List<Meal> mealsWithinRadius(LatLng origin, int radiusMeters) {
    final within = <Restaurant>[];
    for (final restaurant in restaurants) {
      if (distanceMeters(origin, restaurant.position) <= radiusMeters) {
        within.add(restaurant);
      }
    }
    final nearestByGenre = <String, Restaurant>{};
    for (final restaurant in within) {
      final current = nearestByGenre[restaurant.genre];
      if (current == null ||
          distanceMeters(origin, restaurant.position) <
              distanceMeters(origin, current.position)) {
        nearestByGenre[restaurant.genre] = restaurant;
      }
    }

    final result = <Meal>[];
    for (final meal in meals) {
      final restaurantId = meal.restaurantId;
      if (restaurantId != null) {
        final linked = within.where((restaurant) => restaurant.restaurantId == restaurantId);
        if (linked.isNotEmpty) result.add(meal);
        continue;
      }
      if (nearestByGenre.containsKey(meal.genre)) result.add(meal);
    }
    return result;
  }
}
