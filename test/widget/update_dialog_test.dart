import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visionmate/app/providers.dart';
import 'package:visionmate/core/audio/tts_service.dart';
import 'package:visionmate/core/coordinator/unified_voice_controller.dart';
import 'package:visionmate/core/haptics/haptic_service.dart';
import 'package:visionmate/core/speech/speech_service.dart';
import 'package:visionmate/core/storage/preferences_service.dart';
import 'package:visionmate/core/update/in_app_update_service.dart';
import 'package:visionmate/core/update/update_dialog.dart';

class _FakeUpdateService extends InAppUpdateService {
  _FakeUpdateService(super.preferences);

  bool online = true;
  bool enoughSpace = true;
  String result = 'started';
  bool waitForCancel = false;
  final List<String> openedUrls = [];
  UpdateCancelToken? lastToken;

  @override
  Future<bool> hasInternet() async => online;

  @override
  Future<bool> hasEnoughSpace(UpdateInfo update) async => enoughSpace;

  @override
  Future<void> dismissVersion(String version) async {}

  @override
  Future<void> openUrl(String url) async {
    openedUrls.add(url);
  }

  @override
  Future<String> downloadAndInstall(
    UpdateInfo update, {
    void Function(double? progress)? onProgress,
    UpdateCancelToken? cancelToken,
  }) async {
    lastToken = cancelToken;
    onProgress?.call(0.4);
    if (waitForCancel) {
      final completer = Completer<String>();
      cancelToken?.addListener(() {
        if (!completer.isCompleted) completer.complete('cancelled');
      });
      return completer.future;
    }
    return result;
  }
}

class _PromptHost extends ConsumerStatefulWidget {
  final UpdateInfo update;

  const _PromptHost(this.update);

  @override
  ConsumerState<_PromptHost> createState() => _PromptHostState();
}

class _PromptHostState extends ConsumerState<_PromptHost> {
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: ElevatedButton(
          onPressed: () {
            showUpdatePrompt(
              context: context,
              ref: ref,
              update: widget.update,
            );
          },
          child: const Text('open'),
        ),
      ),
    );
  }
}

void main() {
  const update = UpdateInfo(
    version: '1.0.10+11',
    downloadUrl: 'https://example.com/download/visionmate-1.0.10+11.apk',
    releaseNotes: 'Bug fixes',
  );

  late SharedPreferences prefs;
  late MockTtsService tts;
  late UnifiedVoiceController voice;
  late _FakeUpdateService updateService;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'vm_language': 'mr',
      'vm_haptics_enabled': true,
    });
    prefs = await SharedPreferences.getInstance();
    tts = MockTtsService();
    voice = UnifiedVoiceController(
      ttsService: tts,
      speechService: MockSpeechService(),
      hapticService: MockHapticService(),
    );
    updateService = _FakeUpdateService(PreferencesService(prefs));
  });

  tearDown(() {
    voice.dispose();
  });

  Widget createWidget() {
    return ProviderScope(
      overrides: [
        sharedPreferencesProvider.overrideWithValue(prefs),
        inAppUpdateServiceProvider.overrideWithValue(updateService),
        unifiedVoiceControllerProvider.overrideWithValue(voice),
      ],
      child: const MaterialApp(home: _PromptHost(update)),
    );
  }

  Future<void> openPrompt(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(createWidget());
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();

    expect(find.text('नवीन अपडेट उपलब्ध'), findsOneWidget);
    expect(find.textContaining('1.0.10+11'), findsOneWidget);
  }

  Future<void> confirmUpdate(WidgetTester tester) async {
    await tester.tap(find.text('अपडेट करा'));
    await tester.pump();
    await tester.pump();
    await tester.pump();
  }

  testWidgets('shows the stop button and cancels a running download',
      (WidgetTester tester) async {
    updateService.waitForCancel = true;
    await openPrompt(tester);

    await confirmUpdate(tester);

    expect(find.text('अपडेट डाउनलोड होत आहे'), findsOneWidget);
    expect(find.text('40%'), findsOneWidget);
    expect(find.text('थांबवा'), findsOneWidget);

    await tester.tap(find.text('थांबवा'));
    await tester.pump();

    expect(updateService.lastToken!.isCancelled, isTrue);

    await tester.pumpAndSettle();

    expect(find.text('अपडेट डाउनलोड होत आहे'), findsNothing);
    expect(find.text('थांबवा'), findsNothing);
    expect(tts.spokenHistory, contains('डाउनलोड थांबवले.'));
  });

  testWidgets('shows the no internet message before downloading',
      (WidgetTester tester) async {
    updateService.online = false;
    await openPrompt(tester);

    await tester.tap(find.text('अपडेट करा'));
    await tester.pumpAndSettle();

    expect(find.text('इंटरनेट नाही'), findsOneWidget);
    expect(
      find.text('इंटरनेट कनेक्शन नाही. इंटरनेट चालू करा आणि पुन्हा प्रयत्न करा.'),
      findsOneWidget,
    );
    expect(find.text('अपडेट डाउनलोड होत आहे'), findsNothing);

    await tester.tap(find.text('ठीक आहे'));
    await tester.pumpAndSettle();
    expect(find.text('इंटरनेट नाही'), findsNothing);
  });

  testWidgets('shows the no space message before downloading',
      (WidgetTester tester) async {
    updateService.enoughSpace = false;
    await openPrompt(tester);

    await tester.tap(find.text('अपडेट करा'));
    await tester.pumpAndSettle();

    expect(find.text('जागा कमी आहे'), findsOneWidget);
    expect(
      find.text(
        'फोनमध्ये पुरेशी जागा नाही. थोडी जागा मोकळी करा आणि पुन्हा प्रयत्न करा.',
      ),
      findsOneWidget,
    );
    expect(find.text('अपडेट डाउनलोड होत आहे'), findsNothing);

    await tester.tap(find.text('ठीक आहे'));
    await tester.pumpAndSettle();
    expect(find.text('जागा कमी आहे'), findsNothing);
  });

  testWidgets(
      'shows the checksum failed dialog, speaks the message and opens the browser',
      (WidgetTester tester) async {
    updateService.result = 'checksum_failed';
    await openPrompt(tester);

    await confirmUpdate(tester);
    await tester.pumpAndSettle();

    expect(find.text('अपडेट डाउनलोड होत आहे'), findsNothing);
    expect(find.text('फाइल तपासणी पूर्ण झाली नाही'), findsOneWidget);
    expect(
      find.text('डाउनलोड केलेली फाइल तपासता आली नाही. ब्राउझरमध्ये डाउनलोड उघडत आहे.'),
      findsOneWidget,
    );
    expect(updateService.openedUrls, isEmpty);
    expect(
      tts.spokenHistory,
      contains('फाइल तपासणी पूर्ण झाली नाही. ब्राउझरमध्ये डाउनलोड उघडत आहे.'),
    );

    await tester.tap(find.text('ठीक आहे'));
    await tester.pumpAndSettle();

    expect(find.text('फाइल तपासणी पूर्ण झाली नाही'), findsNothing);
    expect(updateService.openedUrls, contains(update.downloadUrl));
  });

  testWidgets('shows the checksum dialog when checksum is missing',
      (WidgetTester tester) async {
    updateService.result = 'checksum_missing';
    await openPrompt(tester);

    await confirmUpdate(tester);
    await tester.pumpAndSettle();

    expect(find.text('फाइल तपासणी पूर्ण झाली नाही'), findsOneWidget);
    expect(
      find.text('डाउनलोड केलेली फाइल तपासता आली नाही. ब्राउझरमध्ये डाउनलोड उघडत आहे.'),
      findsOneWidget,
    );
    expect(updateService.openedUrls, isEmpty);

    await tester.tap(find.text('ठीक आहे'));
    await tester.pumpAndSettle();

    expect(updateService.openedUrls, contains(update.downloadUrl));
  });

  testWidgets('shows the cancelled message when download returns cancelled',
      (WidgetTester tester) async {
    updateService.result = 'cancelled';
    await openPrompt(tester);

    await confirmUpdate(tester);
    await tester.pumpAndSettle();

    expect(find.text('अपडेट डाउनलोड होत आहे'), findsNothing);
    expect(tts.spokenHistory, contains('डाउनलोड थांबवले.'));
    expect(updateService.openedUrls, isEmpty);
  });
}
