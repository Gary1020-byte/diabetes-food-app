/// The map home screen (screen 1 of the MVP).
///
/// Layout follows `ui design.md`: a search bar on the top, the hamburger on
/// the left, the map in the middle, the filter button on the right of the
/// search bar, the locate button on the right of the map and the bottom card
/// with the selected restaurant.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';

import '../../domain/recommendation/recommendation_engine.dart';
import '../../domain/scoring/light_level.dart';
import '../app_scope.dart';
import '../theme.dart';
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
        leading: Builder(
          builder: (context) => IconButton(
            tooltip: '側邊欄',
            icon: const Icon(Icons.menu),
            onPressed: () => Scaffold.of(context).openDrawer(),
          ),
        ),
        title: TextField(
          controller: _searchController,
          onChanged: state.updateSearch,
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            hintText: '搜尋店名…',
            border: InputBorder.none,
            isDense: true,
          ),
        ),
        actions: <Widget>[
          IconButton(
            tooltip: '篩選',
            icon: Icon(_filterOpen ? Icons.filter_alt : Icons.tune),
            onPressed: () => setState(() => _filterOpen = !_filterOpen),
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
                // data itself is bundled (the app works offline).
              ),
              MarkerLayer(
                markers: <Marker>[
                  for (final item in restaurants)
                    Marker(
                      point: LatLng(item.restaurant.position.lat, item.restaurant.position.lng),
                      width: 30,
                      height: 30,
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
          // --- the origin and the weights notice -------------------------- //
          Positioned(
            top: 8,
            left: 8,
            right: 8,
            child: IgnorePointer(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      '起點：${state.originLabel ?? state.origin.name}｜'
                      '範圍 ${state.filter.distance.labelZh}｜'
                      '符合條件 ${restaurants.length} 間',
                      style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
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
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                        color: const Color(0xFFC62828).withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFFC62828)),
                      ),
                      child: Text(
                        '自我檢查失敗：${state.selfCheckMismatches}/${state.selfCheckTotal} '
                        '道菜色的裝置端分數與引擎匯出值不一致，請回報。',
                        style: const TextStyle(
                          fontSize: 11,
                          color: Color(0xFFC62828),
                          fontWeight: FontWeight.w700,
                        ),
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
                child: const ColoredBox(color: Color(0x33000000)),
              ),
            ),
            Positioned(
              top: 8,
              right: 8,
              child: FilterPanel(onClose: () => setState(() => _filterOpen = false)),
            ),
          ],
          // --- the locate button ------------------------------------------ //
          Positioned(
            right: 12,
            bottom: _selected == null ? 20 : 176,
            child: FloatingActionButton(
              heroTag: 'locate',
              tooltip: '回到我的位置／手動選起點',
              backgroundColor: Colors.white,
              foregroundColor: const Color(0xFF2E7D32),
              onPressed: _showOriginPicker,
              child: const Icon(Icons.my_location),
            ),
          ),
          // --- the bottom card -------------------------------------------- //
          if (_selected != null)
            Positioned(
              left: 8,
              right: 8,
              bottom: 8,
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
          children: <Widget>[
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                '定位與起點',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
            ),
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, 12),
              child: Text(
                '本版本沒有申請定位權限（V1 離線、零權限），也讀不到裝置位置；'
                '請手動選擇一個生活圈起點，距離與篩選都依此起點計算。',
                style: TextStyle(fontSize: 12, color: Colors.black54),
              ),
            ),
            for (final point in state.data.startPoints)
              ListTile(
                title: Text(point.name),
                subtitle: Text(point.derivationNote, style: const TextStyle(fontSize: 11)),
                trailing: state.origin.id == point.id
                    ? const Icon(Icons.check, color: Color(0xFF2E7D32))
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

/// The marker of a restaurant (the colour is the overall traffic light).
class _RestaurantMarker extends StatelessWidget {
  final LightLevel light;
  final VoidCallback onTap;

  const _RestaurantMarker({required this.light, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final color = LightColors.of(light);
    return GestureDetector(
      onTap: onTap,
      child: Container(
        decoration: BoxDecoration(
          color: color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 2),
          boxShadow: const <BoxShadow>[
            BoxShadow(color: Color(0x33000000), blurRadius: 3, offset: Offset(0, 1)),
          ],
        ),
        child: const Icon(Icons.restaurant, size: 15, color: Colors.white),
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
    return Card(
      child: InkWell(
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 10, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Row(
                children: <Widget>[
                  LightDot(light: item.score.light),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      restaurant.nameZh,
                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  LightBadge(light: item.score.light),
                  IconButton(
                    icon: const Icon(Icons.close, size: 18),
                    onPressed: onClose,
                    visualDensity: VisualDensity.compact,
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${restaurant.genreZh}・${item.priceTier == null ? '無價位資料' : '價位 ${item.priceTier} 級'}・'
                '離你 ${item.distanceM.round()} m',
                style: const TextStyle(fontSize: 12, color: Colors.black87),
              ),
              const SizedBox(height: 4),
              Text(
                item.topDish == null
                    ? '店內無可用菜色資料（資料不足）'
                    : '最推薦：${item.topDish!.mealNameZh}'
                        '${item.topDish!.dimensions.carbsG == null ? '' : '（碳水約 ${item.topDish!.dimensions.carbsG!.round()} g，推估值）'}',
                style: const TextStyle(fontSize: 12),
              ),
              Text(
                '店內模板菜色 $dishes 道・${item.score.summaryText}',
                style: const TextStyle(fontSize: 11, color: Colors.black54),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
