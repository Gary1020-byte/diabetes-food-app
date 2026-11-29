/// The side drawer (screen 4 of the MVP).
///
/// The drawer replaces the bottom navigation of the MVP information
/// architecture: three sections — 功能 / 我的 / 說明.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/scoring/light_level.dart';
import '../app_scope.dart';
import '../screens/goals_screen.dart';
import '../screens/light_explanation_screen.dart';
import '../screens/personal_lists_screen.dart';
import '../screens/phfai_screen.dart';
import '../screens/report_error_screen.dart';

/// The side drawer of the app.
class AppSideDrawer extends StatelessWidget {
  /// Creates an [AppSideDrawer].
  const AppSideDrawer({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Drawer(
      child: SafeArea(
        child: ListView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: <Widget>[
            const _DrawerHeader(),
            const _SectionLabel('功能'),
            ListTile(
              leading: const Icon(Icons.format_list_bulleted),
              title: const Text('餐廳列表'),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).pushNamed('/list');
              },
            ),
            ListTile(
              leading: const Icon(Icons.tune),
              title: const Text('篩選'),
              subtitle: Text(
                '距離 ${state.filter.distance.labelZh}・'
                '價位 ${state.filter.priceTiers.length}/5 級・'
                '種類 ${state.filter.genres.length} 種・'
                '燈號 ${state.filter.lightLevels.length}/3',
                style: const TextStyle(fontSize: 11),
              ),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).pushNamed('/list');
              },
            ),
            const Divider(height: 24),
            const _SectionLabel('我的'),
            ListTile(
              leading: const Icon(Icons.flag_outlined),
              title: const Text('我的目標'),
              subtitle: Text(
                state.goals.isEmpty
                    ? '尚未勾選目標（使用預設權重）'
                    : '已勾選 ${state.goals.length} 項：'
                        '${state.goals.orderedIds.map((id) => state.goalProfiles.goals[id]?.label ?? id).join('、')}',
                style: const TextStyle(fontSize: 11),
              ),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const GoalsScreen()),
                );
              },
            ),
            ListTile(
              leading: const Icon(Icons.star_border),
              title: const Text('收藏'),
              subtitle: Text('${state.favourites.length} 間', style: const TextStyle(fontSize: 11)),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FavouritesScreen()));
              },
            ),
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('最近看過'),
              subtitle: Text('${state.recentlyViewed.length} 間', style: const TextStyle(fontSize: 11)),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const RecentScreen()));
              },
            ),
            const Divider(height: 24),
            const _SectionLabel('說明'),
            ListTile(
              leading: const Icon(Icons.traffic),
              title: const Text('紅綠燈說明'),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const LightExplanationScreen()));
              },
            ),
            ListTile(
              leading: const Icon(Icons.data_usage),
              title: const Text('資料涵蓋（PHFAI）'),
              subtitle: const Text('分子／分母／覆蓋率／五項取得缺口', style: TextStyle(fontSize: 11)),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PhfaiScreen()));
              },
            ),
            ListTile(
              leading: const Icon(Icons.info_outline),
              title: const Text('關於'),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).pushNamed('/about');
              },
            ),
            ListTile(
              leading: const Icon(Icons.report_gmailerrorred),
              title: const Text('回報錯誤'),
              onTap: () {
                Navigator.of(context).pop();
                Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const ReportErrorScreen()));
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _DrawerHeader extends StatelessWidget {
  const _DrawerHeader();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Text(
            'NutriAccess AI',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          const Text(
            '離線營養紅綠燈 App（V1）',
            style: TextStyle(fontSize: 12, color: Colors.black54),
          ),
          const SizedBox(height: 6),
          Text(
            '起點：${state.originLabel ?? state.origin.name}｜'
            '燈號：${LightLevel.suitable.labelZh}／${LightLevel.caution.labelZh}／${LightLevel.eatLess.labelZh}',
            style: const TextStyle(fontSize: 11, color: Colors.black54),
          ),
        ],
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final String text;

  const _SectionLabel(this.text);

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
      child: Text(
        text,
        style: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w800,
          color: Colors.black87,
        ),
      ),
    );
  }
}
