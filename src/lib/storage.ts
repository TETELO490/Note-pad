import type {
  EncryptedVaultRecord,
  PublicNote,
  VaultPreferencesBlob,
} from '../types';

const DB_NAME = 'notes_local_store';
const DB_VERSION = 1;
const STORE_NOTES = 'notes';
const STORE_META = 'sync_meta';
const STORE_ITEMS = 'cache_items';
const PREFS_KEY = 'prefs_blob';

function openDb(): Promise<IDBDatabase> {
  return new Promise((resolve, reject) => {
    const request = indexedDB.open(DB_NAME, DB_VERSION);
    request.onupgradeneeded = () => {
      const db = request.result;
      if (!db.objectStoreNames.contains(STORE_NOTES)) {
        db.createObjectStore(STORE_NOTES, { keyPath: 'id' });
      }
      if (!db.objectStoreNames.contains(STORE_META)) {
        db.createObjectStore(STORE_META);
      }
      if (!db.objectStoreNames.contains(STORE_ITEMS)) {
        db.createObjectStore(STORE_ITEMS, { keyPath: 'id' });
      }
    };
    request.onsuccess = () => resolve(request.result);
    request.onerror = () => reject(request.error);
  });
}

function getDefaultNotes(): PublicNote[] {
  const now = Date.now();
  return [
    {
      id: 'note-groceries',
      title: 'Grocery run',
      body: 'Sourdough loaf\nGreek yogurt\nWhole bean coffee\nCherry tomatoes\nOlive oil\nOat milk\nBananas and lemons\nFresh basil',
      folder: 'Personal',
      pinned: true,
      createdAt: now - 1000 * 60 * 60 * 24 * 2,
      updatedAt: now - 1000 * 60 * 42,
    },
    {
      id: 'note-meeting',
      title: 'Weekly sync notes',
      body: 'Confirm timeline for Q1 rollout\nFollow up with design on updated invoice PDF\nShare revised budget sheet before Thursday\nBook conference room for retrospective',
      folder: 'Work',
      pinned: false,
      createdAt: now - 1000 * 60 * 60 * 24 * 5,
      updatedAt: now - 1000 * 60 * 60 * 18,
    },
    {
      id: 'note-reading',
      title: 'Books to pick up',
      body: 'The Design of Everyday Things\nFour Thousand Weeks\nWorking in Public\nA Pattern Language',
      folder: 'Ideas',
      pinned: false,
      createdAt: now - 1000 * 60 * 60 * 24 * 12,
      updatedAt: now - 1000 * 60 * 60 * 24 * 4,
    },
  ];
}

export async function loadPublicNotes(): Promise<PublicNote[]> {
  const db = await openDb();
  const notes = await new Promise<PublicNote[]>((resolve, reject) => {
    const tx = db.transaction(STORE_NOTES, 'readonly');
    const req = tx.objectStore(STORE_NOTES).getAll();
    req.onsuccess = () => resolve(req.result as PublicNote[]);
    req.onerror = () => reject(req.error);
  });

  if (notes.length === 0) {
    const seedFlag = localStorage.getItem('notes_seeded_v1');
    if (!seedFlag) {
      const defaults = getDefaultNotes();
      for (const note of defaults) {
        await savePublicNote(note);
      }
      localStorage.setItem('notes_seeded_v1', '1');
      return defaults.sort((a, b) => b.updatedAt - a.updatedAt);
    }
  }

  return notes.sort((a, b) => {
    if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
    return b.updatedAt - a.updatedAt;
  });
}

export async function savePublicNote(note: PublicNote): Promise<void> {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NOTES, 'readwrite');
    tx.objectStore(STORE_NOTES).put(note);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

export async function deletePublicNote(id: string): Promise<void> {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_NOTES, 'readwrite');
    tx.objectStore(STORE_NOTES).delete(id);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

export async function loadVaultPreferences(): Promise<VaultPreferencesBlob | null> {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_META, 'readonly');
    const req = tx.objectStore(STORE_META).get(PREFS_KEY);
    req.onsuccess = () =>
      resolve((req.result as VaultPreferencesBlob | undefined) ?? null);
    req.onerror = () => reject(req.error);
  });
}

export async function saveVaultPreferences(
  blob: VaultPreferencesBlob
): Promise<void> {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_META, 'readwrite');
    tx.objectStore(STORE_META).put(blob, PREFS_KEY);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

export async function loadEncryptedVaultRecords(): Promise<
  EncryptedVaultRecord[]
> {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_ITEMS, 'readonly');
    const req = tx.objectStore(STORE_ITEMS).getAll();
    req.onsuccess = () => resolve(req.result as EncryptedVaultRecord[]);
    req.onerror = () => reject(req.error);
  });
}

export async function saveEncryptedVaultRecord(
  record: EncryptedVaultRecord
): Promise<void> {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_ITEMS, 'readwrite');
    tx.objectStore(STORE_ITEMS).put(record);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

export async function replaceAllVaultRecordsAndPrefs(
  blob: VaultPreferencesBlob,
  records: EncryptedVaultRecord[]
): Promise<void> {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction([STORE_META, STORE_ITEMS], 'readwrite');
    const metaStore = tx.objectStore(STORE_META);
    const itemsStore = tx.objectStore(STORE_ITEMS);
    itemsStore.clear();
    for (const record of records) {
      itemsStore.put(record);
    }
    metaStore.put(blob, PREFS_KEY);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

export async function deleteEncryptedVaultRecord(id: string): Promise<void> {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction(STORE_ITEMS, 'readwrite');
    tx.objectStore(STORE_ITEMS).delete(id);
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

export async function wipeVaultCompletely(): Promise<void> {
  const db = await openDb();
  return new Promise((resolve, reject) => {
    const tx = db.transaction([STORE_META, STORE_ITEMS], 'readwrite');
    tx.objectStore(STORE_META).delete(PREFS_KEY);
    tx.objectStore(STORE_ITEMS).clear();
    tx.oncomplete = () => resolve();
    tx.onerror = () => reject(tx.error);
  });
}

export function formatRelativeTime(timestamp: number): string {
  const diffSec = Math.max(0, Math.floor((Date.now() - timestamp) / 1000));
  if (diffSec < 45) return 'Just now';
  const diffMin = Math.floor(diffSec / 60);
  if (diffMin < 60) return `${diffMin}m ago`;
  const diffHr = Math.floor(diffMin / 60);
  if (diffHr < 24) return `${diffHr}h ago`;
  const diffDays = Math.floor(diffHr / 24);
  if (diffDays === 1) return 'Yesterday';
  if (diffDays < 7) return `${diffDays}d ago`;
  return new Intl.DateTimeFormat(undefined, {
    month: 'short',
    day: 'numeric',
  }).format(timestamp);
}

export function formatBytes(bytes: number): string {
  if (bytes < 1024) return `${bytes} B`;
  if (bytes < 1024 * 1024) return `${(bytes / 1024).toFixed(1)} KB`;
  if (bytes < 1024 * 1024 * 1024) {
    return `${(bytes / (1024 * 1024)).toFixed(1)} MB`;
  }
  return `${(bytes / (1024 * 1024 * 1024)).toFixed(2)} GB`;
}

export function countWords(text: string): number {
  const trimmed = text.trim();
  if (!trimmed) return 0;
  return trimmed.split(/\s+/).length;
}
