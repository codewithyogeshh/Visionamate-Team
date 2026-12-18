import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:visionmate/core/storage/preferences_service.dart';
import 'package:visionmate/core/update/in_app_update_service.dart';

const _channel = MethodChannel('com.visionmate.visionmate/app_info');
const _releasesUrl =
    'https://api.github.com/repos/codewithyogeshh/Visionamate-Team/releases?per_page=30';

String _hex(int length, String char) => List.filled(length, char).join();

class _TestUpdateService extends InAppUpdateService {
  _TestUpdateService(
    super.preferences, {
    super.newClient,
    super.getTempDirectory,
  });

  @override
  Future<bool> hasInternet() async => true;

  @override
  Future<int?> getFreeSpaceBytes() async => 1 << 40;
}

/// Client that sends the first chunk and then waits until it is closed.
class _PausedClient extends http.BaseClient {
  final StreamController<List<int>> _controller = StreamController<List<int>>();

  void addChunk(List<int> chunk) => _controller.add(chunk);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    return http.StreamedResponse(
      _controller.stream,
      200,
      contentLength: 2048,
    );
  }

  @override
  void close() {
    if (!_controller.isClosed) _controller.close();
  }
}

Map<String, dynamic> _asset(
  String name, {
  String? digest,
  int size = 1000,
}) {
  return {
    'name': name,
    'browser_download_url': 'https://example.com/download/$name',
    'digest': digest,
    'size': size,
  };
}

Map<String, dynamic> _release(
  String version,
  List<Map<String, dynamic>> assets, {
  String notes = '',
  bool draft = false,
}) {
  return {
    'tag_name': 'v$version',
    'body': notes,
    'draft': draft,
    'assets': assets,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  String currentVersion = '1.0.9+10';
  String deviceAbi = 'arm64-v8a';
  String installResult = 'started';
  String? installedPath;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentVersion = '1.0.9+10';
    deviceAbi = 'arm64-v8a';
    installResult = 'started';
    installedPath = null;

    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, (call) async {
      switch (call.method) {
        case 'getVersion':
          return currentVersion;
        case 'getAbi':
          return deviceAbi;
        case 'getFreeSpace':
          return 1 << 40;
        case 'installApk':
          final args = Map<String, dynamic>.from(call.arguments as Map);
          installedPath = args['path'] as String?;
          return installResult;
      }
      return null;
    });
  });

  tearDown(() {
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(_channel, null);
  });

  Future<InAppUpdateService> makeService({
    http.Client Function()? newClient,
    Future<Directory> Function()? getTempDirectory,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    return _TestUpdateService(
      PreferencesService(prefs),
      newClient: newClient,
      getTempDirectory: getTempDirectory,
    );
  }

  http.Client releasesClient(
    List<Map<String, dynamic>> releases, {
    Map<String, String> extraBodies = const {},
  }) {
    return MockClient((request) async {
      final url = request.url.toString();
      if (url == _releasesUrl) {
        return http.Response(jsonEncode(releases), 200);
      }
      if (extraBodies.containsKey(url)) {
        return http.Response(extraBodies[url]!, 200);
      }
      return http.Response('not found', 404);
    });
  }

  group('InAppUpdateService version comparison', () {
    test('finds a newer release and returns its info', () async {
      final service = await makeService(
        newClient: () => releasesClient([
          _release('1.0.9+10', [_asset('visionmate-1.0.9+10-arm64-v8a.apk')]),
          _release(
            '1.0.10+11',
            [_asset('visionmate-1.0.10+11-arm64-v8a.apk')],
            notes: 'Bug fixes',
          ),
        ]),
      );

      final update = await service.checkForUpdate();

      expect(update, isNotNull);
      expect(update!.version, equals('1.0.10+11'));
      expect(update.releaseNotes, equals('Bug fixes'));
      expect(
        update.downloadUrl,
        equals(
          'https://example.com/download/visionmate-1.0.10+11-arm64-v8a.apk',
        ),
      );
    });

    test('returns null when the latest release is the same version', () async {
      final service = await makeService(
        newClient: () => releasesClient([
          _release('1.0.9+10', [_asset('visionmate-1.0.9+10-arm64-v8a.apk')]),
        ]),
      );

      expect(await service.checkForUpdate(), isNull);
    });

    test('returns null when the latest release is older', () async {
      currentVersion = '1.0.10+11';
      final service = await makeService(
        newClient: () => releasesClient([
          _release('1.0.9+10', [_asset('visionmate-1.0.9+10-arm64-v8a.apk')]),
        ]),
      );

      expect(await service.checkForUpdate(), isNull);
    });

    test('ignores draft releases', () async {
      final service = await makeService(
        newClient: () => releasesClient([
          _release(
            '1.0.10+11',
            [_asset('visionmate-1.0.10+11-arm64-v8a.apk')],
            draft: true,
          ),
          _release('1.0.9+10', [_asset('visionmate-1.0.9+10-arm64-v8a.apk')]),
        ]),
      );

      expect(await service.checkForUpdate(), isNull);
    });

    test('compares build numbers as numbers, not text', () async {
      currentVersion = '1.0.9+9';
      final service = await makeService(
        newClient: () => releasesClient([
          _release('1.0.9+10', [_asset('visionmate-1.0.9+10-arm64-v8a.apk')]),
        ]),
      );

      final update = await service.checkForUpdate();
      expect(update, isNotNull);
      expect(update!.version, equals('1.0.9+10'));
    });

    test('normalizes split APK version codes before comparing', () async {
      // Split APKs add a CPU offset, so 2010 is really build 10.
      currentVersion = '1.0.9+2010';
      final service = await makeService(
        newClient: () => releasesClient([
          _release('1.0.9+10', [_asset('visionmate-1.0.9+10-arm64-v8a.apk')]),
        ]),
      );

      expect(await service.checkForUpdate(), isNull);

      final newerService = await makeService(
        newClient: () => releasesClient([
          _release(
            '1.0.10+11',
            [_asset('visionmate-1.0.10+11-arm64-v8a.apk')],
          ),
        ]),
      );
      final update = await newerService.checkForUpdate();
      expect(update, isNotNull);
      expect(update!.version, equals('1.0.10+11'));
    });
  });

  group('InAppUpdateService ABI selection', () {
    final release = _release('1.0.10+11', [
      _asset('visionmate-1.0.10+11.apk'),
      _asset('visionmate-1.0.10+11-armeabi-v7a.apk'),
      _asset('visionmate-1.0.10+11-arm64-v8a.apk'),
    ]);

    test('picks the APK for the phone CPU over the universal APK', () async {
      deviceAbi = 'arm64-v8a';
      final service = await makeService(
        newClient: () => releasesClient([release]),
      );

      final update = await service.checkForUpdate();
      expect(
        update!.downloadUrl,
        endsWith('visionmate-1.0.10+11-arm64-v8a.apk'),
      );
    });

    test('picks armeabi-v7a for a 32-bit phone', () async {
      deviceAbi = 'armeabi-v7a';
      final service = await makeService(
        newClient: () => releasesClient([release]),
      );

      final update = await service.checkForUpdate();
      expect(
        update!.downloadUrl,
        endsWith('visionmate-1.0.10+11-armeabi-v7a.apk'),
      );
    });

    test('falls back to the universal APK when the CPU is unknown', () async {
      deviceAbi = '';
      final service = await makeService(
        newClient: () => releasesClient([release]),
      );

      final update = await service.checkForUpdate();
      expect(update!.downloadUrl, endsWith('/visionmate-1.0.10+11.apk'));
    });
  });

  group('InAppUpdateService checksum lookup', () {
    test('reads SHA-256 from the GitHub asset digest', () async {
      final hash = _hex(64, 'a');
      final service = await makeService(
        newClient: () => releasesClient([
          _release('1.0.10+11', [
            _asset(
              'visionmate-1.0.10+11-arm64-v8a.apk',
              digest: 'sha256:${hash.toUpperCase()}',
              size: 12345,
            ),
          ]),
        ]),
      );

      final update = await service.checkForUpdate();
      expect(update, isNotNull);
      expect(update!.sha256, equals(hash));
      expect(update.size, equals(12345));
    });

    test('reads SHA-256 from SHA256SUMS.txt when digest is missing', () async {
      final hash = _hex(64, 'b');
      const sumsUrl = 'https://example.com/download/SHA256SUMS.txt';
      final service = await makeService(
        newClient: () => releasesClient(
          [
            _release('1.0.10+11', [
              _asset('visionmate-1.0.10+11-arm64-v8a.apk'),
              _asset('SHA256SUMS.txt'),
            ]),
          ],
          extraBodies: {
            sumsUrl:
                '${_hex(64, 'c')}  visionmate-1.0.10+11.apk\n'
                '$hash *visionmate-1.0.10+11-arm64-v8a.apk\n',
          },
        ),
      );

      final update = await service.checkForUpdate();
      expect(update, isNotNull);
      expect(update!.sha256, equals(hash));
    });

    test('leaves checksum empty when no valid source exists', () async {
      final service = await makeService(
        newClient: () => releasesClient([
          _release('1.0.10+11', [
            _asset(
              'visionmate-1.0.10+11-arm64-v8a.apk',
              digest: 'sha256:not-a-valid-hash',
            ),
          ]),
        ]),
      );

      final update = await service.checkForUpdate();
      expect(update, isNotNull);
      expect(update!.sha256, isEmpty);
    });
  });

  group('InAppUpdateService download and partial file cleanup', () {
    final bytes = utf8.encode('fake apk file content');
    final goodHash = sha256.convert(bytes).toString();
    late Directory tempDir;

    setUp(() async {
      tempDir = await Directory.systemTemp.createTemp('vm_update_test_');
    });

    tearDown(() async {
      if (await tempDir.exists()) await tempDir.delete(recursive: true);
    });

    Future<InAppUpdateService> serviceWithClient(
      http.Client Function() newClient,
    ) {
      return makeService(
        newClient: newClient,
        getTempDirectory: () async => tempDir,
      );
    }

    List<File> updateFiles() {
      final updatesDir = Directory('${tempDir.path}/updates');
      if (!updatesDir.existsSync()) return [];
      return updatesDir.listSync().whereType<File>().toList();
    }

    UpdateInfo updateInfo({String? sha256, int? size}) {
      return UpdateInfo(
        version: '1.0.10+11',
        downloadUrl: 'https://example.com/download/visionmate-1.0.10+11.apk',
        sha256: sha256 ?? goodHash,
        size: size ?? bytes.length,
      );
    }

    test('downloads, verifies checksum and opens the installer', () async {
      final service = await serviceWithClient(
        () => MockClient((request) async => http.Response.bytes(bytes, 200)),
      );

      final result = await service.downloadAndInstall(updateInfo());

      expect(result, equals('started'));
      final files = updateFiles();
      expect(files, hasLength(1));
      expect(files.first.path, endsWith('visionmate-1.0.10+11.apk'));
      expect(await files.first.readAsBytes(), equals(bytes));
      expect(installedPath, equals(files.first.path));
    });

    test('deletes the .part file when the checksum does not match', () async {
      final service = await serviceWithClient(
        () => MockClient((request) async => http.Response.bytes(bytes, 200)),
      );

      final result = await service.downloadAndInstall(
        updateInfo(sha256: _hex(64, '0')),
      );

      expect(result, equals('checksum_failed'));
      expect(updateFiles(), isEmpty);
      expect(installedPath, isNull);
    });

    test('deletes the .part file when checksum is missing', () async {
      final service = await serviceWithClient(
        () => MockClient((request) async => http.Response.bytes(bytes, 200)),
      );

      final result = await service.downloadAndInstall(updateInfo(sha256: ''));

      expect(result, equals('checksum_missing'));
      expect(updateFiles(), isEmpty);
      expect(installedPath, isNull);
    });

    test('deletes the .part file when the server returns an error', () async {
      final service = await serviceWithClient(
        () => MockClient((request) async => http.Response('error', 500)),
      );

      final result = await service.downloadAndInstall(updateInfo());

      expect(result, equals('failed'));
      expect(updateFiles(), isEmpty);
    });

    test('deletes the .part file when the user cancels mid-download',
        () async {
      final client = _PausedClient();
      final service = await serviceWithClient(() => client);
      final token = UpdateCancelToken();
      final firstChunkReceived = Completer<void>();

      final future = service.downloadAndInstall(
        updateInfo(),
        cancelToken: token,
        onProgress: (_) {
          if (!firstChunkReceived.isCompleted) {
            firstChunkReceived.complete();
            token.cancel();
          }
        },
      );
      client.addChunk([1, 2, 3, 4]);

      final result = await future;

      expect(result, equals('cancelled'));
      expect(firstChunkReceived.isCompleted, isTrue);
      expect(updateFiles(), isEmpty);
      expect(installedPath, isNull);
    });

    test('returns cancelled right away when the token is already cancelled',
        () async {
      final service = await serviceWithClient(
        () => MockClient((request) async => http.Response.bytes(bytes, 200)),
      );
      final token = UpdateCancelToken()..cancel();

      final result = await service.downloadAndInstall(
        updateInfo(),
        cancelToken: token,
      );

      expect(result, equals('cancelled'));
      expect(updateFiles(), isEmpty);
    });
  });
}
