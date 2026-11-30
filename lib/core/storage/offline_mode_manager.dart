import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Manages offline mode - caches descriptions and provides them when no internet
class OfflineModeManager {
  static const String _keyOfflineDescriptions = 'vm_offline_descriptions';
  static const int _maxCachedDescriptions = 50;

  final SharedPreferences _prefs;

  OfflineModeManager(this._prefs);

  /// Check if device is currently offline
  bool get isOffline => !(_prefs.getBool('vm_last_online') ?? true);

  /// Set online status
  Future<void> setOnlineStatus(bool online) async {
    await _prefs.setBool('vm_last_online', online);
  }

  /// Cache a description for offline use
  Future<void> cacheDescription(String key, String description) async {
    try {
      final existing = _getCachedDescriptions();
      existing[key] = {
        'description': description,
        'timestamp': DateTime.now().toIso8601String(),
      };

      // Limit cache size
      if (existing.length > _maxCachedDescriptions) {
        final keys = existing.keys.toList()..removeAt(0);
        for (final k in keys) {
          existing.remove(k);
        }
      }

      await _prefs.setString(
        _keyOfflineDescriptions,
        jsonEncode(existing),
      );
    } catch (e) {
      debugPrint('[OfflineModeManager] Cache error: $e');
    }
  }

  /// Get a cached description for offline use
  String? getCachedDescription(String key) {
    try {
      final existing = _getCachedDescriptions();
      final entry = existing[key];
      if (entry != null && entry is Map) {
        return entry['description'] as String?;
      }
    } catch (e) {
      debugPrint('[OfflineModeManager] Get error: $e');
    }
    return null;
  }

  /// Get all cached descriptions
  Map<String, String> getAllCachedDescriptions() {
    final existing = _getCachedDescriptions();
    final result = <String, String>{};
    existing.forEach((key, value) {
      if (value is Map && value['description'] is String) {
        result[key] = value['description'] as String;
      }
    });
    return result;
  }

  /// Clear all cached descriptions
  Future<void> clearCache() async {
    await _prefs.remove(_keyOfflineDescriptions);
  }

  Map<String, dynamic> _getCachedDescriptions() {
    final raw = _prefs.getString(_keyOfflineDescriptions);
    if (raw == null || raw.isEmpty) return {};
    try {
      return jsonDecode(raw) as Map<String, dynamic>;
    } catch (_) {
      return {};
    }
  }
}
