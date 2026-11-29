/// The honesty notices of the app.
///
/// Every screen that shows a number must also show **where the number comes
/// from**: the provisional-weights notice, the `weights_version` /
/// `weights_source` and the estimate disclaimer.
///
/// The banner is a warm off-white card of the design system (`--bg`) with a
/// hairline border, a 20px radius and the brand vermilion as its marker.  The
/// wording is a factual statement of the app and is **never** restyled into
/// something else.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/scoring/scoring_config.dart';
import '../theme.dart';

/// The banner that states that the weights are provisional.
class WeightsNotice extends StatelessWidget {
  /// The scoring configuration.
  final ScoringConfig config;

  /// Whether the banner is compact (one line).
  final bool compact;

  /// Creates a [WeightsNotice].
  const WeightsNotice({super.key, required this.config, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final provisional = config.weights.isProvisional;
    // The marker of the notice is always the brand vermilion: the contract
    // has exactly one accent and the text of the banner carries the state
    // (provisional / from the configuration file).  Small vermilion text on
    // the warm ground uses `--accent-deep` (4.56:1, AA).
    const Color marker = DsColors.accent;
    const Color markerText = DsColors.accentDeep;
    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: DsColors.bg,
          borderRadius: BorderRadius.circular(DsRadii.sm),
          border: Border.all(color: DsColors.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.info_outline, size: 14, color: marker),
            const SizedBox(width: 6),
            Text(
              '權重為暫用值・未校準（待營養師顧問核定）',
              style: DsType.fineprint.copyWith(color: markerText),
            ),
          ],
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: DsColors.bg,
        borderRadius: BorderRadius.circular(DsRadii.md),
        border: Border.all(color: DsColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Icon(Icons.info_outline, size: 18, color: marker),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  provisional
                      ? '評分權重與門檻為暫用值，尚未經營養師顧問核定'
                      : '評分權重與門檻來自設定檔（請一併確認版本與來源）',
                  style: DsType.body.copyWith(
                    color: markerText,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            'weights_version：${config.version}',
            style: DsType.fineprint.copyWith(color: DsColors.inkSoft),
          ),
          Text(
            'weights_source：${config.source}',
            style: DsType.fineprint.copyWith(color: DsColors.inkSoft),
          ),
        ],
      ),
    );
  }
}

/// The disclaimer that every estimated number carries.
class EstimateDisclaimer extends StatelessWidget {
  /// The text of the disclaimer.
  final String text;

  /// Creates an [EstimateDisclaimer].
  const EstimateDisclaimer({super.key, this.text = '數字是估計範圍，僅供參考'});

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        const Icon(Icons.info_outline, size: 14, color: DsColors.muted),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            text,
            style: DsType.fineprint.copyWith(color: DsColors.muted),
          ),
        ),
      ],
    );
  }
}
