/// NutriAccess AI — the offline nutrition traffic-light app (V1).
///
/// The app ships the whole data package inside itself: it never calls the
/// Python engine and never talks to a server.  The only network request of
/// the app is the OpenStreetMap tile request of the map.
library;

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import 'ui/app_scope.dart';
import 'ui/app_state.dart';
import 'ui/screens/map_home_screen.dart';
import 'ui/screens/report_error_screen.dart';
import 'ui/screens/restaurant_detail_screen.dart';
import 'ui/screens/restaurant_list_screen.dart';
import 'ui/theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final state = await AppState.bootstrap();
  runApp(NutriAccessApp(state: state));
}

/// The root of the app.
class NutriAccessApp extends StatelessWidget {
  /// The application state.
  final AppState state;

  /// Creates a [NutriAccessApp].
  const NutriAccessApp({super.key, required this.state});

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: MaterialApp(
        title: 'NutriAccess AI',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        home: const _Home(),
        routes: <String, WidgetBuilder>{
          '/list': (context) => const RestaurantListScreen(),
          '/about': (context) => const AboutScreen(),
          '/restaurant': (context) {
            final id = ModalRoute.of(context)?.settings.arguments as String?;
            return RestaurantDetailScreen(restaurantId: id ?? '');
          },
        },
      ),
    );
  }
}

class _Home extends StatelessWidget {
  const _Home();

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    if (state.loadError != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('NutriAccess AI')),
        body: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              const Text(
                '資料載入失敗',
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 8),
              Text(
                state.loadError!,
                style: const TextStyle(fontSize: 12, color: Colors.black87),
              ),
              const SizedBox(height: 12),
              const Text(
                'App 的離線資料包是產生的（未入版控）。請先執行：\n'
                '  python scripts/fetch_sources.py\n'
                '  python scripts/build_processed.py\n'
                '  python scripts/export_app_data.py\n'
                '  python scripts/build_flutter_assets.py',
                style: TextStyle(fontSize: 12, height: 1.5),
              ),
            ],
          ),
        ),
      );
    }
    return const MapHomeScreen();
  }
}

/// Opens a URL in the browser (the Google Maps link of a restaurant).
Future<void> openExternal(Uri uri) async {
  await launchUrl(uri, mode: LaunchMode.externalApplication);
}
