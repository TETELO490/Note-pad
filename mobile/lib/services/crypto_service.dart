import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cryptography/cryptography.dart';

import '../models/models.dart';

class CryptoService {
  static const int _pbkdf2Iterations = 200000;
  static const int _nonceLength = 12;
  static const int _macLength = 16;
  static const String _verifierText = 'notes-local-verifier-v1';

  final AesGcm _aesGcm = AesGcm.with256bits();
  final Pbkdf2 _pbkdf2 = Pbkdf2(
    macAlgorithm: Hmac.sha256(),
    iterations: _pbkdf2Iterations,
    bits: 256,
  );
  final Random _random = Random.secure();

  static bool isCandidatePinTitle(String title, String body) {
    if (body.trim().isNotEmpty) return false;
    final trimmed = title.trim();
    return RegExp(r'^(\d{4}|\d{6})$').hasMatch(trimmed);
  }

  Uint8List _randomBytes(int length) {
    return Uint8List.fromList(
      List<int>.generate(length, (_) => _random.nextInt(256)),
    );
  }

  Future<SecretKey> deriveKey(String pin, List<int> salt) {
    return _pbkdf2.deriveKey(
      secretKey: SecretKey(utf8.encode(pin)),
      nonce: salt,
    );
  }

  Future<Uint8List> encryptBytes(SecretKey key, List<int> plaintext) async {
    final nonce = _randomBytes(_nonceLength);
    final box = await _aesGcm.encrypt(
      plaintext,
      secretKey: key,
      nonce: nonce,
    );
    return box.concatenation();
  }

  Future<Uint8List> decryptBytes(SecretKey key, List<int> concatenated) async {
    final box = SecretBox.fromConcatenation(
      concatenated,
      nonceLength: _nonceLength,
      macLength: _macLength,
    );
    final clear = await _aesGcm.decrypt(box, secretKey: key);
    return Uint8List.fromList(clear);
  }

  Future<({VaultPreferencesBlob blob, SecretKey key})> createPreferences(
    String pin,
    VaultSettings settings,
  ) async {
    final salt = _randomBytes(16);
    final key = await deriveKey(pin, salt);
    final verifierBytes = await encryptBytes(key, utf8.encode(_verifierText));
    final settingsBytes =
        await encryptBytes(key, utf8.encode(jsonEncode(settings.toJson())));

    final blob = VaultPreferencesBlob(
      v: 1,
      salt: base64Encode(salt),
      verifier: base64Encode(verifierBytes),
      settings: base64Encode(settingsBytes),
      bioGate: settings.biometricEnabled,
    );
    return (blob: blob, key: key);
  }

  Future<SecretKey?> verifyPin(
    String pin,
    VaultPreferencesBlob blob,
  ) async {
    try {
      final salt = base64Decode(blob.salt);
      final key = await deriveKey(pin, salt);
      final verifierBytes = base64Decode(blob.verifier);
      final clear = await decryptBytes(key, verifierBytes);
      if (utf8.decode(clear) == _verifierText) {
        return key;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<String> encryptSettings(
    SecretKey key,
    VaultSettings settings,
  ) async {
    final encrypted =
        await encryptBytes(key, utf8.encode(jsonEncode(settings.toJson())));
    return base64Encode(encrypted);
  }

  Future<VaultSettings> decryptSettings(
    SecretKey key,
    VaultPreferencesBlob blob,
  ) async {
    final clear = await decryptBytes(key, base64Decode(blob.settings));
    final map = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
    return VaultSettings.fromJson(map);
  }

  Future<EncryptedVaultIndexEntry> encryptItemMeta(
    SecretKey key,
    VaultItem item,
  ) async {
    final encrypted =
        await encryptBytes(key, utf8.encode(jsonEncode(item.toJson())));
    return EncryptedVaultIndexEntry(
      id: item.id,
      metaBox: base64Encode(encrypted),
    );
  }

  Future<VaultItem> decryptItemMeta(
    SecretKey key,
    EncryptedVaultIndexEntry entry,
  ) async {
    final clear = await decryptBytes(key, base64Decode(entry.metaBox));
    final map = jsonDecode(utf8.decode(clear)) as Map<String, dynamic>;
    return VaultItem.fromJson(entry.id, map);
  }
}
