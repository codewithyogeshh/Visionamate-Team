import 'dart:async';

/// Manages adaptive scanning intervals based on motion detection.
/// Faster scanning when motion is detected, slower when scene is static.
class AdaptiveScanController {
  Timer? _timer;
  final StreamController<int> _intervalController =
      StreamController<int>.broadcast();

  int _currentIntervalMs = 2000; // Default scan interval (snappier detection)
  int _minIntervalMs = 1200; // Fastest scan when motion detected
  int _maxIntervalMs = 4000; // Slowest scan when static
  bool _isScanning = false;

  Stream<int> get intervalStream => _intervalController.stream;

  /// Current scan interval in milliseconds.
  int get currentIntervalMs => _currentIntervalMs;

  /// Whether scanning is active.
  bool get isScanning => _isScanning;

  /// Start adaptive scanning with a base interval.
  void start({int baseIntervalMs = 3200}) {
    stop();
    _isScanning = true;
    _currentIntervalMs = baseIntervalMs;
    _scheduleNextScan();
  }

  /// Stop scanning.
  void stop() {
    _timer?.cancel();
    _timer = null;
    _isScanning = false;
    _intervalController.add(_currentIntervalMs);
  }

  /// Schedule next scan with adaptive interval.
  void _scheduleNextScan() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(milliseconds: _currentIntervalMs), (_) {
      // Callback handled externally via onTick
    });
  }

  /// Update scan interval based on motion level (0-1).
  /// Higher motion = faster scan.
  void updateIntervalForMotion(double motionLevel) {
    if (motionLevel > 0.7) {
      _currentIntervalMs = _minIntervalMs; // Fast scan for high motion
    } else if (motionLevel > 0.3) {
      _currentIntervalMs = (_minIntervalMs + _maxIntervalMs) ~/ 2; // Medium
    } else {
      _currentIntervalMs = _maxIntervalMs; // Slow scan for static
    }
    _intervalController.add(_currentIntervalMs);
  }

  /// Set custom min/max bounds.
  void setBounds({int minMs = 1500, int maxMs = 6000}) {
    _minIntervalMs = minMs;
    _maxIntervalMs = maxMs;
  }

  /// Dispose the controller.
  void dispose() {
    _timer?.cancel();
    _timer = null;
    _intervalController.close();
  }
}

/// Stream controller for motion-based adaptive scanning.
class MotionScanStream {
  final StreamController<double> _motionController =
      StreamController<double>.broadcast();
  Stream<double> get motionStream => _motionController.stream;

  void emitMotion(double motionLevel) {
    _motionController.add(motionLevel);
  }

  void dispose() {
    _motionController.close();
  }
}
