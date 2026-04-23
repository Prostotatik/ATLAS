import 'package:flutter/material.dart';
import 'package:flutter_dotenv/flutter_dotenv.dart';
import 'package:provider/provider.dart';
import 'providers/app_state.dart';
import 'screens/map_screen.dart';
import 'services/firebase_bootstrap.dart';
import 'services/gemini_service.dart';
import 'services/simulation_service.dart';
import 'services/storage_service.dart';
import 'utils/theme.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();

  await dotenv.load(fileName: '.env').catchError((_) {});

  await FirebaseBootstrap.ensureInitialized();

  final storage = StorageService();
  await storage.init();

  final gemini = GeminiService(
    dotenv.env['GEMINI_API_KEY'],
    testMode: _envBool('AI_TEST_MODE'),
  );

  final appState = AppState(storage: storage, gemini: gemini);
  appState.attachSimulation(SimulationService(appState));
  await appState.init();

  runApp(
    ChangeNotifierProvider<AppState>.value(
      value: appState,
      child: const AtlasApp(),
    ),
  );
}

bool _envBool(String key) {
  final v = dotenv.env[key]?.trim().toLowerCase();
  return v == '1' || v == 'true' || v == 'yes' || v == 'on';
}

class AtlasApp extends StatelessWidget {
  const AtlasApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'ATLAS — Adaptive Traffic Light AI System',
      debugShowCheckedModeBanner: false,
      theme: AtlasTheme.dark,
      home: const MapScreen(),
    );
  }
}
