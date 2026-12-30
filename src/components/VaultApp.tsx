import {
  ChevronLeft,
  Download,
  FileText,
  Film,
  FolderLock,
  Image as ImageIcon,
  Lock,
  Plus,
  Search,
  Settings,
  Trash2,
  Upload,
  X,
} from 'lucide-react';
import { useEffect, useMemo, useRef, useState } from 'react';
import { encryptVaultItem } from '../lib/crypto';
import {
  deleteEncryptedVaultRecord,
  formatBytes,
  formatRelativeTime,
  saveEncryptedVaultRecord,
} from '../lib/storage';
import type {
  DecryptedVaultFile,
  DecryptedVaultItem,
  DecryptedVaultNote,
  VaultPreferencesBlob,
  VaultSettings,
} from '../types';
import { VaultSettingsView } from './VaultSettingsView';

type VaultTab = 'all' | 'pictures' | 'videos' | 'notes' | 'settings';

function isPicture(item: DecryptedVaultItem): item is DecryptedVaultFile {
  return item.type === 'file' && item.mimeType.startsWith('image/');
}

function isVideo(item: DecryptedVaultItem): item is DecryptedVaultFile {
  return item.type === 'file' && item.mimeType.startsWith('video/');
}

interface MediaThumbnailProps {
  item: DecryptedVaultFile;
}

function MediaThumbnail({ item }: MediaThumbnailProps) {
  const url = useMemo(() => {
    const blob = new Blob([item.data], { type: item.mimeType });
    return URL.createObjectURL(blob);
  }, [item]);

  useEffect(() => {
    return () => URL.revokeObjectURL(url);
  }, [url]);

  if (item.mimeType.startsWith('image/')) {
    return (
      <img
        src={url}
        alt={item.name}
        className="w-full h-full object-cover"
      />
    );
  }

  if (item.mimeType.startsWith('video/')) {
    return (
      <div className="w-full h-full relative bg-[#0B0D11] flex items-center justify-center">
        <video
          src={url}
          muted
          playsInline
          preload="metadata"
          className="w-full h-full object-cover opacity-80"
        />
        <div className="w-10 h-10 rounded-full bg-black/60 border border-white/25 flex items-center justify-center absolute">
          <Film className="w-4 h-4 text-white" />
        </div>
      </div>
    );
  }

  return (
    <div className="w-full h-full flex items-center justify-center bg-[#11141B]">
      <FileText className="w-7 h-7 text-slate-400" />
    </div>
  );
}

interface VaultAppProps {
  vaultKey: CryptoKey;
  prefsBlob: VaultPreferencesBlob;
  settings: VaultSettings;
  initialItems: DecryptedVaultItem[];
  showFirstTimeHint?: boolean;
  onLock: () => void;
  onSettingsUpdated: (
    nextSettings: VaultSettings,
    nextBlob: VaultPreferencesBlob
  ) => void;
  onPinChanged: (
    nextKey: CryptoKey,
    nextBlob: VaultPreferencesBlob,
    nextSettings: VaultSettings
  ) => void;
  onWipeVault: () => Promise<void>;
}

export function VaultApp({
  vaultKey,
  prefsBlob,
  settings,
  initialItems,
  showFirstTimeHint = false,
  onLock,
  onSettingsUpdated,
  onPinChanged,
  onWipeVault,
}: VaultAppProps) {
  const [items, setItems] = useState<DecryptedVaultItem[]>(
    [...initialItems].sort((a, b) => b.updatedAt - a.updatedAt)
  );
  const [activeTab, setActiveTab] = useState<VaultTab>('all');
  const [search, setSearch] = useState('');
  const [selectedId, setSelectedId] = useState<string | null>(null);
  const [mobileDetailOpen, setMobileDetailOpen] = useState(false);
  const [hintDismissed, setHintDismissed] = useState(!showFirstTimeHint);

  // Note editor draft state
  const [noteTitle, setNoteTitle] = useState('');
  const [noteBody, setNoteBody] = useState('');
  const [savingNote, setSavingNote] = useState(false);
  const [savedNoteNotice, setSavedNoteNotice] = useState(false);
  const [confirmDeleteId, setConfirmDeleteId] = useState<string | null>(null);

  // File upload state
  const [uploading, setUploading] = useState(false);
  const [uploadError, setUploadError] = useState<string | null>(null);
  const [dragActive, setDragActive] = useState(false);
  const pictureInputRef = useRef<HTMLInputElement>(null);
  const videoInputRef = useRef<HTMLInputElement>(null);
  const suspendLockRef = useRef(false);

  const openFilePicker = (input: HTMLInputElement | null) => {
    if (!input) return;
    suspendLockRef.current = true;
    const clearSuspend = () => {
      window.setTimeout(() => {
        suspendLockRef.current = false;
      }, 600);
      window.removeEventListener('focus', clearSuspend);
    };
    window.addEventListener('focus', clearSuspend);
    input.click();
  };

  // Auto-lock activity timer
  const lastActivityRef = useRef(Date.now());
  useEffect(() => {
    const bump = () => {
      lastActivityRef.current = Date.now();
    };
    window.addEventListener('pointerdown', bump);
    window.addEventListener('keydown', bump);
    return () => {
      window.removeEventListener('pointerdown', bump);
      window.removeEventListener('keydown', bump);
    };
  }, []);

  useEffect(() => {
    if (settings.autoLockMinutes === 0) return;
    const maxIdleMs = settings.autoLockMinutes * 60 * 1000;
    const interval = window.setInterval(() => {
      if (Date.now() - lastActivityRef.current >= maxIdleMs) {
        onLock();
      }
    }, 10_000);
    return () => window.clearInterval(interval);
  }, [settings.autoLockMinutes, onLock]);

  // Lock immediately on tab hidden / app switched (unless file picker is open)
  useEffect(() => {
    if (!settings.lockOnHidden) return;
    const onVisibility = () => {
      if (document.visibilityState === 'hidden' && !suspendLockRef.current) {
        onLock();
      }
    };
    document.addEventListener('visibilitychange', onVisibility);
    return () => document.removeEventListener('visibilitychange', onVisibility);
  }, [settings.lockOnHidden, onLock]);

  const pictureCount = useMemo(() => items.filter(isPicture).length, [items]);
  const videoCount = useMemo(() => items.filter(isVideo).length, [items]);
  const noteCount = useMemo(
    () => items.filter((i) => i.type === 'note').length,
    [items]
  );

  const filteredItems = useMemo(() => {
    const q = search.trim().toLowerCase();
    return items.filter((item) => {
      if (activeTab === 'pictures' && !isPicture(item)) return false;
      if (activeTab === 'videos' && !isVideo(item)) return false;
      if (activeTab === 'notes' && item.type !== 'note') return false;
      if (!q) return true;
      if (item.type === 'note') {
        return (
          item.title.toLowerCase().includes(q) ||
          item.body.toLowerCase().includes(q)
        );
      }
      return item.name.toLowerCase().includes(q);
    });
  }, [items, activeTab, search]);

  const selectedItem = useMemo(
    () => items.find((item) => item.id === selectedId) ?? null,
    [items, selectedId]
  );

  // Sync draft fields when switching selected private note
  useEffect(() => {
    if (selectedItem?.type === 'note') {
      setNoteTitle(selectedItem.title);
      setNoteBody(selectedItem.body);
    }
    setConfirmDeleteId(null);
    setSavedNoteNotice(false);
  }, [selectedId, selectedItem?.id, selectedItem?.type]);

  // Revocable object URL for decrypted full preview
  const previewUrl = useMemo(() => {
    if (selectedItem?.type !== 'file') return null;
    const blob = new Blob([selectedItem.data], {
      type: selectedItem.mimeType,
    });
    return URL.createObjectURL(blob);
  }, [selectedItem]);

  useEffect(() => {
    return () => {
      if (previewUrl) {
        URL.revokeObjectURL(previewUrl);
      }
    };
  }, [previewUrl]);

  useEffect(() => {
    if (!savedNoteNotice) return;
    const t = window.setTimeout(() => setSavedNoteNotice(false), 1500);
    return () => window.clearTimeout(t);
  }, [savedNoteNotice]);

  const handleCreateNote = async () => {
    const now = Date.now();
    const newNote: DecryptedVaultNote = {
      id: `vnote-${crypto.randomUUID()}`,
      type: 'note',
      title: '',
      body: '',
      createdAt: now,
      updatedAt: now,
    };
    const encrypted = await encryptVaultItem(vaultKey, newNote);
    await saveEncryptedVaultRecord(encrypted);
    setItems((prev) => [newNote, ...prev]);
    setSelectedId(newNote.id);
    setNoteTitle('');
    setNoteBody('');
    setActiveTab('notes');
    setMobileDetailOpen(true);
  };

  const handleSaveNote = async () => {
    if (selectedItem?.type !== 'note' || savingNote) return;
    setSavingNote(true);
    try {
      const updated: DecryptedVaultNote = {
        ...selectedItem,
        title: noteTitle.trim(),
        body: noteBody,
        updatedAt: Date.now(),
      };
      const encrypted = await encryptVaultItem(vaultKey, updated);
      await saveEncryptedVaultRecord(encrypted);
      setItems((prev) =>
        prev
          .map((item) => (item.id === updated.id ? updated : item))
          .sort((a, b) => b.updatedAt - a.updatedAt)
      );
      setSavedNoteNotice(true);
    } finally {
      setSavingNote(false);
    }
  };

  const handleUploadFiles = async (fileList: FileList | null) => {
    if (!fileList || fileList.length === 0) return;
    setUploadError(null);
    setUploading(true);
    try {
      const created: DecryptedVaultFile[] = [];
      for (const file of Array.from(fileList)) {
        const rawBuf = await file.arrayBuffer();
        const bytes = new Uint8Array(new ArrayBuffer(rawBuf.byteLength));
        bytes.set(new Uint8Array(rawBuf));
        const now = Date.now();
        const item: DecryptedVaultFile = {
          id: `vfile-${crypto.randomUUID()}`,
          type: 'file',
          name: file.name,
          mimeType: file.type || 'application/octet-stream',
          size: file.size,
          data: bytes,
          createdAt: now,
          updatedAt: now,
        };
        const encrypted = await encryptVaultItem(vaultKey, item);
        await saveEncryptedVaultRecord(encrypted);
        created.push(item);
      }

      if (created.length > 0) {
        setItems((prev) =>
          [...created, ...prev].sort((a, b) => b.updatedAt - a.updatedAt)
        );
        const first = created[0];
        if (first.mimeType.startsWith('image/')) {
          setActiveTab('pictures');
        } else if (first.mimeType.startsWith('video/')) {
          setActiveTab('videos');
        } else {
          setActiveTab('all');
        }
        setSelectedId(null);
      }
    } catch {
      setUploadError('Failed to encrypt and save one or more files.');
    } finally {
      setUploading(false);
      if (pictureInputRef.current) pictureInputRef.current.value = '';
      if (videoInputRef.current) videoInputRef.current.value = '';
    }
  };

  const handleDownloadFile = (fileItem: DecryptedVaultFile) => {
    const blob = new Blob([fileItem.data], { type: fileItem.mimeType });
    const url = URL.createObjectURL(blob);
    const link = document.createElement('a');
    link.href = url;
    link.download = fileItem.name;
    document.body.appendChild(link);
    link.click();
    link.remove();
    URL.revokeObjectURL(url);
  };

  const handleDeleteItem = async (id: string) => {
    await deleteEncryptedVaultRecord(id);
    const next = items.filter((item) => item.id !== id);
    setItems(next);
    if (selectedId === id) {
      setSelectedId(null);
      setMobileDetailOpen(false);
    }
    setConfirmDeleteId(null);
  };

  const handleSelectTab = (tab: VaultTab) => {
    setActiveTab(tab);
    setSelectedId(null);
    setMobileDetailOpen(tab === 'settings');
  };

  return (
    <div
      className="h-screen w-full bg-[#0F1115] text-slate-100 flex flex-col overflow-hidden"
      onDragOver={(e) => {
        e.preventDefault();
        setDragActive(true);
      }}
      onDragLeave={(e) => {
        if (e.currentTarget === e.target) setDragActive(false);
      }}
      onDrop={(e) => {
        e.preventDefault();
        setDragActive(false);
        void handleUploadFiles(e.dataTransfer.files);
      }}
    >
      <input
        ref={pictureInputRef}
        type="file"
        accept="image/*"
        multiple
        onChange={(e) => void handleUploadFiles(e.target.files)}
        className="hidden"
        aria-label="Add pictures"
      />
      <input
        ref={videoInputRef}
        type="file"
        accept="video/*"
        multiple
        onChange={(e) => void handleUploadFiles(e.target.files)}
        className="hidden"
        aria-label="Add videos"
      />

      {dragActive && (
        <div className="fixed inset-0 z-50 bg-[#0F1115]/90 flex items-center justify-center p-6 pointer-events-none">
          <div className="border border-blue-500/70 bg-[#161920] rounded-2xl px-10 py-8 text-center">
            <Upload className="w-8 h-8 text-blue-400 mx-auto mb-3" />
            <p className="text-base font-semibold text-slate-100">
              Drop pictures or videos to encrypt
            </p>
            <p className="text-xs text-slate-400 mt-1">
              Encrypted on your device before saving
            </p>
          </div>
        </div>
      )}

      {/* First-time quiet reminder right after setup */}
      {!hintDismissed && (
        <div className="px-4 sm:px-6 py-2.5 bg-blue-500/12 border-b border-blue-500/25 flex items-center justify-between gap-4 shrink-0">
          <p className="text-xs text-blue-100 leading-relaxed">
            Add your pictures and videos below. When you press{' '}
            <span className="font-semibold text-white">Close</span>, this app
            turns into a normal notepad. To come back: add a note, type your PIN
            as the title, leave the body empty, and press{' '}
            <span className="font-semibold text-white">Save</span>.
          </p>
          <button
            type="button"
            onClick={() => setHintDismissed(true)}
            className="text-xs font-medium text-blue-200 hover:text-white px-2.5 py-1 rounded-md hover:bg-blue-500/20 whitespace-nowrap shrink-0"
          >
            Got it
          </button>
        </div>
      )}

      <div className="flex-1 flex min-h-0">
        {/* Left Navigation Sidebar */}
        <aside
          className={`w-full lg:w-[272px] lg:shrink-0 border-r border-[#262B36] bg-[#13161C] flex flex-col min-h-0 ${
            mobileDetailOpen ? 'hidden lg:flex' : 'flex'
          }`}
        >
          {/* Header */}
          <div className="h-14 px-4 border-b border-[#262B36] flex items-center justify-between shrink-0">
            <div className="flex items-center gap-2 min-w-0">
              <FolderLock className="w-4 h-4 text-blue-400 shrink-0" />
              <h1 className="text-base font-semibold tracking-tight text-slate-50 whitespace-nowrap">
                Private Vault
              </h1>
            </div>
            <button
              type="button"
              onClick={onLock}
              className="inline-flex items-center gap-1.5 px-3 py-1.5 rounded-lg bg-[#1E2430] border border-[#2C3444] text-xs font-medium text-slate-100 hover:bg-[#272F3F] transition-colors whitespace-nowrap min-h-[34px]"
            >
              <Lock className="w-3.5 h-3.5" />
              Close
            </button>
          </div>

          {/* Dedicated Add Pictures & Add Videos Buttons */}
          <div className="p-3 border-b border-[#262B36] space-y-2 shrink-0">
            <div className="grid grid-cols-2 gap-2">
              <button
                type="button"
                onClick={() => openFilePicker(pictureInputRef.current)}
                disabled={uploading}
                className="h-10 rounded-lg bg-blue-600 text-white text-xs font-medium hover:bg-blue-500 disabled:opacity-50 transition-colors inline-flex items-center justify-center gap-1.5 whitespace-nowrap"
              >
                <ImageIcon className="w-3.5 h-3.5" />
                Add Pictures
              </button>
              <button
                type="button"
                onClick={() => openFilePicker(videoInputRef.current)}
                disabled={uploading}
                className="h-10 rounded-lg bg-[#1D2432] border border-blue-500/40 text-blue-200 text-xs font-medium hover:bg-[#242D3E] disabled:opacity-50 transition-colors inline-flex items-center justify-center gap-1.5 whitespace-nowrap"
              >
                <Film className="w-3.5 h-3.5" />
                Add Videos
              </button>
            </div>
            <button
              type="button"
              onClick={() => void handleCreateNote()}
              className="w-full h-9 rounded-lg bg-[#191D26] border border-[#2A3140] text-slate-300 text-xs font-medium hover:bg-[#212733] hover:text-slate-100 transition-colors inline-flex items-center justify-center gap-1.5 whitespace-nowrap"
            >
              <Plus className="w-3.5 h-3.5" />
              New Private Note
            </button>
          </div>

          {uploadError && (
            <div className="px-3 py-2 text-xs text-amber-300 bg-amber-500/10 border-b border-amber-500/20">
              {uploadError}
            </div>
          )}

          {/* Section Navigation */}
          <nav
            className="flex-1 overflow-y-auto p-3 space-y-1"
            aria-label="Vault folders"
          >
            {(
              [
                {
                  id: 'all',
                  label: 'All Items',
                  count: items.length,
                  icon: FolderLock,
                },
                {
                  id: 'pictures',
                  label: 'Pictures',
                  count: pictureCount,
                  icon: ImageIcon,
                },
                {
                  id: 'videos',
                  label: 'Videos',
                  count: videoCount,
                  icon: Film,
                },
                {
                  id: 'notes',
                  label: 'Private Notes',
                  count: noteCount,
                  icon: FileText,
                },
              ] as const
            ).map((entry) => {
              const Icon = entry.icon;
              const active = activeTab === entry.id;
              return (
                <button
                  key={entry.id}
                  type="button"
                  onClick={() => handleSelectTab(entry.id)}
                  className={`w-full flex items-center justify-between px-3 py-2.5 rounded-xl text-sm transition-colors min-h-[44px] ${
                    active
                      ? 'bg-[#222834] text-slate-50 font-medium'
                      : 'text-slate-400 hover:bg-[#191D26] hover:text-slate-200'
                  }`}
                >
                  <span className="inline-flex items-center gap-2.5">
                    <Icon className="w-4 h-4" />
                    {entry.label}
                  </span>
                  <span className="text-xs tabular-nums text-slate-500">
                    {entry.count}
                  </span>
                </button>
              );
            })}
          </nav>

          {/* Bottom Settings Link */}
          <button
            type="button"
            onClick={() => handleSelectTab('settings')}
            className={`px-4 py-3 border-t border-[#262B36] text-xs flex items-center justify-between transition-colors shrink-0 min-h-[46px] ${
              activeTab === 'settings'
                ? 'bg-[#1D222D] text-slate-100'
                : 'text-slate-400 hover:text-slate-100 hover:bg-[#181C24]'
            }`}
          >
            <span className="inline-flex items-center gap-2">
              <Settings className="w-3.5 h-3.5" />
              PIN & Security Settings
            </span>
            <span className="text-[11px] text-slate-500">AES-256</span>
          </button>
        </aside>

        {/* Main Content Canvas */}
        <main className="flex-1 flex flex-col bg-[#0F1115] min-w-0 min-h-0 overflow-hidden">
          {/* Mobile sub-header when viewing a note/settings/detail */}
          {mobileDetailOpen && (
            <div className="lg:hidden h-14 px-4 border-b border-[#262B36] bg-[#13161C] flex items-center justify-between shrink-0">
              <button
                type="button"
                onClick={() => {
                  setMobileDetailOpen(false);
                  setSelectedId(null);
                  if (activeTab === 'settings') setActiveTab('all');
                }}
                className="inline-flex items-center gap-1 text-sm text-slate-300 min-h-[44px] -ml-2 px-2"
              >
                <ChevronLeft className="w-5 h-5" />
                Back
              </button>
              <button
                type="button"
                onClick={onLock}
                className="px-3 py-1.5 rounded-lg bg-[#1E2430] text-xs font-medium text-slate-100 inline-flex items-center gap-1.5"
              >
                <Lock className="w-3.5 h-3.5" />
                Close
              </button>
            </div>
          )}

          {activeTab === 'settings' ? (
            <div className="flex-1 overflow-y-auto">
              <VaultSettingsView
                vaultKey={vaultKey}
                prefsBlob={prefsBlob}
                settings={settings}
                items={items}
                onSettingsUpdated={onSettingsUpdated}
                onPinChanged={onPinChanged}
                onWipeVault={onWipeVault}
              />
            </div>
          ) : selectedItem?.type === 'note' ? (
            <div className="flex-1 flex flex-col min-h-0">
              <div className="h-14 px-5 sm:px-8 border-b border-[#262B36] flex items-center justify-between gap-4 shrink-0">
                <button
                  type="button"
                  onClick={() => {
                    setSelectedId(null);
                    setMobileDetailOpen(false);
                  }}
                  className="inline-flex items-center gap-1.5 text-xs text-slate-400 hover:text-slate-100 min-h-[36px]"
                >
                  <ChevronLeft className="w-4 h-4" />
                  All items
                </button>
                <div className="flex items-center gap-2">
                  {confirmDeleteId === selectedItem.id ? (
                    <>
                      <button
                        type="button"
                        onClick={() => void handleDeleteItem(selectedItem.id)}
                        className="px-3 py-1.5 text-xs font-medium rounded-lg bg-red-600 text-white hover:bg-red-500 whitespace-nowrap min-h-[34px]"
                      >
                        Delete
                      </button>
                      <button
                        type="button"
                        onClick={() => setConfirmDeleteId(null)}
                        className="px-2.5 py-1.5 text-xs font-medium rounded-lg text-slate-400 hover:bg-[#1E232E] whitespace-nowrap min-h-[34px]"
                      >
                        Cancel
                      </button>
                    </>
                  ) : (
                    <button
                      type="button"
                      onClick={() => setConfirmDeleteId(selectedItem.id)}
                      aria-label="Delete private note"
                      className="min-w-[36px] min-h-[36px] rounded-lg flex items-center justify-center text-slate-400 hover:text-red-400 hover:bg-red-500/10 transition-colors"
                    >
                      <Trash2 className="w-4 h-4" />
                    </button>
                  )}

                  <button
                    type="button"
                    onClick={() => void handleSaveNote()}
                    disabled={savingNote}
                    className="px-4 py-1.5 text-xs font-medium rounded-lg bg-blue-600 text-white hover:bg-blue-500 disabled:opacity-50 transition-colors whitespace-nowrap min-h-[36px]"
                  >
                    {savedNoteNotice
                      ? 'Saved'
                      : savingNote
                        ? 'Saving…'
                        : 'Save'}
                  </button>
                </div>
              </div>

              <div className="flex-1 overflow-y-auto px-5 sm:px-10 py-8">
                <div className="max-w-3xl mx-auto">
                  <p className="text-xs text-slate-500 mb-4 tabular-nums">
                    Updated {formatRelativeTime(selectedItem.updatedAt)}
                  </p>
                  <input
                    type="text"
                    value={noteTitle}
                    onChange={(e) => setNoteTitle(e.target.value)}
                    placeholder="Private title"
                    aria-label="Private note title"
                    className="w-full bg-transparent text-2xl sm:text-3xl font-semibold tracking-tight text-slate-50 placeholder:text-slate-600 focus:outline-none mb-5"
                  />
                  <textarea
                    value={noteBody}
                    onChange={(e) => setNoteBody(e.target.value)}
                    placeholder="Write private notes, passwords, or details…"
                    aria-label="Private note body"
                    className="w-full min-h-[55vh] bg-transparent text-[15px] leading-[1.7] text-slate-200 placeholder:text-slate-600 focus:outline-none resize-none"
                  />
                </div>
              </div>
            </div>
          ) : (
            <div className="flex-1 flex flex-col min-h-0">
              {/* Top canvas bar */}
              <div className="px-5 sm:px-8 py-4 border-b border-[#262B36] flex flex-col sm:flex-row sm:items-center justify-between gap-3 shrink-0">
                <div>
                  <h2 className="text-lg font-semibold text-slate-50">
                    {activeTab === 'all'
                      ? 'Pictures, Videos & Notes'
                      : activeTab === 'pictures'
                        ? 'Pictures'
                        : activeTab === 'videos'
                          ? 'Videos'
                          : 'Private Notes'}
                  </h2>
                  <p className="text-xs text-slate-400 tabular-nums mt-0.5">
                    {uploading
                      ? 'Encrypting and saving…'
                      : `${filteredItems.length} ${
                          filteredItems.length === 1 ? 'item' : 'items'
                        } encrypted on this device`}
                  </p>
                </div>

                <div className="flex items-center gap-2">
                  <div className="relative flex-1 sm:w-56">
                    <Search className="w-4 h-4 text-slate-500 absolute left-3 top-1/2 -translate-y-1/2 pointer-events-none" />
                    <input
                      type="search"
                      value={search}
                      onChange={(e) => setSearch(e.target.value)}
                      placeholder="Search vault"
                      aria-label="Search vault"
                      className="w-full h-9 pl-9 pr-3 rounded-lg bg-[#161920] border border-[#262B36] text-xs text-slate-100 placeholder:text-slate-500 focus:outline-none focus:border-blue-500"
                    />
                  </div>
                </div>
              </div>

              {/* Gallery & Dedicated Upload Targets */}
              <div className="flex-1 overflow-y-auto p-5 sm:p-8">
                {/* Primary Pictures & Videos upload cards always clear when empty or browsing media */}
                {items.length === 0 ||
                (filteredItems.length === 0 && !search.trim()) ? (
                  <div className="max-w-2xl mx-auto py-4">
                    <div className="grid grid-cols-1 sm:grid-cols-2 gap-4 mb-5">
                      <button
                        type="button"
                        onClick={() => openFilePicker(pictureInputRef.current)}
                        disabled={uploading}
                        className="group rounded-2xl border border-dashed border-[#333B4D] bg-[#161920] hover:border-blue-500/70 hover:bg-[#1A202B] transition-colors p-8 text-center flex flex-col items-center justify-center min-h-[200px]"
                      >
                        <div className="w-12 h-12 rounded-xl bg-blue-500/15 border border-blue-500/30 flex items-center justify-center mb-4">
                          <ImageIcon className="w-6 h-6 text-blue-400" />
                        </div>
                        <p className="text-base font-semibold text-slate-100 mb-1">
                          Add Pictures
                        </p>
                        <p className="text-xs text-slate-400">
                          JPG, PNG, WebP, HEIC · Encrypted locally
                        </p>
                      </button>

                      <button
                        type="button"
                        onClick={() => openFilePicker(videoInputRef.current)}
                        disabled={uploading}
                        className="group rounded-2xl border border-dashed border-[#333B4D] bg-[#161920] hover:border-blue-500/70 hover:bg-[#1A202B] transition-colors p-8 text-center flex flex-col items-center justify-center min-h-[200px]"
                      >
                        <div className="w-12 h-12 rounded-xl bg-blue-500/15 border border-blue-500/30 flex items-center justify-center mb-4">
                          <Film className="w-6 h-6 text-blue-400" />
                        </div>
                        <p className="text-base font-semibold text-slate-100 mb-1">
                          Add Videos
                        </p>
                        <p className="text-xs text-slate-400">
                          MP4, MOV, WebM · Encrypted locally
                        </p>
                      </button>
                    </div>

                    <div className="text-center">
                      <button
                        type="button"
                        onClick={() => void handleCreateNote()}
                        className="text-xs font-medium text-slate-400 hover:text-slate-100 underline underline-offset-4"
                      >
                        Or create a private note
                      </button>
                    </div>
                  </div>
                ) : filteredItems.length === 0 ? (
                  <div className="py-16 text-center">
                    <p className="text-sm text-slate-400">
                      No items match your search.
                    </p>
                  </div>
                ) : (
                  <div className="grid grid-cols-2 sm:grid-cols-3 lg:grid-cols-4 gap-4">
                    {filteredItems.map((item) => {
                      if (item.type === 'note') {
                        return (
                          <button
                            key={item.id}
                            type="button"
                            onClick={() => {
                              setSelectedId(item.id);
                              setMobileDetailOpen(true);
                            }}
                            className="aspect-square rounded-xl border border-[#262B36] bg-[#161920] hover:bg-[#1C212B] transition-colors p-4 text-left flex flex-col justify-between overflow-hidden"
                          >
                            <div>
                              <FileText className="w-4 h-4 text-blue-400 mb-2.5" />
                              <p className="text-sm font-medium text-slate-100 line-clamp-2 mb-1">
                                {item.title.trim() || 'Untitled'}
                              </p>
                              <p className="text-xs text-slate-400 line-clamp-3 leading-relaxed">
                                {item.body || 'Empty note'}
                              </p>
                            </div>
                            <p className="text-[11px] text-slate-500 tabular-nums">
                              {formatRelativeTime(item.updatedAt)}
                            </p>
                          </button>
                        );
                      }

                      return (
                        <button
                          key={item.id}
                          type="button"
                          onClick={() => setSelectedId(item.id)}
                          className="group aspect-square rounded-xl border border-[#262B36] bg-[#161920] overflow-hidden relative text-left"
                        >
                          <MediaThumbnail item={item} />
                          <div className="absolute inset-x-0 bottom-0 p-2.5 bg-gradient-to-t from-black/85 via-black/45 to-transparent">
                            <p className="text-xs font-medium text-white truncate">
                              {item.name}
                            </p>
                            <p className="text-[10px] text-slate-300 tabular-nums">
                              {formatBytes(item.size)}
                            </p>
                          </div>
                        </button>
                      );
                    })}
                  </div>
                )}
              </div>
            </div>
          )}
        </main>
      </div>

      {/* Lightbox Modal for selected picture or video */}
      {selectedItem?.type === 'file' && previewUrl && (
        <div
          className="fixed inset-0 z-50 bg-black/90 flex flex-col"
          role="dialog"
          aria-modal="true"
          aria-label={selectedItem.name}
        >
          <div className="h-14 px-4 sm:px-6 border-b border-white/10 flex items-center justify-between gap-4 shrink-0">
            <div className="min-w-0">
              <p className="text-sm font-medium text-white truncate">
                {selectedItem.name}
              </p>
              <p className="text-[11px] text-slate-400 tabular-nums">
                {formatBytes(selectedItem.size)} · {selectedItem.mimeType}
              </p>
            </div>
            <div className="flex items-center gap-2 shrink-0">
              <button
                type="button"
                onClick={() => handleDownloadFile(selectedItem)}
                className="px-3 py-1.5 rounded-lg bg-white/10 text-xs font-medium text-white hover:bg-white/20 inline-flex items-center gap-1.5 whitespace-nowrap min-h-[36px]"
              >
                <Download className="w-3.5 h-3.5" />
                Download
              </button>

              {confirmDeleteId === selectedItem.id ? (
                <>
                  <button
                    type="button"
                    onClick={() => void handleDeleteItem(selectedItem.id)}
                    className="px-3 py-1.5 rounded-lg bg-red-600 text-xs font-medium text-white hover:bg-red-500 whitespace-nowrap min-h-[36px]"
                  >
                    Delete
                  </button>
                  <button
                    type="button"
                    onClick={() => setConfirmDeleteId(null)}
                    className="px-2.5 py-1.5 rounded-lg text-xs text-slate-300 hover:bg-white/10 whitespace-nowrap min-h-[36px]"
                  >
                    Cancel
                  </button>
                </>
              ) : (
                <button
                  type="button"
                  onClick={() => setConfirmDeleteId(selectedItem.id)}
                  aria-label="Delete encrypted file"
                  className="min-w-[36px] min-h-[36px] rounded-lg flex items-center justify-center text-slate-300 hover:text-red-400 hover:bg-white/10"
                >
                  <Trash2 className="w-4 h-4" />
                </button>
              )}

              <button
                type="button"
                onClick={() => setSelectedId(null)}
                aria-label="Close preview"
                className="min-w-[36px] min-h-[36px] rounded-lg flex items-center justify-center text-slate-300 hover:text-white hover:bg-white/10"
              >
                <X className="w-5 h-5" />
              </button>
            </div>
          </div>

          <div className="flex-1 flex items-center justify-center p-4 sm:p-8 overflow-auto">
            {selectedItem.mimeType.startsWith('image/') ? (
              <img
                src={previewUrl}
                alt={selectedItem.name}
                className="max-w-full max-h-full rounded-lg object-contain"
              />
            ) : selectedItem.mimeType.startsWith('video/') ? (
              <video
                src={previewUrl}
                controls
                autoPlay
                playsInline
                className="max-w-full max-h-full rounded-lg bg-black"
              />
            ) : (
              <div className="text-center text-slate-300">
                <FileText className="w-12 h-12 mx-auto mb-3 text-slate-400" />
                <p className="text-sm mb-4">{selectedItem.name}</p>
                <button
                  type="button"
                  onClick={() => handleDownloadFile(selectedItem)}
                  className="px-4 py-2 rounded-lg bg-blue-600 text-white text-xs font-medium hover:bg-blue-500"
                >
                  Download decrypted file
                </button>
              </div>
            )}
          </div>
        </div>
      )}
    </div>
  );
}
