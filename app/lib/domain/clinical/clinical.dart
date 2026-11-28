/// The clinical hard constraints (過敏／每餐醣類上限／每餐鈉上限).
///
/// Hard constraints are checked **before** any ranking and can never be
/// offset by a high score:
///
/// * an allergen hit excludes the dish;
/// * exceeding the per-meal carbohydrate cap excludes the dish;
/// * exceeding the sodium cap excludes the dish;
/// * a limit that has **not** been set must not be reported as "compliant" —
///   the result is 「待確認」 (unknown).
library;

import '../models/models.dart';
import '../scoring/scoring_config.dart';

/// The check status of one constraint.
enum ConstraintStatus {
  /// The constraint is satisfied.
  ok,

  /// The constraint is violated (the dish is excluded).
  violated,

  /// The constraint cannot be evaluated (待確認).
  unknown;

  /// The wire format used by the Python engine.
  String get wire => switch (this) {
        ConstraintStatus.ok => 'ok',
        ConstraintStatus.violated => 'violated',
        ConstraintStatus.unknown => 'unknown',
      };
}

/// One constraint check.
class ConstraintCheck {
  /// The code (`allergen` / `carb_cap` / `sodium_cap`).
  final String code;

  /// The Chinese label.
  final String labelZh;

  /// The status.
  final ConstraintStatus status;

  /// The user readable reason.
  final String reason;

  /// Creates a [ConstraintCheck].
  const ConstraintCheck({
    required this.code,
    required this.labelZh,
    required this.status,
    required this.reason,
  });

  /// True when the constraint is violated.
  bool get isViolated => status == ConstraintStatus.violated;
}

/// The outcome of the hard-constraint evaluation.
class HardCheck {
  /// The overall status.
  final ConstraintStatus status;

  /// The individual checks.
  final List<ConstraintCheck> checks;

  /// Creates a [HardCheck].
  const HardCheck({required this.status, required this.checks});

  /// True when at least one constraint is violated.
  bool get isViolated => status == ConstraintStatus.violated;

  /// The reasons that must be surfaced as 「待確認」.
  List<String> get pendingReasons =>
      checks.where((check) => check.status == ConstraintStatus.unknown).map((check) => check.reason).toList();
}

/// The user's condition (V1: diabetes only, everything else is TBD).
class UserCondition {
  /// The id of the condition preset.
  final String id;

  /// The Chinese label.
  final String labelZh;

  /// Whether the condition is enabled (V1: checked by default).
  final bool enabled;

  /// The per-meal carbohydrate cap in grams (`null` = 待確認).
  final double? carbsLimitGPerMeal;

  /// The per-meal sodium cap in mg (`null` = 待確認).
  final double? sodiumLimitMg;

  /// The allergens / contraindications of the user.
  final List<String> allergies;

  /// The maximum walking distance in metres.
  final int? maxWalkM;

  /// The budget in TWD (used as a price tier threshold, not as an amount).
  final int? budgetTwd;

  /// A note shown in the UI.
  final String note;

  /// Creates a [UserCondition].
  const UserCondition({
    required this.id,
    required this.labelZh,
    required this.enabled,
    required this.carbsLimitGPerMeal,
    required this.sodiumLimitMg,
    required this.allergies,
    required this.maxWalkM,
    required this.budgetTwd,
    required this.note,
  });

  /// The V1 default condition: diabetes, checked, every clinical limit 待確認.
  static UserCondition v1Default({int? maxWalkM}) => UserCondition(
        id: 'v1_diabetes_default',
        labelZh: '糖尿病（V1 預設，僅此一種）',
        enabled: true,
        carbsLimitGPerMeal: null,
        sodiumLimitMg: null,
        allergies: const <String>[],
        maxWalkM: maxWalkM,
        budgetTwd: null,
        note: 'V1 只有糖尿病一種條件，預設勾選；其他五種病延後，不在 V1。',
      );
}

/// The clinical hard-constraint evaluator.
class HardConstraintEvaluator {
  /// The allergen map of the configuration.
  final ClinicalConstraints clinical;

  /// The names of the ingredients (for the user readable reason).
  final Map<String, String> ingredientNames;

  /// Creates a [HardConstraintEvaluator].
  HardConstraintEvaluator({required this.clinical, this.ingredientNames = const <String, String>{}});

  /// Evaluates the hard constraints of [meal] for [condition].
  HardCheck evaluate(UserCondition condition, Meal meal) {
    final checks = <ConstraintCheck>[];

    // --- allergens / contraindications ---------------------------------- //
    if (condition.allergies.isEmpty) {
      checks.add(const ConstraintCheck(
        code: 'allergen',
        labelZh: '過敏／禁忌',
        status: ConstraintStatus.ok,
        reason: '合成病歷未登錄過敏或禁忌（待確認時以醫療團隊設定為準）。',
      ));
    } else {
      final hits = <String>[];
      final unmapped = <String>[];
      for (final allergy in condition.allergies) {
        final keys = lookupAllergen(allergy);
        if (keys == null) {
          unmapped.add(allergy);
          continue;
        }
        final matched = keys.where(meal.ingredientKeys.contains).toList();
        if (matched.isNotEmpty) {
          final names = matched.map((key) => ingredientNames[key] ?? key).join('、');
          hits.add('$allergy（$names）');
        }
      }
      if (hits.isNotEmpty) {
        checks.add(ConstraintCheck(
          code: 'allergen',
          labelZh: '過敏／禁忌',
          status: ConstraintStatus.violated,
          reason: '命中過敏／禁忌：${hits.join('、')}。',
        ));
      } else if (unmapped.isNotEmpty) {
        checks.add(ConstraintCheck(
          code: 'allergen',
          labelZh: '過敏／禁忌',
          status: ConstraintStatus.unknown,
          reason: '過敏原 ${unmapped.join('、')} 未建置成分對應，無法確認是否含有（待確認），不得宣稱不含。',
        ));
      } else {
        checks.add(const ConstraintCheck(
          code: 'allergen',
          labelZh: '過敏／禁忌',
          status: ConstraintStatus.ok,
          reason: '成分明細未命中已登錄的過敏／禁忌成分。',
        ));
      }
    }

    // --- per-meal carbohydrate cap --------------------------------------- //
    final cap = condition.carbsLimitGPerMeal;
    if (cap == null) {
      checks.add(const ConstraintCheck(
        code: 'carb_cap',
        labelZh: '每餐醣類上限',
        status: ConstraintStatus.unknown,
        reason: '每餐醣類上限尚未設定（待確認），不得宣稱符合。',
      ));
    } else if (meal.nutrition.carbsG > cap) {
      checks.add(ConstraintCheck(
        code: 'carb_cap',
        labelZh: '每餐醣類上限',
        status: ConstraintStatus.violated,
        reason: '醣類 ${meal.nutrition.carbsG.round()} g 超過每餐上限 ${cap.round()} g。',
      ));
    } else {
      checks.add(ConstraintCheck(
        code: 'carb_cap',
        labelZh: '每餐醣類上限',
        status: ConstraintStatus.ok,
        reason: '醣類 ${meal.nutrition.carbsG.round()} g 低於每餐上限 ${cap.round()} g。',
      ));
    }

    // --- sodium cap ------------------------------------------------------- //
    final sodiumCap = condition.sodiumLimitMg;
    if (sodiumCap == null) {
      checks.add(const ConstraintCheck(
        code: 'sodium_cap',
        labelZh: '每餐鈉上限',
        status: ConstraintStatus.unknown,
        reason: '每餐鈉上限尚未設定（待確認），不得宣稱符合。',
      ));
    } else if (meal.nutrition.sodiumMg > sodiumCap) {
      checks.add(ConstraintCheck(
        code: 'sodium_cap',
        labelZh: '每餐鈉上限',
        status: ConstraintStatus.violated,
        reason: '鈉 ${meal.nutrition.sodiumMg.round()} mg 超過每餐上限 ${sodiumCap.round()} mg。',
      ));
    } else {
      checks.add(ConstraintCheck(
        code: 'sodium_cap',
        labelZh: '每餐鈉上限',
        status: ConstraintStatus.ok,
        reason: '鈉 ${meal.nutrition.sodiumMg.round()} mg 低於每餐上限 ${sodiumCap.round()} mg。',
      ));
    }

    final status = checks.any((check) => check.isViolated)
        ? ConstraintStatus.violated
        : (checks.any((check) => check.status == ConstraintStatus.unknown)
            ? ConstraintStatus.unknown
            : ConstraintStatus.ok);

    return HardCheck(status: status, checks: checks);
  }

  /// The ingredient keys of an allergen (`null` when it is not mapped).
  List<String>? lookupAllergen(String name) {
    final normalised = name.trim();
    final exact = clinical.allergenMap[normalised];
    if (exact != null) return exact;
    for (final entry in clinical.allergenMap.entries) {
      if (entry.key.contains(normalised) || normalised.contains(entry.key)) {
        return entry.value;
      }
    }
    return null;
  }
}
