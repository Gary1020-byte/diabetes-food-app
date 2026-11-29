/// The restaurant detail (screen 3 of the MVP).
///
/// The dish list is sorted by score (the best first); tapping a dish opens
/// the dish detail with the five dimension bars.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/models/models.dart';
import '../../domain/scoring/light_level.dart';
import '../../domain/scoring/meal_scorer.dart';
import '../../domain/scoring/restaurant_scorer.dart';
import '../app_scope.dart';
import '../widgets/dimension_bars.dart';
import '../widgets/light_badge.dart';
import '../widgets/weights_notice.dart';

/// The detail of one restaurant.
class RestaurantDetailScreen extends StatelessWidget {
  /// The id of the restaurant.
  final String restaurantId;

  /// Creates a [RestaurantDetailScreen].
  const RestaurantDetailScreen({super.key, required this.restaurantId});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final restaurant = state.restaurantOf(restaurantId);
    if (restaurant == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('餐廳詳情')),
        body: const Center(child: Text('找不到這間餐廳')),
      );
    }
    final dishes = state.dishesOf(restaurant);
    final scored = state.result?.restaurants
        .where((item) => item.restaurant.restaurantId == restaurantId)
        .toList();
    final overall = scored?.isNotEmpty == true ? scored!.first : null;
    final distance = overall?.distanceM;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: <Widget>[
            Text(
              restaurant.nameZh,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
            ),
            Text(
              '${restaurant.genreZh}・${restaurant.priceTier == null ? '無價位' : '\$' * restaurant.priceTier!}'
              '${distance == null ? '' : '・${distance.round()} m'}',
              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w400),
            ),
          ],
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '收藏',
            icon: Icon(
              state.favourites.contains(restaurantId) ? Icons.star : Icons.star_border,
            ),
            onPressed: () => state.toggleFavourite(restaurantId),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 12, 12, 28),
        children: <Widget>[
          _OverallCard(
            restaurant: restaurant,
            dishes: dishes,
            score: overall?.score,
          ),
          const SizedBox(height: 10),
          _InfoCard(restaurant: restaurant, distance: distance),
          const SizedBox(height: 14),
          const Text(
            '菜色',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          if (dishes.isEmpty)
            const Card(
              child: Padding(
                padding: EdgeInsets.all(14),
                child: Text('店內沒有可用的菜色模板（資料不足）'),
              ),
            )
          else
            for (final dish in dishes)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: _DishTile(dish: dish),
              ),
          const SizedBox(height: 6),
          WeightsNotice(config: state.config),
          const SizedBox(height: 6),
          Text(
            state.personalProfile == null
                ? '燈號依預設權重計算（尚未勾選任何目標）。'
                : '燈號依你的目標：${state.goals.orderedIds.map((id) => state.goalProfiles.goals[id]?.label ?? id).join('、')}'
                    ' 推導的權重計算 — ${state.personalProfile!.uiSource}',
            style: const TextStyle(fontSize: 11, color: Colors.black54, height: 1.4),
          ),
          const SizedBox(height: 8),
          const EstimateDisclaimer(
            text: '數字是估計範圍，僅供參考；份量與營養為型別推論的推估值，'
                '不是店家實際菜單或實際份量。',
          ),
          const SizedBox(height: 6),
          Text(
            dishes.isEmpty
                ? ''
                : '菜色來源：${dishes.first.provenanceNote}',
            style: const TextStyle(fontSize: 11, color: Colors.black45),
          ),
        ],
      ),
    );
  }
}

/// The card with the overall traffic light of the restaurant.
class _OverallCard extends StatelessWidget {
  final Restaurant restaurant;
  final List<DishScore> dishes;
  final RestaurantScore? score;

  const _OverallCard({required this.restaurant, required this.dishes, required this.score});

  @override
  Widget build(BuildContext context) {
    final light = score?.light;
    final summary = score?.summaryText ?? '尚無整體評分';
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                if (light != null) LightBadge(light: light, bordered: true, fontSize: 15),
                const Spacer(),
                if (score?.compositeScore != null)
                  Text(
                    '整體分數 ${score!.compositeScore}',
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              _summaryLine(),
              style: const TextStyle(fontSize: 13, height: 1.4),
            ),
            const SizedBox(height: 4),
            Text(
              summary,
              style: const TextStyle(fontSize: 11, color: Colors.black54),
            ),
          ],
        ),
      ),
    );
  }

  String _summaryLine() {
    final usable = dishes.where((dish) => dish.compositeScore != null).toList();
    if (usable.isEmpty) return '店內無可用菜色資料（資料不足）';
    var suitable = 0;
    var caution = 0;
    var eatLess = 0;
    for (final dish in usable) {
      switch (dish.light.kind) {
        case LightLevelKind.suitable:
          suitable++;
        case LightLevelKind.caution:
          caution++;
        case LightLevelKind.eatLess:
          eatLess++;
        case LightLevelKind.unknown:
        case LightLevelKind.unresolved:
          break;
      }
    }
    final parts = <String>[];
    if (suitable > 0) parts.add('$suitable 道適合（綠燈）');
    if (caution > 0) parts.add('$caution 道留意（黃燈）');
    if (eatLess > 0) parts.add('$eatLess 道少吃（紅燈）');
    if (parts.isEmpty) return '店內無可用菜色資料（資料不足）';
    return '這家有 ${parts.join('、')}。';
  }
}

/// The card with the information of the restaurant.
class _InfoCard extends StatelessWidget {
  final Restaurant restaurant;
  final double? distance;

  const _InfoCard({required this.restaurant, required this.distance});

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            _row('區域', restaurant.area),
            _row('種類', restaurant.genreZh),
            _row(
              '價位',
              restaurant.priceTier == null
                  ? '無價位資料（上游未提供，不是 0）'
                  : '${restaurant.priceTier} 級（NTUFOOD 級距，不是金額）',
            ),
            _row('距離', distance == null ? '—' : '約 ${distance!.round()} m'),
            _row(
              '地址',
              '來源資料（NTUFOOD）未提供地址欄位，只有區域：${restaurant.area}',
            ),
            const SizedBox(height: 6),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    restaurant.googleMapsUrl,
                    style: const TextStyle(fontSize: 10, color: Colors.black54),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                TextButton.icon(
                  icon: const Icon(Icons.open_in_new, size: 15),
                  label: const Text('開 Google Maps'),
                  onPressed: () => _openMap(context, restaurant.googleMapsUrl),
                ),
                IconButton(
                  tooltip: '複製連結',
                  icon: const Icon(Icons.copy, size: 16),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: restaurant.googleMapsUrl));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已複製 Google Maps 連結')),
                    );
                  },
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 48,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openMap(BuildContext context, String url) async {
    final uri = Uri.parse(url);
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!launched && context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('無法開啟瀏覽器：$url')),
      );
    }
  }
}

/// One dish of the restaurant (the list is sorted by score).
class _DishTile extends StatelessWidget {
  final DishScore dish;

  const _DishTile({required this.dish});

  @override
  Widget build(BuildContext context) {
    final carbs = dish.dimensions.carbsG;
    final range = dish.carbRange;
    return Card(
      child: InkWell(
        onTap: () => _openDish(context),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
          child: Row(
            children: <Widget>[
              LightDot(light: dish.light),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Text(
                      dish.mealNameZh,
                      style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      carbs == null
                          ? '碳水資料不足'
                          : '碳水 ${range.describe('g')}'
                              '${range.isRange ? '' : '（約 ${carbs.round()} g）'}',
                      style: const TextStyle(fontSize: 11, color: Colors.black87),
                    ),
                  ],
                ),
              ),
              if (dish.compositeScore != null)
                Text(
                  '${dish.compositeScore}',
                  style: const TextStyle(fontSize: 12, color: Colors.black54),
                ),
              const SizedBox(width: 6),
              LightBadge(light: dish.light),
            ],
          ),
        ),
      ),
    );
  }

  void _openDish(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => DishDetailSheet(dish: dish),
    );
  }
}

/// The detail of one dish: the five dimensions with their bars.
class DishDetailSheet extends StatelessWidget {
  /// The dish.
  final DishScore dish;

  /// Creates a [DishDetailSheet].
  const DishDetailSheet({super.key, required this.dish});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.72,
        maxChildSize: 0.94,
        builder: (context, controller) => ListView(
          controller: controller,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    dish.mealNameZh,
                    style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                  ),
                ),
                LightBadge(light: dish.light, bordered: true),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              dish.compositeScore == null
                  ? '此菜色資料不足，不評分'
                  : '加權分數 ${dish.compositeScore}（${dish.coverageLabel}）',
              style: const TextStyle(fontSize: 12, color: Colors.black54),
            ),
            if (dish.degraded)
              const Padding(
                padding: EdgeInsets.only(top: 6),
                child: Text(
                  '降級評分：缺少維度（GI），已以可評估維度重新正規化計分。',
                  style: TextStyle(fontSize: 12, color: Color(0xFFB26A00)),
                ),
              ),
            const Divider(height: 20),
            const Text(
              '五個維度',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            DishDimensionBars(score: dish),
            const Divider(height: 20),
            const Text(
              '估計範圍與來源',
              style: TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 6),
            Text(
              '每餐醣類：${dish.carbRange.describe('g')}'
              '${dish.carbRange.isRange ? '（設定檔分段區間）' : ''}',
              style: const TextStyle(fontSize: 12),
            ),
            Text(
              '熱量：約 ${dish.nutrition.kcal.round()} kcal',
              style: const TextStyle(fontSize: 12),
            ),
            Text(
              '鈉：約 ${dish.nutrition.sodiumMg.round()} mg',
              style: const TextStyle(fontSize: 12),
            ),
            const SizedBox(height: 8),
            for (final entry in dish.dimensionProvenance.entries)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    SizedBox(
                      width: 68,
                      child: Text(
                        dimensionLabelsZh[entry.key] ?? entry.key.name,
                        style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '來源：${entry.value.source?.wire ?? '無'}／'
                            '可信度：${entry.value.confidence.wire}／${entry.value.badgeZh}',
                            style: const TextStyle(fontSize: 11, color: Colors.black87),
                          ),
                          Text(
                            entry.value.note,
                            style: const TextStyle(fontSize: 11, color: Colors.black54),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 10),
            const EstimateDisclaimer(
              text: '數字是估計範圍，僅供參考。份量與營養為型別推論的推估值，'
                  '不是店家實際菜單；GI 資料不足，此評分以可評估維度計算。',
            ),
          ],
        ),
      ),
    );
  }
}
