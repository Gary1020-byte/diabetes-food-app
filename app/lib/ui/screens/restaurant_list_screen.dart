/// The restaurant list (screen 2 of the MVP).
///
/// Every row shows the name, the genre and the price tier, the distance, the
/// traffic light (dot **and** text) and the most recommended dish.
///
/// The look follows the design system (contract §1–§7): the warm off-white
/// ground, white cards with the 20px radius and the soft card shadow, the
/// display/body type scale and the pill-shaped sort switch.  The sort switch
/// is the only vermilion object of the screen (the 2px ring of the selected
/// segment); the traffic light keeps its own functional palette.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/recommendation/recommendation_engine.dart';
import '../app_scope.dart';
import '../app_state.dart';
import '../theme.dart';
import '../widgets/cta_button.dart';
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
        title: const Text('餐廳'),
        actions: <Widget>[
          _SortSwitch(
            sort: state.sort,
            onChanged: state.updateSort,
          ),
        ],
      ),
      body: restaurants.isEmpty
          ? const _EmptyList()
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(
                DsSpacing.side,
                4,
                DsSpacing.side,
                DsSpacing.bottom,
              ),
              itemCount: restaurants.length + 1,
              separatorBuilder: (_, _) => const SizedBox(height: DsSpacing.gap),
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

/// The switch between the two sort orders (distance / score).
///
/// It is the segmented control of the contract: a 999px capsule with a
/// hairline border; the selected segment is printed in ink and carries the
/// 2px vermilion ring (the only vermilion object of the screen).
class _SortSwitch extends StatelessWidget {
  final RestaurantSort sort;
  final ValueChanged<RestaurantSort> onChanged;

  const _SortSwitch({required this.sort, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(right: 12),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: DsColors.surface,
        borderRadius: BorderRadius.circular(DsRadii.pill),
        border: Border.all(color: DsColors.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: <Widget>[
          _SortSegment(
            label: '距離',
            selected: sort == RestaurantSort.distance,
            onTap: () => onChanged(RestaurantSort.distance),
          ),
          _SortSegment(
            label: '分數',
            selected: sort == RestaurantSort.score,
            onTap: () => onChanged(RestaurantSort.score),
          ),
        ],
      ),
    );
  }
}

/// One segment of the sort switch.
class _SortSegment extends StatelessWidget {
  final String label;
  final bool selected;
  final VoidCallback onTap;

  const _SortSegment({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return DsFocusRing(
      radius: DsRadii.pill,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(DsRadii.pill),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: selected ? DsColors.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(DsRadii.pill),
              border: selected
                  ? Border.all(color: DsColors.accent, width: 2)
                  : null,
            ),
            child: Text(
              label,
              style: DsType.feature.copyWith(
                color: selected ? DsColors.fg : DsColors.inkSoft,
              ),
            ),
          ),
        ),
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
    return Container(
      decoration: DsCards.decoration,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(DsRadii.md),
        clipBehavior: Clip.antiAlias,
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
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: LightDot(light: item.score.light),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: <Widget>[
                      Text(
                        restaurant.nameZh,
                        style: DsType.cardTitle.copyWith(color: DsColors.fg),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${restaurant.genreZh} $price・${item.distanceM.round()} m',
                        style: DsType.note.copyWith(color: DsColors.inkSoft),
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: <Widget>[
                          LightBadge(light: item.score.light),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              item.topDish == null
                                  ? '店內無可用菜色資料（資料不足）'
                                  : '最推薦：${item.topDish!.mealNameZh}',
                              style: DsType.body.copyWith(color: DsColors.fg),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 6),
                const Icon(Icons.chevron_right, size: 18, color: DsColors.muted),
              ],
            ),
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
        padding: const EdgeInsets.all(DsSpacing.side),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            const Icon(Icons.search_off, size: 40, color: DsColors.muted),
            const SizedBox(height: 10),
            Text(
              '目前篩選條件下沒有餐廳',
              style: DsType.feature.copyWith(color: DsColors.fg),
            ),
            const SizedBox(height: 6),
            Text(
              '範圍：${state.filter.distance.labelZh}｜'
              '價位 ${state.filter.priceTiers.length}/5 級｜'
              '種類 ${state.filter.genres.length} 種｜'
              '燈號 ${state.filter.lightLevels.length}/3',
              style: DsType.note.copyWith(color: DsColors.muted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              '請放寬距離、價位、種類或燈號條件。',
              style: DsType.note.copyWith(color: DsColors.muted),
            ),
          ],
        ),
      ),
    );
  }
}
