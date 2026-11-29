/// The "收藏" and "最近看過" pages (side drawer → 我的).
///
/// Both lists are stored **on this device only**: the app has no account, no
/// cloud sync and no server, and nothing is uploaded anywhere.  They survive
/// a restart of the app; a new phone starts with empty lists.
///
/// The look follows the design system: white cards with the 20px radius and
/// the soft card shadow, the traffic light always as **colour + text + icon**
/// (the badge of B1) and the chevron in ink.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/recommendation/recommendation_engine.dart';
import '../app_scope.dart';
import '../app_state.dart';
import '../theme.dart';
import '../widgets/cta_button.dart';
import '../widgets/light_badge.dart';

/// The favourites page.
class FavouritesScreen extends StatelessWidget {
  /// Creates a [FavouritesScreen].
  const FavouritesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final items = _itemsOf(state, state.favourites.toList());
    return Scaffold(
      appBar: AppBar(title: const Text('收藏')),
      body: items.isEmpty
          ? const _EmptyHint(
              icon: Icons.star_border,
              title: '還沒有收藏',
              hint: '在餐廳詳情頁右上角按星星即可收藏。'
                  '收藏只存在這支手機（不需帳號、不上傳、不連後端）；'
                  '換手機不會保留。',
            )
          : _RestaurantList(items: items),
    );
  }
}

/// The recently seen page.
class RecentScreen extends StatelessWidget {
  /// Creates a [RecentScreen].
  const RecentScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final items = _itemsOf(state, state.recentlyViewed);
    return Scaffold(
      appBar: AppBar(title: const Text('最近看過')),
      body: items.isEmpty
          ? const _EmptyHint(
              icon: Icons.history,
              title: '還沒有看過任何餐廳',
              hint: '從地圖或列表點進餐廳詳情後，這裡會顯示最近看過的店。',
            )
          : _RestaurantList(items: items),
    );
  }
}

List<ScoredRestaurant> _itemsOf(AppState state, List<String> ids) {
  final all = state.result?.restaurants ?? const <ScoredRestaurant>[];
  final byId = <String, ScoredRestaurant>{
    for (final item in all) item.restaurant.restaurantId: item,
  };
  final items = <ScoredRestaurant>[];
  for (final id in ids) {
    final item = byId[id];
    if (item != null) items.add(item);
  }
  return items;
}

class _RestaurantList extends StatelessWidget {
  final List<ScoredRestaurant> items;

  const _RestaurantList({required this.items});

  @override
  Widget build(BuildContext context) {
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(
        DsSpacing.side,
        8,
        DsSpacing.side,
        DsSpacing.bottom,
      ),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 12),
      itemBuilder: (context, index) {
        final item = items[index];
        return DsFocusRing(
          radius: DsRadii.md,
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: () {
                Navigator.of(context).pushNamed(
                  '/restaurant',
                  arguments: item.restaurant.restaurantId,
                );
              },
              borderRadius: BorderRadius.circular(DsRadii.md),
              child: Container(
                decoration: DsCards.decoration,
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
                child: Row(
                  children: <Widget>[
                    LightBadge(light: item.score.light),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            item.restaurant.nameZh,
                            style: DsType.bodyBold.copyWith(color: DsColors.fg),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${item.restaurant.genreZh}・${item.distanceM.round()} m',
                            style: DsType.note.copyWith(color: DsColors.muted),
                          ),
                        ],
                      ),
                    ),
                    const Icon(
                      Icons.chevron_right,
                      size: 18,
                      color: DsColors.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _EmptyHint extends StatelessWidget {
  final IconData icon;
  final String title;
  final String hint;

  const _EmptyHint({required this.icon, required this.title, required this.hint});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(DsSpacing.side),
        child: Container(
          width: double.infinity,
          decoration: DsCards.decoration,
          padding: const EdgeInsets.all(DsSpacing.inset),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              // The one vermilion object of the page: a round icon mark
              // (contract §7 `.feature`: a 30px vermilion round icon).
              Container(
                width: 44,
                height: 44,
                decoration: const BoxDecoration(
                  color: DsColors.accent,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 22, color: DsColors.onWhite),
              ),
              const SizedBox(height: 12),
              Text(
                title,
                style: DsType.cardTitle.copyWith(color: DsColors.fg),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                hint,
                style: DsType.note.copyWith(color: DsColors.muted),
                textAlign: TextAlign.center,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
