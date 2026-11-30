/// Tracks latency for various operations and suggests model switching
class LatencyTracker {
  static const int _maxSamples = 50;
  static const double _slowThresholdMs = 2000.0;

  final Map<String, List<double>> _latencies = {};
  final Map<String, int> _callCounts = {};

  /// Record a latency measurement
  void record(String operation, double durationMs) {
    _latencies.putIfAbsent(operation, () => []);
    _latencies[operation]!.add(durationMs);

    // Keep only recent samples
    if (_latencies[operation]!.length > _maxSamples) {
      _latencies[operation]!.removeAt(0);
    }

    _callCounts[operation] = (_callCounts[operation] ?? 0) + 1;
  }

  /// Get average latency for an operation
  double? getAverageLatency(String operation) {
    final samples = _latencies[operation];
    if (samples == null || samples.isEmpty) return null;

    return samples.reduce((a, b) => a + b) / samples.length;
  }

  /// Get the most recent latency for an operation
  double? getLastLatency(String operation) {
    final samples = _latencies[operation];
    if (samples == null || samples.isEmpty) return null;

    return samples.last;
  }

  /// Check if an operation is consistently slow
  bool isSlow(String operation) {
    final avg = getAverageLatency(operation);
    if (avg == null) return false;
    return avg > _slowThresholdMs;
  }

  /// Get recommended model based on latency
  /// Returns 'local' if cloud is too slow, 'cloud' otherwise
  String recommendModel(String cloudOperation, String localOperation) {
    final cloudAvg = getAverageLatency(cloudOperation);
    final localAvg = getAverageLatency(localOperation);

    if (cloudAvg == null && localAvg == null) return 'cloud';
    if (cloudAvg == null) return 'local';
    if (localAvg == null) return 'cloud';

    // If cloud is more than 2x slower than local, use local
    if (cloudAvg > localAvg * 2.0) return 'local';

    return 'cloud';
  }

  /// Get all operation statistics
  Map<String, Map<String, double>> getAllStats() {
    final stats = <String, Map<String, double>>{};

    _latencies.forEach((operation, samples) {
      if (samples.isEmpty) return;

      final avg = samples.reduce((a, b) => a + b) / samples.length;
      final min = samples.reduce((a, b) => a < b ? a : b);
      final max = samples.reduce((a, b) => a > b ? a : b);
      final count = _callCounts[operation] ?? 0;

      stats[operation] = {
        'avg_ms': avg,
        'min_ms': min,
        'max_ms': max,
        'count': count.toDouble(),
      };
    });

    return stats;
  }

  /// Clear all latency data
  void clear() {
    _latencies.clear();
    _callCounts.clear();
  }

  /// Dispose resources
  void dispose() {
    clear();
  }
}
