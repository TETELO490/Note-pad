import 'dart:async';
import 'dart:io';

import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';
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
    });
    try {
      final picked = await _picker.pickMultiImage();
      if (picked.isEmpty) {
        if (mounted) setState(() => _uploading = false);
        return;
      }
      final added = <VaultItem>[];
      for (final xfile in picked) {
        final file = File(xfile.path);
        final size = await file.length();
        final id = 'pic-${_uuid.v4()}';
        await widget.storage.writeEncryptedMediaFile(widget.vaultKey, id, file);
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
      });
      await _saveIndex();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _statusError = 'Could not encrypt one or more pictures.';
      });
    }
  }

  Future<void> _addVideo() async {
    _bumpActivity();
    setState(() {
      _statusError = null;
      _uploading = true;
    });
    try {
      final picked = await _picker.pickVideo(source: ImageSource.gallery);
      if (picked == null) {
        if (mounted) setState(() => _uploading = false);
        return;
      }
      final file = File(picked.path);
      final size = await file.length();
      final id = 'vid-${_uuid.v4()}';
      await widget.storage.writeEncryptedMediaFile(widget.vaultKey, id, file);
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
      });
      await _saveIndex();
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _uploading = false;
        _statusError = 'Could not encrypt selected video.';
      });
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
    final tempFile =
        await widget.storage.decryptMediaToTempFile(widget.vaultKey, item);
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeCtx) => _MediaViewerScreen(
          item: item,
          file: tempFile,
          onExport: () async {
            await Share.shareXFiles([XFile(tempFile.path)], text: item.title);
          },
          onDelete: () async {
            await _deleteItem(item);
            if (!routeCtx.mounted) return;
            Navigator.of(routeCtx).pop();
          },
        ),
      ),
    );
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
                      const LinearProgressIndicator(
                        color: Color(0xFF3B82F6),
                        backgroundColor: Color(0xFF1F2937),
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

  @override
  void initState() {
    super.initState();
    if (widget.item.type == VaultItemType.video) {
      _videoCtrl = VideoPlayerController.file(widget.file)
        ..initialize().then((_) {
          if (!mounted) return;
          setState(() {});
          _videoCtrl?.play();
        });
    }
  }

  @override
  void dispose() {
    _videoCtrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final vc = _videoCtrl;

    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
        title: Text(
          widget.item.title,
          style: const TextStyle(color: Colors.white, fontSize: 15),
        ),
        actions: [
          IconButton(
            onPressed: widget.onExport,
            icon: const Icon(Icons.share_outlined),
          ),
          if (!_confirmDelete)
            IconButton(
              onPressed: () => setState(() => _confirmDelete = true),
              icon: const Icon(Icons.delete_outline, color: Color(0xFFF87171)),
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
      ),
      body: Center(
        child: widget.item.type == VaultItemType.picture
            ? InteractiveViewer(
                child: Image.file(widget.file, fit: BoxFit.contain),
              )
            : (vc != null && vc.value.isInitialized)
                ? GestureDetector(
                    onTap: () {
                      setState(() {
                        vc.value.isPlaying ? vc.pause() : vc.play();
                      });
                    },
                    child: Stack(
                      alignment: Alignment.center,
                      children: [
                        AspectRatio(
                          aspectRatio: vc.value.aspectRatio,
                          child: VideoPlayer(vc),
                        ),
                        if (!vc.value.isPlaying)
                          Container(
                            width: 60,
                            height: 60,
                            decoration: const BoxDecoration(
                              color: Colors.black54,
                              shape: BoxShape.circle,
                            ),
                            child: const Icon(
                              Icons.play_arrow,
                              color: Colors.white,
                              size: 36,
                            ),
                          ),
                      ],
                    ),
                  )
                : const CircularProgressIndicator(color: Color(0xFF3B82F6)),
      ),
    );
  }
}
