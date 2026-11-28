/// The "我的條件" page (side drawer → 我的).
///
/// V1 has exactly one condition — diabetes — and it is checked by default.
/// The other five conditions (腎臟病、高血壓、高血脂、痛風、心血管疾病) are
/// explicitly **out of V1**.
library;

import 'package:material_ui/material_ui.dart';

import '../app_scope.dart';
import '../widgets/weights_notice.dart';

/// The user conditions page.
class ConditionScreen extends StatelessWidget {
  /// Creates a [ConditionScreen].
  const ConditionScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final condition = state.condition;
    return Scaffold(
      appBar: AppBar(title: const Text('我的條件')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: <Widget>[
          Card(
            child: Column(
              children: <Widget>[
                CheckboxListTile(
                  value: condition.enabled,
                  onChanged: (value) => state.toggleCondition(value ?? false),
                  title: const Text('糖尿病'),
                  subtitle: const Text('V1 預設勾選；只有這一種條件'),
                  controlAffinity: ListTileControlAffinity.leading,
                ),
                const Divider(height: 1),
                const ListTile(
                  title: Text('其他五種病'),
                  subtitle: Text('腎臟病、高血壓、高血脂、痛風、心血管疾病 —— 不在 V1'),
                  enabled: false,
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '臨床限制（目前皆為待確認）',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: const <Widget>[
                  Text(
                    '每餐醣類上限：未設定（待確認）',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 2),
                  Text(
                    '醫療團隊尚未設定每餐醣類上限，App 不得自行假設數值；'
                    '因此不會有任何菜色因為醣類上限被排除。',
                    style: TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                  SizedBox(height: 10),
                  Text(
                    '每餐鈉上限：未設定（待確認）',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 2),
                  Text(
                    '同上：鈉上限尚未由醫療團隊設定，App 不自行假設。',
                    style: TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                  SizedBox(height: 10),
                  Text(
                    '過敏／禁忌：未登錄',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                  SizedBox(height: 2),
                  Text(
                    'V1 沒有登錄過敏原的介面；成分明細未命中已登錄的過敏／禁忌成分時，'
                    '也不代表「不含過敏原」。',
                    style: TextStyle(fontSize: 11, color: Colors.black54),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          WeightsNotice(config: state.config),
          const SizedBox(height: 8),
          const EstimateDisclaimer(
            text: '硬限制只在醫療團隊設定之後才會生效；V1 的結果是「依糖尿病的一般原則推估」，'
                '不是個人化處方。',
          ),
        ],
      ),
    );
  }
}
