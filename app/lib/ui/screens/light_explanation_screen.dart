/// The "紅綠燈說明" page (side drawer → 說明).
///
/// The page explains what the three lights mean, where every number comes
/// from and — importantly — what the app **cannot** tell the user.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/scoring/light_level.dart';
import '../app_scope.dart';
import '../widgets/light_badge.dart';
import '../widgets/weights_notice.dart';

/// The traffic-light explanation page.
class LightExplanationScreen extends StatelessWidget {
  /// Creates a [LightExplanationScreen].
  const LightExplanationScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final config = state.config;
    return Scaffold(
      appBar: AppBar(title: const Text('紅綠燈說明')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: <Widget>[
          const Text(
            '三個燈號',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _lightRow(LightLevel.suitable, '五維度加權分數 ≥ '
                      '${config.lightThresholds.suitableAt?.toStringAsFixed(1) ?? '—'}'),
                  _lightRow(LightLevel.caution, '五維度加權分數 ≥ '
                      '${config.lightThresholds.cautionAt?.toStringAsFixed(1) ?? '—'}'
                      ' 且低於適合門檻'),
                  _lightRow(LightLevel.eatLess, '五維度加權分數低於留意門檻'),
                  const Divider(height: 20),
                  const Text(
                    '資料不足與權重待核定不是燈號值：資料不足時不給任何燈號，也不會用 0 分代替。',
                    style: TextStyle(fontSize: 11, color: Colors.black54, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '五個維度與權重',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: <Widget>[
                  _weightRow('碳水', state.activeWeights.carbs, '每餐總碳水克數（TFDA × 推定量份量）'),
                  _weightRow('糖', state.activeWeights.sugar, '添加糖負荷代理值（近似對應，非臨床標示）'),
                  _weightRow('纖維', state.activeWeights.fiber, '每餐膳食纖維克數'),
                  _weightRow('GI', state.activeWeights.gi, '恆為未知：沒有合法可引用的 GI 來源，不參與計分'),
                  _weightRow('烹調方式', state.activeWeights.cookingMethod, '由成分清單推得的分類層級估計'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            state.personalProfile == null
                ? '燈號是依「你的目標對應的權重」算出的暫用值；'
                    '你尚未勾選任何目標，因此目前使用的是預設權重。'
                : '燈號是依「你的目標對應的權重」算出的暫用值 — '
                    '${state.personalProfile!.uiSource}',
            style: const TextStyle(fontSize: 11, color: Colors.black54, height: 1.4),
          ),
          const SizedBox(height: 10),
          WeightsNotice(config: config),
          const SizedBox(height: 10),
          const Text(
            '這個 App 不會告訴你的事',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  _bullet('菜色是依店家名稱與型別推論的代表性餐點，不是任何店家的實際菜單。'),
                  _bullet('營養是每 100g 基準的推估值，不是這份便當有幾大卡。'),
                  _bullet('GI 沒有任何合法來源，恆為未知；每一個燈號都是降級評分。'),
                  _bullet('權重與門檻是暫用值，尚未經營養師顧問核定，也未經臨床或專業人員核定。'),
                  _bullet('暫用門檻下目前沒有菜色落到「少吃」——這是門檻尚未校準的結果，\n不是資料分布經過驗證的結論。'),
                  _bullet('沒有拍照片、沒有菜單辨識、沒有個人化病歷、沒有血糖紀錄。'),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          const EstimateDisclaimer(
            text: '所有數字都是估計值，僅供參考；本 App 的輸出不是醫療建議。',
          ),
        ],
      ),
    );
  }

  Widget _lightRow(LightLevel light, String meaning) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: <Widget>[
          LightBadge(light: light, bordered: true),
          const SizedBox(width: 10),
          Expanded(child: Text(meaning, style: const TextStyle(fontSize: 12))),
        ],
      ),
    );
  }

  Widget _weightRow(String label, double? weight, String meaning) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 62,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          SizedBox(
            width: 40,
            child: Text(
              weight == null ? '待定' : weight.toStringAsFixed(2),
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
            ),
          ),
          Expanded(
            child: Text(
              meaning,
              style: const TextStyle(fontSize: 11, color: Colors.black54, height: 1.3),
            ),
          ),
        ],
      ),
    );
  }

  Widget _bullet(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          const Padding(
            padding: EdgeInsets.only(top: 4, right: 6),
            child: Icon(Icons.circle, size: 6, color: Colors.black45),
          ),
          Expanded(
            child: Text(text, style: const TextStyle(fontSize: 12, height: 1.4)),
          ),
        ],
      ),
    );
  }
}
