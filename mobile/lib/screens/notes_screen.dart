import 'package:flutter/material.dart';

import '../models/models.dart';

class NotesScreen extends StatefulWidget {
  final List<PublicNote> notes;
  final Future<bool> Function({
    required String? id,
    required String title,
    required String body,
    required NoteFolder folder,
    required bool pinned,
  }) onSaveNote; // returns true if vault opened
  final Future<void> Function(String id) onDeleteNote;
  final Future<void> Function(PublicNote note) onTogglePin;

  const NotesScreen({
    super.key,
    required this.notes,
    required this.onSaveNote,
    required this.onDeleteNote,
    required this.onTogglePin,
  });

  @override
  State<NotesScreen> createState() => _NotesScreenState();
}

enum _NoteFilter { all, pinned, personal, work, ideas }

class _NotesScreenState extends State<NotesScreen> {
  _NoteFilter _filter = _NoteFilter.all;
  String _search = '';

  List<PublicNote> get _filteredNotes {
    final q = _search.trim().toLowerCase();
    return widget.notes.where((note) {
      if (_filter == _NoteFilter.pinned && !note.pinned) return false;
      if (_filter == _NoteFilter.personal &&
          note.folder != NoteFolder.personal) {
        return false;
      }
      if (_filter == _NoteFilter.work && note.folder != NoteFolder.work) {
        return false;
      }
      if (_filter == _NoteFilter.ideas && note.folder != NoteFolder.ideas) {
        return false;
      }
      if (q.isEmpty) return true;
      return note.title.toLowerCase().contains(q) ||
          note.body.toLowerCase().contains(q);
    }).toList();
  }

  void _openEditor({PublicNote? note}) {
    final defaultFolder = _filter == _NoteFilter.work
        ? NoteFolder.work
        : _filter == _NoteFilter.ideas
            ? NoteFolder.ideas
            : NoteFolder.personal;

    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (routeCtx) => _NoteEditorScreen(
          initialNote: note,
          defaultFolder: defaultFolder,
          onSave: ({
            required title,
            required body,
            required folder,
            required pinned,
          }) async {
            final openedVault = await widget.onSaveNote(
              id: note?.id,
              title: title,
              body: body,
              folder: folder,
              pinned: pinned,
            );
            if (!openedVault && routeCtx.mounted) {
              Navigator.of(routeCtx).pop();
              if (mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Note saved'),
                    duration: Duration(milliseconds: 1200),
                  ),
                );
              }
            }
          },
          onDelete: note == null
              ? null
              : () async {
                  await widget.onDeleteNote(note.id);
                  if (!routeCtx.mounted) return;
                  Navigator.of(routeCtx).pop();
                },
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final filtered = _filteredNotes;

    return Scaffold(
      backgroundColor: const Color(0xFFFAF9F7),
      appBar: AppBar(
        backgroundColor: const Color(0xFFF4F2EE),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(7),
              child: Image.asset(
                'assets/app_icon.jpg',
                width: 28,
                height: 28,
                fit: BoxFit.cover,
              ),
            ),
            const SizedBox(width: 10),
            const Text(
              'Note pad',
              style: TextStyle(
                color: Color(0xFF1C1B18),
                fontSize: 20,
                fontWeight: FontWeight.w600,
              ),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ElevatedButton.icon(
              onPressed: () => _openEditor(),
              icon: const Icon(Icons.add, size: 16),
              label: const Text('Add Note'),
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1C1B18),
                foregroundColor: Colors.white,
                elevation: 0,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                minimumSize: const Size(0, 38),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFE6E2DC)),
        ),
      ),
      body: Column(
        children: [
          Container(
            color: const Color(0xFFF4F2EE),
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Column(
              children: [
                TextField(
                  onChanged: (v) => setState(() => _search = v),
                  decoration: InputDecoration(
                    hintText: 'Search notes',
                    hintStyle: const TextStyle(color: Color(0xFF969087)),
                    prefixIcon: const Icon(
                      Icons.search,
                      size: 18,
                      color: Color(0xFF858077),
                    ),
                    filled: true,
                    fillColor: Colors.white,
                    contentPadding: const EdgeInsets.symmetric(vertical: 0),
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFE2DDD6)),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFFE2DDD6)),
                    ),
                    focusedBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(10),
                      borderSide: const BorderSide(color: Color(0xFF1C1B18)),
                    ),
                  ),
                ),
                const SizedBox(height: 10),
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      _filterChip(_NoteFilter.all, 'All'),
                      _filterChip(_NoteFilter.pinned, 'Pinned'),
                      _filterChip(_NoteFilter.personal, 'Personal'),
                      _filterChip(_NoteFilter.work, 'Work'),
                      _filterChip(_NoteFilter.ideas, 'Ideas'),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: Color(0xFFE6E2DC)),
          Expanded(
            child: filtered.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            _search.trim().isNotEmpty
                                ? 'No notes match your search.'
                                : 'No notes in this folder yet.',
                            style: const TextStyle(
                              color: Color(0xFF6E6A63),
                              fontSize: 14,
                            ),
                          ),
                          const SizedBox(height: 10),
                          TextButton(
                            onPressed: () => _openEditor(),
                            child: const Text(
                              'Write a note',
                              style: TextStyle(
                                color: Color(0xFF1C1B18),
                                decoration: TextDecoration.underline,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) =>
                        const Divider(height: 1, color: Color(0xFFE6E2DC)),
                    itemBuilder: (context, idx) {
                      final note = filtered[idx];
                      final snippet = note.body
                          .replaceAll(RegExp(r'\s+'), ' ')
                          .trim();
                      return InkWell(
                        onTap: () => _openEditor(note: note),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 14,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      note.title.trim().isEmpty
                                          ? 'Untitled'
                                          : note.title,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        color: Color(0xFF1C1B18),
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                  ),
                                  if (note.pinned)
                                    const Icon(
                                      Icons.push_pin_outlined,
                                      size: 16,
                                      color: Color(0xFFB45309),
                                    ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                snippet.isEmpty
                                    ? 'No additional text'
                                    : snippet,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  color: Color(0xFF6E6A63),
                                  fontSize: 13,
                                ),
                              ),
                              const SizedBox(height: 6),
                              Text(
                                '${note.folder.label} · ${formatRelativeTime(note.updatedAt)}',
                                style: const TextStyle(
                                  color: Color(0xFF858077),
                                  fontSize: 11.5,
                                  fontFeatures: [FontFeature.tabularFigures()],
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFFF4F2EE),
              border: Border(top: BorderSide(color: Color(0xFFE6E2DC))),
            ),
            child: Text(
              '${widget.notes.length} ${widget.notes.length == 1 ? 'note' : 'notes'} saved on device',
              style: const TextStyle(
                color: Color(0xFF858077),
                fontSize: 11.5,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _filterChip(_NoteFilter filter, String label) {
    final active = _filter == filter;
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: GestureDetector(
        onTap: () => setState(() => _filter = filter),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: active ? Colors.white : Colors.transparent,
            borderRadius: BorderRadius.circular(8),
          ),
          child: Text(
            label,
            style: TextStyle(
              color: active
                  ? const Color(0xFF1C1B18)
                  : const Color(0xFF6E6A63),
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }
}

class _NoteEditorScreen extends StatefulWidget {
  final PublicNote? initialNote;
  final NoteFolder defaultFolder;
  final Future<void> Function({
    required String title,
    required String body,
    required NoteFolder folder,
    required bool pinned,
  }) onSave;
  final Future<void> Function()? onDelete;

  const _NoteEditorScreen({
    required this.initialNote,
    required this.defaultFolder,
    required this.onSave,
    this.onDelete,
  });

  @override
  State<_NoteEditorScreen> createState() => _NoteEditorScreenState();
}

class _NoteEditorScreenState extends State<_NoteEditorScreen> {
  late final TextEditingController _titleCtrl;
  late final TextEditingController _bodyCtrl;
  late NoteFolder _folder;
  late bool _pinned;
  bool _saving = false;
  bool _confirmDelete = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.initialNote?.title ?? '');
    _bodyCtrl = TextEditingController(text: widget.initialNote?.body ?? '');
    _folder = widget.initialNote?.folder ?? widget.defaultFolder;
    _pinned = widget.initialNote?.pinned ?? false;
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _bodyCtrl.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_saving) return;
    if (_titleCtrl.text.trim().isEmpty && _bodyCtrl.text.trim().isEmpty) {
      return;
    }
    setState(() => _saving = true);
    await widget.onSave(
      title: _titleCtrl.text,
      body: _bodyCtrl.text,
      folder: _folder,
      pinned: _pinned,
    );
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final words = countWords(_bodyCtrl.text);

    return Scaffold(
      backgroundColor: const Color(0xFFFAF9F7),
      appBar: AppBar(
        backgroundColor: Colors.white,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        iconTheme: const IconThemeData(color: Color(0xFF1C1B18)),
        title: DropdownButtonHideUnderline(
          child: DropdownButton<NoteFolder>(
            value: _folder,
            dropdownColor: Colors.white,
            style: const TextStyle(
              color: Color(0xFF4F4B45),
              fontSize: 13.5,
              fontWeight: FontWeight.w500,
            ),
            items: NoteFolder.values
                .map(
                  (f) => DropdownMenuItem(value: f, child: Text(f.label)),
                )
                .toList(),
            onChanged: (v) {
              if (v != null) setState(() => _folder = v);
            },
          ),
        ),
        actions: [
          IconButton(
            onPressed: () => setState(() => _pinned = !_pinned),
            icon: Icon(
              _pinned ? Icons.push_pin : Icons.push_pin_outlined,
              color: _pinned
                  ? const Color(0xFFB45309)
                  : const Color(0xFF6E6A63),
              size: 20,
            ),
          ),
          if (widget.onDelete != null && !_confirmDelete)
            IconButton(
              onPressed: () => setState(() => _confirmDelete = true),
              icon: const Icon(
                Icons.delete_outline,
                color: Color(0xFF6E6A63),
                size: 20,
              ),
            ),
          if (widget.onDelete != null && _confirmDelete)
            TextButton(
              onPressed: () => widget.onDelete!(),
              child: const Text(
                'Delete',
                style: TextStyle(color: Color(0xFFDC2626)),
              ),
            ),
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: ElevatedButton(
              onPressed: _saving ? null : _save,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF1C1B18),
                foregroundColor: Colors.white,
                elevation: 0,
                minimumSize: const Size(0, 36),
                padding: const EdgeInsets.symmetric(horizontal: 16),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
                textStyle: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              child: Text(_saving ? 'Saving…' : 'Save'),
            ),
          ),
        ],
        bottom: const PreferredSize(
          preferredSize: Size.fromHeight(1),
          child: Divider(height: 1, color: Color(0xFFE6E2DC)),
        ),
      ),
      body: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.initialNote != null ? 'Updated ${formatRelativeTime(widget.initialNote!.updatedAt)}' : 'New note'} · $words ${words == 1 ? 'word' : 'words'}',
              style: const TextStyle(
                color: Color(0xFF858077),
                fontSize: 12,
                fontFeatures: [FontFeature.tabularFigures()],
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _titleCtrl,
              autofocus: widget.initialNote == null,
              style: const TextStyle(
                color: Color(0xFF1C1B18),
                fontSize: 24,
                fontWeight: FontWeight.w600,
              ),
              decoration: const InputDecoration(
                hintText: 'Title',
                hintStyle: TextStyle(color: Color(0xFFB5AFA5)),
                border: InputBorder.none,
              ),
            ),
            Expanded(
              child: TextField(
                controller: _bodyCtrl,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(
                  color: Color(0xFF2A2824),
                  fontSize: 15.5,
                  height: 1.65,
                ),
                decoration: const InputDecoration(
                  hintText: 'Start writing…',
                  hintStyle: TextStyle(color: Color(0xFFB5AFA5)),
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
