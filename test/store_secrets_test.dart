import 'dart:io';

import 'package:flutter/services.dart' show PlatformException;
import 'package:flutter_test/flutter_test.dart';
import 'package:imagyn/core/models.dart';
import 'package:imagyn/core/store.dart';
import 'package:path/path.dart' as p;

/// Stands in for a Linux session with no usable Secret Service: every call
/// fails the way the plugin reports it.
class LockedKeychain implements SecretBackend {
  int reads = 0;
  int writes = 0;

  @override
  Future<String?> read(String key) async {
    reads++;
    throw PlatformException(code: 'KeyringLocked');
  }

  @override
  Future<void> write(String key, String value) async {
    writes++;
    throw PlatformException(code: 'KeyringLocked');
  }
}

class MemoryKeychain implements SecretBackend {
  final values = <String, String>{};
  int writes = 0;

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async {
    writes++;
    values[key] = value;
  }
}

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('imagyn-keys-');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  File fallback() => File(p.join(dir.path, 'keys.json'));

  test('a locked keyring keeps the keys in the fallback file', () async {
    final keychain = LockedKeychain();
    final store = await LocalStore.openIn(dir, secrets: keychain);

    await store.saveConfig(
      const ServiceConfig(),
      'agent-key',
      'image-key',
      'clip-key',
    );

    // The first key write fails; the rest go straight to the file.
    expect(keychain.writes, 1);
    expect(await store.apiKey(), 'agent-key');
    expect(await store.imageKey(), 'image-key');
    expect(await store.videoKey(), 'clip-key');
    expect(await fallback().exists(), isTrue);

    // A failed keychain is not retried for the rest of this run.
    expect(keychain.reads, 0);
    await store.db.close();

    final reopened = await LocalStore.openIn(dir, secrets: LockedKeychain());
    expect(await reopened.apiKey(), 'agent-key');
    expect(await reopened.imageKey(), 'image-key');
    expect(await reopened.videoKey(), 'clip-key');
    await reopened.db.close();
  });

  test('the keys move back to the keychain and the file goes away', () async {
    final locked = await LocalStore.openIn(dir, secrets: LockedKeychain());
    await locked.saveConfig(
      const ServiceConfig(),
      'agent-key',
      'image-key',
      'clip-key',
    );
    await locked.db.close();
    expect(await fallback().exists(), isTrue);

    final keychain = MemoryKeychain();
    final store = await LocalStore.openIn(dir, secrets: keychain);
    expect(await store.apiKey(), 'agent-key');

    await store.saveConfig(
      const ServiceConfig(),
      'agent-key',
      'image-key',
      'clip-key',
    );
    expect(keychain.values, {
      'api_key': 'agent-key',
      'image_key': 'image-key',
      'video_key': 'clip-key',
    });
    expect(await fallback().exists(), isFalse);
    await store.db.close();
  });

  test('a working keychain never writes a plaintext copy', () async {
    final keychain = MemoryKeychain()
      ..values.addAll({
        'api_key': 'agent-key',
        'image_key': 'image-key',
        'video_key': 'clip-key',
      });
    final store = await LocalStore.openIn(dir, secrets: keychain);

    expect(await store.apiKey(), 'agent-key');
    await store.saveConfig(const ServiceConfig(), 'a2', 'i2', 'v2');
    expect(await fallback().exists(), isFalse);
    expect(await store.apiKey(), 'a2');
    await store.db.close();
  });

  test('a fresh install with no keyring starts empty', () async {
    final keychain = LockedKeychain();
    final store = await LocalStore.openIn(dir, secrets: keychain);

    expect(await store.apiKey(), '');
    expect(keychain.reads, 1);
    expect(await store.imageKey(), '');
    expect(await store.videoKey(), '');
    expect(keychain.reads, 1);
    expect(await fallback().exists(), isFalse);
    await store.db.close();
  });
}
