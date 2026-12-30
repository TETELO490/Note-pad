import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';

import 'models/models.dart';
import 'screens/biometric_gate_screen.dart';
import 'screens/notes_screen.dart';
import 'screens/setup_screen.dart';
import 'screens/vault_screen.dart';
import 'services/biometric_service.dart';
import 'services/crypto_service.dart';
import 'services/storage_service.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const NotesApp());
}

enum _AppView { loading, setup, notes, biometric, vault }

class NotesApp extends StatefulWidget {
  const NotesApp({super.key});

  @override
  State<NotesApp> createState() => _NotesAppState();
}

class _NotesAppState extends State<NotesApp> with WidgetsBindingObserver {
  final CryptoService _crypto = CryptoService();
  final StorageService _storage = StorageService();
  final BiometricService _biometric = BiometricService();

  _AppView _view = _AppView.loading;
  List<PublicNote> _notes = [];
  VaultPreferencesBlob? _prefsBlob;

  SecretKey? _vaultKey;
  VaultSettings? _vaultSettings;
  List<VaultItem> _vaultItems = [];
  bool _showFirstTimeHint = false;
  bool _suspendAutoLock = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _bootstrap();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_suspendAutoLock) return;
    if (_view == _AppView.vault &&
        (_vaultSettings?.lockOnBackground ?? true) &&
        (state == AppLifecycleState.paused ||
            state == AppLifecycleState.hidden)) {
      _closeVault();
    }
  }

  Future<void> _bootstrap() async {
    await _storage.clearTempPreviews();
    final loadedNotes = await _storage.loadPublicNotes();
    final loadedPrefs = await _storage.loadPreferences();
    if (!mounted) return;
    setState(() {
      _notes = loadedNotes;
      _prefsBlob = loadedPrefs;
      _view = loadedPrefs == null ? _AppView.setup : _AppView.notes;
    });
  }

  Future<void> _unlockVault(
    SecretKey key,
    VaultPreferencesBlob blob,
  ) async {
    final settings = await _crypto.decryptSettings(key, blob);
    final index = await _storage.loadVaultIndex();
    final items = <VaultItem>[];
    for (final entry in index) {
      try {
        items.add(await _crypto.decryptItemMeta(key, entry));
      } catch (_) {
        // Skip unreadable entry cleanly
      }
    }
    items.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    if (!mounted) return;
    setState(() {
      _vaultKey = key;
      _vaultSettings = settings;
      _vaultItems = items;
      _view = _AppView.vault;
    });
  }

  void _closeVault() {
    _storage.clearTempPreviews();
    setState(() {
      _vaultKey = null;
      _vaultSettings = null;
      _vaultItems = [];
      _showFirstTimeHint = false;
      _view = _AppView.notes;
    });
  }

  void _handleSetupComplete(
    VaultPreferencesBlob blob,
    SecretKey key,
    VaultSettings settings,
  ) {
    setState(() {
      _prefsBlob = blob;
      _vaultKey = key;
      _vaultSettings = settings;
      _vaultItems = [];
      _showFirstTimeHint = true;
      _view = _AppView.vault;
    });
  }

  Future<bool> _handleSavePublicNote({
    required String? id,
    required String title,
    required String body,
    required NoteFolder folder,
    required bool pinned,
  }) async {
    final prefs = _prefsBlob;
    if (prefs != null && CryptoService.isCandidatePinTitle(title, body)) {
      final derived = await _crypto.verifyPin(title.trim(), prefs);
      if (derived != null) {
        if (prefs.bioGate) {
          setState(() {
            _vaultKey = derived;
            _view = _AppView.biometric;
          });
        } else {
          await _unlockVault(derived, prefs);
        }
        return true;
      }
    }

    // Wrong PIN or normal note: save quietly with zero hint or error
    final now = DateTime.now().millisecondsSinceEpoch;
    final existingIdx = id == null ? -1 : _notes.indexWhere((n) => n.id == id);
    final saved = PublicNote(
      id: existingIdx >= 0 ? _notes[existingIdx].id : 'note-$now',
      title: title,
      body: body,
      folder: folder,
      pinned: pinned,
      createdAt: existingIdx >= 0 ? _notes[existingIdx].createdAt : now,
      updatedAt: now,
    );
    final next = [
      saved,
      ..._notes.where((n) => n.id != saved.id),
    ];
    await _storage.savePublicNotes(next);
    if (!mounted) return false;
    setState(() {
      _notes = next;
    });
    return false;
  }

  Future<void> _handleDeletePublicNote(String id) async {
    final next = _notes.where((n) => n.id != id).toList();
    await _storage.savePublicNotes(next);
    if (!mounted) return;
    setState(() => _notes = next);
  }

  Future<void> _handleTogglePin(PublicNote note) async {
    final updated = note.copyWith(
      pinned: !note.pinned,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
    );
    final next = _notes.map((n) => n.id == updated.id ? updated : n).toList();
    await _storage.savePublicNotes(next);
    if (!mounted) return;
    setState(() => _notes = next);
  }

  Future<void> _handleWipeVault() async {
    await _storage.wipeVaultCompletely();
    if (!mounted) return;
    setState(() {
      _vaultKey = null;
      _vaultSettings = null;
      _vaultItems = [];
      _prefsBlob = null;
      _showFirstTimeHint = false;
      _view = _AppView.setup;
    });
  }

  @override
  Widget build(BuildContext context) {
    Widget home;
    switch (_view) {
      case _AppView.loading:
        home = const Scaffold(backgroundColor: Color(0xFFFAF9F7));
        break;
      case _AppView.setup:
        home = SetupScreen(
          crypto: _crypto,
          storage: _storage,
          biometric: _biometric,
          onComplete: _handleSetupComplete,
        );
        break;
      case _AppView.biometric:
        home = BiometricGateScreen(
          biometric: _biometric,
          onVerified: () {
            final k = _vaultKey;
            final b = _prefsBlob;
            if (k != null && b != null) {
              _unlockVault(k, b);
            } else {
              _closeVault();
            }
          },
          onCancel: _closeVault,
        );
        break;
      case _AppView.vault:
        final k = _vaultKey;
        final b = _prefsBlob;
        final s = _vaultSettings;
        if (k == null || b == null || s == null) {
          home = NotesScreen(
            notes: _notes,
            onSaveNote: _handleSavePublicNote,
            onDeleteNote: _handleDeletePublicNote,
            onTogglePin: _handleTogglePin,
          );
        } else {
          home = VaultScreen(
            crypto: _crypto,
            storage: _storage,
            biometric: _biometric,
            vaultKey: k,
            prefsBlob: b,
            settings: s,
            initialItems: _vaultItems,
            showFirstTimeHint: _showFirstTimeHint,
            onSuspendAutoLock: (suspend) {
              _suspendAutoLock = suspend;
            },
            onClose: _closeVault,
            onSettingsUpdated: (nextSettings, nextBlob) => setState(() {
              _vaultSettings = nextSettings;
              _prefsBlob = nextBlob;
            }),
            onPinChanged: (nextKey, nextBlob, nextSettings) => setState(() {
              _vaultKey = nextKey;
              _prefsBlob = nextBlob;
              _vaultSettings = nextSettings;
            }),
            onWipeVault: _handleWipeVault,
          );
        }
        break;
      case _AppView.notes:
        home = NotesScreen(
          notes: _notes,
          onSaveNote: _handleSavePublicNote,
          onDeleteNote: _handleDeletePublicNote,
          onTogglePin: _handleTogglePin,
        );
        break;
    }

    return MaterialApp(
      title: 'Note pad',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF1C1B18)),
        scaffoldBackgroundColor: const Color(0xFFFAF9F7),
      ),
      home: home,
    );
  }
}
