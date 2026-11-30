import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../storage/preferences_service.dart';
import '../haptics/haptic_service.dart';
import '../haptics/haptic_patterns.dart';
import '../audio/tts_service.dart';

/// Wake word detection service for hands-free app activation
/// Uses on-device speech recognition for privacy and battery efficiency
class WakeWordService {
  static const MethodChannel _channel = MethodChannel(
    'com.visionmate.visionmate/wake_word',
  );

  final PreferencesService _preferences;
  final HapticService _hapticService;
  final TtsService _ttsService;

  bool _isListening = false;
  bool _isInitialized = false;

  // Callbacks
  Function()? onWakeWordDetected;
  Function(String)? onError;

  WakeWordService({
    required this._preferences,
    required this._hapticService,
    required this._ttsService,
  });

  /// Initialize the wake word detection service
  Future<bool> initialize() async {
    if (_isInitialized) return true;

    try {
      // Check if wake word is enabled
      if (!_preferences.wakeWordEnabled) {
        debugPrint(
          '[WakeWordService] Wake word detection is disabled in settings',
        );
        return false;
      }

      // Set up method channel handler for wake word events from native
      _channel.setMethodCallHandler(_handleMethodCall);

      // Initialize native wake word detector
      final result = await _channel.invokeMethod<bool>('initialize', {
        'wakeWordPhrase': _preferences.wakeWordPhrase,
        'language': _preferences.language,
      });

      _isInitialized = result ?? false;
      return _isInitialized;
    } catch (e) {
      debugPrint('[WakeWordService] Initialization error: $e');
      onError?.call('Failed to initialize wake word detection: $e');
      return false;
    }
  }

  /// Start listening for wake word in background
  Future<void> startListening() async {
    if (!_isInitialized) {
      final initialized = await initialize();
      if (!initialized) return;
    }

    if (_isListening) return;

    try {
      await _channel.invokeMethod('startListening');
      _isListening = true;
      debugPrint('[WakeWordService] Started listening for wake word');
    } catch (e) {
      debugPrint('[WakeWordService] Start listening error: $e');
      onError?.call('Failed to start wake word listening: $e');
    }
  }

  /// Stop listening for wake word
  Future<void> stopListening() async {
    if (!_isListening) return;

    try {
      await _channel.invokeMethod('stopListening');
      _isListening = false;
      debugPrint('[WakeWordService] Stopped listening for wake word');
    } catch (e) {
      debugPrint('[WakeWordService] Stop listening error: $e');
    }
  }

  /// Handle method calls from native Android code
  Future<dynamic> _handleMethodCall(MethodCall call) async {
    switch (call.method) {
      case 'onWakeWordDetected':
        await _onWakeWordDetected();
        break;
      case 'onError':
        final error = call.arguments as String?;
        onError?.call(error ?? 'Unknown wake word error');
        break;
      case 'onListeningStateChanged':
        final isListening = call.arguments as bool?;
        _isListening = isListening ?? false;
        break;
    }
  }

  /// Called when wake word is detected
  Future<void> _onWakeWordDetected() async {
    debugPrint('[WakeWordService] Wake word detected!');

    // Provide haptic feedback
    await _hapticService.trigger(HapticPattern.listeningStarted);

    // Speak confirmation
    await _ttsService.speak(
      'VisionMate is ready. How can I help you?',
      interrupt: true,
    );

    // Trigger callback to launch app / start voice session
    onWakeWordDetected?.call();
  }

  /// Update wake word phrase (requires restart of listening)
  Future<void> updateWakeWordPhrase(String phrase) async {
    await _preferences.setWakeWordPhrase(phrase);
    if (_isListening) {
      await stopListening();
      await startListening();
    }
  }

  /// Enable/disable wake word detection
  Future<void> setEnabled(bool enabled) async {
    await _preferences.setWakeWordEnabled(enabled);
    if (enabled) {
      await startListening();
    } else {
      await stopListening();
    }
  }

  /// Check if currently listening
  bool get isListening => _isListening;

  /// Check if initialized
  bool get isInitialized => _isInitialized;

  /// Dispose resources
  Future<void> dispose() async {
    await stopListening();
    _channel.setMethodCallHandler(null);
    _isInitialized = false;
  }
}
