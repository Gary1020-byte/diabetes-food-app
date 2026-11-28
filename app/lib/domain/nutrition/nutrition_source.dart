/// The pluggable nutrition source (V1 extension point).
///
/// V1 contains **no** vision model and **no** image data: the app never asks
/// for the camera, never stores a photo and never calls a vision model.  The
/// visual source below is only a placeholder for V2.
library;

import '../models/models.dart';

/// A source of per-100 g nutrition values.
abstract class NutritionSource {
  /// The source id (`tfda` / `usda` / `type-inferred` / `model-derived`).
  String get id;

  /// The Chinese display name.
  String get displayNameZh;

  /// Whether the source can be used right now.
  bool isAvailable();

  /// The per-100 g values of an ingredient (`null` when unknown).
  NutritionValue? per100g(String ingredientKey);
}

/// The TFDA (食藥署) per-100 g reference values — the formal V1 source.
class TfdaNutritionSource implements NutritionSource {
  /// The reference values by ingredient key.
  final Map<String, NutritionValue> byIngredientKey;

  /// Creates a [TfdaNutritionSource].
  TfdaNutritionSource(this.byIngredientKey);

  @override
  String get id => 'tfda';

  @override
  String get displayNameZh => '食藥署食品營養成分資料集';

  @override
  bool isAvailable() => byIngredientKey.isNotEmpty;

  @override
  NutritionValue? per100g(String ingredientKey) => byIngredientKey[ingredientKey];
}

/// The photo-recognition (vision model) source — **not implemented in V1**.
class VisionNutritionSource implements NutritionSource {
  /// Creates a [VisionNutritionSource] (never available in V1).
  VisionNutritionSource();

  @override
  String get id => 'model-derived';

  @override
  String get displayNameZh => '照片辨識（視覺模型）';

  @override
  bool isAvailable() => false;

  @override
  NutritionValue? per100g(String ingredientKey) {
    throw UnimplementedError(
      'V1 不含視覺模型與影像資料；營養來源擴充點保留給 V2。',
    );
  }
}
