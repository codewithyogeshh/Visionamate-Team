import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../storage/preferences_service.dart';

/// An available app update found on GitHub releases.
class UpdateInfo {
  final String version;
  final String downloadUrl;

  const UpdateInfo({required this.version, required this.downloadUrl});
}

/// In-app update service that checks GitHub releases for a newer APK
/// and shows an update popup.
class InAppUpdateService {
  final PreferencesService _preferences;

  static const MethodChannel _channel =
      MethodChannel('com.visionmate.visionmate/app_info');

  static const String _keyDismissedVersion = 'vm_dismissed_version';
  static const String _keyUpdateUrl = 'vm_update_url';

  // GitHub repository for updates
  static const String githubRepo = 'codewithyogeshh/Visionamate-Team';
  static const String _githubReleasesUrl =
      'https://api.github.com/repos/$githubRepo/releases?per_page=30';

  String? _cachedVersion;

  InAppUpdateService(this._preferences);

  /// Current installed app version, for example "1.0.1+2".
  Future<String> getCurrentVersion() async {
    if (_cachedVersion != null) return _cachedVersion!;
    try {
      final version = await _channel.invokeMethod<String>('getVersion');
      if (version != null && version.trim().isNotEmpty) {
        _cachedVersion = version.trim();
        return _cachedVersion!;
      }
    } catch (_) {
      // Version is unknown; update check will be skipped.
    }
    _cachedVersion = '';
    return _cachedVersion!;
  }

  /// Checks GitHub releases for an APK newer than the installed version.
  /// Returns null when no update is available or the check fails.
  Future<UpdateInfo?> checkForUpdate() async {
    try {
      final currentVersion = await getCurrentVersion();
      if (currentVersion.isEmpty) return null;

      final latest = await _fetchLatestUpdate();
      if (latest == null) return null;

      if (_isVersionNewer(latest.version, currentVersion)) {
        await _preferences.setString(_keyUpdateUrl, latest.downloadUrl);
        return latest;
      }

      return null;
    } catch (e) {
      debugPrint('[InAppUpdateService] Check error: $e');
      return null;
    }
  }

  /// Finds the newest release that has a downloadable APK asset.
  Future<UpdateInfo?> _fetchLatestUpdate() async {
    try {
      final response = await http
          .get(
            Uri.parse(_githubReleasesUrl),
            headers: {'Accept': 'application/vnd.github.v3+json'},
          )
          .timeout(const Duration(seconds: 10));

      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body);
      if (data is! List) return null;

      UpdateInfo? best;
      for (final release in data) {
        if (release is! Map) continue;
        if (release['draft'] == true) continue;

        final assets = release['assets'];
        if (assets is! List) continue;

        for (final asset in assets) {
          if (asset is! Map) continue;
          final name = asset['name']?.toString() ?? '';
          final url = asset['browser_download_url']?.toString() ?? '';
          if (url.isEmpty) continue;

          final version = _parseAssetVersion(name);
          if (version == null) continue;

          if (best == null || _isVersionNewer(version, best.version)) {
            best = UpdateInfo(version: version, downloadUrl: url);
          }
        }
      }
      return best;
    } catch (e) {
      debugPrint('[InAppUpdateService] Fetch error: $e');
      return null;
    }
  }

  /// Reads the version from an APK asset name like "visionmate-1.0.1+2.apk".
  String? _parseAssetVersion(String assetName) {
    final match = RegExp(
      r'visionmate-([0-9]+(?:\.[0-9]+)*(?:\+[0-9]+)?)\.apk$',
      caseSensitive: false,
    ).firstMatch(assetName.trim());
    return match?.group(1);
  }

  /// Compares versions like "1.0.1+2" and "1.0.2+3".
  bool _isVersionNewer(String latest, String current) {
    try {
      List<int> parts(String value) {
        final clean = value.trim().replaceFirst(RegExp(r'^v'), '');
        return clean.split(RegExp(r'[.+]')).map(int.parse).toList();
      }

      final latestParts = parts(latest);
      final currentParts = parts(current);
      final length = latestParts.length > currentParts.length
          ? latestParts.length
          : currentParts.length;

      for (var i = 0; i < length; i++) {
        final l = i < latestParts.length ? latestParts[i] : 0;
        final c = i < currentParts.length ? currentParts[i] : 0;
        if (l > c) return true;
        if (l < c) return false;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  /// Check if user has dismissed this version.
  bool isDismissed(String version) {
    final dismissed = _preferences.getString(_keyDismissedVersion);
    return dismissed == version;
  }

  /// Mark this version as dismissed by user.
  Future<void> dismissVersion(String version) async {
    await _preferences.setString(_keyDismissedVersion, version);
  }

  /// Get the update URL.
  String get updateUrl => _preferences.getString(_keyUpdateUrl) ?? '';

  /// Open the update URL in the browser to download the APK.
  Future<void> openUpdateUrl() async {
    final url = updateUrl;
    if (url.isEmpty) return;
    final uri = Uri.parse(url);
    try {
      if (await canLaunchUrl(uri)) {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      }
    } catch (e) {
      debugPrint('[InAppUpdateService] canLaunchUrl error: $e');
    }
    // On Android 11+ canLaunchUrl can fail without a matching <queries> entry.
    // Try to open the link directly anyway.
    try {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (e) {
      debugPrint('[InAppUpdateService] launchUrl error: $e');
    }
  }
}
