import 'dart:typed_data';
import 'dart:math' as math;

/// Detects significant scene changes to avoid redundant API calls.
/// Compares image histograms to determine if the scene has changed enough
/// to warrant a new analysis request.
class SceneChangeDetector {
  /// Minimum histogram difference threshold to trigger re-analysis (0.0 to 1.0)
  final double _threshold;

  /// Previous frame histogram for comparison
  List<double>? _previousHistogram;

  /// Previous frame timestamp
  DateTime? _previousFrameTime;

  /// Minimum time between analyses (prevents rapid-fire requests)
  final Duration _minInterval;

  SceneChangeDetector({
    this._threshold = 0.15,
    this._minInterval = const Duration(milliseconds: 800),
  });

  /// Check if the scene has changed significantly enough to warrant re-analysis.
  /// Returns true if analysis should proceed.
  bool shouldAnalyze(Uint8List imageBytes) {
    final now = DateTime.now();

    // First frame always triggers analysis
    if (_previousHistogram == null) {
      _previousHistogram = _computeHistogram(imageBytes);
      _previousFrameTime = now;
      return true;
    }

    // Check minimum interval
    if (_previousFrameTime != null &&
        now.difference(_previousFrameTime!) < _minInterval) {
      return false;
    }

    // Compute current histogram
    final currentHistogram = _computeHistogram(imageBytes);

    // Calculate histogram difference
    final difference = _histogramDifference(
      _previousHistogram!,
      currentHistogram,
    );

    // Update previous frame data
    _previousHistogram = currentHistogram;
    _previousFrameTime = now;

    // Return true if difference exceeds threshold
    return difference > _threshold;
  }

  /// Compute a simple RGB histogram from image bytes.
  /// Divides image into 4x4 grid and computes average color per cell.
  List<double> _computeHistogram(Uint8List bytes) {
    if (bytes.isEmpty) return List.filled(16, 0.0);

    final histogram = List<double>.filled(16, 0.0);
    final pixelCount = bytes.length ~/ 3; // Assuming RGB format
    if (pixelCount == 0) return histogram;

    for (int i = 0; i < pixelCount && i < bytes.length - 2; i += 3) {
      final cell = (i ~/ 3) % 16;
      final r = bytes[i];
      final g = bytes[i + 1];
      final b = bytes[i + 2];

      // Simple luminance calculation
      final luminance = (0.299 * r + 0.587 * g + 0.114 * b) / 255.0;
      histogram[cell] += luminance;
    }

    // Normalize
    final count = pixelCount / 16.0;
    for (int i = 0; i < histogram.length; i++) {
      histogram[i] /= count;
    }

    return histogram;
  }

  /// Calculate difference between two histograms.
  /// Returns value between 0.0 (identical) and 1.0 (completely different).
  double _histogramDifference(List<double> h1, List<double> h2) {
    if (h1.length != h2.length) return 1.0;

    double totalDifference = 0.0;
    for (int i = 0; i < h1.length; i++) {
      totalDifference += (h1[i] - h2[i]).abs();
    }

    return totalDifference / h1.length;
  }

  /// Reset the detector (e.g., when starting a new scanning session)
  void reset() {
    _previousHistogram = null;
    _previousFrameTime = null;
  }

  /// Get the current threshold
  double get threshold => _threshold;

  /// Update the threshold
  void setThreshold(double value) {
    // Threshold is final, so we'd need to recreate the detector
    // This is a placeholder for future implementation
  }
}

/// Tracks object positions across frames for smooth tracking.
class ObjectTracker {
  final Map<String, TrackedObject> _trackedObjects = {};
  final double maxDistance; // Maximum distance to associate objects

  ObjectTracker({this.maxDistance = 0.3});

  /// Update tracked objects with new detections.
  /// Returns list of object IDs that are new or significantly moved.
  List<String> update(List<Map<String, dynamic>> detections) {
    final newOrMoved = <String>[];

    for (final detection in detections) {
      final label = detection['label'] as String? ?? 'unknown';
      final x = detection['x'] as double? ?? 0.5;
      final y = detection['y'] as double? ?? 0.5;

      TrackedObject? matched;
      String? matchedId;

      // Find closest existing object of same type
      for (final entry in _trackedObjects.entries) {
        if (entry.value.label == label) {
          final distance = _distance(entry.value.x, entry.value.y, x, y);
          if (distance < maxDistance) {
            matched = entry.value;
            matchedId = entry.key;
            break;
          }
        }
      }

      if (matched != null && matchedId != null) {
        // Update existing object
        final moved = _distance(matched.x, matched.y, x, y) > 0.1;
        matched.x = x;
        matched.y = y;
        matched.lastSeen = DateTime.now();
        matched.detectionCount++;

        if (moved || matched.detectionCount == 1) {
          newOrMoved.add(matchedId);
        }
      } else {
        // New object
        final id = '${label}_${DateTime.now().millisecondsSinceEpoch}';
        _trackedObjects[id] = TrackedObject(
          id: id,
          label: label,
          x: x,
          y: y,
          lastSeen: DateTime.now(),
        );
        newOrMoved.add(id);
      }
    }

    // Remove objects not seen recently (older than 5 seconds)
    final now = DateTime.now();
    _trackedObjects.removeWhere(
      (id, obj) => now.difference(obj.lastSeen).inSeconds > 5,
    );

    return newOrMoved;
  }

  double _distance(double x1, double y1, double x2, double y2) {
    final dx = x1 - x2;
    final dy = y1 - y2;
    return math.sqrt(dx * dx + dy * dy);
  }

  /// Get all currently tracked objects
  List<TrackedObject> get trackedObjects => _trackedObjects.values.toList();

  /// Clear all tracked objects
  void clear() => _trackedObjects.clear();
}

class TrackedObject {
  final String id;
  final String label;
  double x;
  double y;
  DateTime lastSeen;
  int detectionCount = 0;

  TrackedObject({
    required this.id,
    required this.label,
    required this.x,
    required this.y,
    required this.lastSeen,
  });
}
