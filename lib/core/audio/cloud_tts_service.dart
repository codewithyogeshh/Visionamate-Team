import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:audioplayers/audioplayers.dart';

import '../storage/preferences_service.dart';

/// Cloud TTS service supporting Google Cloud TTS and Bhashini for Indian languages.
/// Provides natural-sounding voices for Marathi, Hindi, and other Indian languages.
class CloudTtsService {
  final PreferencesService _preferences;
  final AudioPlayer _audioPlayer = AudioPlayer();

  bool _isInitialized = false;
  String? _currentLanguage;

  CloudTtsService(this._preferences);

  /// Initialize the cloud TTS service
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      // Check if any cloud TTS is configured
      final hasGoogleCloud = _preferences.googleCloudTtsApiKey.isNotEmpty;
      final hasBhashini = _preferences.bhashiniApiKey.isNotEmpty;

      if (hasGoogleCloud || hasBhashini) {
        _isInitialized = true;
        debugPrint(
          '[CloudTtsService] Initialized - Google: $hasGoogleCloud, Bhashini: $hasBhashini',
        );
      }
    } catch (e) {
      debugPrint('[CloudTtsService] Init error: $e');
    }
  }

  /// Check if cloud TTS is available
  bool get isConfigured => _isInitialized;

  /// Get the best available cloud TTS provider
  String? get preferredProvider {
    if (_preferences.bhashiniApiKey.isNotEmpty) return 'bhashini';
    if (_preferences.googleCloudTtsApiKey.isNotEmpty) return 'google';
    return null;
  }

  /// Speak text using cloud TTS
  Future<bool> speak(String text, {String? languageCode}) async {
    if (!_isInitialized || text.isEmpty) return false;

    try {
      final provider = preferredProvider;
      if (provider == null) return false;

      final lang = languageCode ?? _currentLanguage ?? 'en-IN';
      String? audioUrl;

      if (provider == 'bhashini') {
        audioUrl = await _speakBhashini(text, lang);
      } else if (provider == 'google') {
        audioUrl = await _speakGoogleCloud(text, lang);
      }

      if (audioUrl != null) {
        await _audioPlayer.play(UrlSource(audioUrl));
        return true;
      }

      return false;
    } catch (e) {
      debugPrint('[CloudTtsService] Speak error: $e');
      return false;
    }
  }

  /// Speak using Bhashini API (supports Indian languages)
  Future<String?> _speakBhashini(String text, String languageCode) async {
    try {
      final apiKey = _preferences.bhashiniApiKey;
      if (apiKey.isEmpty) return null;

      // Bhashini TTS endpoint
      final response = await http
          .post(
            Uri.parse('https://api.bhashini.ai/v1/tts'),
            headers: {
              'Content-Type': 'application/json',
              'Authorization': 'Bearer $apiKey',
            },
            body: jsonEncode({
              'text': text,
              'language': languageCode,
              'voice': _getBhashiniVoice(languageCode),
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        return data['audio_url'] as String?;
      }

      debugPrint('[CloudTtsService] Bhashini error: ${response.statusCode}');
      return null;
    } catch (e) {
      debugPrint('[CloudTtsService] Bhashini exception: $e');
      return null;
    }
  }

  /// Speak using Google Cloud TTS
  Future<String?> _speakGoogleCloud(String text, String languageCode) async {
    try {
      final apiKey = _preferences.googleCloudTtsApiKey;
      if (apiKey.isEmpty) return null;

      final response = await http
          .post(
            Uri.parse(
              'https://texttospeech.googleapis.com/v1/text:synthesize?key=$apiKey',
            ),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'input': {'text': text},
              'voice': {
                'languageCode': languageCode,
                'name': _getGoogleVoice(languageCode),
              },
              'audioConfig': {
                'audioEncoding': 'MP3',
                'speakingRate': 0.9,
                'pitch': 0.0,
              },
            }),
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final audioContent = data['audioContent'] as String?;
        if (audioContent != null) {
          // Return data URL
          return 'data:audio/mp3;base64,$audioContent';
        }
      }

      debugPrint(
        '[CloudTtsService] Google Cloud error: ${response.statusCode}',
      );
      return null;
    } catch (e) {
      debugPrint('[CloudTtsService] Google Cloud exception: $e');
      return null;
    }
  }

  /// Get appropriate Bhashini voice for language
  String _getBhashiniVoice(String languageCode) {
    switch (languageCode) {
      case 'mr-IN':
      case 'hi-IN':
        return 'female';
      case 'ta-IN':
      case 'te-IN':
        return 'female';
      default:
        return 'female';
    }
  }

  /// Get appropriate Google Cloud voice for language
  String _getGoogleVoice(String languageCode) {
    switch (languageCode) {
      case 'mr-IN':
        return 'mr-IN-Wavenet-A';
      case 'hi-IN':
        return 'hi-IN-Wavenet-A';
      case 'ta-IN':
        return 'ta-IN-Wavenet-A';
      case 'te-IN':
        return 'te-IN-Wavenet-A';
      case 'bn-IN':
        return 'bn-IN-Wavenet-A';
      case 'gu-IN':
        return 'gu-IN-Wavenet-A';
      case 'kn-IN':
        return 'kn-IN-Wavenet-A';
      case 'ml-IN':
        return 'ml-IN-Wavenet-A';
      case 'pa-IN':
        return 'pa-IN-Wavenet-A';
      default:
        return 'en-US-Wavenet-A';
    }
  }

  /// Set current language
  void setLanguage(String languageCode) {
    _currentLanguage = languageCode;
  }

  /// Stop playback
  Future<void> stop() async {
    await _audioPlayer.stop();
  }

  /// Dispose resources
  void dispose() {
    _audioPlayer.dispose();
  }
}
