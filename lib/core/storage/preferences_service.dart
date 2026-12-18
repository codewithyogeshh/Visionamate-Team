import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PreferencesService {
  // Legacy XOR salt. Only used to read old values for migration and the
  // emergency contact phone that still lives in SharedPreferences.
  static const String _vaultSalt = 'visionmate_local_salt_v1';

  static String _legacyDecrypt(String? encoded) {
    if (encoded == null || encoded.isEmpty) return '';
    if (!encoded.startsWith('vm_enc_')) {
      return encoded.trim(); // Backward compatible with plain keys
    }
    try {
      final raw = base64Decode(encoded.substring(7));
      final salt = utf8.encode(_vaultSalt);
      final dec = List<int>.generate(
        raw.length,
        (i) => raw[i] ^ salt[i % salt.length],
      );
      return utf8.decode(dec).trim();
    } catch (_) {
      return '';
    }
  }

  static const String _keyThemeMode = 'vm_theme_mode';
  static const String _keyLanguage = 'vm_language';
  static const String _keyHapticsEnabled = 'vm_haptics_enabled';
  static const String _keySpeechRate = 'vm_speech_rate';
  static const String _keyAutoTorch = 'vm_auto_torch';
  static const String _keyShakeSos = 'vm_shake_sos';
  static const String _keySmartMotion = 'vm_smart_motion';
  static const String _keyVerbosity = 'vm_verbosity';
  static const String _keyEmergencyContactName = 'vm_emergency_name';
  static const String _keyEmergencyContactPhone = 'vm_emergency_phone';
  static const String _keyOnboardingCompleted = 'vm_onboarding_done';
  static const String _keyGeminiApiKey = 'vm_gemini_api_key';
  static const String _keyVoicePersona = 'vm_voice_persona';
  static const String _keyVoicePitch = 'vm_voice_pitch';
  static const String _keyAiVoiceProvider = 'vm_ai_voice_provider';
  static const String _keyElevenLabsApiKey = 'vm_elevenlabs_api_key';
  static const String _keyElevenLabsVoiceId = 'vm_elevenlabs_voice_id';
  static const String _keyElevenLabsStability = 'vm_elevenlabs_stability';
  static const String _keyElevenLabsSimilarityBoost =
      'vm_elevenlabs_similarity_boost';
  static const String _keyElevenLabsStyle = 'vm_elevenlabs_style';
  static const String _keyOpenAiApiKey = 'vm_openai_api_key';
  static const String _keyOpenAiVoice = 'vm_openai_voice';
  static const String _keyGoogleCloudTtsApiKey = 'vm_google_cloud_tts_api_key';
  static const String _keyBhashiniApiKey = 'vm_bhashini_api_key';
  static const String _keyWakeWordEnabled = 'vm_wake_word_enabled';
  static const String _keyWakeWordPhrase = 'vm_wake_word_phrase';
  static const String defaultGeminiApiKey = '';

  // All API keys are stored only in the device secure storage (Android
  // Keystore / iOS Keychain), never in SharedPreferences.
  static const List<String> _secretKeys = [
    _keyGeminiApiKey,
    _keyElevenLabsApiKey,
    _keyOpenAiApiKey,
    _keyGoogleCloudTtsApiKey,
    _keyBhashiniApiKey,
  ];

  static const List<String> _legacyEncryptedKeys = [
    _keyGeminiApiKey,
    _keyElevenLabsApiKey,
    _keyOpenAiApiKey,
  ];

  final SharedPreferences _prefs;
  final FlutterSecureStorage _secureStorage;
  final Map<String, String> _secretCache = {};

  PreferencesService(this._prefs, {FlutterSecureStorage? secureStorage})
      : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  static Future<PreferencesService> create([SharedPreferences? prefs]) async {
    final resolvedPrefs = prefs ?? await SharedPreferences.getInstance();
    final service = PreferencesService(resolvedPrefs);
    await service._loadSecrets();
    return service;
  }

  /// Loads API keys from secure storage into memory. Moves old keys from
  /// SharedPreferences into secure storage and removes the old copies.
  Future<void> _loadSecrets() async {
    for (final key in _secretKeys) {
      var value = '';
      try {
        value = (await _secureStorage.read(key: key)) ?? '';
      } catch (_) {
        value = '';
      }

      if (value.isNotEmpty) {
        _secretCache[key] = value;
        await _prefs.remove(key);
        continue;
      }

      final legacyRaw = _prefs.getString(key);
      if (legacyRaw == null) continue;

      final migrated = _legacyEncryptedKeys.contains(key)
          ? _legacyDecrypt(legacyRaw)
          : legacyRaw.trim();
      if (migrated.isNotEmpty) {
        final clean = key == _keyGeminiApiKey
            ? _normalizeGeminiKey(migrated)
            : migrated;
        _secretCache[key] = clean;
        await _secureStorage.write(key: key, value: clean);
      }
      await _prefs.remove(key);
    }
  }

  static String _normalizeGeminiKey(String key) {
    final clean = key.trim();
    if (clean.startsWith('Q.Ab8RN')) return 'A$clean';
    return clean;
  }

  String _readSecret(String key) => _secretCache[key] ?? '';

  Future<void> _writeSecret(String key, String value) async {
    final clean = value.trim();
    if (clean.isEmpty) {
      _secretCache.remove(key);
      await _secureStorage.delete(key: key);
    } else {
      _secretCache[key] = clean;
      await _secureStorage.write(key: key, value: clean);
    }
    // Make sure no old copy stays in SharedPreferences.
    await _prefs.remove(key);
  }

  String get geminiApiKey {
    final decrypted = _readSecret(_keyGeminiApiKey);
    if (decrypted.isNotEmpty) return decrypted;
    if (defaultGeminiApiKey.trim().isNotEmpty) return defaultGeminiApiKey;
    return '';
  }

  bool get hasGeminiApiKey => geminiApiKey.trim().isNotEmpty;
  Future<void> setGeminiApiKey(String key) =>
      _writeSecret(_keyGeminiApiKey, _normalizeGeminiKey(key));

  String get themeMode => _prefs.getString(_keyThemeMode) ?? 'dark';
  Future<void> setThemeMode(String mode) =>
      _prefs.setString(_keyThemeMode, mode);

  String get language => _prefs.getString(_keyLanguage) ?? 'en';
  Future<void> setLanguage(String lang) => _prefs.setString(_keyLanguage, lang);

  bool get hapticsEnabled => _prefs.getBool(_keyHapticsEnabled) ?? true;
  Future<void> setHapticsEnabled(bool enabled) =>
      _prefs.setBool(_keyHapticsEnabled, enabled);

  double get speechRate => _prefs.getDouble(_keySpeechRate) ?? 0.55;
  Future<void> setSpeechRate(double rate) =>
      _prefs.setDouble(_keySpeechRate, rate);

  bool get autoTorchEnabled => _prefs.getBool(_keyAutoTorch) ?? true;
  Future<void> setAutoTorchEnabled(bool enabled) =>
      _prefs.setBool(_keyAutoTorch, enabled);

  bool get shakeSosEnabled => _prefs.getBool(_keyShakeSos) ?? true;
  Future<void> setShakeSosEnabled(bool enabled) =>
      _prefs.setBool(_keyShakeSos, enabled);

  bool get smartMotionEnabled => _prefs.getBool(_keySmartMotion) ?? true;
  Future<void> setSmartMotionEnabled(bool enabled) =>
      _prefs.setBool(_keySmartMotion, enabled);

  String get verbosity => _prefs.getString(_keyVerbosity) ?? 'concise';
  Future<void> setVerbosity(String verbosity) =>
      _prefs.setString(_keyVerbosity, verbosity);

  String get voicePersona =>
      _prefs.getString(_keyVoicePersona) ?? 'warm_female';
  Future<void> setVoicePersona(String persona) =>
      _prefs.setString(_keyVoicePersona, persona);

  double get voicePitch => _prefs.getDouble(_keyVoicePitch) ?? 1.04;
  Future<void> setVoicePitch(double pitch) =>
      _prefs.setDouble(_keyVoicePitch, pitch);

  String get aiVoiceProvider {
    final saved = _prefs.getString(_keyAiVoiceProvider);
    if (saved != null && saved.isNotEmpty) return saved;
    return 'device';
  }

  Future<void> setAiVoiceProvider(String provider) =>
      _prefs.setString(_keyAiVoiceProvider, provider);

  String get elevenLabsApiKey => _readSecret(_keyElevenLabsApiKey);
  Future<void> setElevenLabsApiKey(String key) =>
      _writeSecret(_keyElevenLabsApiKey, key);

  String get elevenLabsVoiceId =>
      _prefs.getString(_keyElevenLabsVoiceId) ?? '21m00Tcm4TlvDq8ikWAM';
  Future<void> setElevenLabsVoiceId(String id) =>
      _prefs.setString(_keyElevenLabsVoiceId, id);

  double get elevenLabsStability =>
      _prefs.getDouble(_keyElevenLabsStability) ?? 0.4;
  Future<void> setElevenLabsStability(double value) =>
      _prefs.setDouble(_keyElevenLabsStability, value);

  double get elevenLabsSimilarityBoost =>
      _prefs.getDouble(_keyElevenLabsSimilarityBoost) ?? 0.8;
  Future<void> setElevenLabsSimilarityBoost(double value) =>
      _prefs.setDouble(_keyElevenLabsSimilarityBoost, value);

  double get elevenLabsStyle => _prefs.getDouble(_keyElevenLabsStyle) ?? 0.3;
  Future<void> setElevenLabsStyle(double value) =>
      _prefs.setDouble(_keyElevenLabsStyle, value);

  String get googleCloudTtsApiKey => _readSecret(_keyGoogleCloudTtsApiKey);
  Future<void> setGoogleCloudTtsApiKey(String key) =>
      _writeSecret(_keyGoogleCloudTtsApiKey, key);

  String get bhashiniApiKey => _readSecret(_keyBhashiniApiKey);
  Future<void> setBhashiniApiKey(String key) =>
      _writeSecret(_keyBhashiniApiKey, key);

  bool get wakeWordEnabled => _prefs.getBool(_keyWakeWordEnabled) ?? false;
  Future<void> setWakeWordEnabled(bool enabled) =>
      _prefs.setBool(_keyWakeWordEnabled, enabled);

  String get wakeWordPhrase =>
      _prefs.getString(_keyWakeWordPhrase) ?? 'open visionmate';
  Future<void> setWakeWordPhrase(String phrase) =>
      _prefs.setString(_keyWakeWordPhrase, phrase.toLowerCase().trim());

  String get openAiApiKey => _readSecret(_keyOpenAiApiKey);
  Future<void> setOpenAiApiKey(String key) =>
      _writeSecret(_keyOpenAiApiKey, key);

  String get openAiVoice => _prefs.getString(_keyOpenAiVoice) ?? 'nova';
  Future<void> setOpenAiVoice(String voice) =>
      _prefs.setString(_keyOpenAiVoice, voice);

  String? get emergencyContactName =>
      _prefs.getString(_keyEmergencyContactName);
  String? get emergencyContactPhone {
    final v = _legacyDecrypt(_prefs.getString(_keyEmergencyContactPhone));
    return v.isEmpty ? null : v;
  }

  Future<void> setEmergencyContact(String name, String phone) async {
    await _prefs.setString(_keyEmergencyContactName, name);
    await _prefs.setString(_keyEmergencyContactPhone, phone);
  }

  bool get isOnboardingCompleted =>
      _prefs.getBool(_keyOnboardingCompleted) ?? false;
  Future<void> setOnboardingCompleted(bool completed) =>
      _prefs.setBool(_keyOnboardingCompleted, completed);

  Future<void> clearAll() async {
    for (final key in _secretKeys) {
      try {
        await _secureStorage.delete(key: key);
      } catch (_) {
        // Ignore storage errors during reset.
      }
    }
    _secretCache.clear();
    await _prefs.clear();
  }

  /// Public access to SharedPreferences for services that need direct access
  SharedPreferences get prefs => _prefs;

  String? getString(String key) => _prefs.getString(key);
  Future<bool> setString(String key, String value) =>
      _prefs.setString(key, value);
}
