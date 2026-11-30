import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../storage/preferences_service.dart';

/// In-app update service that checks for updates and shows a popup
/// Supports GitHub releases and Firebase App Distribution
class InAppUpdateService {
  final PreferencesService _preferences;

  static const String _keyLastUpdateCheck = 'vm_last_update_check';
  static const String _keyDismissedVersion = 'vm_dismissed_version';
  static const String _keyUpdateUrl = 'vm_update_url';

  // GitHub repository for updates
  static const String _githubRepo = 'Samruddhi66/Visionamate-Team';
  static const String _githubApiUrl =
      'https://api.github.com/repos/$_githubRepo/releases/latest';

  // Play Store URL (set this to your app's Play Store link)
  static const String _playStoreUrl =
      'https://play.google.com/store/apps/details?id=com.visionmate.visionmate';

  InAppUpdateService(this._preferences);

  /// Current app version from pubspec
  static const String _currentVersion = '1.0.0+1';

  /// Check if an update is available
  Future<bool> checkForUpdate({bool force = false}) async {
    try {
      // Don't check too frequently (once per day)
      if (!force) {
        final lastCheck = _preferences.getString(_keyLastUpdateCheck);
        if (lastCheck != null) {
          final lastCheckTime = DateTime.tryParse(lastCheck);
          if (lastCheckTime != null) {
            final now = DateTime.now();
            if (now.difference(lastCheckTime).inHours < 24) {
              return false;
            }
          }
        }
      }

      final latestVersion = await _fetchLatestVersion();
      if (latestVersion == null) return false;

      final isNewer = _isVersionNewer(latestVersion, _currentVersion);
      if (isNewer) {
        await _preferences.setString(
          _keyLastUpdateCheck,
          DateTime.now().toIso8601String(),
        );
        await _preferences.setString(_keyUpdateUrl, _playStoreUrl);
        return true;
      }

      return false;
    } catch (e) {
      debugPrint('[InAppUpdateService] Check error: $e');
      return false;
    }
  }

  /// Fetch latest version from GitHub API
  Future<String?> _fetchLatestVersion() async {
    try {
      final response = await http
          .get(
            Uri.parse(_githubApiUrl),
            headers: {'Accept': 'application/vnd.github.v3+json'},
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode == 200) {
        final data = jsonDecode(response.body);
        final tagName = data['tag_name'] as String?;
        return tagName;
      }

      return null;
    } catch (e) {
      debugPrint('[InAppUpdateService] Fetch error: $e');
      return null;
    }
  }

  /// Compare two version strings (e.g., "1.0.1" vs "1.0.0")
  bool _isVersionNewer(String latest, String current) {
    try {
      // Strip 'v' prefix and build number
      final cleanLatest = latest.replaceFirst('v', '').split('+').first;
      final cleanCurrent = current.split('+').first;

      final latestParts = cleanLatest.split('.').map(int.parse).toList();
      final currentParts = cleanCurrent.split('.').map(int.parse).toList();

      for (int i = 0; i < latestParts.length; i++) {
        if (i >= currentParts.length) return true;
        if (latestParts[i] > currentParts[i]) return true;
        if (latestParts[i] < currentParts[i]) return false;
      }

      return false;
    } catch (_) {
      return false;
    }
  }

  /// Check if user has dismissed this version
  bool isDismissed(String version) {
    final dismissed = _preferences.getString(_keyDismissedVersion);
    return dismissed == version;
  }

  /// Mark this version as dismissed by user
  Future<void> dismissVersion(String version) async {
    await _preferences.setString(_keyDismissedVersion, version);
  }

  /// Get the update URL
  String get updateUrl =>
      _preferences.getString(_keyUpdateUrl) ?? _playStoreUrl;

  /// Open the update URL in browser
  Future<void> openUpdateUrl() async {
    final url = updateUrl;
    if (await canLaunchUrl(Uri.parse(url))) {
      await launchUrl(Uri.parse(url));
    }
  }

  /// Get current app version
  String get currentVersion => _currentVersion;
}
