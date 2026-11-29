/// The "我的目標" page (side drawer → 我的).
///
/// The page is the **user layer** of the personalisation: the user picks
/// life goals（少油／少鹽／少糖／清淡／想減肥／想減體脂／高纖維／想穩定血糖）,
/// and the app derives the personal weights from them.
///
/// The page shows **no clinical input at all** — no gram, no milligram: the
/// clinical limits live in the research layer and never reach this screen.
///
/// The look follows the design system (contract §1–§7): the warm off-white
/// ground, white cards with a 20px radius and the soft card shadow, the
/// display/body type scale and **no vermilion at all** — the check boxes are
/// printed in ink so that the single accent of the app stays free for the
/// focus ring (the contract's "only green" is reserved for the switches).
library;

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../theme.dart';
import '../widgets/cta_button.dart';
import '../widgets/weights_notice.dart';

/// The one-tap presets of the goals.
class _Preset {
  final String label;
  final String hint;
  final List<String> goalIds;

  const _Preset(this.label, this.hint, this.goalIds);
}

/// The goals page.
class GoalsScreen extends StatelessWidget {
  /// Creates a [GoalsScreen].
  const GoalsScreen({super.key});

  /// The three presets of the page.
  static const List<_Preset> _presets = <_Preset>[
    _Preset('均衡', '不勾任何目標，使用預設權重', <String>[]),
    _Preset('清淡', '少油 ＋ 少鹽', <String>['less_oil', 'less_salt']),
    _Preset(
      '減脂',
      '想減肥（控制熱量）＋ 想減體脂 ＋ 高纖維',
      <String>['lose_weight', 'lose_fat', 'high_fiber'],
    ),
  ];

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final profiles = state.goalProfiles;
    final personal = state.personalProfile;
    final weights = state.activeWeights;

    return Scaffold(
      appBar: AppBar(title: const Text('我的目標')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          DsSpacing.side,
          4,
          DsSpacing.side,
          DsSpacing.bottom,
        ),
        children: <Widget>[
          Text(
            '你今天想怎麼吃？（可複選）',
            style: DsType.feature.copyWith(color: DsColors.fg),
          ),
          const SizedBox(height: 4),
          Text(
            '勾選後，燈號、排序與資料涵蓋會立即重算；取消勾選即回到預設權重。',
            style: DsType.note.copyWith(color: DsColors.muted),
          ),
          const SizedBox(height: 12),
          _Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                children: <Widget>[
                  for (final goalId in profiles.goalIds)
                    _GoalRow(
                      selected: state.goals.contains(goalId),
                      label: profiles.goals[goalId]!.label,
                      description: profiles.goals[goalId]!.description,
                      onToggle: () => state.toggleGoal(goalId),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '一鍵預設',
            style: DsType.feature.copyWith(color: DsColors.fg),
          ),
          const SizedBox(height: 8),
          Row(
            children: <Widget>[
              for (final preset in _presets)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: DsFocusRing(
                      radius: DsRadii.pill,
                      child: OutlinedButton(
                        onPressed: () => state.applyGoalPreset(preset.goalIds),
                        child: Text(preset.label),
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _presets.map((preset) => '${preset.label}：${preset.hint}').join('　'),
            style: DsType.note.copyWith(color: DsColors.muted),
          ),
          const SizedBox(height: 18),
          Text(
            '目前套用的權重',
            style: DsType.feature.copyWith(color: DsColors.fg),
          ),
          const SizedBox(height: 8),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '碳水 ${_weight(weights.carbs)}／糖 ${_weight(weights.sugar)}／'
                  '纖維 ${_weight(weights.fiber)}／'
                  'GI ${_weight(weights.gi)}（無資料來源，未參與計分）／'
                  '烹調方式 ${_weight(weights.cookingMethod)}',
                  style: DsType.body.copyWith(color: DsColors.fg),
                ),
                const SizedBox(height: 10),
                const Divider(height: 1),
                const SizedBox(height: 10),
                Text(
                  '來源：${state.personalSourceLabel}',
                  style: DsType.note.copyWith(color: DsColors.inkSoft),
                ),
                Text(
                  'weights_version：${weights.version}',
                  style: DsType.fineprint.copyWith(color: DsColors.inkSoft),
                ),
                Text(
                  'weights_source：${weights.source}',
                  style: DsType.fineprint.copyWith(color: DsColors.inkSoft),
                ),
                if (personal != null) ...<Widget>[
                  const SizedBox(height: 4),
                  Text(
                    '推導時間：${personal.derivedAt.toIso8601String()}'
                    '（base=${personal.baseWeightsVersion}／'
                    'goals=${personal.goalProfilesVersion}）',
                    style: DsType.fineprint.copyWith(color: DsColors.muted),
                  ),
                ],
                if (state.personalWeightsStale)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: <Widget>[
                        const Icon(
                          Icons.info_outline,
                          size: 14,
                          color: DsLight.caution,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            '權重設定版本已更新，個人權重已重新推導。',
                            style: DsType.fineprint.copyWith(
                              color: DsLight.caution,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    const Icon(Icons.lock_outline, size: 16, color: DsColors.fg),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '你的資料只存在這支手機。不需帳號、不上傳、不連後端。',
                        style: DsType.feature.copyWith(color: DsColors.fg),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  '勾選的目標、推導出的權重、收藏與最近看過都只寫在這支手機上；'
                  'App 不連任何伺服器，也不會把你的資料上傳。',
                  style: DsType.note.copyWith(color: DsColors.inkSoft),
                ),
                const SizedBox(height: 6),
                Text(
                  '換手機不會保留這些設定（沒有帳號也沒有雲端同步，這是刻意的取捨）。',
                  style: DsType.note.copyWith(color: DsColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          DsFocusRing(
            radius: DsRadii.pill,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.delete_outline, size: 18),
              label: const Text('清除我的資料'),
              onPressed: () => _confirmClear(context),
            ),
          ),
          const SizedBox(height: 12),
          const EstimateDisclaimer(
            text: '目標與權重的對應尚未經營養師顧問核定，是暫用值；'
                '餐點為型別推論非店家實際菜單，份量為假設值；'
                'GI 沒有資料來源，每個燈號都是降級評分。',
          ),
        ],
      ),
    );
  }

  /// Asks before the data of the device is deleted.
  Future<void> _confirmClear(BuildContext context) async {
    final state = AppScope.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('清除我的資料？'),
        content: const Text(
          '只會刪除這支手機上本 App 的四項資料：'
          '勾選的目標、推導出的權重、收藏與最近看過。'
          'App 沒有伺服器，所以沒有任何資料需要從雲端刪除。',
        ),
        actions: <Widget>[
          DsFocusRing(
            radius: DsRadii.pill,
            child: TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('取消'),
            ),
          ),
          DsFocusRing(
            radius: DsRadii.pill,
            child: FilledButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('清除'),
            ),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await state.clearMyData();
    }
  }
}

/// One goal of the multi-select list.
///
/// The check box is printed in **ink**, not in the brand vermilion and not in
/// green: the contract keeps the accent for the primary action and the focus
/// ring only (the green of the contract is the state of a switch).
class _GoalRow extends StatelessWidget {
  final bool selected;
  final String label;
  final String description;
  final VoidCallback onToggle;

  const _GoalRow({
    required this.selected,
    required this.label,
    required this.description,
    required this.onToggle,
  });

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(
        checkboxTheme: CheckboxThemeData(
          fillColor: WidgetStateProperty.resolveWith<Color>(
            (Set<WidgetState> states) => states.contains(WidgetState.selected)
                ? DsColors.fg
                : DsColors.surface,
          ),
          checkColor: const WidgetStatePropertyAll<Color>(DsColors.onWhite),
          side: const BorderSide(color: DsColors.borderStrong, width: 1.5),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(DsRadii.sm),
          ),
          overlayColor: WidgetStateProperty.resolveWith<Color?>(
            (Set<WidgetState> states) =>
                states.contains(WidgetState.selected)
                    ? DsColors.fg.withValues(alpha: 0.08)
                    : DsColors.accent.withValues(alpha: 0.10),
          ),
          materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
          visualDensity: VisualDensity.compact,
        ),
      ),
      child: DsFocusRing(
        radius: DsRadii.sm,
        child: CheckboxListTile(
          value: selected,
          onChanged: (_) => onToggle(),
          title: Text(
            label,
            style: DsType.feature.copyWith(color: DsColors.fg),
          ),
          subtitle: Text(
            description,
            style: DsType.note.copyWith(color: DsColors.muted),
          ),
          controlAffinity: ListTileControlAffinity.leading,
          dense: true,
          contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        ),
      ),
    );
  }
}

/// A card of the design system: white ground, 20px radius, hairline border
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

/// Formats one weight (three decimals).
String _weight(double? value) =>
    value == null ? '—' : value.toStringAsFixed(3);
