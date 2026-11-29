/// The "我的目標" page (side drawer → 我的).
///
/// The page is the **user layer** of the personalisation: the user picks
/// life goals（少油／少鹽／少糖／清淡／想減肥／想減體脂／高纖維／想穩定血糖）,
/// and the app derives the personal weights from them.
///
/// The page shows **no clinical input at all** — no gram, no milligram: the
/// clinical limits live in the research layer and never reach this screen.
library;

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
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
        padding: const EdgeInsets.all(12),
        children: <Widget>[
          const Text(
            '你今天想怎麼吃？（可複選）',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 2),
          const Text(
            '勾選後，燈號、排序與資料涵蓋會立即重算；取消勾選即回到預設權重。',
            style: TextStyle(fontSize: 11, color: Colors.black54),
          ),
          const SizedBox(height: 6),
          Card(
            child: Column(
              children: <Widget>[
                for (final goalId in profiles.goalIds)
                  CheckboxListTile(
                    value: state.goals.contains(goalId),
                    onChanged: (_) => state.toggleGoal(goalId),
                    title: Text(profiles.goals[goalId]!.label),
                    subtitle: Text(
                      profiles.goals[goalId]!.description,
                      style: const TextStyle(fontSize: 11),
                    ),
                    controlAffinity: ListTileControlAffinity.leading,
                    dense: true,
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '一鍵預設',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Row(
            children: <Widget>[
              for (final preset in _presets)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: OutlinedButton(
                      onPressed: () => state.applyGoalPreset(preset.goalIds),
                      child: Text(preset.label),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            _presets.map((preset) => '${preset.label}：${preset.hint}').join('　'),
            style: const TextStyle(fontSize: 11, color: Colors.black54),
          ),
          const SizedBox(height: 10),
          const Text(
            '目前套用的權重',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '碳水 ${_weight(weights.carbs)}／糖 ${_weight(weights.sugar)}／'
                    '纖維 ${_weight(weights.fiber)}／'
                    'GI ${_weight(weights.gi)}（無資料來源，未參與計分）／'
                    '烹調方式 ${_weight(weights.cookingMethod)}',
                    style: const TextStyle(fontSize: 13, height: 1.5),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    personal == null
                        ? '來源：權重為暫用值・尚未經營養師顧問核定'
                            '（尚未勾選任何目標，使用預設權重）'
                        : '來源：${personal.uiSource}',
                    style: const TextStyle(fontSize: 12, height: 1.5),
                  ),
                  Text(
                    'weights_version：${weights.version}',
                    style: const TextStyle(fontSize: 11, color: Colors.black87),
                  ),
                  Text(
                    'weights_source：${weights.source}',
                    style: const TextStyle(fontSize: 11, color: Colors.black87),
                  ),
                  if (personal != null) ...<Widget>[
                    const SizedBox(height: 2),
                    Text(
                      '推導時間：${personal.derivedAt.toIso8601String()}'
                      '（base=${personal.baseWeightsVersion}／'
                      'goals=${personal.goalProfilesVersion}）',
                      style: const TextStyle(fontSize: 11, color: Colors.black54),
                    ),
                  ],
                  if (state.personalWeightsStale)
                    const Padding(
                      padding: EdgeInsets.only(top: 6),
                      child: Text(
                        '權重設定版本已更新，個人權重已重新推導。',
                        style: TextStyle(
                          fontSize: 11,
                          color: Color(0xFFB26A00),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const <Widget>[
                  Text(
                    '你的資料只存在這支手機。不需帳號、不上傳、不連後端。',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, height: 1.5),
                  ),
                  SizedBox(height: 4),
                  Text(
                    '勾選的目標、推導出的權重、收藏與最近看過都只寫在這支手機上；'
                    'App 不連任何伺服器，也不會把你的資料上傳。',
                    style: TextStyle(fontSize: 11, color: Colors.black54, height: 1.4),
                  ),
                  SizedBox(height: 4),
                  Text(
                    '換手機不會保留這些設定（沒有帳號也沒有雲端同步，這是刻意的取捨）。',
                    style: TextStyle(fontSize: 11, color: Colors.black54, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton.icon(
            icon: const Icon(Icons.delete_outline),
            label: const Text('清除我的資料'),
            onPressed: () => _confirmClear(context),
          ),
          const SizedBox(height: 6),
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
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('清除'),
          ),
        ],
      ),
    );
    if (confirmed ?? false) {
      await state.clearMyData();
    }
  }
}

/// Formats one weight (three decimals).
String _weight(double? value) =>
    value == null ? '—' : value.toStringAsFixed(3);
