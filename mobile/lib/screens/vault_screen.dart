import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';
import 'package:uuid/uuid.dart';
import 'package:video_player/video_player.dart';

import '../models/models.dart';
import '../services/biometric_service.dart';
import '../services/crypto_service.dart';
import '../services/storage_service.dart';
import 'vault_settings_screen.dart';

enum _VaultTab { all, pictures, videos, notes, settings }

class VaultScreen extends StatefulWidget {
  final CryptoService crypto;
  final StorageService storage;
  final BiometricService biometric;
  final SecretKey vaultKey;
  final VaultPreferencesBlob prefsBlob;
  final VaultSettings settings;
  final List<VaultItem> initialItems;
  final bool showFirstTimeHint;
  final ValueChanged<bool> onSuspendAutoLock;
  final VoidCallback onClose;
  final void Function(VaultSettings nextSettings, VaultPreferencesBlob nextBlob)
      onSettingsUpdated;
  final void Function(
    SecretKey nextKey,
    VaultPreferencesBlob nextBlob,
    VaultSettings nextSettings,
  ) onPinChanged;
  final Future<void> Function() onWipeVault;

  const VaultScreen({
    super.key,
    required this.crypto,
    required this.storage,
    required this.biometric,
    required this.vaultKey,
    required this.prefsBlob,
    required this.settings,
    required this.initialItems,
    required this.showFirstTimeHint,
    required this.onSuspendAutoLock,
    required this.onClose,
    required this.onSettingsUpdated,
    required this.onPinChanged,
    required this.onWipeVault,
  });

  @override
  State<VaultScreen> createState() => _VaultScreenState();
}

class _VaultScreenState extends State<VaultScreen> {
  final _picker = ImagePicker();
  final _uuid = const Uuid();

  late List<VaultItem> _items;
  _VaultTab _tab = _VaultTab.all;
  bool _hintDismissed = false;
  bool _uploading = false;
  double? _uploadProgress;
  String? _statusError;
  Timer? _idleTimer;
  DateTime _lastInteraction = DateTime.now();

  @override
  void initState() {
    super.initState();
    _items = [...widget.initialItems]
      ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    _hintDismissed = !widget.showFirstTimeHint;
    _startIdleTimer();
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    super.dispose();
  }

  void _bumpActivity() {
    _lastInteraction = DateTime.now();
  }

  void _startIdleTimer() {
    _idleTimer?.cancel();
    if (widget.settings.autoLockMinutes == 0) return;
    _idleTimer = Timer.periodic(const Duration(seconds: 15), (_) {
      final elapsed = DateTime.now().difference(_lastInteraction).inMinutes;
      if (elapsed >= widget.settings.autoLockMinutes) {
        widget.onClose();
      }
    });
  }

  List<VaultItem> get _filteredItems {
    return _items.where((i) {
      switch (_tab) {
        case _VaultTab.pictures:
          return i.type == VaultItemType.picture;
        case _VaultTab.videos:
          return i.type == VaultItemType.video;
        case _VaultTab.notes:
          return i.type == VaultItemType.note;
        default:
          return true;
      }
    }).toList();
  }

  Future<void> _saveIndex() async {
    final entries = <EncryptedVaultIndexEntry>[];
    for (final item in _items) {
      entries.add(await widget.crypto.encryptItemMeta(widget.vaultKey, item));
    }
    await widget.storage.saveVaultIndex(entries);
  }

  Future<void> _addPictures() async {
    _bumpActivity();
    setState(() {
      _statusError = null;
      _uploading = true;
      _uploadProgress = null;
    });
    widget.onSuspendAutoLock(true);
    try {
      final picked = await _picker.pickMultiImage();
      widget.onSuspendAutoLock(false);
      if (picked.isEmpty) {
        if (mounted) setState(() => _uploading = false);
        return;
      }
      final added = <VaultItem>[];
      for (final xfile in picked) {
        final file = File(xfile.path);
        final size = await file.length();
        final id = 'pic-${_uuid.v4()}';
        await widget.storage.writeEncryptedMediaFile(
          widget.vaultKey,
          id,
          file,
          onProgress: (p) {
            if (mounted) setState(() => _uploadProgress = p);
          },
        );
        final now = DateTime.now().millisecondsSinceEpoch;
        added.add(
          VaultItem(
            id: id,
            type: VaultItemType.picture,
            title: xfile.name,
            body: '',
            mimeType: xfile.mimeType ?? 'image/jpeg',
            sizeBytes: size,
            createdAt: now,
            updatedAt: now,
          ),
        );
      }
      if (!mounted) return;
      setState(() {
        _items = [...added, ..._items]
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        _tab = _VaultTab.pictures;
        _uploading = false;
        _uploadProgress = null;
      });
      await _saveIndex();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _uploadProgress = null;
        _statusError = 'Could not encrypt picture: $e';
      });
    } finally {
      widget.onSuspendAutoLock(false);
    }
  }

  Future<void> _addVideo() async {
    _bumpActivity();
    setState(() {
      _statusError = null;
      _uploading = true;
      _uploadProgress = null;
    });
    widget.onSuspendAutoLock(true);
    try {
      final picked = await _picker.pickVideo(source: ImageSource.gallery);
      widget.onSuspendAutoLock(false);
      if (picked == null) {
        if (mounted) setState(() => _uploading = false);
        return;
      }
      final file = File(picked.path);
      final size = await file.length();
      final id = 'vid-${_uuid.v4()}';
      await widget.storage.writeEncryptedMediaFile(
        widget.vaultKey,
        id,
        file,
        onProgress: (p) {
          if (mounted) setState(() => _uploadProgress = p);
        },
      );
      final now = DateTime.now().millisecondsSinceEpoch;
      final item = VaultItem(
        id: id,
        type: VaultItemType.video,
        title: picked.name,
        body: '',
        mimeType: picked.mimeType ?? 'video/mp4',
        sizeBytes: size,
        createdAt: now,
        updatedAt: now,
      );
      if (!mounted) return;
      setState(() {
        _items = [item, ..._items]
          ..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
        _tab = _VaultTab.videos;
        _uploading = false;
        _uploadProgress = null;
      });
      await _saveIndex();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _uploadProgress = null;
        _statusError = 'Could not encrypt video: $e';
      });
    } finally {
      widget.onSuspendAutoLock(false);
    }
  }

  Future<void> _openPrivateNoteEditor({VaultItem? existing}) async {
    _bumpActivity();
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeCtx) => _PrivateNoteEditor(
          existing: existing,
          onSave: (title, body) async {
            final now = DateTime.now().millisecondsSinceEpoch;
            final updated = existing == null
                ? VaultItem(
                    id: 'vn-${_uuid.v4()}',
                    type: VaultItemType.note,
                    title: title,
                    body: body,
                    mimeType: 'text/plain',
                    sizeBytes: body.length,
                    createdAt: now,
                    updatedAt: now,
                  )
                : existing.copyWith(
                    title: title,
                    body: body,
                    updatedAt: now,
                  );
            setState(() {
              _items = [
                updated,
                ..._items.where((i) => i.id != updated.id),
              ]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
              _tab = _VaultTab.notes;
            });
            await _saveIndex();
            if (!routeCtx.mounted) return;
            Navigator.of(routeCtx).pop();
          },
          onDelete: existing == null
              ? null
              : () async {
                  await _deleteItem(existing);
                  if (!routeCtx.mounted) return;
                  Navigator.of(routeCtx).pop();
                },
        ),
      ),
    );
  }

  Future<void> _openMediaViewer(VaultItem item) async {
    _bumpActivity();
    setState(() => _statusError = null);

    final progressNotifier = ValueNotifier<double>(0.0);
    var dialogOpen = true;
    showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (_) => PopScope(
        canPop: false,
        child: AlertDialog(
          backgroundColor: const Color(0xFF161920),
          content: ValueListenableBuilder<double>(
            valueListenable: progressNotifier,
            builder: (_, value, __) {
              final pct = (value * 100).round();
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    item.type == VaultItemType.video
                        ? 'Opening video…'
                        : 'Opening picture…',
                    style: const TextStyle(
                      color: Color(0xFFF1F5F9),
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 12),
                  LinearProgressIndicator(
                    value: value > 0 ? value : null,
                    color: const Color(0xFF3B82F6),
                    backgroundColor: const Color(0xFF262B36),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    value > 0
                        ? '$pct% · ${formatBytes(item.sizeBytes)}'
                        : formatBytes(item.sizeBytes),
                    style: const TextStyle(
                      color: Color(0xFF94A3B8),
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    ).whenComplete(() => dialogOpen = false);

    File? tempFile;
    try {
      tempFile = await widget.storage.decryptMediaToTempFile(
        widget.vaultKey,
        item,
        onProgress: (p) {
          progressNotifier.value = p;
        },
      );
    } catch (e) {
      if (mounted && dialogOpen) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      if (mounted) {
        setState(() {
          _statusError =
              'Could not decrypt ${item.title}. It may have been saved with a different PIN or interrupted.';
        });
      }
      progressNotifier.dispose();
      return;
    }

    if (mounted && dialogOpen) {
      Navigator.of(context, rootNavigator: true).pop();
    }
    progressNotifier.dispose();
    if (!mounted) return;

    final fileToOpen = tempFile;
    try {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (routeCtx) => _MediaViewerScreen(
            item: item,
            file: fileToOpen,
            onExport: () async {
              widget.onSuspendAutoLock(true);
              try {
                await Share.shareXFiles(
                  [XFile(fileToOpen.path)],
                  text: item.title,
                );
              } finally {
                widget.onSuspendAutoLock(false);
              }
            },
            onDelete: () async {
              await _deleteItem(item);
              if (!routeCtx.mounted) return;
              Navigator.of(routeCtx).pop();
            },
          ),
        ),
      );
    } finally {
      if (await fileToOpen.exists()) {
        try {
          await fileToOpen.delete();
        } catch (_) {}
      }
    }
  }

  Future<void> _deleteItem(VaultItem item) async {
    if (item.type != VaultItemType.note) {
      await widget.storage.deleteEncryptedBlob(item.id);
    }
    setState(() {
      _items = _items.where((i) => i.id != item.id).toList();
    });
    await _saveIndex();
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredItems;

    return Listener(
      onPointerDown: (_) => _bumpActivity(),
      child: Scaffold(
        backgroundColor: const Color(0xFF0F1115),
        appBar: AppBar(
          backgroundColor: const Color(0xFF13161C),
          surfaceTintColor: Colors.transparent,
          elevation: 0,
          title: const Row(
            children: [
              Icon(Icons.folder_outlined, color: Color(0xFF60A5FA), size: 20),
              SizedBox(width: 8),
              Text(
                'Private Vault',
                style: TextStyle(
                  color: Color(0xFFF8FAFC),
                  fontSize: 17,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
          actions: [
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: OutlinedButton.icon(
                onPressed: widget.onClose,
                icon: const Icon(Icons.lock_outline, size: 15),
                label: const Text('Close'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFF1F5F9),
                  side: const BorderSide(color: Color(0xFF2C3444)),
                  backgroundColor: const Color(0xFF1E2430),
                  minimumSize: const Size(0, 36),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
            ),
          ],
          bottom: const PreferredSize(
            preferredSize: Size.fromHeight(1),
            child: Divider(height: 1, color: Color(0xFF262B36)),
          ),
        ),
        body: Column(
          children: [
            if (!_hintDismissed)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                color: const Color(0x1F3B82F6),
                child: Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Add your pictures and videos below. When you press Close, this app becomes a normal notepad. To return: Add Note, enter your PIN as title (body empty), and press Save.',
                        style: TextStyle(
                          color: Color(0xFFDBEAFE),
                          fontSize: 12,
                          height: 1.35,
                        ),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() => _hintDismissed = true),
                      child: const Text(
                        'Got it',
                        style: TextStyle(
                          color: Colors.white,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            if (_statusError != null)
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                color: const Color(0x26F59E0B),
                child: Text(
                  _statusError!,
                  style: const TextStyle(
                    color: Color(0xFFFCD34D),
                    fontSize: 12,
                  ),
                ),
              ),
            if (_tab != _VaultTab.settings)
              Container(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
                color: const Color(0xFF13161C),
                child: Column(
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 42,
                            child: ElevatedButton.icon(
                              onPressed: _uploading ? null : _addPictures,
                              icon: const Icon(Icons.image_outlined, size: 17),
                              label: const Text('Add Pictures'),
                              style: ElevatedButton.styleFrom(
                                backgroundColor: const Color(0xFF2563EB),
                                foregroundColor: Colors.white,
                                elevation: 0,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: SizedBox(
                            height: 42,
                            child: OutlinedButton.icon(
                              onPressed: _uploading ? null : _addVideo,
                              icon: const Icon(Icons.videocam_outlined, size: 18),
                              label: const Text('Add Videos'),
                              style: OutlinedButton.styleFrom(
                                foregroundColor: const Color(0xFFBFDBFE),
                                side:
                                    const BorderSide(color: Color(0x663B82F6)),
                                backgroundColor: const Color(0xFF1D2432),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(10),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (_uploading) ...[
                      const SizedBox(height: 8),
                      LinearProgressIndicator(
                        value: _uploadProgress,
                        color: const Color(0xFF3B82F6),
                        backgroundColor: const Color(0xFF1F2937),
                      ),
                    ],
                  ],
                ),
              ),
            Expanded(
              child: _tab == _VaultTab.settings
                  ? VaultSettingsScreen(
                      crypto: widget.crypto,
                      storage: widget.storage,
                      biometric: widget.biometric,
                      vaultKey: widget.vaultKey,
                      prefsBlob: widget.prefsBlob,
                      settings: widget.settings,
                      items: _items,
                      onSettingsUpdated: widget.onSettingsUpdated,
                      onPinChanged: widget.onPinChanged,
                      onWipeVault: widget.onWipeVault,
                    )
                  : filtered.isEmpty
                      ? Center(
                          child: SingleChildScrollView(
                            padding: const EdgeInsets.all(20),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Row(
                                  children: [
                                    Expanded(
                                      child: _emptyTargetCard(
                                        icon: Icons.image_outlined,
                                        title: 'Add Pictures',
                                        subtitle: 'Encrypted on device',
                                        onTap: _addPictures,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: _emptyTargetCard(
                                        icon: Icons.videocam_outlined,
                                        title: 'Add Videos',
                                        subtitle: 'No size limit',
                                        onTap: _addVideo,
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 16),
                                TextButton.icon(
                                  onPressed: () => _openPrivateNoteEditor(),
                                  icon: const Icon(Icons.note_add_outlined,
                                      size: 16),
                                  label: const Text('Or create a private note'),
                                  style: TextButton.styleFrom(
                                    foregroundColor: const Color(0xFF94A3B8),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        )
                      : GridView.builder(
                          padding: const EdgeInsets.all(14),
                          itemCount: filtered.length,
                          gridDelegate:
                              const SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount: 2,
                            crossAxisSpacing: 12,
                            mainAxisSpacing: 12,
                          ),
                          itemBuilder: (context, idx) {
                            final item = filtered[idx];
                            if (item.type == VaultItemType.note) {
                              return InkWell(
                                borderRadius: BorderRadius.circular(14),
                                onTap: () =>
                                    _openPrivateNoteEditor(existing: item),
                                child: Container(
                                  padding: const EdgeInsets.all(14),
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF161920),
                                    borderRadius: BorderRadius.circular(14),
                                    border: Border.all(
                                      color: const Color(0xFF262B36),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      const Icon(
                                        Icons.description_outlined,
                                        color: Color(0xFF60A5FA),
                                        size: 20,
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        item.title.trim().isEmpty
                                            ? 'Untitled'
                                            : item.title,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Color(0xFFF1F5F9),
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      const SizedBox(height: 4),
                                      Expanded(
                                        child: Text(
                                          item.body,
                                          maxLines: 3,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFF94A3B8),
                                            fontSize: 12,
                                          ),
                                        ),
                                      ),
                                      Text(
                                        formatRelativeTime(item.updatedAt),
                                        style: const TextStyle(
                                          color: Color(0xFF64748B),
                                          fontSize: 11,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              );
                            }

                            final isPic = item.type == VaultItemType.picture;
                            return InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => _openMediaViewer(item),
                              child: Container(
                                padding: const EdgeInsets.all(14),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF161920),
                                  borderRadius: BorderRadius.circular(14),
                                  border: Border.all(
                                    color: const Color(0xFF262B36),
                                  ),
                                ),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1D2432),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Icon(
                                        isPic
                                            ? Icons.image_outlined
                                            : Icons.play_arrow_rounded,
                                        color: const Color(0xFF60A5FA),
                                        size: 24,
                                      ),
                                    ),
                                    Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          item.title,
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            color: Color(0xFFF1F5F9),
                                            fontSize: 13,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                        const SizedBox(height: 4),
                                        Text(
                                          '${isPic ? 'Picture' : 'Video'} · ${formatBytes(item.sizeBytes)}',
                                          style: const TextStyle(
                                            color: Color(0xFF94A3B8),
                                            fontSize: 11,
                                            fontFeatures: [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
            ),
          ],
        ),
        floatingActionButton: _tab == _VaultTab.notes
            ? FloatingActionButton(
                onPressed: () => _openPrivateNoteEditor(),
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                child: const Icon(Icons.add),
              )
            : null,
        bottomNavigationBar: NavigationBar(
          backgroundColor: const Color(0xFF13161C),
          indicatorColor: const Color(0xFF222834),
          selectedIndex: _tab.index,
          onDestinationSelected: (i) {
            _bumpActivity();
            setState(() => _tab = _VaultTab.values[i]);
          },
          labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.grid_view_outlined, color: Color(0xFF94A3B8)),
              selectedIcon: Icon(Icons.grid_view, color: Color(0xFF60A5FA)),
              label: 'All',
            ),
            NavigationDestination(
              icon: Icon(Icons.image_outlined, color: Color(0xFF94A3B8)),
              selectedIcon: Icon(Icons.image, color: Color(0xFF60A5FA)),
              label: 'Pictures',
            ),
            NavigationDestination(
              icon: Icon(Icons.videocam_outlined, color: Color(0xFF94A3B8)),
              selectedIcon: Icon(Icons.videocam, color: Color(0xFF60A5FA)),
              label: 'Videos',
            ),
            NavigationDestination(
              icon: Icon(Icons.description_outlined, color: Color(0xFF94A3B8)),
              selectedIcon: Icon(Icons.description, color: Color(0xFF60A5FA)),
              label: 'Notes',
            ),
            NavigationDestination(
              icon: Icon(Icons.settings_outlined, color: Color(0xFF94A3B8)),
              selectedIcon: Icon(Icons.settings, color: Color(0xFF60A5FA)),
              label: 'Settings',
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyTargetCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required VoidCallback onTap,
  }) {
    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: _uploading ? null : onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 28),
        decoration: BoxDecoration(
          color: const Color(0xFF161920),
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: const Color(0xFF2F3748)),
        ),
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: const Color(0x223B82F6),
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: const Color(0x553B82F6)),
              ),
              child: Icon(icon, color: const Color(0xFF60A5FA), size: 24),
            ),
            const SizedBox(height: 12),
            Text(
              title,
              style: const TextStyle(
                color: Color(0xFFF8FAFC),
                fontSize: 15,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              subtitle,
              style: const TextStyle(
                color: Color(0xFF94A3B8),
                fontSize: 11.5,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PrivateNoteEditor extends StatefulWidget {
  final VaultItem? existing;
  final Future<void> Function(String title, String body) onSave;
  final Future<void> Function()? onDelete;

  const _PrivateNoteEditor({
    this.existing,
    required this.onSave,
    this.onDelete,
  });

  @override
  State<_PrivateNoteEditor> createState() => _PrivateNoteEditorState();
}

class _PrivateNoteEditorState extends State<_PrivateNoteEditor> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _bodyCtrl;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.existing?.title ?? '');
    _bodyCtrl = TextEditingController(text: widget.existing?.body ?? '');
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF0F1115),
      appBar: AppBar(
        backgroundColor: const Color(0xFF13161C),
        iconTheme: const IconThemeData(color: Color(0xFFF1F5F9)),
        title: const Text(
          'Private Note',
          style: TextStyle(color: Color(0xFFF1F5F9), fontSize: 16),
        ),
        actions: [
          if (widget.onDelete != null)
            IconButton(
              onPressed: () => widget.onDelete!(),
              icon: const Icon(Icons.delete_outline, color: Color(0xFFF87171)),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ElevatedButton(
              onPressed: _saving
                  ? null
                  : () async {
                      setState(() => _saving = true);
                      await widget.onSave(_titleCtrl.text.trim(), _bodyCtrl.text);
                    },
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2563EB),
                foregroundColor: Colors.white,
                elevation: 0,
              ),
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
          ),
        ],
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            TextField(
              controller: _titleCtrl,
              style: const TextStyle(
                color: Color(0xFFF8FAFC),
                fontSize: 22,
                fontWeight: FontWeight.w600,
              ),
              decoration: const InputDecoration(
                hintText: 'Private title',
                hintStyle: TextStyle(color: Color(0xFF475569)),
                border: InputBorder.none,
              ),
            ),
            Expanded(
              child: TextField(
                controller: _bodyCtrl,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                style: const TextStyle(
                  color: Color(0xFFE2E8F0),
                  fontSize: 15,
                  height: 1.6,
                ),
                decoration: const InputDecoration(
                  hintText: 'Write private details…',
                  hintStyle: TextStyle(color: Color(0xFF475569)),
                  border: InputBorder.none,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MediaViewerScreen extends StatefulWidget {
  final VaultItem item;
  final File file;
  final Future<void> Function() onExport;
  final Future<void> Function() onDelete;

  const _MediaViewerScreen({
    required this.item,
    required this.file,
    required this.onExport,
    required this.onDelete,
  });

  @override
  State<_MediaViewerScreen> createState() => _MediaViewerScreenState();
}

class _MediaViewerScreenState extends State<_MediaViewerScreen> {
  VideoPlayerController? _videoCtrl;
  bool _confirmDelete = false;
  bool _showControls = true;
  bool _isDragging = false;
  bool _isMuted = false;
  bool _isLandscape = false;
  double _dragValueMs = 0;
  String? _loadError;
  String? _seekBadge;
  Timer? _hideTimer;
  Timer? _badgeTimer;

  @override
  void initState() {
    super.initState();
    if (widget.item.type == VaultItemType.video) {
      _initVideo();
    }
  }

  Future<void> _initVideo() async {
    final ctrl = VideoPlayerController.file(widget.file);
    _videoCtrl = ctrl;
    try {
      await ctrl.initialize();
      ctrl.addListener(_onVideoTick);
      if (!mounted) return;
      setState(() {});
      await ctrl.play();
      _scheduleHideControls();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadError =
            'Could not play this video format inside the app ($e). Tap Open / Share to watch it in your phone player.';
      });
    }
  }

  void _onVideoTick() {
    if (!mounted) return;
    final vc = _videoCtrl;
    if (vc == null) return;
    if (vc.value.hasError && _loadError == null) {
      setState(() {
        _loadError =
            vc.value.errorDescription ??
            'Playback error. Tap Open / Share to watch this video in your phone player.';
      });
      return;
    }
    if (!vc.value.isPlaying && !_isDragging && !_showControls) {
      setState(() => _showControls = true);
      return;
    }
    if (!_isDragging) {
      setState(() {});
    }
  }

  void _scheduleHideControls() {
    _hideTimer?.cancel();
    final vc = _videoCtrl;
    if (vc == null || !vc.value.isPlaying) return;
    _hideTimer = Timer(const Duration(seconds: 3), () {
      if (!mounted || _isDragging) return;
      final current = _videoCtrl;
      if (current != null && current.value.isPlaying) {
        setState(() => _showControls = false);
      }
    });
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls) {
      _scheduleHideControls();
    } else {
      _hideTimer?.cancel();
    }
  }

  Future<void> _togglePlayPause() async {
    final vc = _videoCtrl;
    if (vc == null || !vc.value.isInitialized) return;
    if (vc.value.isPlaying) {
      await vc.pause();
      _hideTimer?.cancel();
      if (mounted) setState(() => _showControls = true);
    } else {
      if (vc.value.duration > Duration.zero &&
          vc.value.position >= vc.value.duration - const Duration(milliseconds: 250)) {
        await vc.seekTo(Duration.zero);
      }
      await vc.play();
      if (mounted) setState(() => _showControls = true);
      _scheduleHideControls();
    }
  }

  Future<void> _seekBy(Duration delta) async {
    final vc = _videoCtrl;
    if (vc == null || !vc.value.isInitialized) return;
    final duration = vc.value.duration;
    var target = vc.value.position + delta;
    if (target < Duration.zero) target = Duration.zero;
    if (target > duration) target = duration;
    await vc.seekTo(target);
    _badgeTimer?.cancel();
    if (mounted) {
      setState(() {
        _seekBadge = delta.isNegative ? '−10s' : '+10s';
        _showControls = true;
      });
    }
    _badgeTimer = Timer(const Duration(milliseconds: 650), () {
      if (mounted) setState(() => _seekBadge = null);
    });
    _scheduleHideControls();
  }

  Future<void> _toggleMute() async {
    final vc = _videoCtrl;
    if (vc == null) return;
    final next = !_isMuted;
    await vc.setVolume(next ? 0.0 : 1.0);
    if (mounted) setState(() => _isMuted = next);
    _scheduleHideControls();
  }

  Future<void> _toggleOrientation() async {
    final next = !_isLandscape;
    setState(() => _isLandscape = next);
    if (next) {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      await SystemChrome.setPreferredOrientations([
        DeviceOrientation.portraitUp,
        DeviceOrientation.landscapeLeft,
        DeviceOrientation.landscapeRight,
      ]);
      await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _scheduleHideControls();
  }

  String _formatDuration(Duration d) {
    final totalSeconds = d.inSeconds;
    final hours = totalSeconds ~/ 3600;
    final minutes = (totalSeconds % 3600) ~/ 60;
    final seconds = totalSeconds % 60;
    final mm = minutes.toString().padLeft(hours > 0 ? 2 : 1, '0');
    final ss = seconds.toString().padLeft(2, '0');
    if (hours > 0) return '$hours:$mm:$ss';
    return '$mm:$ss';
  }

  @override
  void dispose() {
    _hideTimer?.cancel();
    _badgeTimer?.cancel();
    _videoCtrl?.removeListener(_onVideoTick);
    _videoCtrl?.dispose();
    if (_isLandscape) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.portraitUp,
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
    ]);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vc = _videoCtrl;
    final isVideo = widget.item.type == VaultItemType.video;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: (!isVideo || _showControls)
          ? AppBar(
              backgroundColor: Colors.black.withValues(alpha: 0.72),
              iconTheme: const IconThemeData(color: Colors.white),
              title: Text(
                widget.item.title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: Colors.white, fontSize: 15),
              ),
              actions: [
                IconButton(
                  onPressed: widget.onExport,
                  tooltip: 'Share',
                  icon: const Icon(Icons.share_outlined),
                ),
                if (!_confirmDelete)
                  IconButton(
                    onPressed: () => setState(() => _confirmDelete = true),
                    tooltip: 'Delete',
                    icon: const Icon(
                      Icons.delete_outline,
                      color: Color(0xFFF87171),
                    ),
                  )
                else
                  TextButton(
                    onPressed: widget.onDelete,
                    child: const Text(
                      'Delete',
                      style: TextStyle(color: Color(0xFFF87171)),
                    ),
                  ),
              ],
            )
          : null,
      extendBodyBehindAppBar: isVideo,
      body: SafeArea(
        top: !isVideo,
        child: !isVideo
            ? Center(
                child: InteractiveViewer(
                  child: Image.file(widget.file, fit: BoxFit.contain),
                ),
              )
            : _loadError != null
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(
                            Icons.error_outline,
                            color: Color(0xFFFBBF24),
                            size: 42,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            _loadError!,
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              color: Color(0xFFE2E8F0),
                              fontSize: 14,
                              height: 1.4,
                            ),
                          ),
                          const SizedBox(height: 18),
                          ElevatedButton.icon(
                            onPressed: widget.onExport,
                            icon: const Icon(Icons.share_outlined, size: 18),
                            label: const Text('Open / Share video'),
                            style: ElevatedButton.styleFrom(
                              backgroundColor: const Color(0xFF2563EB),
                              foregroundColor: Colors.white,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : (vc != null && vc.value.isInitialized)
                    ? _buildVideoBody(vc)
                    : const Center(
                        child: CircularProgressIndicator(
                          color: Color(0xFF3B82F6),
                        ),
                      ),
      ),
    );
  }

  Widget _buildVideoBody(VideoPlayerController vc) {
    final duration = vc.value.duration;
    final position = _isDragging
        ? Duration(milliseconds: _dragValueMs.round())
        : vc.value.position;
    final maxMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds.toDouble()
        : 1.0;
    final currentMs = position.inMilliseconds.toDouble().clamp(0.0, maxMs);

    final size = vc.value.size;
    final videoWidth = size.width > 0 ? size.width : 16.0;
    final videoHeight = size.height > 0 ? size.height : 9.0;

    return Stack(
      fit: StackFit.expand,
      children: [
        // Proper aspect-ratio video surface (never stretches or crops)
        Positioned.fill(
          child: Center(
            child: FittedBox(
              fit: BoxFit.contain,
              child: SizedBox(
                width: videoWidth,
                height: videoHeight,
                child: VideoPlayer(vc),
              ),
            ),
          ),
        ),

        // Touch zones: tap toggles controls, double-tap left/right skips 10s
        Positioned.fill(
          child: Row(
            children: [
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _toggleControls,
                  onDoubleTap: () => _seekBy(const Duration(seconds: -10)),
                ),
              ),
              Expanded(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _toggleControls,
                  onDoubleTap: () => _seekBy(const Duration(seconds: 10)),
                ),
              ),
            ],
          ),
        ),

        // Brief −10s / +10s feedback badge
        if (_seekBadge != null)
          Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.72),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                _seekBadge!,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),

        // Center playback controls (Rewind 10s / Play-Pause / Forward 10s)
        if (_showControls && _seekBadge == null)
          Center(
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _circleControl(
                  icon: Icons.replay_10,
                  size: 48,
                  iconSize: 28,
                  onTap: () => _seekBy(const Duration(seconds: -10)),
                ),
                const SizedBox(width: 24),
                _circleControl(
                  icon: vc.value.isPlaying ? Icons.pause : Icons.play_arrow,
                  size: 64,
                  iconSize: 38,
                  onTap: _togglePlayPause,
                ),
                const SizedBox(width: 24),
                _circleControl(
                  icon: Icons.forward_10,
                  size: 48,
                  iconSize: 28,
                  onTap: () => _seekBy(const Duration(seconds: 10)),
                ),
              ],
            ),
          ),

        // Bottom seek bar + time + mute + rotate fullscreen
        if (_showControls)
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: Container(
              padding: const EdgeInsets.fromLTRB(12, 24, 12, 14),
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomCenter,
                  end: Alignment.topCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.85),
                    Colors.transparent,
                  ],
                ),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 4,
                      activeTrackColor: const Color(0xFF3B82F6),
                      inactiveTrackColor: Colors.white24,
                      thumbColor: Colors.white,
                      thumbShape: const RoundSliderThumbShape(
                        enabledThumbRadius: 7,
                      ),
                      overlayShape: const RoundSliderOverlayShape(
                        overlayRadius: 16,
                      ),
                    ),
                    child: Slider(
                      value: currentMs,
                      min: 0,
                      max: maxMs,
                      onChangeStart: (v) {
                        _hideTimer?.cancel();
                        setState(() {
                          _isDragging = true;
                          _dragValueMs = v;
                        });
                      },
                      onChanged: (v) {
                        setState(() => _dragValueMs = v);
                      },
                      onChangeEnd: (v) async {
                        await vc.seekTo(Duration(milliseconds: v.round()));
                        if (!mounted) return;
                        setState(() => _isDragging = false);
                        _scheduleHideControls();
                      },
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      children: [
                        Text(
                          _formatDuration(position),
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 12.5,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const Text(
                          ' / ',
                          style: TextStyle(color: Colors.white54, fontSize: 12),
                        ),
                        Text(
                          _formatDuration(duration),
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 12.5,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                        const Spacer(),
                        IconButton(
                          onPressed: _toggleMute,
                          tooltip: _isMuted ? 'Unmute' : 'Mute',
                          icon: Icon(
                            _isMuted
                                ? Icons.volume_off_outlined
                                : Icons.volume_up_outlined,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                        IconButton(
                          onPressed: _toggleOrientation,
                          tooltip: _isLandscape ? 'Exit fullscreen' : 'Rotate',
                          icon: Icon(
                            _isLandscape
                                ? Icons.fullscreen_exit
                                : Icons.fullscreen,
                            color: Colors.white,
                            size: 24,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }

  Widget _circleControl({
    required IconData icon,
    required double size,
    required double iconSize,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.black.withValues(alpha: 0.58),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onTap,
        child: SizedBox(
          width: size,
          height: size,
          child: Icon(icon, color: Colors.white, size: iconSize),
        ),
      ),
    );
  }
}
