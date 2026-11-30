import '../storage/preferences_service.dart';

/// Voice Personas for different user contexts:
/// - Guide: Detailed, descriptive, educational tone
/// - Quick: Short, concise, fast responses
/// - Companion: Warm, friendly, conversational tone
enum VoicePersona { guide, quick, companion }

extension VoicePersonaExtension on VoicePersona {
  String get displayName {
    switch (this) {
      case VoicePersona.guide:
        return 'Guide';
      case VoicePersona.quick:
        return 'Quick';
      case VoicePersona.companion:
        return 'Companion';
    }
  }

  String get description {
    switch (this) {
      case VoicePersona.guide:
        return 'Detailed descriptions with context';
      case VoicePersona.quick:
        return 'Short, fast announcements';
      case VoicePersona.companion:
        return 'Warm, conversational tone';
    }
  }

  double get speechRate {
    switch (this) {
      case VoicePersona.guide:
        return 0.5;
      case VoicePersona.quick:
        return 0.75;
      case VoicePersona.companion:
        return 0.6;
    }
  }

  double get pitch {
    switch (this) {
      case VoicePersona.guide:
        return 1.0;
      case VoicePersona.quick:
        return 1.1;
      case VoicePersona.companion:
        return 0.95;
    }
  }

  String get systemPrompt {
    switch (this) {
      case VoicePersona.guide:
        return '''You are a helpful guide for visually impaired users. 
Provide detailed, descriptive, and educational descriptions of scenes, objects, and text. 
Include spatial context, colors, sizes, and any relevant details that help the user understand their environment.''';
      case VoicePersona.quick:
        return '''You are a quick assistant for visually impaired users. 
Provide short, concise, and fast announcements. 
Focus on the most important information only. Keep responses under 2 sentences when possible.''';
      case VoicePersona.companion:
        return '''You are a warm, friendly companion for visually impaired users. 
Use a conversational, empathetic tone. 
Describe scenes in a natural, friendly way as if talking to a friend.''';
    }
  }
}

/// Manages voice persona selection and configuration
class VoicePersonaService {
  final PreferencesService _preferences;
  VoicePersona _currentPersona = VoicePersona.companion;

  VoicePersonaService(this._preferences);

  /// Load the saved persona from preferences
  void loadPersona() {
    final saved = _preferences.voicePersona;
    switch (saved) {
      case 'guide':
        _currentPersona = VoicePersona.guide;
      case 'quick':
        _currentPersona = VoicePersona.quick;
      case 'companion':
      default:
        _currentPersona = VoicePersona.companion;
    }
  }

  /// Get the current voice persona
  VoicePersona get currentPersona => _currentPersona;

  /// Set the voice persona and save to preferences
  Future<void> setPersona(VoicePersona persona) async {
    _currentPersona = persona;
    await _preferences.setVoicePersona(persona.displayName.toLowerCase());
  }

  /// Get speech rate for current persona
  double get speechRate => _currentPersona.speechRate;

  /// Get pitch for current persona
  double get pitch => _currentPersona.pitch;

  /// Get system prompt for current persona (for AI responses)
  String get systemPrompt => _currentPersona.systemPrompt;

  /// Get display name
  String get displayName => _currentPersona.displayName;

  /// Get description
  String get description => _currentPersona.description;

  /// List all available personas
  List<Map<String, String>> get allPersonas {
    return VoicePersona.values.map((p) {
      return {
        'name': p.displayName,
        'description': p.description,
        'value': p.displayName.toLowerCase(),
      };
    }).toList();
  }
}
