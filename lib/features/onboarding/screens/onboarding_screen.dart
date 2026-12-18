import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/providers.dart';
import '../../../app/theme/accessibility_tokens.dart';
import '../../../app/theme/app_colors.dart';
import '../../../core/haptics/haptic_patterns.dart';
import '../../../core/widgets/accessible_action_button.dart';

/// Asks for camera, microphone and location. Returns which ones are allowed.
typedef PermissionRequester = Future<Map<String, bool>> Function();

/// Checks that a Gemini API key works.
typedef ApiKeyVerifier = Future<bool> Function(String apiKey);

/// Opens a web page in the phone browser.
typedef UrlOpener = Future<bool> Function(Uri uri);

const String _geminiKeyPageUrl = 'https://aistudio.google.com/app/apikey';

/// Spoken, simple first-run setup:
/// 1. Language  2. Permissions  3. AI key (free, optional)  4. Done
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({
    super.key,
    this.requestPermissions,
    this.verifyApiKey,
    this.openUrl,
  });

  final PermissionRequester? requestPermissions;
  final ApiKeyVerifier? verifyApiKey;
  final UrlOpener? openUrl;

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  static const int _totalSteps = 4;

  int _step = 0;
  final TextEditingController _keyController = TextEditingController();
  Map<String, bool>? _permissionResults;
  bool _busy = false;
  bool _keyVerified = false;
  String _keyMessage = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _speakStep();
    });
  }

  @override
  void dispose() {
    _keyController.dispose();
    super.dispose();
  }

  String get _languageCode =>
      ref.read(localeProvider).languageCode;

  _SetupCopy _copy() => _SetupCopy.of(_languageCode);

  Future<void> _speak(String text) async {
    if (!mounted) return;
    await ref.read(unifiedVoiceControllerProvider).speak(text, interrupt: true);
  }

  void _speakStep() {
    final c = _copy();
    switch (_step) {
      case 0:
        _speak(c.languageSpoken);
        break;
      case 1:
        _speak(c.permissionsSpoken);
        break;
      case 2:
        _speak(c.keySpoken);
        break;
      default:
        _speak(c.doneSpoken);
    }
  }

  void _goToStep(int step) {
    final c = _copy();
    ref.read(hapticServiceProvider).trigger(HapticPattern.lightTap);
    setState(() {
      _step = step;
    });
    if (step == 2) {
      final saved = ref.read(preferencesServiceProvider).geminiApiKey;
      if (saved.isNotEmpty && _keyController.text.isEmpty) {
        _keyController.text = saved;
      }
    }
    _speak(c.stepSpoken(step));
  }

  Future<void> _selectLanguage(String code) async {
    final haptics = ref.read(hapticServiceProvider);
    final voice = ref.read(unifiedVoiceControllerProvider);
    await ref.read(localeProvider.notifier).setLocale(code);
    await haptics.trigger(HapticPattern.actionSuccess);
    final c = _SetupCopy.of(code);
    await voice.speak(c.languageSelected, interrupt: true);
  }

  Future<Map<String, bool>> _defaultRequestPermissions() async {
    final statuses = await <Permission>[
      Permission.camera,
      Permission.microphone,
      Permission.locationWhenInUse,
    ].request();
    return <String, bool>{
      'camera': statuses[Permission.camera]?.isGranted ?? false,
      'microphone': statuses[Permission.microphone]?.isGranted ?? false,
      'location':
          statuses[Permission.locationWhenInUse]?.isGranted ?? false,
    };
  }

  Future<void> _requestPermissions() async {
    final c = _copy();
    final haptics = ref.read(hapticServiceProvider);
    final voice = ref.read(unifiedVoiceControllerProvider);
    await voice.speak(c.askingPermissions, interrupt: true);

    Map<String, bool> results;
    try {
      results = await (widget.requestPermissions ??
          _defaultRequestPermissions)();
    } catch (_) {
      results = <String, bool>{
        'camera': false,
        'microphone': false,
        'location': false,
      };
    }
    if (!mounted) return;

    setState(() => _permissionResults = results);
    final allAllowed = results.values.every((v) => v);
    await haptics.trigger(
      allAllowed ? HapticPattern.actionSuccess : HapticPattern.lightTap,
    );
    await voice.speak(c.permissionsResult(results), interrupt: true);
  }

  Future<void> _openKeyPage() async {
    final c = _copy();
    final opener = widget.openUrl ??
        (uri) => launchUrl(uri, mode: LaunchMode.externalApplication);
    bool opened = false;
    try {
      opened = await opener(Uri.parse(_geminiKeyPageUrl));
    } catch (_) {
      opened = false;
    }
    if (!opened) {
      await _speak(c.browserFailed);
    }
  }

  Future<void> _saveAndTestKey() async {
    final c = _copy();
    final haptics = ref.read(hapticServiceProvider);
    final voice = ref.read(unifiedVoiceControllerProvider);
    final prefs = ref.read(preferencesServiceProvider);

    var key = _keyController.text.trim();
    if (key.isEmpty) {
      setState(() {
        _keyMessage = c.keyEmpty;
        _keyVerified = false;
      });
      await haptics.trigger(HapticPattern.actionError);
      await voice.speak(c.keyEmpty, interrupt: true);
      return;
    }
    if (key.startsWith('Q.Ab8RN')) key = 'A$key';

    setState(() {
      _busy = true;
      _keyMessage = c.testingKey;
      _keyVerified = false;
    });

    bool ok = false;
    try {
      if (widget.verifyApiKey != null) {
        ok = await widget.verifyApiKey!(key);
      } else {
        ok = await ref
            .read(geminiVisionServiceProvider)
            .testConnection(customKey: key);
      }
    } catch (_) {
      ok = false;
    }

    await prefs.setGeminiApiKey(key);
    if (!mounted) return;

    setState(() {
      _busy = false;
      _keyVerified = ok;
      _keyMessage = ok ? c.keyVerified : c.keyUnverified;
    });
    await haptics.trigger(
      ok ? HapticPattern.actionSuccess : HapticPattern.actionError,
    );
    await voice.speak(
      ok ? c.keyVerified : c.keyUnverified,
      interrupt: true,
    );
  }

  Future<void> _finishSetup() async {
    final prefs = ref.read(preferencesServiceProvider);
    await prefs.setOnboardingCompleted(true);
    await ref.read(hapticServiceProvider).trigger(HapticPattern.actionSuccess);
    if (!mounted) return;
    context.go('/');
  }

  @override
  Widget build(BuildContext context) {
    // Watch the locale so the whole setup changes language at once.
    final locale = ref.watch(localeProvider);
    final c = _SetupCopy.of(locale.languageCode);

    return Scaffold(
      backgroundColor: AppColors.backgroundDark,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(
                child: Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: const Color(0xFF16233B),
                    borderRadius:
                        BorderRadius.circular(AccessibilityTokens.radiusM),
                    border: Border.all(color: AppColors.primaryCyan, width: 2),
                  ),
                  child: const Icon(
                    Icons.remove_red_eye_rounded,
                    color: AppColors.primaryCyan,
                    size: 32,
                  ),
                ),
              ),
              const SizedBox(height: AccessibilityTokens.spaceM),
              Text(
                c.stepLabel(_step + 1, _totalSteps),
                style: const TextStyle(
                  color: AppColors.primaryCyan,
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: AccessibilityTokens.spaceS),
              Expanded(
                child: SingleChildScrollView(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: _buildStepBody(c, locale.languageCode),
                  ),
                ),
              ),
              TextButton.icon(
                icon: const Icon(Icons.volume_up_rounded,
                    color: AppColors.primaryCyan),
                label: Text(
                  c.repeat,
                  style: const TextStyle(
                      color: AppColors.primaryCyan, fontSize: 16),
                ),
                onPressed: _speakStep,
              ),
              const SizedBox(height: AccessibilityTokens.spaceS),
              ..._buildActions(c),
              if (_step > 0)
                TextButton(
                  onPressed: () => _goToStep(_step - 1),
                  child: Text(
                    c.back,
                    style: const TextStyle(
                        color: AppColors.textSecondaryDark, fontSize: 15),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildStepBody(_SetupCopy c, String langCode) {
    switch (_step) {
      case 0:
        return _buildLanguageStep(c, langCode);
      case 1:
        return _buildPermissionsStep(c);
      case 2:
        return _buildKeyStep(c);
      default:
        return _buildDoneStep(c);
    }
  }

  Widget _buildTitleAndBody(_SetupCopy c, String title, String body) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.displayMedium?.copyWith(
                color: Colors.white,
                fontWeight: FontWeight.w800,
                fontSize: 24,
              ),
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AccessibilityTokens.spaceM),
        Text(
          body,
          style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                color: AppColors.textSecondaryDark,
                fontSize: 17,
                height: 1.5,
              ),
        ),
      ],
    );
  }

  Widget _buildLanguageStep(_SetupCopy c, String currentCode) {
    final options = <Map<String, String>>[
      {'code': 'mr', 'label': c.optionMr, 'sub': c.optionMrSub},
      {'code': 'hi', 'label': c.optionHi, 'sub': c.optionHiSub},
      {'code': 'en', 'label': c.optionEn, 'sub': c.optionEnSub},
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTitleAndBody(c, c.languageTitle, c.languageBody),
        const SizedBox(height: AccessibilityTokens.spaceM),
        ...options.map((o) {
          final selected = currentCode == o['code'];
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Semantics(
              button: true,
              selected: selected,
              label: '${o['label']}. ${o['sub']}',
              excludeSemantics: true,
              child: Material(
                color: selected
                    ? const Color(0xFF1E2D4A)
                    : const Color(0xFF162035),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: selected ? AppColors.primaryCyan : Colors.white12,
                    width: selected ? 2 : 1,
                  ),
                ),
                child: InkWell(
                  borderRadius: BorderRadius.circular(16),
                  onTap: () => _selectLanguage(o['code']!),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 18,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                o['label']!,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 19,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                o['sub']!,
                                style: const TextStyle(
                                  color: AppColors.textSecondaryDark,
                                  fontSize: 13,
                                ),
                              ),
                            ],
                          ),
                        ),
                        if (selected)
                          const Icon(
                            Icons.check_circle_rounded,
                            color: AppColors.primaryCyan,
                            size: 26,
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _buildPermissionsStep(_SetupCopy c) {
    final results = _permissionResults;
    Widget row(String label, bool? allowed) {
      final icon = allowed == null
          ? Icons.help_outline_rounded
          : (allowed ? Icons.check_circle_rounded : Icons.cancel_rounded);
      final color = allowed == null
          ? AppColors.textSecondaryDark
          : (allowed ? AppColors.successGreen : AppColors.warningAmber);
      final valueText =
          allowed == null ? c.notAsked : (allowed ? c.allowed : c.notAllowed);
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(
          children: [
            Icon(icon, color: color, size: 24),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
            Text(
              valueText,
              style: TextStyle(
                color: color,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTitleAndBody(c, c.permissionsTitle, c.permissionsBody),
        const SizedBox(height: AccessibilityTokens.spaceM),
        row(c.permissionCamera, results?['camera']),
        row(c.permissionMicrophone, results?['microphone']),
        row(c.permissionLocation, results?['location']),
      ],
    );
  }

  Widget _buildKeyStep(_SetupCopy c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildTitleAndBody(c, c.keyTitle, c.keyBody),
        const SizedBox(height: AccessibilityTokens.spaceM),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: AppColors.primaryCyan,
            side: const BorderSide(color: AppColors.primaryCyan),
            minimumSize: const Size.fromHeight(56),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
            ),
          ),
          icon: const Icon(Icons.open_in_browser_rounded),
          label: Text(
            c.openStudio,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
          ),
          onPressed: _openKeyPage,
        ),
        const SizedBox(height: AccessibilityTokens.spaceM),
        TextField(
          controller: _keyController,
          autocorrect: false,
          enableSuggestions: false,
          style: const TextStyle(color: Colors.white, fontSize: 15),
          decoration: InputDecoration(
            labelText: c.keyFieldLabel,
            labelStyle: const TextStyle(color: AppColors.primaryCyan),
            hintText: c.keyFieldHint,
            hintStyle: const TextStyle(color: Colors.white38),
            filled: true,
            fillColor: const Color(0xFF162035),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide: const BorderSide(color: Colors.white12),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(14),
              borderSide:
                  const BorderSide(color: AppColors.primaryCyan, width: 1.5),
            ),
          ),
        ),
        if (_keyMessage.isNotEmpty) ...[
          const SizedBox(height: AccessibilityTokens.spaceS),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            decoration: BoxDecoration(
              color: (_keyVerified
                      ? AppColors.successGreen
                      : AppColors.warningAmber)
                  .withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: (_keyVerified
                        ? AppColors.successGreen
                        : AppColors.warningAmber)
                    .withValues(alpha: 0.4),
              ),
            ),
            child: Text(
              _keyMessage,
              style: TextStyle(
                color: _keyVerified
                    ? AppColors.successGreen
                    : AppColors.warningAmber,
                fontSize: 14,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildDoneStep(_SetupCopy c) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Icon(
          Icons.check_circle_rounded,
          color: AppColors.successGreen,
          size: 72,
        ),
        const SizedBox(height: AccessibilityTokens.spaceM),
        _buildTitleAndBody(c, c.doneTitle, c.doneBody),
      ],
    );
  }

  List<Widget> _buildActions(_SetupCopy c) {
    switch (_step) {
      case 0:
        return [
          AccessibleActionButton(
            label: c.next,
            icon: Icons.arrow_forward_rounded,
            onPressed: () => _goToStep(1),
          ),
        ];
      case 1:
        if (_permissionResults == null) {
          return [
            AccessibleActionButton(
              label: c.allowPermissions,
              icon: Icons.verified_user_rounded,
              onPressed: _requestPermissions,
            ),
            const SizedBox(height: AccessibilityTokens.spaceS),
            OutlinedButton(
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryCyan,
                side: const BorderSide(color: AppColors.primaryCyan),
                minimumSize: const Size.fromHeight(52),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: () => _goToStep(2),
              child: Text(
                c.notNow,
                style:
                    const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
          ];
        }
        return [
          AccessibleActionButton(
            label: c.next,
            icon: Icons.arrow_forward_rounded,
            onPressed: () => _goToStep(2),
          ),
        ];
      case 2:
        if (_keyVerified) {
          return [
            AccessibleActionButton(
              label: c.next,
              icon: Icons.arrow_forward_rounded,
              onPressed: () => _goToStep(3),
            ),
          ];
        }
        return [
          AccessibleActionButton(
            label: _busy ? c.testingKey : c.saveAndTest,
            icon: Icons.key_rounded,
            isLoading: _busy,
            onPressed: _busy ? null : _saveAndTestKey,
          ),
          const SizedBox(height: AccessibilityTokens.spaceS),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppColors.primaryCyan,
              side: const BorderSide(color: AppColors.primaryCyan),
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: _busy ? null : () => _goToStep(3),
            child: Text(
              c.notNow,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ];
      default:
        return [
          AccessibleActionButton(
            label: c.start,
            icon: Icons.check_circle_rounded,
            onPressed: _finishSetup,
          ),
        ];
    }
  }
}

/// All spoken and visible text for the setup, in English, Hindi and Marathi.
class _SetupCopy {
  final String languageTitle;
  final String languageBody;
  final String languageSpoken;
  final String languageSelected;
  final String optionMr;
  final String optionMrSub;
  final String optionHi;
  final String optionHiSub;
  final String optionEn;
  final String optionEnSub;
  final String next;
  final String back;
  final String repeat;
  final String permissionsTitle;
  final String permissionsBody;
  final String permissionsSpoken;
  final String askingPermissions;
  final String allowPermissions;
  final String notNow;
  final String permissionCamera;
  final String permissionMicrophone;
  final String permissionLocation;
  final String allowed;
  final String notAllowed;
  final String notAsked;
  final String keyTitle;
  final String keyBody;
  final String keySpoken;
  final String openStudio;
  final String keyFieldLabel;
  final String keyFieldHint;
  final String saveAndTest;
  final String testingKey;
  final String keyEmpty;
  final String keyVerified;
  final String keyUnverified;
  final String browserFailed;
  final String doneTitle;
  final String doneBody;
  final String doneSpoken;
  final String start;
  final String Function(int step) stepSpoken;
  final String Function(Map<String, bool> results) permissionsResult;

  const _SetupCopy({
    required this.languageTitle,
    required this.languageBody,
    required this.languageSpoken,
    required this.languageSelected,
    required this.optionMr,
    required this.optionMrSub,
    required this.optionHi,
    required this.optionHiSub,
    required this.optionEn,
    required this.optionEnSub,
    required this.next,
    required this.back,
    required this.repeat,
    required this.permissionsTitle,
    required this.permissionsBody,
    required this.permissionsSpoken,
    required this.askingPermissions,
    required this.allowPermissions,
    required this.notNow,
    required this.permissionCamera,
    required this.permissionMicrophone,
    required this.permissionLocation,
    required this.allowed,
    required this.notAllowed,
    required this.notAsked,
    required this.keyTitle,
    required this.keyBody,
    required this.keySpoken,
    required this.openStudio,
    required this.keyFieldLabel,
    required this.keyFieldHint,
    required this.saveAndTest,
    required this.testingKey,
    required this.keyEmpty,
    required this.keyVerified,
    required this.keyUnverified,
    required this.browserFailed,
    required this.doneTitle,
    required this.doneBody,
    required this.doneSpoken,
    required this.start,
    required this.stepSpoken,
    required this.permissionsResult,
  });

  static _SetupCopy of(String code) {
    switch (code) {
      case 'mr':
        return _mr;
      case 'hi':
        return _hi;
      case 'en':
      default:
        return _en;
    }
  }

  static const _en = _SetupCopy(
    languageTitle: 'Choose Language',
    languageBody:
        'VisionMate will speak in your language. Choose the language you like best. You can change it later in Settings.',
    languageSpoken:
        'Welcome to VisionMate setup. Step 1 of 4. Choose your language. Select Marathi, Hindi or English.',
    languageSelected: 'English selected. Tap Next to continue.',
    optionMr: 'मराठी',
    optionMrSub: 'Marathi voice and menu',
    optionHi: 'हिंदी',
    optionHiSub: 'Hindi voice and menu',
    optionEn: 'English',
    optionEnSub: 'English voice and menu',
    next: 'Next',
    back: 'Back',
    repeat: 'Repeat Spoken Instructions',
    permissionsTitle: 'Permissions',
    permissionsBody:
        'VisionMate needs these permissions:\n\n• Camera — to see around you, read text and find objects\n• Microphone — to hear your voice commands\n• Location — for walking directions and SOS\n\nYour photos and data are not sold to anyone.',
    permissionsSpoken:
        'Step 2 of 4. Permissions. VisionMate needs camera to see around you, microphone to hear your voice, and location for directions. Tap Allow Permissions below.',
    askingPermissions: 'Please allow the permissions on the screen.',
    allowPermissions: 'Allow Permissions',
    notNow: 'Not Now',
    permissionCamera: 'Camera',
    permissionMicrophone: 'Microphone',
    permissionLocation: 'Location',
    allowed: 'Allowed',
    notAllowed: 'Not allowed',
    notAsked: 'Not asked',
    keyTitle: 'Set Up AI Key',
    keyBody:
        'AI features need a free Google Gemini key. Do this only once:\n\n1. Tap "Open AI Studio" below.\n2. Sign in with your Google account.\n3. Tap "Create API key" and copy the key.\n4. Come back to VisionMate, paste the key below and tap "Save & Test".\n\nIf you skip this now, some features work in simple local mode. You can add the key later in Settings.',
    keySpoken:
        'Step 3 of 4. AI key. AI features need a free Google Gemini key. Tap Open AI Studio, copy your key, then paste it here and tap Save and Test. You can also tap Not Now.',
    openStudio: 'Open AI Studio',
    keyFieldLabel: 'Gemini API Key',
    keyFieldHint: 'Paste your key here',
    saveAndTest: 'Save & Test',
    testingKey: 'Checking the key...',
    keyEmpty: 'Paste the key first, or tap Not Now.',
    keyVerified: 'Key checked. AI is ready.',
    keyUnverified:
        'Key saved, but it could not be checked now. Check your internet. You can test it later in Settings.',
    browserFailed: 'Could not open the browser. Open aistudio.google.com on your phone.',
    doneTitle: 'Setup Complete!',
    doneBody:
        'VisionMate is ready. Tap anywhere on the screen and the voice will guide you. Tap the button below to start. You can change all of this later in Settings.',
    doneSpoken:
        'Step 4 of 4. Setup complete. VisionMate is ready. Tap Start VisionMate to begin.',
    start: 'Start VisionMate',
    stepSpoken: _enStepSpoken,
    permissionsResult: _enPermissionsResult,
  );

  static String _enStepSpoken(int step) {
    switch (step) {
      case 0:
        return _en.languageSpoken;
      case 1:
        return _en.permissionsSpoken;
      case 2:
        return _en.keySpoken;
      default:
        return _en.doneSpoken;
    }
  }

  static String _enPermissionsResult(Map<String, bool> r) {
    final parts = <String>[
      'Camera: ${r['camera'] == true ? 'allowed' : 'not allowed'}',
      'Microphone: ${r['microphone'] == true ? 'allowed' : 'not allowed'}',
      'Location: ${r['location'] == true ? 'allowed' : 'not allowed'}',
    ];
    final all = r.values.every((v) => v);
    return '${parts.join('. ')}. ${all ? 'All ready. Tap Next to continue.' : 'You can allow the rest later in your phone settings. Tap Next to continue.'}';
  }

  static const _hi = _SetupCopy(
    languageTitle: 'भाषा चुनें',
    languageBody:
        'VisionMate आपकी भाषा में बोलेगा। अपनी पसंदीदा भाषा चुनें। इसे बाद में सेटिंग्स में बदल सकते हैं।',
    languageSpoken:
        'VisionMate सेटअप में स्वागत है। पायरी 1, कुल 4। अपनी भाषा चुनें। मराठी, हिंदी या अंग्रेजी चुनें।',
    languageSelected: 'हिंदी चुनी गई है। आगे बढ़ने के लिए आगे बटन दबाएं।',
    optionMr: 'मराठी',
    optionMrSub: 'मराठी आवाज और मेनू',
    optionHi: 'हिंदी',
    optionHiSub: 'हिंदी आवाज और मेनू',
    optionEn: 'English',
    optionEnSub: 'अंग्रेजी आवाज और मेनू',
    next: 'आगे',
    back: 'पीछे',
    repeat: 'निर्देश फिर से सुनें',
    permissionsTitle: 'अनुमतियां',
    permissionsBody:
        'VisionMate को इन अनुमतियों की जरूरत है:\n\n• कैमरा — आसपास देखने, टेक्स्ट पढ़ने और चीजें पहचानने के लिए\n• माइक्रोफोन — आपकी आवाज सुनने के लिए\n• लोकेशन — रास्ता और SOS के लिए\n\nआपकी फोटो और डेटा किसी को नहीं बेची जाती।',
    permissionsSpoken:
        'पायरी 2, कुल 4। अनुमतियां। VisionMate को आसपास देखने के लिए कैमरा, आवाज सुनने के लिए माइक्रोफोन और रास्ते के लिए लोकेशन चाहिए। नीचे अनुमतियां दें बटन दबाएं।',
    askingPermissions: 'स्क्रीन पर अनुमतियां दें।',
    allowPermissions: 'अनुमतियां दें',
    notNow: 'अभी नहीं',
    permissionCamera: 'कैमरा',
    permissionMicrophone: 'माइक्रोफोन',
    permissionLocation: 'लोकेशन',
    allowed: 'मंजूर',
    notAllowed: 'मंजूर नहीं',
    notAsked: 'नहीं पूछा',
    keyTitle: 'AI की सेट करें',
    keyBody:
        'AI सुविधाओं के लिए मुफ्त Google Gemini की जरूरत है। यह सिर्फ एक बार करें:\n\n1. नीचे "AI Studio खोलें" दबाएं।\n2. Google खाते से लॉगिन करें।\n3. "Create API key" दबाएं और की कॉपी करें।\n4. VisionMate पर वापस आएं, की यहां पेस्ट करें और "सेव व टेस्ट" दबाएं।\n\nअभी छोड़ दें तो कुछ सुविधाएं सरल लोकल मोड में चलेंगी। की बाद में सेटिंग्स में डाल सकते हैं।',
    keySpoken:
        'पायरी 3, कुल 4। AI की। AI सुविधाओं के लिए मुफ्त Google Gemini की चाहिए। AI Studio खोलें दबाएं, की कॉपी करें, यहां पेस्ट करें और सेव व टेस्ट दबाएं। अभी नहीं भी दबा सकते हैं।',
    openStudio: 'AI Studio खोलें',
    keyFieldLabel: 'Gemini API की',
    keyFieldHint: 'यहां की पेस्ट करें',
    saveAndTest: 'सेव व टेस्ट',
    testingKey: 'की जांच हो रही है...',
    keyEmpty: 'पहले की पेस्ट करें, या अभी नहीं दबाएं।',
    keyVerified: 'की सही है। AI तैयार है।',
    keyUnverified:
        'की सेव हो गई, पर अभी जांच नहीं हो सकी। इंटरनेट देखें। बाद में सेटिंग्स में जांच सकते हैं।',
    browserFailed: 'ब्राउजर नहीं खुला। फोन में aistudio.google.com खोलें।',
    doneTitle: 'सेटअप पूरा!',
    doneBody:
        'VisionMate तैयार है। स्क्रीन पर कहीं भी टैप करें, आवाज मार्गदर्शन करेगी। शुरू करने के लिए नीचे बटन दबाएं। यह सब बाद में सेटिंग्स में बदल सकते हैं।',
    doneSpoken:
        'पायरी 4, कुल 4। सेटअप पूरा। VisionMate तैयार है। शुरू करने के लिए VisionMate शुरू करें दबाएं।',
    start: 'VisionMate शुरू करें',
    stepSpoken: _hiStepSpoken,
    permissionsResult: _hiPermissionsResult,
  );

  static String _hiStepSpoken(int step) {
    switch (step) {
      case 0:
        return _hi.languageSpoken;
      case 1:
        return _hi.permissionsSpoken;
      case 2:
        return _hi.keySpoken;
      default:
        return _hi.doneSpoken;
    }
  }

  static String _hiPermissionsResult(Map<String, bool> r) {
    final parts = <String>[
      'कैमरा: ${r['camera'] == true ? 'मंजूर' : 'मंजूर नहीं'}',
      'माइक्रोफोन: ${r['microphone'] == true ? 'मंजूर' : 'मंजूर नहीं'}',
      'लोकेशन: ${r['location'] == true ? 'मंजूर' : 'मंजूर नहीं'}',
    ];
    final all = r.values.every((v) => v);
    return '${parts.join('. ')}. ${all ? 'सब तैयार है। आगे बटन दबाएं।' : 'बाकी अनुमतियां बाद में फोन की सेटिंग्स से दे सकते हैं। आगे बटन दबाएं।'}';
  }

  static const _mr = _SetupCopy(
    languageTitle: 'भाषा निवडा',
    languageBody:
        'VisionMate तुमच्या भाषेत बोलेल. तुम्हाला आवडणारी भाषा निवडा. ती नंतर सेटिंग्जमध्ये बदलता येईल.',
    languageSpoken:
        'VisionMate सेटअपमध्ये स्वागत आहे. पायरी 1 पैकी 4. भाषा निवडा. मराठी, हिंदी किंवा इंग्रजी निवडा.',
    languageSelected: 'मराठी निवडली आहे. पुढे जाण्यासाठी पुढे जा बटण दाबा.',
    optionMr: 'मराठी',
    optionMrSub: 'मराठी आवाज आणि मेनू',
    optionHi: 'हिंदी',
    optionHiSub: 'हिंदी आवाज आणि मेनू',
    optionEn: 'English',
    optionEnSub: 'इंग्रजी आवाज आणि मेनू',
    next: 'पुढे जा',
    back: 'मागे',
    repeat: 'सूचना पुन्हा ऐका',
    permissionsTitle: 'परवानग्या',
    permissionsBody:
        'VisionMate ला या गोष्टींची परवानगी लागते:\n\n• कॅमेरा — आजूबाजूचे दृश्य पाहणे, मजकूर वाचणे आणि वस्तू ओळखण्यासाठी\n• मायक्रोफोन — तुमचा आवाज ऐकण्यासाठी\n• लोकेशन — पायी मार्गदर्शन आणि SOS साठी\n\nतुमचे फोटो किंवा डेटा कोणालाही विकला जात नाही.',
    permissionsSpoken:
        'पायरी 2 पैकी 4. परवानग्या. VisionMate ला आजूबाजूचे पाहण्यासाठी कॅमेरा, आवाज ऐकण्यासाठी मायक्रोफोन आणि मार्गासाठी लोकेशन लागते. खाली परवानग्या द्या बटण दाबा.',
    askingPermissions: 'स्क्रीनवर परवानग्या द्या.',
    allowPermissions: 'परवानग्या द्या',
    notNow: 'आत्ता नको',
    permissionCamera: 'कॅमेरा',
    permissionMicrophone: 'मायक्रोफोन',
    permissionLocation: 'लोकेशन',
    allowed: 'मंजूर',
    notAllowed: 'मंजूर नाही',
    notAsked: 'विचारले नाही',
    keyTitle: 'AI की सेट करा',
    keyBody:
        'AI सुविधांसाठी मोफत Google Gemini की लागते. ही पायऱ्या फक्त एकदाच करा:\n\n1. खाली "AI Studio उघडा" दाबा.\n2. Google खात्याने लॉगिन करा.\n3. "Create API key" दाबा आणि की कॉपी करा.\n4. VisionMate वर परत या, की खाली पेस्ट करा आणि "जतन करा व तपासा" दाबा.\n\nआत्ता वगळले तर काही सुविधा साध्या लोकल मोडमध्ये चालतील. की नंतर सेटिंग्जमध्ये टाकता येईल.',
    keySpoken:
        'पायरी 3 पैकी 4. AI की. AI सुविधांसाठी मोफत Google Gemini की लागते. AI Studio उघडा दाबा, की कॉपी करा, खाली पेस्ट करा आणि जतन करा व तपासा दाबा. आत्ता नको हे पण दाबता येईल.',
    openStudio: 'AI Studio उघडा',
    keyFieldLabel: 'Gemini API की',
    keyFieldHint: 'येथे की पेस्ट करा',
    saveAndTest: 'जतन करा व तपासा',
    testingKey: 'की तपासत आहे...',
    keyEmpty: 'आधी की पेस्ट करा, किंवा आत्ता नको दाबा.',
    keyVerified: 'की बरोबर आहे. AI तयार आहे.',
    keyUnverified:
        'की जतन झाली, पण आत्ता तपासता आली नाही. इंटरनेट तपासा. नंतर सेटिंग्जमध्ये तपासता येईल.',
    browserFailed: 'ब्राउझर उघडता आला नाही. फोनमध्ये aistudio.google.com उघडा.',
    doneTitle: 'सेटअप पूर्ण!',
    doneBody:
        'VisionMate तयार आहे. स्क्रीनवर कुठेही टॅप करा, आवाज मार्गदर्शन करेल. सुरू करण्यासाठी खालील बटण दाबा. हे सर्व नंतर सेटिंग्जमध्ये बदलता येईल.',
    doneSpoken:
        'पायरी 4 पैकी 4. सेटअप पूर्ण. VisionMate तयार आहे. सुरू करण्यासाठी VisionMate सुरू करा बटण दाबा.',
    start: 'VisionMate सुरू करा',
    stepSpoken: _mrStepSpoken,
    permissionsResult: _mrPermissionsResult,
  );

  static String _mrStepSpoken(int step) {
    switch (step) {
      case 0:
        return _mr.languageSpoken;
      case 1:
        return _mr.permissionsSpoken;
      case 2:
        return _mr.keySpoken;
      default:
        return _mr.doneSpoken;
    }
  }

  static String _mrPermissionsResult(Map<String, bool> r) {
    final parts = <String>[
      'कॅमेरा: ${r['camera'] == true ? 'मंजूर' : 'मंजूर नाही'}',
      'मायक्रोफोन: ${r['microphone'] == true ? 'मंजूर' : 'मंजूर नाही'}',
      'लोकेशन: ${r['location'] == true ? 'मंजूर' : 'मंजूर नाही'}',
    ];
    final all = r.values.every((v) => v);
    return '${parts.join('. ')}. ${all ? 'सर्व तयार आहे. पुढे जा बटण दाबा.' : 'उरलेल्या परवानग्या नंतर फोनच्या सेटिंग्जमधून देता येतील. पुढे जा बटण दाबा.'}';
  }

  String stepLabel(int current, int total) {
    if (identical(this, _mr)) return 'पायरी $current / $total';
    if (identical(this, _hi)) return 'पायरी $current / $total';
    return 'Step $current of $total';
  }
}
