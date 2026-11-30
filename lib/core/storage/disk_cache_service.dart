import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';
import 'package:crypto/crypto.dart';

/// Disk-based cache for API responses to persist across app restarts.
/// Uses SHA-256 hash of request as key for fast lookup.
class DiskCacheService {
  static const String _cacheDirName = 'gemini_cache';
  static const int _maxEntries = 500;

  Directory? _cacheDir;
  bool _isInitialized = false;

  /// Initialize the cache directory.
  Future<void> initialize() async {
    if (_isInitialized) return;

    try {
      final appDir = await getApplicationDocumentsDirectory();
      _cacheDir = Directory('${appDir.path}/$_cacheDirName');
      if (!await _cacheDir!.exists()) {
        await _cacheDir!.create(recursive: true);
      }
      _isInitialized = true;
      await _cleanupIfNeeded();
    } catch (e) {
      // Cache initialization failed, continue without disk cache
      _isInitialized = false;
    }
  }

  /// Generate a cache key from request data.
  String _generateKey(String prompt, List<int>? imageBytes) {
    final bytes = utf8.encode(prompt);
    final hash = sha256.convert(bytes);
    if (imageBytes != null && imageBytes.isNotEmpty) {
      final imageHash = sha256.convert(imageBytes);
      return '${hash.toString()}_${imageHash.toString()}';
    }
    return hash.toString();
  }

  /// Get cached response if available and not expired.
  Future<String?> get(String prompt, List<int>? imageBytes) async {
    if (!_isInitialized) await initialize();
    if (!_isInitialized || _cacheDir == null) return null;

    final key = _generateKey(prompt, imageBytes);
    final file = File('${_cacheDir!.path}/$key.json');

    if (!await file.exists()) return null;

    try {
      final content = await file.readAsString();
      final data = jsonDecode(content) as Map<String, dynamic>;
      final timestamp = data['timestamp'] as int;
      final now = DateTime.now().millisecondsSinceEpoch;

      // Expire after 7 days
      if (now - timestamp > 7 * 24 * 60 * 60 * 1000) {
        await file.delete();
        return null;
      }

      return data['response'] as String?;
    } catch (e) {
      return null;
    }
  }

  /// Store response in cache.
  Future<void> set(
    String prompt,
    List<int>? imageBytes,
    String response,
  ) async {
    if (!_isInitialized) await initialize();
    if (!_isInitialized || _cacheDir == null) return;

    final key = _generateKey(prompt, imageBytes);
    final file = File('${_cacheDir!.path}/$key.json');

    try {
      final data = {
        'response': response,
        'timestamp': DateTime.now().millisecondsSinceEpoch,
        'prompt': prompt,
      };
      await file.writeAsString(jsonEncode(data));
      await _cleanupIfNeeded();
    } catch (e) {
      // Ignore cache write errors
    }
  }

  /// Clear all cached entries.
  Future<void> clear() async {
    if (!_isInitialized || _cacheDir == null) return;

    try {
      await _cacheDir!.delete(recursive: true);
      await _cacheDir!.create();
    } catch (e) {
      // Ignore
    }
  }

  /// Clean up old entries if cache exceeds size limits.
  Future<void> _cleanupIfNeeded() async {
    if (_cacheDir == null) return;

    try {
      final files = _cacheDir!.listSync().whereType<File>().toList();
      if (files.length <= _maxEntries) return;

      // Sort by last modified (oldest first)
      files.sort(
        (a, b) => a.lastModifiedSync().compareTo(b.lastModifiedSync()),
      );

      // Delete oldest files until under limit
      final toDelete = files.length - _maxEntries;
      for (int i = 0; i < toDelete; i++) {
        try {
          await files[i].delete();
        } catch (_) {}
      }
    } catch (e) {
      // Ignore cleanup errors
    }
  }

  /// Get cache statistics.
  Future<Map<String, dynamic>> getStats() async {
    if (!_isInitialized || _cacheDir == null) {
      return {'entries': 0, 'sizeBytes': 0};
    }

    try {
      final files = _cacheDir!.listSync().whereType<File>().toList();
      int totalSize = 0;
      for (final file in files) {
        totalSize += await file.length();
      }
      return {'entries': files.length, 'sizeBytes': totalSize};
    } catch (e) {
      return {'entries': 0, 'sizeBytes': 0};
    }
  }

  void dispose() {
    // Cleanup is handled by clear()
  }
}
