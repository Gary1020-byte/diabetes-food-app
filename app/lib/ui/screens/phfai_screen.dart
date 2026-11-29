/// The PHFAI page (side drawer → 說明 → 資料涵蓋).
///
/// The page shows the numerator, the denominator, the coverage and the five
/// access gaps.  What cannot be computed is shown as 「資料不足」 — never as 0.
///
/// The look follows the design system: white cards with the 20px radius and
/// the soft card shadow, the coverage of the five scoring dimensions drawn
/// with the dimension bars of B1 and the traffic-light palette never used
/// for anything but the lights themselves.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/models/models.dart';
import '../../domain/research/phfai_calculator.dart';
import '../app_scope.dart';
import '../theme.dart';
import '../widgets/dimension_bars.dart';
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
        padding: const EdgeInsets.fromLTRB(
          DsSpacing.side,
          4,
          DsSpacing.side,
          DsSpacing.bottom,
        ),
        children: <Widget>[
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '起點：${state.origin.name}（${state.origin.derivationNote}）',
                  style: DsType.note.copyWith(color: DsColors.inkSoft),
                ),
                const SizedBox(height: 10),
                Text(
                  result.status == 'ok'
                      ? 'PHFAI = 100 × |A| / |M| = 100 × ${result.numerator} / ${result.denominator} = ${result.phfai!.toStringAsFixed(2)}'
                      : result.statusNote,
                  style: DsType.feature.copyWith(color: DsColors.fg),
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 6),
                _kv('分子 |A(u,x)|（符合條件的餐點）', '${result.numerator}'),
                _kv('分母 |M(x)|（生活圈內已收錄餐點）', '${result.denominator}'),
                _kv('PHFAI 指數', result.phfai?.toStringAsFixed(2) ?? '資料不足'),
                _kv('資料覆蓋率', _coverageText(result)),
                _kv(
                  '半徑',
                  '${state.config.phfai.radiusM.toStringAsFixed(0)} m',
                  note: '（設定檔值，與 App 篩選半徑無關）',
                ),
                const SizedBox(height: 8),
                Text(
                  '分母是「生活圈內已收錄的餐點數」，不是餐廳數、也不是全體餐點數；'
                  '型別通用餐點在該型別於範圍內有店時只計一次。',
                  style: DsType.note.copyWith(color: DsColors.muted),
                ),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '各維度覆蓋率',
            style: DsType.feature.copyWith(color: DsColors.fg),
          ),
          const SizedBox(height: 8),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                DimensionBar(
                  dimension: Dimension.carbs,
                  score: result.coverageByDimension['carbs'],
                  value: _coverageValue(result.coverageByDimension['carbs']),
                  note: '此維度可完整評估的餐點占比',
                ),
                DimensionBar(
                  dimension: Dimension.sugar,
                  score: result.coverageByDimension['sugar'],
                  value: _coverageValue(result.coverageByDimension['sugar']),
                  note: '此維度可完整評估的餐點占比',
                ),
                DimensionBar(
                  dimension: Dimension.fiber,
                  score: result.coverageByDimension['fiber'],
                  value: _coverageValue(result.coverageByDimension['fiber']),
                  note: '此維度可完整評估的餐點占比',
                ),
                DimensionBar(
                  dimension: Dimension.gi,
                  score: result.coverageByDimension['gi'],
                  value: _coverageValue(result.coverageByDimension['gi']),
                  note: 'GI 沒有資料來源，恆為未知；此處是「有 GI 資料的餐點占比」',
                ),
                DimensionBar(
                  dimension: Dimension.cookingMethod,
                  score: result.coverageByDimension['cooking'],
                  value: _coverageValue(result.coverageByDimension['cooking']),
                  note: '此維度可完整評估的餐點占比',
                ),
                const SizedBox(height: 6),
                const Divider(height: 1),
                const SizedBox(height: 6),
                _kv('價位', _coverageValue(result.coverageByDimension['price']),
                    note: '有價位級距的餐點占比'),
                _kv('距離', _coverageValue(result.coverageByDimension['distance']),
                    note: '生活圈內餐點的距離都算得出來'),
                _kv('時段', _coverageValue(result.coverageByDimension['time']),
                    note: 'NTUFOOD 沒有營業時間欄位，無法計算供應時間落差'),
              ],
            ),
          ),
          const SizedBox(height: 18),
          Text(
            '五項取得缺口',
            style: DsType.feature.copyWith(color: DsColors.fg),
          ),
          const SizedBox(height: 8),
          for (final gap in result.gaps)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: _Card(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: <Widget>[
                    Row(
                      children: <Widget>[
                        Icon(
                          _gapIcon(gap.code),
                          size: 18,
                          color: DsColors.fg,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            gap.labelZh,
                            style: DsType.cardTitle.copyWith(color: DsColors.fg),
                          ),
                        ),
                        Text(
                          gap.computable
                              ? '${gap.value!.toStringAsFixed(2)} ${gap.unit}'
                              : '資料不足',
                          style: DsType.bodyBold.copyWith(
                            color: gap.computable
                                ? DsColors.fg
                                : DsLight.caution,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      gap.note,
                      style: DsType.note.copyWith(color: DsColors.muted),
                    ),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 6),
          WeightsNotice(config: state.config),
          const SizedBox(height: 12),
          const EstimateDisclaimer(
            text: 'PHFAI 衡量的是「已收錄餐點的可近性比例」，不是健康效益證據，'
                '不可推論糖尿病風險下降。',
          ),
        ],
      ),
    );
  }

  /// The coverage of the data.
  ///
  /// When the index cannot be computed the coverage is 「資料不足」 — the
  /// page must never print 0 or 100 for a case that has no data.
  String _coverageText(PhfaiResult result) {
    if (result.status != 'ok') return '資料不足';
    final coverage = result.coverage;
    if (coverage == null) return '資料不足';
    final percent = '${(coverage * 100).toStringAsFixed(0)}%';
    return result.lowCoverage ? '$percent（低於門檻，不得單獨作為主要證據）' : percent;
  }

  /// The coverage of one dimension (a percentage or 「資料不足」).
  String _coverageValue(double? coverage) {
    if (coverage == null) return '資料不足';
    return '${(coverage * 100).toStringAsFixed(0)}%';
  }

  Widget _kv(String label, String value, {String? note}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Expanded(
                flex: 3,
                child: Text(
                  label,
                  style: DsType.note.copyWith(color: DsColors.inkSoft),
                ),
              ),
              Expanded(
                flex: 2,
                child: Text(
                  value,
                  style: DsType.bodyBold.copyWith(color: DsColors.fg),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
          if (note != null)
            Text(
              note,
              style: DsType.fineprint.copyWith(color: DsColors.muted),
            ),
        ],
      ),
    );
  }

  /// The icon of one access gap (a Material icon, never an emoji).
  IconData _gapIcon(String code) {
    switch (code) {
      case 'price':
        return Icons.sell_outlined;
      case 'distance':
        return Icons.straighten;
      case 'choice':
        return Icons.tune;
      case 'time':
        return Icons.schedule;
      case 'information':
        return Icons.info_outline;
      default:
        return Icons.help_outline;
    }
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
