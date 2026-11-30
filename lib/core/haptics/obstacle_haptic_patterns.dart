import 'package:vibration/vibration.dart';

/// Haptic feedback patterns for obstacle proximity and alerts
class ObstacleHapticPatterns {
  static const int _lightVibration = 100;
  static const int _mediumVibration = 300;
  static const int _heavyVibration = 500;

  /// Play haptic feedback based on obstacle distance category
  static Future<void> playForDistance(String distanceCategory) async {
    switch (distanceCategory) {
      case 'very_close':
        await _heavyPulse();
        break;
      case 'close':
        await _mediumPulse();
        break;
      case 'moderate':
        await _lightPulse();
        break;
      default:
        break;
    }
  }

  /// Play haptic for obstacle alert
  static Future<void> playObstacleAlert() async {
    await Vibration.vibrate(duration: _mediumVibration);
  }

  /// Play haptic for emergency
  static Future<void> playEmergencyAlert() async {
    await Vibration.vibrate(duration: _heavyVibration);
    await Future.delayed(const Duration(milliseconds: 200));
    await Vibration.vibrate(duration: _heavyVibration);
  }

  /// Play haptic for success/confirmation
  static Future<void> playSuccess() async {
    await Vibration.vibrate(duration: _lightVibration);
  }

  /// Play haptic for error
  static Future<void> playError() async {
    await Vibration.vibrate(duration: _lightVibration);
    await Future.delayed(const Duration(milliseconds: 100));
    await Vibration.vibrate(duration: _lightVibration);
  }

  /// Play haptic for navigation guidance
  static Future<void> playNavigationGuidance() async {
    await Vibration.vibrate(duration: _lightVibration);
  }

  // Private helper methods
  static Future<void> _lightPulse() async {
    await Vibration.vibrate(duration: _lightVibration);
  }

  static Future<void> _mediumPulse() async {
    await Vibration.vibrate(duration: _mediumVibration);
  }

  static Future<void> _heavyPulse() async {
    await Vibration.vibrate(duration: _heavyVibration);
  }
}
