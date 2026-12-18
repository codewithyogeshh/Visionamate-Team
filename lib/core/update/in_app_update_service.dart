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
  String? _cachedAbi;

  InAppUpdateService(this._preferences);

  /// Current installed app version, for example "1.0.1+2".
  Future<String> getCurrentVersion() async {
    if (_cachedVersion != null) return _cachedVersion!;
    try {
      final version = await _channel.invokeMethod<String>('getVersion');
      if (version != null && version.trim().isNotEmpty) {
        _cachedVersion = _normalizeVersion(version.trim());
        return _cachedVersion!;
      }
    } catch (_) {
      // Version is unknown; update check will be skipped.
    }
    _cachedVersion = '';
    return _cachedVersion!;
  }

  /// Split APKs add a CPU offset to the version code (for example 2008).
  /// Convert it back to the real build number (8) so update checks compare
  /// the same numbers as the release asset names.
  String _normalizeVersion(String version) {
    final parts = version.split('+');
    if (parts.length != 2) return version;
    final code = int.tryParse(parts[1]);
    if (code == null || code < 1000) return version;
    return '${parts[0]}+${code % 1000}';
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

  /// Device CPU ABI, for example "arm64-v8a". Empty when unknown.
  Future<String> _getDeviceAbi() async {
    if (_cachedAbi != null) return _cachedAbi!;
    try {
      final abi = await _channel.invokeMethod<String>('getAbi');
      _cachedAbi = (abi ?? '').trim();
    } catch (_) {
      _cachedAbi = '';
    }
    return _cachedAbi!;
  }

  /// Finds the newest release that has an APK asset for this device.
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

      final deviceAbi = await _getDeviceAbi();
      _UpdateAsset? best;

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

          final parsed = _parseAsset(name, url);
          if (parsed == null) continue;
          if (!_isAssetForDevice(parsed.abi, deviceAbi)) continue;

          if (best == null || _isVersionNewer(parsed.version, best.version)) {
            best = parsed;
          } else if (parsed.version == best.version &&
              parsed.abi != null &&
              parsed.abi == deviceAbi &&
              best.abi != deviceAbi) {
            // Prefer the APK built for this phone's CPU over the universal APK.
            best = parsed;
          }
        }
      }
      if (best == null) return null;
      return UpdateInfo(version: best.version, downloadUrl: best.url);
    } catch (e) {
      debugPrint('[InAppUpdateService] Fetch error: $e');
      return null;
    }
  }

  /// True when [abi] is null (universal APK) or matches the device ABI.
  bool _isAssetForDevice(String? abi, String deviceAbi) {
    if (abi == null) return true;
    if (deviceAbi.isEmpty) return false;
    return abi == deviceAbi;
  }

  /// Reads version and ABI from names like "visionmate-1.0.1+2.apk" or
  /// "visionmate-1.0.1+2-arm64-v8a.apk".
  _UpdateAsset? _parseAsset(String assetName, String url) {
    final match = RegExp(
      r'visionmate-([0-9]+(?:\.[0-9]+)*(?:\+[0-9]+)?)(?:-(arm64-v8a|armeabi-v7a|x86_64|x86))?\.apk$',
      caseSensitive: false,
    ).firstMatch(assetName.trim());
    if (match == null) return null;
    final version = match.group(1);
    if (version == null) return null;
    return _UpdateAsset(
      version: version,
      abi: match.group(2)?.toLowerCase(),
      url: url,
    );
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

class _UpdateAsset {
  final String version;
  final String? abi;
  final String url;

  const _UpdateAsset({required this.version, required this.abi, required this.url});
}
