/// The side drawer (screen 4 of the MVP).
///
/// The drawer replaces the bottom navigation of the MVP information
/// architecture: three sections — 功能 / 我的 / 說明.
///
/// The panel is the white ground of the design system with a hairline border
/// and the rounded right corners; its content enters on the one curve of the
/// system (`cubic-bezier(0.23, 1, 0.32, 1)`) over 240ms.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/scoring/light_level.dart';
import '../app_scope.dart';
import '../screens/goals_screen.dart';
import '../screens/light_explanation_screen.dart';
import '../screens/personal_lists_screen.dart';
import '../screens/phfai_screen.dart';
import '../screens/report_error_screen.dart';
import '../theme.dart';
import 'cta_button.dart';

/// The side drawer of the app.
class AppSideDrawer extends StatefulWidget {
  /// Creates an [AppSideDrawer].
  const AppSideDrawer({super.key});

  @override
  State<AppSideDrawer> createState() => _AppSideDrawerState();
}

class _AppSideDrawerState extends State<AppSideDrawer>
    with SingleTickerProviderStateMixin {
  late final AnimationController _enter = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 240),
  );

  late final Animation<double> _curve = CurvedAnimation(
    parent: _enter,
    curve: DsMotion.curve,
  );

  @override
  void initState() {
    super.initState();
    _enter.forward();
  }

  @override
  void dispose() {
    _enter.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Drawer(
      backgroundColor: DsColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(
          top: Radius.circular(DsRadii.md),
          bottom: Radius.circular(DsRadii.md),
        ),
        side: BorderSide(color: DsColors.border),
      ),
      child: FadeTransition(
        opacity: _curve,
        child: SlideTransition(
          position: Tween<Offset>(
            begin: const Offset(-0.04, 0),
            end: Offset.zero,
          ).animate(_curve),
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 8),
              children: <Widget>[
                const _DrawerHeader(),
                const _SectionLabel('功能'),
                _DrawerEntry(
                  icon: Icons.format_list_bulleted,
                  title: '餐廳列表',
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).pushNamed('/list');
                  },
                ),
                _DrawerEntry(
                  icon: Icons.tune,
                  title: '篩選',
                  subtitle: '距離 ${state.filter.distance.labelZh}・'
                      '價位 ${state.filter.priceTiers.length}/5 級・'
                      '種類 ${state.filter.genres.length} 種・'
                      '燈號 ${state.filter.lightLevels.length}/3',
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).pushNamed('/list');
                  },
                ),
                const Divider(height: 24),
                const _SectionLabel('我的'),
                _DrawerEntry(
                  icon: Icons.flag_outlined,
                  title: '我的目標',
                  subtitle: state.goals.isEmpty
                      ? '尚未勾選目標（使用預設權重）'
                      : '已勾選 ${state.goals.length} 項：${state.goalLabels.join('、')}',
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const GoalsScreen(),
                      ),
                    );
                  },
                ),
                _DrawerEntry(
                  icon: Icons.star_border,
                  title: '收藏',
                  subtitle: '${state.favourites.length} 間',
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const FavouritesScreen(),
                      ),
                    );
                  },
                ),
                _DrawerEntry(
                  icon: Icons.history,
                  title: '最近看過',
                  subtitle: '${state.recentlyViewed.length} 間',
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const RecentScreen(),
                      ),
                    );
                  },
                ),
                const Divider(height: 24),
                const _SectionLabel('說明'),
                _DrawerEntry(
                  icon: Icons.traffic,
                  title: '紅綠燈說明',
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const LightExplanationScreen(),
                      ),
                    );
                  },
                ),
                _DrawerEntry(
                  icon: Icons.data_usage,
                  title: '資料涵蓋（PHFAI）',
                  subtitle: '分子／分母／覆蓋率／五項取得缺口',
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const PhfaiScreen(),
                      ),
                    );
                  },
                ),
                _DrawerEntry(
                  icon: Icons.info_outline,
                  title: '關於',
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).pushNamed('/about');
                  },
                ),
                _DrawerEntry(
                  icon: Icons.report_gmailerrorred,
                  title: '回報錯誤',
                  onTap: () {
                    Navigator.of(context).pop();
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const ReportErrorScreen(),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One entry of the drawer: an icon, a title and an optional note.
class _DrawerEntry extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  final VoidCallback onTap;

  const _DrawerEntry({
    required this.icon,
    required this.title,
    required this.onTap,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return DsFocusRing(
      radius: DsRadii.sm,
      child: ListTile(
        leading: Icon(icon, size: 22, color: DsColors.fg),
        title: Text(
          title,
          style: DsType.bodyBold.copyWith(color: DsColors.fg),
        ),
        subtitle: subtitle == null
            ? null
            : Text(
                subtitle!,
                style: DsType.note.copyWith(color: DsColors.muted),
              ),
        onTap: onTap,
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
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            'NutriAccess AI',
            style: DsType.cardTitle.copyWith(color: DsColors.fg),
          ),
          const SizedBox(height: 2),
          Text(
            '離線營養紅綠燈 App（V1）',
            style: DsType.note.copyWith(color: DsColors.muted),
          ),
          const SizedBox(height: 6),
          Text(
            '起點：${state.originLabel ?? state.origin.name}｜'
            '燈號：${LightLevel.suitable.labelZh}／${LightLevel.caution.labelZh}／${LightLevel.eatLess.labelZh}',
            style: DsType.fineprint.copyWith(color: DsColors.muted),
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
      padding: const EdgeInsets.fromLTRB(22, 8, 22, 4),
      child: Text(
        text,
        style: DsType.feature.copyWith(color: DsColors.fg),
      ),
    );
  }
}
