import 'package:flutter/foundation.dart';
import 'package:battery_plus/battery_plus.dart';

/// Monitors battery state and adjusts app behavior to conserve power
class BatteryOptimizationService {
  final Battery _battery = Battery();

  double _batteryLevel = 1.0;
  BatteryState _batteryState = BatteryState.unknown;

  /// Stream of battery level changes
  Stream<double> get batteryLevelStream =>
      _battery.onBatteryStateChanged.asyncMap((_) => _batteryLevel);

  /// Stream of battery state changes
  Stream<BatteryState> get batteryStateStream => _battery.onBatteryStateChanged;

  BatteryOptimizationService() {
    _initialize();
  }

  Future<void> _initialize() async {
    try {
      _batteryLevel = await _battery.batteryLevel / 100.0;
      _batteryState = await _battery.batteryState;
    } catch (e) {
      debugPrint('[BatteryOptimizationService] Init error: $e');
    }
  }

  /// Get current battery level (0.0 to 1.0)
  double get batteryLevel => _batteryLevel;

  /// Get current battery state
  BatteryState get batteryState => _batteryState;

  /// Check if battery is low (below 20%)
  bool get isBatteryLow => _batteryLevel < 0.2;

  /// Check if battery is critical (below 10%)
  bool get isBatteryCritical => _batteryLevel < 0.1;

  /// Check if device is charging
  bool get isCharging =>
      _batteryState == BatteryState.charging ||
      _batteryState == BatteryState.full;

  /// Get recommended scan interval based on battery state
  /// Returns interval in milliseconds
  int get recommendedScanInterval {
    if (isBatteryCritical) return 8000; // Scan less frequently
    if (isBatteryLow && !isCharging) return 6000;
    if (!isCharging) return 4000;
    return 3000; // Normal when charging
  }

  /// Get recommended camera resolution preset name
  String get recommendedResolution {
    if (isBatteryCritical || (isBatteryLow && !isCharging)) {
      return 'low';
    }
    return 'medium';
  }

  /// Whether to disable non-essential features
  bool get shouldDisableNonEssential => isBatteryLow && !isCharging;

  /// Listen to battery changes
  void listen(void Function(double level, BatteryState state) onChange) {
    _battery.onBatteryStateChanged.listen((state) {
      _batteryState = state;
      _battery.batteryLevel.then((level) {
        _batteryLevel = level / 100.0;
        onChange(_batteryLevel, _batteryState);
      });
    });
  }
}
