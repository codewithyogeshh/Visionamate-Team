import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../storage/preferences_service.dart';

/// An available app update found on GitHub releases.
class UpdateInfo {
  final String version;
  final String downloadUrl;
  final String releaseNotes;

  /// Expected SHA-256 of the APK file, lowercase hex. Empty when unknown.
  final String sha256;

  /// APK file size in bytes. 0 when unknown.
  final int size;

  const UpdateInfo({
    required this.version,
    required this.downloadUrl,
    this.releaseNotes = '',
    this.sha256 = '',
    this.size = 0,
  });
}

/// Lets the user stop an update download.
class UpdateCancelToken {
  bool _cancelled = false;
  final List<void Function()> _listeners = [];

  bool get isCancelled => _cancelled;

  void cancel() {
    if (_cancelled) return;
    _cancelled = true;
    for (final listener in List.of(_listeners)) {
      try {
        listener();
      } catch (_) {}
    }
    _listeners.clear();
  }

  void addListener(void Function() listener) {
    if (_cancelled) {
      listener();
    } else {
      _listeners.add(listener);
    }
  }

  void removeListener(void Function() listener) {
    _listeners.remove(listener);
  }
}

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// In-app update service that checks GitHub releases for a newer APK
/// and shows an update popup.
class InAppUpdateService {
  final PreferencesService _preferences;

  static const MethodChannel _channel =
      MethodChannel('com.visionmate.visionmate/app_info');

  static const String _keyDismissedVersion = 'vm_dismissed_version';
  static const String _keyUpdateUrl = 'vm_update_url';

  /// Extra free space kept after the APK size, for safe installation.
  static const int _spaceMarginBytes = 20 * 1024 * 1024;

  // GitHub repository for updates
  static const String githubRepo = 'codewithyogeshh/Visionamate-Team';
  static const String _githubReleasesUrl =
      'https://api.github.com/repos/$githubRepo/releases?per_page=30';

  final http.Client Function() _newClient;
  final Future<Directory> Function() _getTempDirectory;

  String? _cachedVersion;
  String? _cachedAbi;

  InAppUpdateService(
    this._preferences, {
    http.Client Function()? newClient,
    Future<Directory> Function()? getTempDirectory,
  }) : _newClient = newClient ?? http.Client.new,
       _getTempDirectory = getTempDirectory ?? getTemporaryDirectory;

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
      final response = await _httpGet(
        Uri.parse(_githubReleasesUrl),
        headers: {'Accept': 'application/vnd.github.v3+json'},
      );

      if (response.statusCode != 200) return null;

      final data = jsonDecode(response.body);
      if (data is! List) return null;

      final deviceAbi = await _getDeviceAbi();
      _UpdateAsset? best;
      String bestNotes = '';

      for (final release in data) {
        if (release is! Map) continue;
        if (release['draft'] == true) continue;

        final assets = release['assets'];
        if (assets is! List) continue;

        final notes = release['body']?.toString().trim() ?? '';
        _UpdateAsset? releaseBest;
        String? checksumUrl;

        for (final asset in assets) {
          if (asset is! Map) continue;
          final name = asset['name']?.toString() ?? '';
          final url = asset['browser_download_url']?.toString() ?? '';
          if (url.isEmpty) continue;

          if (name.toLowerCase() == 'sha256sums.txt') {
            checksumUrl = url;
            continue;
          }

          final parsed = _parseAsset(name, url);
          if (parsed == null) continue;
          if (!_isAssetForDevice(parsed.abi, deviceAbi)) continue;

          final candidate = _UpdateAsset(
            name: name,
            version: parsed.version,
            abi: parsed.abi,
            url: url,
            sha256: _parseDigest(asset['digest']?.toString() ?? ''),
            size: asset['size'] is int ? asset['size'] as int : 0,
          );

          if (releaseBest == null ||
              _isVersionNewer(candidate.version, releaseBest.version)) {
            releaseBest = candidate;
          } else if (candidate.version == releaseBest.version &&
              candidate.abi != null &&
              candidate.abi == deviceAbi &&
              releaseBest.abi != deviceAbi) {
            // Prefer the APK built for this phone's CPU over the universal APK.
            releaseBest = candidate;
          }
        }

        if (releaseBest == null) continue;
        if (releaseBest.sha256.isEmpty && checksumUrl != null) {
          final hash = await _fetchChecksum(checksumUrl, releaseBest.name);
          if (hash.isNotEmpty) {
            releaseBest = releaseBest.withSha256(hash);
          }
        }
        if (best == null || _isVersionNewer(releaseBest.version, best.version)) {
          best = releaseBest;
          bestNotes = notes;
        } else if (releaseBest.version == best.version &&
            releaseBest.abi != null &&
            releaseBest.abi == deviceAbi &&
            best.abi != deviceAbi) {
          best = releaseBest;
          if (bestNotes.isEmpty) bestNotes = notes;
        }
      }
      if (best == null) return null;
      return UpdateInfo(
        version: best.version,
        downloadUrl: best.url,
        releaseNotes: bestNotes,
        sha256: best.sha256,
        size: best.size,
      );
    } catch (e) {
      debugPrint('[InAppUpdateService] Fetch error: $e');
      return null;
    }
  }

  /// Reads "sha256:<hex>" from the GitHub asset digest field.
  String _parseDigest(String digest) {
    final value = digest.trim().toLowerCase();
    final hex = value.startsWith('sha256:') ? value.substring(7) : value;
    if (!RegExp(r'^[0-9a-f]{64}$').hasMatch(hex)) return '';
    return hex;
  }

  /// Reads the SHA-256 for [assetName] from a SHA256SUMS.txt file.
  Future<String> _fetchChecksum(String checksumUrl, String assetName) async {
    try {
      final response = await _httpGet(Uri.parse(checksumUrl));
      if (response.statusCode != 200) return '';
      final wanted = assetName.trim().toLowerCase();
      for (final line in response.body.split(RegExp(r'\r?\n'))) {
        final match = RegExp(
          r'^([0-9a-fA-F]{64})\s+\*?(.+)$',
        ).firstMatch(line.trim());
        if (match == null) continue;
        final name = match.group(2)?.trim().toLowerCase() ?? '';
        if (name == wanted) return match.group(1)!.toLowerCase();
      }
    } catch (e) {
      debugPrint('[InAppUpdateService] Checksum fetch error: $e');
    }
    return '';
  }

  Future<http.Response> _httpGet(
    Uri uri, {
    Map<String, String>? headers,
  }) async {
    final client = _newClient();
    try {
      return await client
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 10));
    } finally {
      client.close();
    }
  }

  /// True when the phone has a network connection.
  Future<bool> hasInternet() async {
    try {
      final results = await Connectivity().checkConnectivity();
      return results.any((result) => result != ConnectivityResult.none);
    } catch (_) {
      // Cannot check; let the download try.
      return true;
    }
  }

  /// Free space in bytes on the app storage, or null when unknown.
  Future<int?> getFreeSpaceBytes() async {
    try {
      return await _channel.invokeMethod<int>('getFreeSpace');
    } catch (_) {
      return null;
    }
  }

  /// True when the phone has enough free space for the APK.
  Future<bool> hasEnoughSpace(UpdateInfo update) async {
    if (update.size <= 0) return true;
    final free = await getFreeSpaceBytes();
    if (free == null) return true;
    return free >= update.size + _spaceMarginBytes;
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
      name: assetName.trim(),
      version: version,
      abi: match.group(2)?.toLowerCase(),
      url: url,
      sha256: '',
      size: 0,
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

  /// Download the APK for this phone, verify its SHA-256 and open the
  /// system install screen.
  ///
  /// Returns "started", "permission_required", "cancelled", "no_internet",
  /// "no_space", "checksum_failed", "checksum_missing" or "failed".
  Future<String> downloadAndInstall(
    UpdateInfo update, {
    void Function(double? progress)? onProgress,
    UpdateCancelToken? cancelToken,
  }) async {
    File? partFile;
    File? finalFile;
    http.Client? client;
    void closeClient() {
      try {
        client?.close();
      } catch (_) {}
    }

    try {
      if (!await hasInternet()) return 'no_internet';
      if (!await hasEnoughSpace(update)) return 'no_space';
      if (cancelToken?.isCancelled == true) return 'cancelled';

      final dir = await _getTempDirectory();
      final updateDir = Directory('${dir.path}/updates');
      if (!await updateDir.exists()) {
        await updateDir.create(recursive: true);
      }
      final safeVersion = update.version.replaceAll(RegExp(r'[^0-9A-Za-z._+-]'), '_');
      finalFile = File('${updateDir.path}/visionmate-$safeVersion.apk');
      partFile = File('${finalFile.path}.part');
      if (await finalFile.exists()) await finalFile.delete();
      if (await partFile.exists()) await partFile.delete();

      client = _newClient();
      cancelToken?.addListener(closeClient);

      final request = http.Request('GET', Uri.parse(update.downloadUrl));
      final response = await client.send(request).timeout(
        const Duration(seconds: 30),
      );
      if (response.statusCode != 200) {
        await _deleteQuietly(partFile);
        return 'failed';
      }

      final total = response.contentLength ?? -1;
      if (total > 0) {
        final free = await getFreeSpaceBytes();
        if (free != null && free < total + _spaceMarginBytes) {
          await _deleteQuietly(partFile);
          return 'no_space';
        }
      }

      final digestSink = _DigestSink();
      final hasher = sha256.startChunkedConversion(digestSink);
      final sink = partFile.openWrite();
      var received = 0;
      var cancelled = false;
      try {
        await for (final chunk in response.stream.timeout(
          const Duration(seconds: 30),
        )) {
          if (cancelToken?.isCancelled == true) {
            cancelled = true;
            break;
          }
          sink.add(chunk);
          hasher.add(chunk);
          received += chunk.length;
          onProgress?.call(total > 0 ? received / total : null);
        }
      } catch (e) {
        if (cancelToken?.isCancelled == true) {
          cancelled = true;
        } else {
          rethrow;
        }
      } finally {
        await sink.close();
      }

      if (cancelled || cancelToken?.isCancelled == true) {
        await _deleteQuietly(partFile);
        return 'cancelled';
      }

      hasher.close();
      if (!await partFile.exists() || await partFile.length() == 0) {
        await _deleteQuietly(partFile);
        return 'failed';
      }

      final expected = update.sha256.trim().toLowerCase();
      if (expected.isEmpty) {
        await _deleteQuietly(partFile);
        return 'checksum_missing';
      }
      final actual = digestSink.value?.toString().toLowerCase() ?? '';
      if (actual != expected) {
        debugPrint(
          '[InAppUpdateService] Checksum mismatch: expected $expected, got $actual',
        );
        await _deleteQuietly(partFile);
        return 'checksum_failed';
      }

      await partFile.rename(finalFile.path);

      final result = await _channel.invokeMethod<String>(
        'installApk',
        {'path': finalFile.path},
      );
      return result ?? 'failed';
    } catch (e) {
      if (cancelToken?.isCancelled == true) {
        await _deleteQuietly(partFile);
        return 'cancelled';
      }
      debugPrint('[InAppUpdateService] Download/install error: $e');
      await _deleteQuietly(partFile);
      return 'failed';
    } finally {
      cancelToken?.removeListener(closeClient);
      client?.close();
    }
  }

  Future<void> _deleteQuietly(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  /// Open the update URL in the browser to download the APK.
  Future<void> openUpdateUrl() async {
    final url = updateUrl;
    if (url.isEmpty) return;
    await openUrl(url);
  }

  /// Open any URL in the browser.
  Future<void> openUrl(String url) async {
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
  final String name;
  final String version;
  final String? abi;
  final String url;
  final String sha256;
  final int size;

  const _UpdateAsset({
    required this.name,
    required this.version,
    required this.abi,
    required this.url,
    required this.sha256,
    required this.size,
  });

  _UpdateAsset withSha256(String value) => _UpdateAsset(
    name: name,
    version: version,
    abi: abi,
    url: url,
    sha256: value,
    size: size,
  );
}
