import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'core/storage/preferences_service.dart';
import 'app/app.dart';
import 'app/providers.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Set system UI overlay style to match midnight navy aesthetic
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      statusBarIconBrightness: Brightness.light,
      systemNavigationBarColor: Color(0xFF090D1A),
      systemNavigationBarIconBrightness: Brightness.light,
    ),
  );

  // Initialize persistent preferences and load API keys from secure storage
  final sharedPreferences = await SharedPreferences.getInstance();
  final preferencesService = await PreferencesService.create(sharedPreferences);

  runApp(
    ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(sharedPreferences),
        preferencesServiceProvider.overrideWithValue(preferencesService),
      ],
      child: const VisionMateApp(),
    ),
  );
}
