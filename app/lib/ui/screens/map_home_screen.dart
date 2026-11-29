/// The map home screen (screen 1 of the MVP).
///
/// The layout follows `ui design.md`: a top row (the side-drawer button, the
/// search field and the filter button), the map as the body, the locate
/// button on the lower left and the recommendation card of the selected
/// restaurant at the bottom.
///
/// The look follows the design system (contract §1–§7): the warm off-white
/// ground, white cards with the 20px radius and the soft card shadow, the
/// display/body type scale and **no vermilion of its own** — the brand accent
/// stays reserved for the focus ring and the honesty banner.
///
/// The map tiles are the only network request of the app; when they cannot
/// be loaded the screen says so explicitly, because everything else (the data
/// package, the scoring, the traffic lights) works offline.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../domain/recommendation/recommendation_engine.dart';
import '../../domain/scoring/light_level.dart';
import '../app_scope.dart';
import '../theme.dart';
import '../widgets/cta_button.dart';
import '../widgets/filter_panel.dart';
import '../widgets/light_badge.dart';
import '../widgets/side_drawer.dart';
import '../widgets/weights_notice.dart';
import 'restaurant_detail_screen.dart';

/// The map home screen.
class MapHomeScreen extends StatefulWidget {
  /// Creates a [MapHomeScreen].
  const MapHomeScreen({super.key});

  @override
  State<MapHomeScreen> createState() => _MapHomeScreenState();
}

class _MapHomeScreenState extends State<MapHomeScreen> {
  final MapController _mapController = MapController();
  final TextEditingController _searchController = TextEditingController();
  ScoredRestaurant? _selected;
  bool _filterOpen = false;

  /// True when a map tile could not be loaded.
  ///
  /// The app itself stays usable: only the tiles of OpenStreetMap need the
  /// network, so the screen shows an explicit notice instead of an empty
  /// grey map.
  bool _tilesUnavailable = false;

  @override
  void dispose() {
    _mapController.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _openRestaurant(ScoredRestaurant item) {
    final state = AppScope.read(context);
    state.markViewed(item.restaurant.restaurantId);
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => RestaurantDetailScreen(restaurantId: item.restaurant.restaurantId),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final restaurants = state.visibleRestaurants;

    return Scaffold(
      drawer: const AppSideDrawer(),
      appBar: AppBar(
        // The top row is a solid warm off-white bar: the search field has to
        // be readable on top of the map.
        backgroundColor: DsColors.bg,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        shape: const Border(bottom: BorderSide(color: DsColors.border)),
        titleSpacing: 4,
        leading: Builder(
          builder: (context) => DsFocusRing(
            radius: DsRadii.pill,
            child: IconButton(
              tooltip: '側邊欄',
              icon: const Icon(Icons.menu),
              onPressed: () => Scaffold.of(context).openDrawer(),
            ),
          ),
        ),
        title: DsFocusRing(
          radius: DsRadii.pill,
          child: TextField(
            controller: _searchController,
            onChanged: state.updateSearch,
            textInputAction: TextInputAction.search,
            style: DsType.lead.copyWith(color: DsColors.fg),
            decoration: InputDecoration(
              hintText: '搜尋店名…',
              isDense: true,
              filled: true,
              fillColor: DsColors.surface,
              prefixIcon: const Icon(Icons.search, size: 18, color: DsColors.muted),
              prefixIconConstraints:
                  const BoxConstraints(minWidth: 36, minHeight: 36),
              contentPadding:
                  const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
              border: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(DsRadii.pill)),
                borderSide: BorderSide(color: DsColors.border),
              ),
              enabledBorder: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(DsRadii.pill)),
                borderSide: BorderSide(color: DsColors.border),
              ),
              // The focus ring of the contract (3px vermilion) is drawn by
              // [DsFocusRing]; the field itself keeps its hairline border.
              focusedBorder: const OutlineInputBorder(
                borderRadius: BorderRadius.all(Radius.circular(DsRadii.pill)),
                borderSide: BorderSide(color: DsColors.border),
              ),
            ),
          ),
        ),
        actions: <Widget>[
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: DsFocusRing(
              radius: DsRadii.pill,
              child: IconButton(
                tooltip: '篩選',
                icon: Icon(_filterOpen ? Icons.filter_alt : Icons.tune),
                onPressed: () => setState(() => _filterOpen = !_filterOpen),
              ),
            ),
          ),
        ],
      ),
      body: Stack(
        children: <Widget>[
          FlutterMap(
            mapController: _mapController,
            options: MapOptions(
              initialCenter: LatLng(state.origin.lat, state.origin.lng),
              initialZoom: 15.2,
              onTap: (tapPosition, point) {
                if (_filterOpen) setState(() => _filterOpen = false);
              },
            ),
            children: <Widget>[
              TileLayer(
                urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                userAgentPackageName: 'com.nutriaccess.nutriaccess',
                // The map tiles are the only network request of the app; the
                // data itself is bundled (the app works offline).  A failed
                // tile is the only reliable sign that the device is offline.
                errorTileCallback: (TileImage tile, Object error, StackTrace? stackTrace) {
                  if (_tilesUnavailable) return;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (!mounted) return;
                    setState(() => _tilesUnavailable = true);
                  });
                },
              ),
              MarkerLayer(
                markers: <Marker>[
                  for (final item in restaurants)
                    Marker(
                      point: LatLng(item.restaurant.position.lat, item.restaurant.position.lng),
                      width: 34,
                      height: 34,
                      child: _RestaurantMarker(
                        light: item.score.light,
                        onTap: () => setState(() => _selected = item),
                      ),
                    ),
                ],
              ),
              const RichAttributionWidget(
                attributions: <SourceAttribution>[
                  TextSourceAttribution('© OpenStreetMap contributors'),
                ],
              ),
            ],
          ),
          // --- the notices above the map ---------------------------------- //
          Positioned(
            top: 12,
            left: 12,
            right: 12,
            child: IgnorePointer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (_tilesUnavailable) ...<Widget>[
                    const _OfflineNotice(),
                    const SizedBox(height: 6),
                  ],
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: DsColors.surface.withValues(alpha: 0.94),
                      borderRadius: BorderRadius.circular(DsRadii.sm),
                      border: Border.all(color: DsColors.border),
                      boxShadow: DsShadows.card,
                    ),
                    child: Text(
                      '起點：${state.originLabel ?? state.origin.name}｜'
                      '範圍 ${state.filter.distance.labelZh}｜'
                      '符合條件 ${restaurants.length} 間',
                      style: DsType.fineprint.copyWith(color: DsColors.fg),
                    ),
                  ),
                  const SizedBox(height: 6),
                  Align(
                    alignment: Alignment.centerLeft,
                    child: WeightsNotice(config: state.config, compact: true),
                  ),
                  if (state.selfCheckMismatches > 0) ...<Widget>[
                    const SizedBox(height: 6),
                    Container(
                      padding:
                          const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: DsLight.avoid.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(DsRadii.sm),
                        border: Border.all(color: DsLight.avoid),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: <Widget>[
                          const Icon(Icons.error_outline,
                              size: 14, color: DsLight.avoid),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(
                              '自我檢查失敗：${state.selfCheckMismatches}/${state.selfCheckTotal} '
                              '道菜色的裝置端分數與引擎匯出值不一致，請回報。',
                              style:
                                  DsType.fineprint.copyWith(color: DsColors.fg),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          // --- the filter drop-down --------------------------------------- //
          if (_filterOpen) ...<Widget>[
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _filterOpen = false),
                child: ColoredBox(color: DsColors.fg.withValues(alpha: 0.2)),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: FilterPanel(onClose: () => setState(() => _filterOpen = false)),
            ),
          ],
          // --- the locate button (lower left) ---------------------------- //
          Positioned(
            left: 12,
            bottom: _selected == null ? 20 : 196,
            child: DsFocusRing(
              radius: DsRadii.pill,
              child: Tooltip(
                message: '回到我的位置／手動選起點',
                child: Container(
                  decoration: BoxDecoration(
                    color: DsColors.surface,
                    shape: BoxShape.circle,
                    border: Border.all(color: DsColors.border),
                    boxShadow: DsShadows.card,
                  ),
                  child: Material(
                    color: Colors.transparent,
                    shape: const CircleBorder(),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: _showOriginPicker,
                      child: const SizedBox(
                        width: 48,
                        height: 48,
                        child: Icon(Icons.my_location,
                            size: 22, color: DsColors.fg),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
          // --- the bottom card -------------------------------------------- //
          if (_selected != null)
            Positioned(
              left: 12,
              right: 12,
              bottom: 12,
              child: _RestaurantCard(
                item: _selected!,
                onOpen: () => _openRestaurant(_selected!),
                onClose: () => setState(() => _selected = null),
              ),
            ),
        ],
      ),
    );
  }

  void _showOriginPicker() {
    final state = AppScope.read(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(
            DsSpacing.side,
            0,
            DsSpacing.side,
            DsSpacing.gap,
          ),
          children: <Widget>[
            const Text(
              '定位與起點',
              style: DsType.sheetTitle,
            ),
            const SizedBox(height: 6),
            const Text(
              '本版本沒有申請定位權限（V1 離線、零權限），也讀不到裝置位置；'
              '請手動選擇一個生活圈起點，距離與篩選都依此起點計算。',
              style: DsType.body,
            ),
            const SizedBox(height: 8),
            for (final point in state.data.startPoints)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  point.name,
                  style: DsType.bodyBold.copyWith(color: DsColors.fg),
                ),
                subtitle: Text(
                  point.derivationNote,
                  style: DsType.note.copyWith(color: DsColors.muted),
                ),
                trailing: state.origin.id == point.id
                    ? const Icon(Icons.check, color: DsColors.fg)
                    : null,
                onTap: () {
                  state.updateOrigin(point);
                  _mapController.move(LatLng(point.lat, point.lng), 15.2);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
    );
  }
}

/// The notice that tells the user that the map tiles cannot be loaded.
///
/// The app itself keeps working: the data package, the scoring and the
/// traffic lights are all on the device.
class _OfflineNotice extends StatelessWidget {
  const _OfflineNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: DsColors.surface.withValues(alpha: 0.94),
        borderRadius: BorderRadius.circular(DsRadii.sm),
        border: Border.all(color: DsColors.border),
        boxShadow: DsShadows.card,
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Icon(Icons.cloud_off, size: 15, color: DsColors.fg),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              '地圖圖磚無法載入（可能離線）：餐廳資料與燈號仍可離線使用。',
              style: DsType.fineprint.copyWith(color: DsColors.fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// The marker of a restaurant (the colour is the overall traffic light).
class _RestaurantMarker extends StatelessWidget {
  final LightLevel light;
  final VoidCallback onTap;

  const _RestaurantMarker({required this.light, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = DsLight.of(light);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          // The map pin of the contract: a 34px circle with a 2px white
          // border and a shadow.
          border: Border.all(color: DsColors.onWhite, width: 2),
          boxShadow: DsShadows.card,
        ),
        child: const Icon(Icons.restaurant, size: 16, color: DsColors.onWhite),
      ),
    );
  }
}

/// The bottom card of the selected restaurant.
class _RestaurantCard extends StatelessWidget {
  final ScoredRestaurant item;
  final VoidCallback onOpen;
  final VoidCallback onClose;

  const _RestaurantCard({required this.item, required this.onOpen, required this.onClose});

  @override
  Widget build(BuildContext context) {
    final restaurant = item.restaurant;
    final dishes = item.score.dishCount;
    final top = item.topDish;
    final price = item.priceTier == null ? '' : '\$' * item.priceTier!;
    return Container(
      decoration: DsCards.decoration,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(DsRadii.md),
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Expanded(
                  child: InkWell(
                    onTap: onOpen,
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(14, 12, 4, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          Row(
                            children: <Widget>[
                              LightDot(light: item.score.light),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  restaurant.nameZh,
                                  style: DsType.cardTitle
                                      .copyWith(color: DsColors.fg),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              const SizedBox(width: 8),
                              LightBadge(light: item.score.light),
                              const SizedBox(width: 8),
                              Text(
                                '離你 ${item.distanceM.round()} m',
                                style:
                                    DsType.note.copyWith(color: DsColors.inkSoft),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            top == null
                                ? '店內無可用菜色資料（資料不足）'
                                : '最推薦：${top.mealNameZh}'
                                    '${price.isEmpty ? '' : '　$price'}'
                                    '${top.dimensions.carbsG == null ? '' : '（碳水約 ${top.dimensions.carbsG!.round()} g，推估值）'}',
                            style: DsType.body.copyWith(color: DsColors.fg),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            '${restaurant.genreZh}・'
                            '${item.priceTier == null ? '無價位資料' : '價位 ${item.priceTier} 級'}・'
                            '店內模板菜色 $dishes 道・${item.score.summaryText}',
                            style: DsType.fineprint.copyWith(color: DsColors.muted),
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                // The close button is a sibling of the tap area: a button
                // inside a button hides the label of the card from the
                // accessibility tree.
                IconButton(
                  tooltip: '關閉',
                  icon: const Icon(Icons.close, size: 18, color: DsColors.fg),
                  onPressed: onClose,
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
            // The primary action of the screen: the black pill of the
            // contract (`.cta`).
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              child: CtaButton(
                label: '查看這間餐廳',
                onPressed: onOpen,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
