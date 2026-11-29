/// The "收藏" and "最近看過" pages (side drawer → 我的).
///
/// Both lists are stored **on this device only**: the app has no account, no
/// cloud sync and no server, and nothing is uploaded anywhere.  They survive
/// a restart of the app; a new phone starts with empty lists.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/recommendation/recommendation_engine.dart';
import '../app_scope.dart';
import '../app_state.dart';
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
      padding: const EdgeInsets.all(12),
      itemCount: items.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final item = items[index];
        return Card(
          child: ListTile(
            leading: LightBadge(light: item.score.light),
            title: Text(item.restaurant.nameZh),
            subtitle: Text(
              '${item.restaurant.genreZh}・${item.distanceM.round()} m',
              style: const TextStyle(fontSize: 12),
            ),
            trailing: const Icon(Icons.chevron_right, size: 18),
            onTap: () {
              Navigator.of(context).pushNamed(
                '/restaurant',
                arguments: item.restaurant.restaurantId,
              );
            },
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
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Icon(icon, size: 40, color: Colors.black38),
            const SizedBox(height: 10),
            Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 6),
            Text(
              hint,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }
}
