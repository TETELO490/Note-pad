import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:path_provider/path_provider.dart';

import '../models/models.dart';
import 'crypto_service.dart';

class StorageService {
  final CryptoService _crypto = CryptoService();

  Future<Directory> _baseDir() async {
    return getApplicationDocumentsDirectory();
  }

  Future<Directory> _blobsDir() async {
    final base = await _baseDir();
    final dir = Directory('${base.path}/.cache_v');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> _tempPreviewDir() async {
    final temp = await getTemporaryDirectory();
    final dir = Directory('${temp.path}/vtmp');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> clearTempPreviews() async {
    try {
      final temp = await getTemporaryDirectory();
      final dir = Directory('${temp.path}/vtmp');
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {
      // Best-effort cleanup
    }
  }

  Future<File> _notesFile() async {
    final base = await _baseDir();
    return File('${base.path}/notes_public.json');
  }

  Future<File> _prefsFile() async {
    final base = await _baseDir();
    return File('${base.path}/prefs_blob.json');
  }

  Future<File> _indexFile() async {
    final base = await _baseDir();
    return File('${base.path}/cache_index.json');
  }

  Future<File> _blobFileFor(String id) async {
    final dir = await _blobsDir();
    return File('${dir.path}/$id.bin');
  }

  List<PublicNote> _seedNotes() {
    final now = DateTime.now().millisecondsSinceEpoch;
    return [
      PublicNote(
        id: 'note-groceries',
        title: 'Grocery run',
        body:
            'Sourdough loaf\nGreek yogurt\nWhole bean coffee\nCherry tomatoes\nOlive oil\nOat milk\nBananas and lemons',
        folder: NoteFolder.personal,
        pinned: true,
        createdAt: now - 1000 * 60 * 60 * 24 * 2,
        updatedAt: now - 1000 * 60 * 40,
      ),
      PublicNote(
        id: 'note-sync',
        title: 'Weekly sync notes',
        body:
            'Confirm timeline for rollout\nFollow up on invoice PDF\nShare revised budget sheet before Thursday',
        folder: NoteFolder.work,
        pinned: false,
        createdAt: now - 1000 * 60 * 60 * 24 * 5,
        updatedAt: now - 1000 * 60 * 60 * 16,
      ),
      PublicNote(
        id: 'note-books',
        title: 'Books to pick up',
        body:
            'The Design of Everyday Things\nFour Thousand Weeks\nWorking in Public',
        folder: NoteFolder.ideas,
        pinned: false,
        createdAt: now - 1000 * 60 * 60 * 24 * 12,
        updatedAt: now - 1000 * 60 * 60 * 24 * 3,
      ),
    ];
  }

  List<PublicNote> _sortNotes(List<PublicNote> list) {
    final copy = [...list];
    copy.sort((a, b) {
      if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
      return b.updatedAt.compareTo(a.updatedAt);
    });
    return copy;
  }

  Future<List<PublicNote>> loadPublicNotes() async {
    final file = await _notesFile();
    if (!await file.exists()) {
      final seed = _seedNotes();
      await savePublicNotes(seed);
      return _sortNotes(seed);
    }
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw) as List<dynamic>;
      final list = decoded
          .map((e) => PublicNote.fromJson(e as Map<String, dynamic>))
          .toList();
      return _sortNotes(list);
    } catch (_) {
      return [];
    }
  }

  Future<void> savePublicNotes(List<PublicNote> notes) async {
    final file = await _notesFile();
    final sorted = _sortNotes(notes);
    await file.writeAsString(
      jsonEncode(sorted.map((n) => n.toJson()).toList()),
      flush: true,
    );
  }

  Future<VaultPreferencesBlob?> loadPreferences() async {
    final file = await _prefsFile();
    if (!await file.exists()) return null;
    try {
      final raw = await file.readAsString();
      return VaultPreferencesBlob.fromJson(
        jsonDecode(raw) as Map<String, dynamic>,
      );
    } catch (_) {
      return null;
    }
  }

  Future<void> savePreferences(VaultPreferencesBlob blob) async {
    final file = await _prefsFile();
    await file.writeAsString(jsonEncode(blob.toJson()), flush: true);
  }

  Future<List<EncryptedVaultIndexEntry>> loadVaultIndex() async {
    final file = await _indexFile();
    if (!await file.exists()) return [];
    try {
      final raw = await file.readAsString();
      final decoded = jsonDecode(raw) as List<dynamic>;
      return decoded
          .map(
            (e) =>
                EncryptedVaultIndexEntry.fromJson(e as Map<String, dynamic>),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> saveVaultIndex(List<EncryptedVaultIndexEntry> entries) async {
    final file = await _indexFile();
    await file.writeAsString(
      jsonEncode(entries.map((e) => e.toJson()).toList()),
      flush: true,
    );
  }

  static const List<int> _chunkMagic = [0x4E, 0x54, 0x56, 0x32]; // "NTV2"
  static const int _chunkPlainSize = 1024 * 1024; // 1 MB per encrypted chunk

  bool _hasChunkMagic(List<int> header) {
    if (header.length < 4) return false;
    return header[0] == _chunkMagic[0] &&
        header[1] == _chunkMagic[1] &&
        header[2] == _chunkMagic[2] &&
        header[3] == _chunkMagic[3];
  }

  List<int> _u32be(int value) => [
        (value >> 24) & 0xFF,
        (value >> 16) & 0xFF,
        (value >> 8) & 0xFF,
        value & 0xFF,
      ];

  int _readU32be(List<int> bytes, int offset) =>
      ((bytes[offset] & 0xFF) << 24) |
      ((bytes[offset + 1] & 0xFF) << 16) |
      ((bytes[offset + 2] & 0xFF) << 8) |
      (bytes[offset + 3] & 0xFF);

  Future<void> writeEncryptedMediaFile(
    SecretKey key,
    String id,
    File sourceFile, {
    void Function(double progress)? onProgress,
  }) async {
    final totalBytes = await sourceFile.length();
    final dest = await _blobFileFor(id);
    final sink = dest.openWrite();
    final raf = await sourceFile.open(mode: FileMode.read);
    try {
      sink.add(_chunkMagic);
      var processed = 0;
      while (true) {
        final chunk = await raf.read(_chunkPlainSize);
        if (chunk.isEmpty) break;
        final enc = await _crypto.encryptBytes(key, chunk);
        sink.add(_u32be(enc.length));
        sink.add(enc);
        processed += chunk.length;
        if (onProgress != null && totalBytes > 0) {
          onProgress((processed / totalBytes).clamp(0.0, 1.0));
        }
      }
      await sink.flush();
    } finally {
      await raf.close();
      await sink.close();
    }
  }

  Future<File> decryptMediaToTempFile(
    SecretKey key,
    VaultItem item, {
    void Function(double progress)? onProgress,
  }) async {
    final src = await _blobFileFor(item.id);
    if (!await src.exists()) {
      throw Exception('Encrypted file is missing from device storage.');
    }
    final totalBytes = await src.length();
    final tmpDir = await _tempPreviewDir();
    final safeExt = _extensionFromName(item.title, item.type);
    final out = File('${tmpDir.path}/${item.id}$safeExt');

    final raf = await src.open(mode: FileMode.read);
    final sink = out.openWrite();
    try {
      final header = await raf.read(4);
      if (_hasChunkMagic(header)) {
        var processed = 4;
        while (true) {
          final lenBytes = await raf.read(4);
          if (lenBytes.isEmpty) break;
          if (lenBytes.length < 4) {
            throw Exception('Corrupted encrypted video chunk header.');
          }
          final chunkLen = _readU32be(lenBytes, 0);
          final encChunk = await raf.read(chunkLen);
          if (encChunk.length < chunkLen) {
            throw Exception('Encrypted video file was truncated.');
          }
          final clear = await _crypto.decryptBytes(key, encChunk);
          sink.add(clear);
          processed += 4 + chunkLen;
          if (onProgress != null && totalBytes > 0) {
            onProgress((processed / totalBytes).clamp(0.0, 1.0));
          }
        }
      } else {
        // Legacy single-blob format compatibility
        await raf.setPosition(0);
        final encrypted = await src.readAsBytes();
        final clear = await _crypto.decryptBytes(key, encrypted);
        sink.add(clear);
        if (onProgress != null) onProgress(1.0);
      }
      await sink.flush();
      return out;
    } catch (e) {
      await sink.close();
      if (await out.exists()) {
        await out.delete();
      }
      rethrow;
    } finally {
      await raf.close();
      try {
        await sink.close();
      } catch (_) {}
    }
  }

  String _extensionFromName(String name, VaultItemType type) {
    final dot = name.lastIndexOf('.');
    if (dot != -1 && dot < name.length - 1) {
      final ext = name.substring(dot).replaceAll(RegExp(r'[^a-zA-Z0-9.]'), '');
      if (ext.length <= 6) return ext.toLowerCase();
    }
    return type == VaultItemType.video ? '.mp4' : '.jpg';
  }

  Future<void> deleteEncryptedBlob(String id) async {
    final f = await _blobFileFor(id);
    if (await f.exists()) {
      await f.delete();
    }
  }

  Future<void> reEncryptAllItems({
    required SecretKey oldKey,
    required SecretKey newKey,
    required VaultPreferencesBlob newPrefs,
    required List<VaultItem> items,
  }) async {
    final nextEntries = <EncryptedVaultIndexEntry>[];
    for (final item in items) {
      if (item.type == VaultItemType.picture ||
          item.type == VaultItemType.video) {
        final blobFile = await _blobFileFor(item.id);
        if (await blobFile.exists()) {
          final tempDec = await decryptMediaToTempFile(oldKey, item);
          try {
            await writeEncryptedMediaFile(newKey, item.id, tempDec);
          } finally {
            if (await tempDec.exists()) {
              await tempDec.delete();
            }
          }
        }
      }
      nextEntries.add(await _crypto.encryptItemMeta(newKey, item));
    }
    await saveVaultIndex(nextEntries);
    await savePreferences(newPrefs);
  }

  Future<void> wipeVaultCompletely() async {
    await clearTempPreviews();
    final prefs = await _prefsFile();
    if (await prefs.exists()) await prefs.delete();
    final idx = await _indexFile();
    if (await idx.exists()) await idx.delete();
    final blobs = await _blobsDir();
    if (await blobs.exists()) await blobs.delete(recursive: true);
  }
}
