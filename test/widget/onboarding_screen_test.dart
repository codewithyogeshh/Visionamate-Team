import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visionmate/app/providers.dart';
import 'package:visionmate/core/audio/tts_service.dart';
import 'package:visionmate/core/haptics/haptic_patterns.dart';
import 'package:visionmate/core/haptics/haptic_service.dart';
import 'package:visionmate/core/speech/speech_service.dart';
import 'package:visionmate/core/storage/preferences_service.dart';
import 'package:visionmate/features/onboarding/screens/onboarding_screen.dart';

void main() {
  group('First-run Setup Screen Widget Tests', () {
    late SharedPreferences prefs;
    late PreferencesService service;
    late MockTtsService mockTts;
    late MockSpeechService mockSpeech;
    late MockHapticService mockHaptics;
    late GoRouter router;

    Future<Map<String, bool>> allowedAll() async => {
          'camera': true,
          'microphone': true,
          'location': true,
        };

    setUp(() async {
      SharedPreferences.setMockInitialValues({
        'vm_theme_mode': 'dark',
        'vm_language': 'en',
        'vm_haptics_enabled': true,
        'vm_speech_rate': 0.5,
      });
      FlutterSecureStorage.setMockInitialValues({});
      prefs = await SharedPreferences.getInstance();
      service = await PreferencesService.create(prefs);
      mockTts = MockTtsService();
      mockSpeech = MockSpeechService();
      mockHaptics = MockHapticService();
    });

    Future<void> pumpSetup(
      WidgetTester tester, {
      PermissionRequester? requestPermissions,
      ApiKeyVerifier? verifyApiKey,
      UrlOpener? openUrl,
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.resetPhysicalSize);

      router = GoRouter(
        initialLocation: '/onboarding',
        routes: [
          GoRoute(
            path: '/onboarding',
            builder: (context, state) => OnboardingScreen(
              requestPermissions: requestPermissions ?? allowedAll,
              verifyApiKey: verifyApiKey,
              openUrl: openUrl,
            ),
          ),
          GoRoute(
            path: '/',
            builder: (context, state) =>
                const Scaffold(body: Center(child: Text('Dashboard Home'))),
          ),
        ],
      );
      addTearDown(router.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            sharedPreferencesProvider.overrideWithValue(prefs),
            preferencesServiceProvider.overrideWithValue(service),
            ttsServiceProvider.overrideWithValue(mockTts),
            speechServiceProvider.overrideWithValue(mockSpeech),
            hapticServiceProvider.overrideWithValue(mockHaptics),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('speaks first step and switches language to Marathi',
        (WidgetTester tester) async {
      await pumpSetup(tester);

      expect(find.text('Choose Language'), findsOneWidget);
      expect(find.text('Step 1 of 4'), findsOneWidget);
      expect(
        mockTts.spokenHistory.any((m) => m.contains('Choose your language')),
        isTrue,
      );

      await tester.tap(find.text('मराठी'));
      await tester.pumpAndSettle();

      expect(service.language, 'mr');
      expect(find.text('भाषा निवडा'), findsOneWidget);
      expect(find.text('पायरी 1 / 4'), findsOneWidget);
      expect(
        mockTts.spokenHistory,
        contains('मराठी निवडली आहे. पुढे जाण्यासाठी पुढे जा बटण दाबा.'),
      );

      // Next step also uses Marathi.
      await tester.tap(find.text('पुढे जा'));
      await tester.pumpAndSettle();
      expect(find.text('परवानग्या'), findsOneWidget);
      expect(find.text('परवानग्या द्या'), findsOneWidget);
      expect(find.text('कॅमेरा'), findsOneWidget);
    });

    testWidgets('asks permissions, shows and speaks the result, then continues',
        (WidgetTester tester) async {
      await pumpSetup(tester);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Permissions'), findsOneWidget);
      expect(find.text('Not asked'), findsNWidgets(3));

      await tester.tap(find.text('Allow Permissions'));
      await tester.pumpAndSettle();

      expect(find.text('Allowed'), findsNWidgets(3));
      expect(
        mockTts.spokenHistory.any(
          (m) => m.contains('Camera: allowed') && m.contains('All ready'),
        ),
        isTrue,
      );

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Set Up AI Key'), findsOneWidget);
    });

    testWidgets('saves and verifies Gemini key, then completes setup',
        (WidgetTester tester) async {
      String? verifiedKey;
      bool openedBrowser = false;

      await pumpSetup(
        tester,
        verifyApiKey: (key) async {
          verifiedKey = key;
          return true;
        },
        openUrl: (uri) async {
          openedBrowser = uri.toString().contains('aistudio.google.com');
          return true;
        },
      );

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not Now'));
      await tester.pumpAndSettle();
      expect(find.text('Set Up AI Key'), findsOneWidget);

      await tester.tap(find.text('Open AI Studio'));
      await tester.pumpAndSettle();
      expect(openedBrowser, isTrue);

      // Empty key: keep the user on the key step with a clear message.
      await tester.tap(find.text('Save & Test'));
      await tester.pumpAndSettle();
      expect(find.text('Paste the key first, or tap Not Now.'), findsOneWidget);
      expect(find.text('Set Up AI Key'), findsOneWidget);

      await tester.enterText(find.byType(TextField), 'AIza-test-key');
      await tester.tap(find.text('Save & Test'));
      await tester.pumpAndSettle();

      expect(verifiedKey, 'AIza-test-key');
      expect(service.geminiApiKey, 'AIza-test-key');
      expect(find.text('Key checked. AI is ready.'), findsOneWidget);
      expect(
        mockHaptics.triggeredPatterns,
        contains(HapticPattern.actionSuccess),
      );

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      expect(find.text('Setup Complete!'), findsOneWidget);

      await tester.tap(find.text('Start VisionMate'));
      await tester.pumpAndSettle();

      expect(service.isOnboardingCompleted, isTrue);
      expect(find.text('Dashboard Home'), findsOneWidget);
    });

    testWidgets('can skip AI key and finish setup', (WidgetTester tester) async {
      await pumpSetup(tester);

      await tester.tap(find.text('Next'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not Now'));
      await tester.pumpAndSettle();

      // Skip the AI key step.
      await tester.tap(find.text('Not Now'));
      await tester.pumpAndSettle();
      expect(find.text('Setup Complete!'), findsOneWidget);

      await tester.tap(find.text('Start VisionMate'));
      await tester.pumpAndSettle();
      expect(service.isOnboardingCompleted, isTrue);
      expect(service.geminiApiKey, isEmpty);
      expect(find.text('Dashboard Home'), findsOneWidget);
    });
  });
}
