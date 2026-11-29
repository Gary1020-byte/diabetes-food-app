/// The PHFAI page (side drawer → 說明 → 資料涵蓋).
///
/// The page shows the numerator, the denominator, the coverage and the five
/// access gaps.  What cannot be computed is shown as 「資料不足」 — never as 0.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/research/phfai_calculator.dart';
import '../app_scope.dart';
import '../widgets/weights_notice.dart';

/// The PHFAI page.
class PhfaiScreen extends StatelessWidget {
  /// Creates a [PhfaiScreen].
  const PhfaiScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final condition = state.condition;
    final result = state.phfaiCalculator.compute(
      condition,
      state.origin,
      personal: state.personalProfile,
    );

    return Scaffold(
      appBar: AppBar(title: const Text('資料涵蓋（PHFAI）')),
      body: ListView(
        padding: const EdgeInsets.all(12),
        children: <Widget>[
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    '起點：${state.origin.name}（${state.origin.derivationNote}）',
                    style: const TextStyle(fontSize: 12, height: 1.4),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    result.status == 'ok'
                        ? 'PHFAI = 100 × |A| / |M| = 100 × ${result.numerator} / ${result.denominator} = ${result.phfai!.toStringAsFixed(2)}'
                        : result.statusNote,
                    style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  _kv('分子 |A(u,x)|（符合條件的餐點）', '${result.numerator}'),
                  _kv('分母 |M(x)|（生活圈內已收錄餐點）', '${result.denominator}'),
                  _kv('PHFAI 指數', result.phfai?.toStringAsFixed(2) ?? '資料不足'),
                  _kv('資料覆蓋率', _coverageText(result)),
                  _kv(
                    '半徑',
                    '${state.config.phfai.radiusM.toStringAsFixed(0)} m（設定檔值，與 App 篩選半徑無關）',
                  ),
                  const SizedBox(height: 6),
                  const Text(
                    '分母是「生活圈內已收錄的餐點數」，不是餐廳數、也不是全體餐點數；'
                    '型別通用餐點在該型別於範圍內有店時只計一次。',
                    style: TextStyle(fontSize: 11, color: Colors.black54, height: 1.4),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '各維度覆蓋率',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                children: <Widget>[
                  for (final entry in result.coverageByDimension.entries)
                    _kv(
                      _dimensionLabel(entry.key),
                      entry.value == null ? '資料不足' : '${(entry.value! * 100).toStringAsFixed(0)}%',
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            '五項取得缺口',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          for (final gap in result.gaps)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Text(
                          gap.labelZh,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w800),
                        ),
                        const Spacer(),
                        Text(
                          gap.computable
                              ? '${gap.value!.toStringAsFixed(2)} ${gap.unit}'
                              : '資料不足',
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                            color: gap.computable ? Colors.black87 : const Color(0xFFB26A00),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      gap.note,
                      style: const TextStyle(fontSize: 11, color: Colors.black54, height: 1.4),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 4),
          WeightsNotice(config: state.config),
          const SizedBox(height: 8),
          const EstimateDisclaimer(
            text: 'PHFAI 衡量的是「已收錄餐點的可近性比例」，不是健康效益證據，'
                '不可推論糖尿病風險下降。',
          ),
        ],
      ),
    );
  }

  String _coverageText(PhfaiResult result) {
    final coverage = result.coverage;
    if (coverage == null) return '資料不足';
    final percent = '${(coverage * 100).toStringAsFixed(0)}%';
    return result.lowCoverage ? '$percent（低於門檻，不得單獨作為主要證據）' : percent;
  }

  Widget _kv(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            flex: 3,
            child: Text(label, style: const TextStyle(fontSize: 12, color: Colors.black54)),
          ),
          Expanded(
            flex: 2,
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              textAlign: TextAlign.right,
            ),
          ),
        ],
      ),
    );
  }

  String _dimensionLabel(String key) {
    switch (key) {
      case 'carbs':
        return '碳水';
      case 'sugar':
        return '糖';
      case 'fiber':
        return '纖維';
      case 'gi':
        return 'GI';
      case 'cooking':
        return '烹調方式';
      case 'price':
        return '價位';
      case 'distance':
        return '距離';
      case 'time':
        return '時段';
      default:
        return key;
    }
  }
}
