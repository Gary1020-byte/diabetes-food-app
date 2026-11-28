/// The traffic light: 適合 / 留意 / 少吃 — always with text, never colour only.
///
/// The three values are fixed Chinese words (`docs/architecture/02`): the UI,
/// the reports and the demo script must all use the same wording.
library;

import 'scoring_config.dart';

/// The kind of a traffic light.
enum LightLevelKind {
  /// 適合 — the dish fits a diabetes-friendly plate.
  suitable,

  /// 留意 — eat with care.
  caution,

  /// 少吃 — eat less often.
  eatLess,

  /// 資料不足 — not a light value: there is not enough data.
  unknown,

  /// 權重待核定 — not a light value: the weights are not settled yet.
  unresolved,
}

/// A traffic light with its text and its (colour-blind friendly) tokens.
class LightLevel {
  /// The kind of the light.
  final LightLevelKind kind;

  /// The text shown next to the colour.
  final String labelZh;

  /// The colour token (`success` / `warning` / `danger` / `neutral`).
  final String colorToken;

  /// The icon token (colour + text + icon are always shown together).
  final String iconToken;

  /// Creates a [LightLevel].
  const LightLevel(this.kind, this.labelZh, this.colorToken, this.iconToken);

  /// 🟢 適合.
  static const LightLevel suitable =
      LightLevel(LightLevelKind.suitable, '適合', 'success', 'check');

  /// 🟡 留意.
  static const LightLevel caution =
      LightLevel(LightLevelKind.caution, '留意', 'warning', 'alert');

  /// 🔴 少吃.
  static const LightLevel eatLess =
      LightLevel(LightLevelKind.eatLess, '少吃', 'danger', 'cross');

  /// ⚪ 資料不足 — **not** a light value.
  static const LightLevel insufficient =
      LightLevel(LightLevelKind.unknown, '資料不足', 'neutral', 'help');

  /// ⚪ 權重待核定 — **not** a light value; no light may be shown.
  static const LightLevel unresolved =
      LightLevel(LightLevelKind.unresolved, '權重待核定', 'neutral', 'pending');

  /// Maps a 0..100 score to a traffic light using the configured thresholds.
  ///
  /// When the thresholds are not resolved (TBD) the result is
  /// [LightLevel.unresolved] — **never** one of the three light values.
  static LightLevel classify(double score, LightThresholds thresholds) {
    final suitableAt = thresholds.suitableAt;
    final cautionAt = thresholds.cautionAt;
    if (suitableAt == null || cautionAt == null) return LightLevel.unresolved;
    if (score >= suitableAt) return LightLevel.suitable;
    if (score >= cautionAt) return LightLevel.caution;
    return LightLevel.eatLess;
  }

  /// The light of an optional score (`null` → 資料不足).
  static LightLevel fromScore(double? score, LightThresholds thresholds) {
    if (score == null) return LightLevel.insufficient;
    return classify(score, thresholds);
  }

  /// The light of a wire value (the values used by the engine).
  static LightLevel fromLabel(String label) => switch (label) {
        '適合' => LightLevel.suitable,
        '留意' => LightLevel.caution,
        '少吃' => LightLevel.eatLess,
        '權重待核定' => LightLevel.unresolved,
        _ => LightLevel.insufficient,
      };

  /// True for the three real light values.
  bool get isLight => kind == LightLevelKind.suitable ||
      kind == LightLevelKind.caution ||
      kind == LightLevelKind.eatLess;

  @override
  String toString() => labelZh;
}
