/// The "關於" and "回報錯誤" pages (side drawer → 說明).
///
/// V1 has no server: the app never uploads anything.  The error report is
/// therefore composed **locally** and copied to the clipboard by the user.
///
/// The look follows the design system: white cards with the 20px radius and
/// the soft card shadow, the input field of the contract (22px radius, a
/// hairline border that turns vermilion on focus) and the secondary button
/// of the contract for the only action of the page.
library;

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../app_scope.dart';
import '../theme.dart';
import '../widgets/cta_button.dart';
import '../widgets/weights_notice.dart';

/// The about page.
class AboutScreen extends StatelessWidget {
  /// Creates an [AboutScreen].
  const AboutScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('關於')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          DsSpacing.side,
          4,
          DsSpacing.side,
          DsSpacing.bottom,
        ),
        children: <Widget>[
          Text(
            'NutriAccess AI',
            style: DsType.sectionTitle.copyWith(color: DsColors.fg),
          ),
          const SizedBox(height: 4),
          Text(
            '離線營養紅綠燈 App（V1）',
            style: DsType.note.copyWith(color: DsColors.muted),
          ),
          const SizedBox(height: 14),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                _row('資料', '${state.data.restaurants.length} 間餐廳、'
                    '${state.data.meals.length} 道菜色模板、'
                    '${state.data.nutritionByKey.length} 筆每 100g 營養參照'),
                _row('起點', '${state.data.startPoints.length} 個生活圈起點'
                    '（座標由餐廳座標按區域取重心推導，非官方地標）'),
                _row('地圖', 'OpenStreetMap 圖磚（唯一的網路請求；離線時圖磚會空白）'),
                _row('評分', '裝置端計算五維度加權（V1 不連 server、不需帳號）'),
                _row('個人資料', '無帳號、無上傳、無遙測；收藏與最近看過只留在本次執行'),
                _row('相機', 'V1 不申請相機權限、不處理或存放任何照片'),
              ],
            ),
          ),
          const SizedBox(height: 18),
          _Card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  '資料來源',
                  style: DsType.cardTitle.copyWith(color: DsColors.fg),
                ),
                const SizedBox(height: 8),
                Text(
                  '• NTUFOOD 餐廳清單（176 筆，作者書面同意使用；標示來源、不得再散布）\n'
                  '• 食藥署「食品營養成分資料集」（TFDA，開放資料）\n'
                  '• 評分權重設定檔：config/scoring_weights.yaml（唯一的權重來源）',
                  style: DsType.body.copyWith(color: DsColors.inkSoft),
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          WeightsNotice(config: state.config),
          const SizedBox(height: 12),
          _Card(
            child: Text(
              '示範版使用型別推論資料與暫用權重，非臨床核定結果。'
              '權重為暫用值・待營養師顧問核定（目前沒有營養師／醫師顧問在案，'
              '專家適切性評估列為初審後待補）。本 App 的輸出不是醫療建議。',
              style: DsType.body.copyWith(color: DsColors.inkSoft),
            ),
          ),
        ],
      ),
    );
  }

  Widget _row(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          SizedBox(
            width: 58,
            child: Text(
              label,
              style: DsType.note.copyWith(color: DsColors.inkSoft),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: DsType.body.copyWith(color: DsColors.fg),
            ),
          ),
        ],
      ),
    );
  }
}

/// The error-report page (nothing is uploaded — V1 has no server).
class ReportErrorScreen extends StatefulWidget {
  /// Creates a [ReportErrorScreen].
  const ReportErrorScreen({super.key});

  @override
  State<ReportErrorScreen> createState() => _ReportErrorScreenState();
}

class _ReportErrorScreenState extends State<ReportErrorScreen> {
  final TextEditingController _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('回報錯誤')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(
          DsSpacing.side,
          4,
          DsSpacing.side,
          DsSpacing.bottom,
        ),
        children: <Widget>[
          _Card(
            child: Text(
              'V1 不連 server、不上傳任何資料，也沒有任何遙測。'
              '請把店名、菜名與你認為不正確的數字寫在下面，'
              '自行複製給維護者——App 不會自動送出。',
              style: DsType.body.copyWith(color: DsColors.inkSoft),
            ),
          ),
          const SizedBox(height: 14),
          DsFocusRing(
            radius: DsRadii.input,
            child: TextField(
              controller: _controller,
              maxLines: 6,
              style: DsType.body.copyWith(color: DsColors.fg),
              decoration: const InputDecoration(
                labelText: '店名／菜名／你認為不正確的內容',
              ),
            ),
          ),
          const SizedBox(height: 14),
          DsFocusRing(
            radius: DsRadii.pill,
            child: OutlinedButton.icon(
              icon: const Icon(Icons.copy, size: 16),
              label: const Text('複製內容'),
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: _controller.text));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(content: Text('已複製到剪貼簿（本 App 不會上傳任何內容）')),
                );
              },
            ),
          ),
          const SizedBox(height: 14),
          const EstimateDisclaimer(
            text: '回報內容只留在你的裝置與剪貼簿；營養資料本身來自公開的食藥署資料集與'
                'NTUFOOD 餐廳清單，錯的是推論結果，不是來源資料。',
          ),
        ],
      ),
    );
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
