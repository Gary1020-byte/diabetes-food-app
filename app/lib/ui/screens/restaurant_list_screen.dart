/// The restaurant list (screen 2 of the MVP).
///
/// Every row shows the name, the genre and the price tier, the distance, the
/// traffic light (dot **and** text) and the most recommended dish.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/recommendation/recommendation_engine.dart';
import '../app_scope.dart';
import '../app_state.dart';
import '../widgets/light_badge.dart';
import '../widgets/weights_notice.dart';
import 'restaurant_detail_screen.dart';

/// The restaurant list screen.
class RestaurantListScreen extends StatelessWidget {
  /// Creates a [RestaurantListScreen].
  const RestaurantListScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final restaurants = state.visibleRestaurants;

    return Scaffold(
      appBar: AppBar(
        title: const Text('餐廳列表'),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: SegmentedButton<RestaurantSort>(
              style: const ButtonStyle(visualDensity: VisualDensity.compact),
              showSelectedIcon: false,
              segments: const <ButtonSegment<RestaurantSort>>[
                ButtonSegment<RestaurantSort>(
                  value: RestaurantSort.distance,
                  label: Text('距離'),
                ),
                ButtonSegment<RestaurantSort>(
                  value: RestaurantSort.score,
                  label: Text('分數'),
                ),
              ],
              selected: <RestaurantSort>{state.sort},
              onSelectionChanged: (selection) => state.updateSort(selection.first),
            ),
          ),
        ],
      ),
      body: restaurants.isEmpty
          ? const _EmptyList()
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 24),
              itemCount: restaurants.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                if (index == restaurants.length) {
                  return Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        WeightsNotice(config: state.config),
                        const SizedBox(height: 8),
                        const EstimateDisclaimer(
                          text: '所有數字都是估計值，僅供參考；菜色為依店家名稱與型別推論的代表性餐點，'
                              '不是店家實際菜單。',
                        ),
                      ],
                    ),
                  );
                }
                return _RestaurantRow(item: restaurants[index]);
              },
            ),
    );
  }
}

class _RestaurantRow extends StatelessWidget {
  final ScoredRestaurant item;

  const _RestaurantRow({required this.item});

  @override
  Widget build(BuildContext context) {
    final restaurant = item.restaurant;
    final price = item.priceTier == null ? '無價位資料' : '\$' * item.priceTier!;
    return Card(
      child: InkWell(
        onTap: () {
          AppScope.read(context).markViewed(restaurant.restaurantId);
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => RestaurantDetailScreen(restaurantId: restaurant.restaurantId),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Padding(
                padding: const EdgeInsets.only(top: 3),
                child: LightDot(light: item.score.light),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      restaurant.nameZh,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      '${restaurant.genreZh} $price・${item.distanceM.round()} m',
                      style: const TextStyle(fontSize: 12, color: Colors.black87),
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: <Widget>[
                        LightBadge(light: item.score.light),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            item.topDish == null
                                ? '店內無可用菜色資料（資料不足）'
                                : '最推薦：${item.topDish!.mealNameZh}',
                            style: const TextStyle(fontSize: 12),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right, size: 18, color: Colors.black38),
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyList extends StatelessWidget {
  const _EmptyList();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Icon(Icons.search_off, size: 40, color: Colors.black38),
            const SizedBox(height: 10),
            const Text(
              '目前篩選條件下沒有餐廳',
              style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 6),
            Text(
              '範圍：${state.filter.distance.labelZh}｜'
              '價位 ${state.filter.priceTiers.length}/5 級｜'
              '種類 ${state.filter.genres.length} 種｜'
              '燈號 ${state.filter.lightLevels.length}/3',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            const Text(
              '請放寬距離、價位、種類或燈號條件。',
              style: TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }
}
