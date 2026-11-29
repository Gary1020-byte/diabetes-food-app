/// The honesty notices of the app.
///
/// Every screen that shows a number must also show **where the number comes
/// from**: the provisional-weights notice, the `weights_version` /
/// `weights_source` and the estimate disclaimer.
library;

import 'package:material_ui/material_ui.dart';

import '../../domain/scoring/scoring_config.dart';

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
    final color = provisional ? const Color(0xFFB26A00) : const Color(0xFF2E7D32);
    if (compact) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: color.withValues(alpha: 0.4)),
        ),
        child: Text(
          '權重為暫定值・未校準（待營養師顧問核定）',
          style: TextStyle(fontSize: 11, color: color, fontWeight: FontWeight.w600),
        ),
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Row(
            children: <Widget>[
              Icon(Icons.info_outline, size: 16, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  provisional
                      ? '評分權重與門檻為暫用值，尚未經營養師顧問核定'
                      : '評分權重與門檻來自設定檔（請一併確認版本與來源）',
                  style: TextStyle(
                    fontSize: 12,
                    color: color,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'weights_version：${config.version}',
            style: const TextStyle(fontSize: 11, color: Colors.black87),
          ),
          Text(
            'weights_source：${config.source}',
            style: const TextStyle(fontSize: 11, color: Colors.black87),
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
        const Icon(Icons.info_outline, size: 14, color: Colors.black45),
        const SizedBox(width: 4),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 11, color: Colors.black54, height: 1.3),
          ),
        ),
      ],
    );
  }
}
