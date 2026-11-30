/// Estimates obstacle distance based on object size in camera frame
/// Uses the principle that larger objects in frame are closer
class ObstacleDistanceEstimator {
  // Calibration constants - these should be calibrated for the specific device
  static const double _focalLength =
      640.0; // Approximate focal length in pixels

  /// Estimate distance to an object in meters
  /// [objectHeightPixels] - height of the object in the camera frame
  /// [realHeightMeters] - estimated real height of the object in meters
  double estimateDistance(double objectHeightPixels, double realHeightMeters) {
    if (objectHeightPixels <= 0) return double.infinity;

    // Distance = (Real Height * Focal Length) / Object Height in Pixels
    final distance = (realHeightMeters * _focalLength) / objectHeightPixels;

    // Clamp to reasonable range
    return distance.clamp(0.1, 100.0);
  }

  /// Estimate distance based on bounding box height
  /// [bboxHeight] - height of bounding box in pixels
  /// [objectType] - type of object for height estimation
  double estimateDistanceFromBbox(double bboxHeight, String objectType) {
    final realHeight = _estimateRealHeight(objectType);
    return estimateDistance(bboxHeight, realHeight);
  }

  /// Get estimated real height for common object types
  double _estimateRealHeight(String objectType) {
    final type = objectType.toLowerCase();

    if (type.contains('person') ||
        type.contains('human') ||
        type.contains('man') ||
        type.contains('woman')) {
      return 1.7;
    }
    if (type.contains('car') || type.contains('vehicle')) {
      return 1.5;
    }
    if (type.contains('chair') || type.contains('table')) {
      return 0.8;
    }
    if (type.contains('door')) {
      return 2.0;
    }
    if (type.contains('stairs') || type.contains('step')) {
      return 0.15;
    }
    if (type.contains('tree')) {
      return 5.0;
    }

    return 1.0; // Default
  }

  /// Get distance category for haptic feedback
  String getDistanceCategory(double distanceMeters) {
    if (distanceMeters < 1.0) return 'very_close';
    if (distanceMeters < 2.0) return 'close';
    if (distanceMeters < 5.0) return 'moderate';
    if (distanceMeters < 10.0) return 'far';
    return 'very_far';
  }

  /// Get haptic intensity based on distance (0.0 to 1.0)
  double getHapticIntensity(double distanceMeters) {
    if (distanceMeters < 1.0) return 1.0;
    if (distanceMeters < 2.0) return 0.7;
    if (distanceMeters < 5.0) return 0.4;
    if (distanceMeters < 10.0) return 0.2;
    return 0.0;
  }

  /// Get warning message for distance
  String getWarningMessage(double distanceMeters, String objectType) {
    final category = getDistanceCategory(distanceMeters);
    final distanceStr = distanceMeters.toStringAsFixed(1);

    switch (category) {
      case 'very_close':
        return 'Caution: $objectType very close, about $distanceStr meters';
      case 'close':
        return '$objectType ahead, about $distanceStr meters';
      case 'moderate':
        return '$objectType detected, about $distanceStr meters away';
      case 'far':
        return '$objectType in distance, about $distanceStr meters';
      default:
        return '$objectType detected';
    }
  }
}
