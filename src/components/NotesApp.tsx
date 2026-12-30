import {
  ChevronLeft,
  Pin,
  Plus,
  Search,
  Trash2,
} from 'lucide-react';
import { useEffect, useMemo, useRef, useState } from 'react';
import { countWords, formatRelativeTime } from '../lib/storage';
import type { NoteFolder, PublicNote } from '../types';

type FilterTab = 'All' | 'Pinned' | NoteFolder;

const FOLDERS: NoteFolder[] = ['Personal', 'Work', 'Ideas'];
const FILTER_TABS: FilterTab[] = ['All', 'Pinned', 'Personal', 'Work', 'Ideas'];

interface NotesAppProps {
  notes: PublicNote[];
  onSaveNote: (draft: {
    id: string | null;
    title: string;
    body: string;
    folder: NoteFolder;
    pinned: boolean;
  }) => Promise<{ status: 'vault-opened' } | { status: 'saved'; id: string }>;
  onDeleteNote: (id: string) => Promise<void>;
  onTogglePin: (note: PublicNote) => Promise<void>;
}

export function NotesApp({
  notes,
  onSaveNote,
  onDeleteNote,
  onTogglePin,
}: NotesAppProps) {
  const [filter, setFilter] = useState<FilterTab>('All');
  const [search, setSearch] = useState('');
  const [activeId, setActiveId] = useState<string | null>(
    notes[0]?.id ?? null
  );
  const [isNewDraft, setIsNewDraft] = useState(notes.length === 0);
  const [mobileShowEditor, setMobileShowEditor] = useState(false);

  const [title, setTitle] = useState(notes[0]?.title ?? '');
  const [body, setBody] = useState(notes[0]?.body ?? '');
  const [folder, setFolder] = useState<NoteFolder>(
    notes[0]?.folder ?? 'Personal'
  );
  const [pinned, setPinned] = useState(notes[0]?.pinned ?? false);
  const [isSaving, setIsSaving] = useState(false);
  const [savedNotice, setSavedNotice] = useState(false);
  const [confirmDelete, setConfirmDelete] = useState(false);

  const titleInputRef = useRef<HTMLInputElement>(null);

  const filteredNotes = useMemo(() => {
    const query = search.trim().toLowerCase();
    return notes.filter((note) => {
      if (filter === 'Pinned' && !note.pinned) return false;
      if (
        (filter === 'Personal' || filter === 'Work' || filter === 'Ideas') &&
        note.folder !== filter
      ) {
        return false;
      }
      if (!query) return true;
      return (
        note.title.toLowerCase().includes(query) ||
        note.body.toLowerCase().includes(query)
      );
    });
  }, [notes, filter, search]);

  const activeNote = useMemo(
    () => (isNewDraft ? null : notes.find((n) => n.id === activeId) ?? null),
    [notes, activeId, isNewDraft]
  );

  const isDirty = useMemo(() => {
    if (isNewDraft) {
      return title.length > 0 || body.length > 0;
    }
    if (!activeNote) return false;
    return (
      title !== activeNote.title ||
      body !== activeNote.body ||
      folder !== activeNote.folder ||
      pinned !== activeNote.pinned
    );
  }, [isNewDraft, activeNote, title, body, folder, pinned]);

  useEffect(() => {
    if (!savedNotice) return;
    const timer = window.setTimeout(() => setSavedNotice(false), 1600);
    return () => window.clearTimeout(timer);
  }, [savedNotice]);

  useEffect(() => {
    setConfirmDelete(false);
  }, [activeId, isNewDraft]);

  const handleSelectNote = (note: PublicNote) => {
    setIsNewDraft(false);
    setActiveId(note.id);
    setTitle(note.title);
    setBody(note.body);
    setFolder(note.folder);
    setPinned(note.pinned);
    setMobileShowEditor(true);
    setSavedNotice(false);
  };

  const handleNewNote = () => {
    const defaultFolder: NoteFolder =
      filter === 'Work' || filter === 'Ideas' ? filter : 'Personal';
    setIsNewDraft(true);
    setActiveId(null);
    setTitle('');
    setBody('');
    setFolder(defaultFolder);
    setPinned(false);
    setMobileShowEditor(true);
    setSavedNotice(false);
    setConfirmDelete(false);
    requestAnimationFrame(() => {
      titleInputRef.current?.focus();
    });
  };

  const handleSave = async () => {
    if (isSaving) return;
    if (!title.trim() && !body.trim()) return;

    setIsSaving(true);
    try {
      const outcome = await onSaveNote({
        id: isNewDraft ? null : activeId,
        title,
        body,
        folder,
        pinned,
      });
      if (outcome.status === 'vault-opened') {
        setTitle('');
        setBody('');
        setIsNewDraft(true);
        setActiveId(null);
        setMobileShowEditor(false);
        return;
      }
      setIsNewDraft(false);
      setActiveId(outcome.id);
      setSavedNotice(true);
    } finally {
      setIsSaving(false);
    }
  };

  // Keyboard shortcut Cmd/Ctrl + S to save
  useEffect(() => {
    const onKeyDown = (e: KeyboardEvent) => {
      if ((e.metaKey || e.ctrlKey) && e.key.toLowerCase() === 's') {
        e.preventDefault();
        void handleSave();
      }
    };
    window.addEventListener('keydown', onKeyDown);
    return () => window.removeEventListener('keydown', onKeyDown);
  });

  const handleDelete = async () => {
    if (!activeNote) {
      setTitle('');
      setBody('');
      setMobileShowEditor(false);
      return;
    }
    const idToDelete = activeNote.id;
    await onDeleteNote(idToDelete);
    const remaining = notes.filter((n) => n.id !== idToDelete);
    if (remaining.length > 0) {
      handleSelectNote(remaining[0]);
      setMobileShowEditor(false);
    } else {
      handleNewNote();
      setMobileShowEditor(false);
    }
    setConfirmDelete(false);
  };

  const handlePinToggle = async () => {
    const nextPinned = !pinned;
    setPinned(nextPinned);
    if (activeNote) {
      await onTogglePin(activeNote);
    }
  };

  const words = countWords(body);

  return (
    <div className="h-screen w-full bg-[#FAF9F7] text-[#1C1B18] flex flex-col overflow-hidden">
      {/* Main split workspace */}
      <div className="flex-1 flex min-h-0">
        {/* Left Sidebar: Note List */}
        <aside
          className={`w-full lg:w-[320px] lg:shrink-0 border-r border-[#E6E2DC] bg-[#F4F2EE] flex flex-col min-h-0 ${
            mobileShowEditor ? 'hidden lg:flex' : 'flex'
          }`}
        >
          {/* Sidebar header */}
          <div className="h-14 px-4 border-b border-[#E6E2DC] flex items-center justify-between shrink-0">
            <div className="flex items-center gap-2.5 min-w-0">
              <img
                src="/assets/aistudio/IMG-20261230-WA0048_f53d53c3.jpg"
                alt="Note pad icon"
                className="w-7 h-7 rounded-lg object-cover shrink-0"
              />
              <h1 className="text-lg font-semibold tracking-tight text-[#1C1B18] whitespace-nowrap">
                Note pad
              </h1>
            </div>
            <button
              type="button"
              onClick={handleNewNote}
              className="inline-flex items-center gap-1.5 px-3 py-2 rounded-lg bg-[#1C1B18] text-white text-xs font-medium hover:bg-[#32302B] transition-colors whitespace-nowrap min-h-[36px]"
            >
              <Plus className="w-3.5 h-3.5" />
              Add Note
            </button>
          </div>

          {/* Search input */}
          <div className="p-3 border-b border-[#E6E2DC] shrink-0">
            <div className="relative">
              <Search className="w-4 h-4 text-[#858077] absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
              <input
                type="search"
                value={search}
                onChange={(e) => setSearch(e.target.value)}
                placeholder="Search notes"
                aria-label="Search notes"
                className="w-full h-10 pl-9 pr-3 rounded-lg bg-white border border-[#E2DDD6] text-sm text-[#1C1B18] placeholder:text-[#969087] focus:outline-none focus:border-[#1C1B18] transition-colors"
              />
            </div>

            {/* Filter tabs */}
            <div
              className="flex items-center gap-1 mt-2.5 overflow-x-auto pb-0.5"
              role="tablist"
              aria-label="Note folders"
            >
              {FILTER_TABS.map((tab) => {
                const active = filter === tab;
                return (
                  <button
                    key={tab}
                    type="button"
                    role="tab"
                    aria-selected={active}
                    onClick={() => setFilter(tab)}
                    className={`px-2.5 py-1.5 text-xs font-medium rounded-md transition-colors whitespace-nowrap shrink-0 min-h-[32px] ${
                      active
                        ? 'bg-white text-[#1C1B18] shadow-[0_1px_2px_rgba(0,0,0,0.06)]'
                        : 'text-[#6E6A63] hover:text-[#1C1B18]'
                    }`}
                  >
                    {tab}
                  </button>
                );
              })}
            </div>
          </div>

          {/* Note items */}
          <div className="flex-1 overflow-y-auto divide-y divide-[#E6E2DC]">
            {filteredNotes.length === 0 ? (
              <div className="p-8 text-center">
                <p className="text-sm text-[#6E6A63] mb-3">
                  {search.trim()
                    ? 'No notes match your search.'
                    : 'No notes in this folder yet.'}
                </p>
                <button
                  type="button"
                  onClick={handleNewNote}
                  className="text-xs font-medium text-[#1C1B18] underline underline-offset-4 hover:text-[#B45309]"
                >
                  Write a note
                </button>
              </div>
            ) : (
              filteredNotes.map((note) => {
                const selected = !isNewDraft && activeId === note.id;
                const snippet = note.body.replace(/\s+/g, ' ').trim();
                return (
                  <button
                    key={note.id}
                    type="button"
                    onClick={() => handleSelectNote(note)}
                    className={`w-full text-left px-4 py-3.5 transition-colors focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-[#1C1B18] min-h-[68px] ${
                      selected ? 'bg-white' : 'hover:bg-[#EFECE6]'
                    }`}
                  >
                    <div className="flex items-center justify-between gap-2 mb-1">
                      <span className="text-sm font-semibold text-[#1C1B18] truncate">
                        {note.title.trim() || 'Untitled'}
                      </span>
                      {note.pinned && (
                        <Pin
                          className="w-3.5 h-3.5 text-[#B45309] shrink-0"
                          aria-label="Pinned"
                        />
                      )}
                    </div>
                    <p className="text-xs text-[#6E6A63] truncate mb-1.5">
                      {snippet || 'No additional text'}
                    </p>
                    <div className="flex items-center gap-1.5 text-[11px] text-[#858077] tabular-nums">
                      <span>{note.folder}</span>
                      <span aria-hidden="true">·</span>
                      <span>{formatRelativeTime(note.updatedAt)}</span>
                    </div>
                  </button>
                );
              })
            )}
          </div>

          <div className="px-4 py-2.5 border-t border-[#E6E2DC] text-[11px] text-[#858077] tabular-nums shrink-0">
            {notes.length} {notes.length === 1 ? 'note' : 'notes'} saved locally
          </div>
        </aside>

        {/* Right Pane: Editor */}
        <main
          className={`flex-1 flex flex-col bg-[#FAF9F7] min-w-0 min-h-0 ${
            mobileShowEditor ? 'flex' : 'hidden lg:flex'
          }`}
        >
          {/* Editor toolbar */}
          <header className="h-14 px-4 sm:px-6 border-b border-[#E6E2DC] bg-white/80 flex items-center justify-between gap-4 shrink-0">
            <div className="flex items-center gap-2 min-w-0">
              <button
                type="button"
                onClick={() => setMobileShowEditor(false)}
                aria-label="Back to notes list"
                className="lg:hidden -ml-2 min-w-[44px] min-h-[44px] flex items-center justify-center text-[#4F4B45] hover:text-[#1C1B18]"
              >
                <ChevronLeft className="w-5 h-5" />
              </button>

              <label className="sr-only" htmlFor="note-folder-select">
                Folder
              </label>
              <select
                id="note-folder-select"
                value={folder}
                onChange={(e) => setFolder(e.target.value as NoteFolder)}
                className="text-xs font-medium text-[#4F4B45] bg-[#F4F2EE] border border-[#E2DDD6] rounded-lg px-2.5 py-1.5 focus:outline-none focus:border-[#1C1B18] min-h-[34px]"
              >
                {FOLDERS.map((f) => (
                  <option key={f} value={f}>
                    {f}
                  </option>
                ))}
              </select>

              <button
                type="button"
                onClick={() => void handlePinToggle()}
                aria-label={pinned ? 'Unpin note' : 'Pin note'}
                aria-pressed={pinned}
                className={`min-w-[36px] min-h-[36px] rounded-lg flex items-center justify-center transition-colors ${
                  pinned
                    ? 'text-[#B45309] bg-amber-50'
                    : 'text-[#6E6A63] hover:bg-[#F4F2EE] hover:text-[#1C1B18]'
                }`}
              >
                <Pin className="w-4 h-4" />
              </button>
            </div>

            <div className="flex items-center gap-2 shrink-0">
              {confirmDelete ? (
                <div className="flex items-center gap-1.5">
                  <button
                    type="button"
                    onClick={() => void handleDelete()}
                    className="px-3 py-1.5 text-xs font-medium rounded-lg bg-red-600 text-white hover:bg-red-700 transition-colors whitespace-nowrap min-h-[34px]"
                  >
                    Delete
                  </button>
                  <button
                    type="button"
                    onClick={() => setConfirmDelete(false)}
                    className="px-2.5 py-1.5 text-xs font-medium rounded-lg text-[#6E6A63] hover:bg-[#F4F2EE] whitespace-nowrap min-h-[34px]"
                  >
                    Cancel
                  </button>
                </div>
              ) : (
                activeNote && (
                  <button
                    type="button"
                    onClick={() => setConfirmDelete(true)}
                    aria-label="Delete note"
                    className="min-w-[36px] min-h-[36px] rounded-lg flex items-center justify-center text-[#6E6A63] hover:text-red-600 hover:bg-red-50 transition-colors"
                  >
                    <Trash2 className="w-4 h-4" />
                  </button>
                )
              )}

              <button
                type="button"
                onClick={() => void handleSave()}
                disabled={isSaving || (!title.trim() && !body.trim())}
                className={`px-4 py-1.5 text-xs font-medium rounded-lg transition-colors whitespace-nowrap min-h-[36px] ${
                  isDirty || isNewDraft
                    ? 'bg-[#1C1B18] text-white hover:bg-[#32302B] disabled:opacity-40'
                    : 'bg-[#EDEAE4] text-[#5B564E] hover:bg-[#E4E0D8]'
                }`}
              >
                {savedNotice ? 'Saved' : isSaving ? 'Saving…' : 'Save'}
              </button>
            </div>
          </header>

          {/* Writing canvas */}
          <div className="flex-1 overflow-y-auto px-5 sm:px-10 lg:px-14 py-8">
            <div className="max-w-3xl mx-auto">
              <div className="flex items-center gap-2 text-xs text-[#858077] mb-5 tabular-nums">
                <span>
                  {activeNote
                    ? `Updated ${formatRelativeTime(activeNote.updatedAt)}`
                    : 'New note'}
                </span>
                <span aria-hidden="true">·</span>
                <span>
                  {words} {words === 1 ? 'word' : 'words'}
                </span>
              </div>

              <input
                ref={titleInputRef}
                type="text"
                value={title}
                onChange={(e) => setTitle(e.target.value)}
                placeholder="Title"
                aria-label="Note title"
                className="w-full bg-transparent text-2xl sm:text-3xl font-semibold tracking-tight text-[#1C1B18] placeholder:text-[#B5AFA5] focus:outline-none mb-5"
              />

              <textarea
                value={body}
                onChange={(e) => setBody(e.target.value)}
                placeholder="Start writing…"
                aria-label="Note body"
                className="w-full min-h-[55vh] bg-transparent text-[15px] leading-[1.7] text-[#2A2824] placeholder:text-[#B5AFA5] focus:outline-none resize-none"
              />
            </div>
          </div>
        </main>
      </div>
    </div>
  );
}
