/// The restaurant detail (screen 3 of the MVP).
///
/// The dish list is sorted by score (the best first); the chevron of a dish
/// expands the five dimension bars in place and the dish itself opens the
/// dish sheet with the sources of every number.
///
/// The look follows the design system (contract §1–§7): the warm off-white
/// ground, white cards with the 20px radius and the soft card shadow, the
/// display/body type scale.  The traffic light keeps its functional palette
/// (colour **and** text, never a bare colour) and the vermilion of the brand
/// stays reserved for the focus ring and the honesty banner.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../domain/models/models.dart';
import '../../domain/scoring/light_level.dart';
import '../../domain/scoring/meal_scorer.dart';
import '../../domain/scoring/restaurant_scorer.dart';
import '../app_scope.dart';
import '../theme.dart';
import '../widgets/cta_button.dart';
import '../widgets/dimension_bars.dart';
import '../widgets/light_badge.dart';
import '../widgets/weights_notice.dart';
import 'phfai_screen.dart';

/// The detail of one restaurant.
class RestaurantDetailScreen extends StatefulWidget {
  /// The id of the restaurant.
  final String restaurantId;

  /// Creates a [RestaurantDetailScreen].
  const RestaurantDetailScreen({super.key, required this.restaurantId});

  @override
  State<RestaurantDetailScreen> createState() => _RestaurantDetailScreenState();
}

class _RestaurantDetailScreenState extends State<RestaurantDetailScreen> {
  /// The ids of the dishes whose dimension bars are expanded in place.
  final Set<String> _expanded = <String>{};

  void _toggle(String mealId) {
    setState(() {
      if (!_expanded.remove(mealId)) _expanded.add(mealId);
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final restaurant = state.restaurantOf(widget.restaurantId);
    if (restaurant == null) {
      return Scaffold(
        appBar: AppBar(title: const Text('餐廳詳情')),
        body: Center(
          child: Text(
            '找不到這間餐廳',
            style: DsType.body.copyWith(color: DsColors.inkSoft),
          ),
        ),
      );
    }
    final dishes = state.dishesOf(restaurant);
    final scored = state.result?.restaurants
        .where((item) => item.restaurant.restaurantId == widget.restaurantId)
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
              style: DsType.cardTitle.copyWith(color: DsColors.fg),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
            Text(
              '${restaurant.genreZh}・${restaurant.priceTier == null ? '無價位' : '\$' * restaurant.priceTier!}'
              '${distance == null ? '' : '・${distance.round()} m'}',
              style: DsType.note.copyWith(color: DsColors.inkSoft),
            ),
          ],
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: DsFocusRing(
              radius: DsRadii.pill,
              child: IconButton(
                tooltip: '收藏',
                icon: Icon(
                  state.favourites.contains(widget.restaurantId)
                      ? Icons.star
                      : Icons.star_border,
                ),
                onPressed: () => state.toggleFavourite(widget.restaurantId),
              ),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          DsSpacing.side,
          4,
          DsSpacing.side,
          DsSpacing.bottom,
        ),
        children: <Widget>[
          _OverallCard(
            restaurant: restaurant,
            dishes: dishes,
            score: overall?.score,
          ),
          const SizedBox(height: DsSpacing.gap),
          _InfoCard(restaurant: restaurant, distance: distance),
          const SizedBox(height: 18),
          Text(
            '菜色',
            style: DsType.feature.copyWith(color: DsColors.fg),
          ),
          const SizedBox(height: 8),
          if (dishes.isEmpty)
            _Card(
              child: Text(
                '店內沒有可用的菜色模板（資料不足）',
                style: DsType.body.copyWith(color: DsColors.inkSoft),
              ),
            )
          else
            for (final dish in dishes)
              _DishTile(
                dish: dish,
                expanded: _expanded.contains(dish.mealId),
                onToggle: () => _toggle(dish.mealId),
              ),
          const SizedBox(height: 8),
          WeightsNotice(config: state.config),
          const SizedBox(height: 6),
          Text(
            state.personalProfile == null
                ? '燈號依預設權重計算（尚未勾選任何目標）。'
                : '燈號依你的目標：${state.goalLabels.join('、')} 推導的權重計算 — '
                    '${state.personalSourceLabel}',
            style: DsType.fineprint.copyWith(color: DsColors.inkSoft),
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
            style: DsType.fineprint.copyWith(color: DsColors.muted),
          ),
          const SizedBox(height: 10),
          DsFocusRing(
            radius: DsRadii.pill,
            child: TextButton.icon(
              icon: const Icon(Icons.data_usage, size: 18),
              label: const Text('資料涵蓋（PHFAI）'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const PhfaiScreen()),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The card of the design system: white ground, 20px radius, hairline border
/// and the soft shadow of the contract (§7).
class _Card extends StatelessWidget {
  final Widget child;

  const _Card({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: DsCards.decoration,
      padding: const EdgeInsets.all(DsSpacing.inset),
      child: child,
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
    return _Card(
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
                  style: DsType.bodyBold.copyWith(color: DsColors.fg),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _summaryLine(),
            style: DsType.lead.copyWith(color: DsColors.fg),
          ),
          const SizedBox(height: 4),
          Text(
            summary,
            style: DsType.note.copyWith(color: DsColors.muted),
          ),
        ],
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
    return _Card(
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
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              Expanded(
                child: Text(
                  restaurant.googleMapsUrl,
                  style: DsType.fineprint.copyWith(color: DsColors.muted),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              DsFocusRing(
                radius: DsRadii.pill,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: DsColors.fg,
                    textStyle: DsType.feature,
                  ),
                  icon: const Icon(Icons.open_in_new, size: 15),
                  label: const Text('開 Google Maps'),
                  onPressed: () => _openMap(context, restaurant.googleMapsUrl),
                ),
              ),
              DsFocusRing(
                radius: DsRadii.pill,
                child: IconButton(
                  tooltip: '複製連結',
                  icon: const Icon(Icons.copy, size: 16, color: DsColors.fg),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: restaurant.googleMapsUrl));
                    if (!context.mounted) return;
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已複製 Google Maps 連結')),
                    );
                  },
                ),
              ),
            ],
          ),
        ],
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
              style: DsType.note.copyWith(color: DsColors.muted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: DsType.body.copyWith(color: DsColors.fg),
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
///
/// Tapping the dish expands the five dimension bars in place (the 「點一道菜
/// 展開維度長條」 of the design); the expanded part carries the link to the
/// sheet with the source and the confidence of every number.
///
/// The row itself carries **no** button of its own: a button inside the row
/// would turn the row into a group in the accessibility tree and the label of
/// the dish would be lost.
class _DishTile extends StatelessWidget {
  final DishScore dish;
  final bool expanded;
  final VoidCallback onToggle;

  const _DishTile({
    required this.dish,
    required this.expanded,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    final carbs = dish.dimensions.carbsG;
    final range = dish.carbRange;
    return Container(
      margin: const EdgeInsets.only(bottom: DsSpacing.gap),
      decoration: DsCards.decoration,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(DsRadii.md),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            InkWell(
              onTap: onToggle,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: LightDot(light: dish.light),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            dish.mealNameZh,
                            style: DsType.cardTitle.copyWith(color: DsColors.fg),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                          const SizedBox(height: 2),
                          Text(
                            carbs == null
                                ? '碳水資料不足'
                                : '碳水 ${range.describe('g')}',
                            style: DsType.note.copyWith(color: DsColors.inkSoft),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    if (dish.compositeScore != null)
                      Text(
                        '${dish.compositeScore}',
                        style: DsType.note.copyWith(color: DsColors.muted),
                      ),
                    const SizedBox(width: 8),
                    LightBadge(light: dish.light),
                    Icon(
                      expanded ? Icons.expand_less : Icons.expand_more,
                      size: 20,
                      color: DsColors.fg,
                    ),
                  ],
                ),
              ),
            ),
            AnimatedSize(
              duration: DsMotion.enter,
              curve: DsMotion.curve,
              alignment: Alignment.topCenter,
              child: expanded
                  ? Container(
                      width: double.infinity,
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Divider(height: 16),
                          DishDimensionBars(score: dish),
                          const SizedBox(height: 6),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: DsFocusRing(
                              radius: DsRadii.pill,
                              child: TextButton.icon(
                                style: TextButton.styleFrom(
                                  foregroundColor: DsColors.fg,
                                  textStyle: DsType.feature,
                                ),
                                icon: const Icon(Icons.info_outline, size: 16),
                                label: const Text('完整資料（來源與可信度）'),
                                onPressed: () => _openDish(context),
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  : const SizedBox(width: double.infinity),
            ),
          ],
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
          padding: const EdgeInsets.fromLTRB(
            DsSpacing.side,
            0,
            DsSpacing.side,
            DsSpacing.gap,
          ),
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    dish.mealNameZh,
                    style: DsType.sheetTitle.copyWith(color: DsColors.fg),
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
              style: DsType.note.copyWith(color: DsColors.muted),
            ),
            if (dish.degraded)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  '降級評分：缺少維度（GI），已以可評估維度重新正規化計分。',
                  style: DsType.body.copyWith(color: DsLight.caution),
                ),
              ),
            const Divider(height: 20),
            Text(
              '五個維度',
              style: DsType.feature.copyWith(color: DsColors.fg),
            ),
            const SizedBox(height: 4),
            DishDimensionBars(score: dish),
            const Divider(height: 20),
            Text(
              '估計範圍與來源',
              style: DsType.feature.copyWith(color: DsColors.fg),
            ),
            const SizedBox(height: 6),
            Text(
              '每餐醣類：${dish.carbRange.describe('g')}'
              '${dish.carbRange.isRange ? '（設定檔分段區間）' : ''}',
              style: DsType.body.copyWith(color: DsColors.fg),
            ),
            Text(
              '熱量：約 ${dish.nutrition.kcal.round()} kcal',
              style: DsType.body.copyWith(color: DsColors.fg),
            ),
            Text(
              '鈉：約 ${dish.nutrition.sodiumMg.round()} mg',
              style: DsType.body.copyWith(color: DsColors.fg),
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
                        style: DsType.bodyBold.copyWith(color: DsColors.fg),
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          Text(
                            '來源：${entry.value.source?.wire ?? '無'}／'
                            '可信度：${entry.value.confidence.wire}／${entry.value.badgeZh}',
                            style:
                                DsType.note.copyWith(color: DsColors.inkSoft),
                          ),
                          Text(
                            entry.value.note,
                            style: DsType.fineprint.copyWith(color: DsColors.muted),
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
