import { useCallback, useEffect, useState } from 'react';
import { BiometricGate } from './components/BiometricGate';
import { NotesApp } from './components/NotesApp';
import { SetupFlow } from './components/SetupFlow';
import { VaultApp } from './components/VaultApp';
import {
  decryptSettings,
  decryptVaultItem,
  isCandidatePinTitle,
  verifyPinAndDeriveKey,
} from './lib/crypto';
import {
  deletePublicNote,
  loadEncryptedVaultRecords,
  loadPublicNotes,
  loadVaultPreferences,
  savePublicNote,
  wipeVaultCompletely,
} from './lib/storage';
import type {
  DecryptedVaultItem,
  NoteFolder,
  PublicNote,
  VaultPreferencesBlob,
  VaultSettings,
} from './types';

type AppView = 'loading' | 'setup' | 'notes' | 'biometric' | 'vault';

function sortNotes(list: PublicNote[]): PublicNote[] {
  return [...list].sort((a, b) => {
    if (a.pinned !== b.pinned) return a.pinned ? -1 : 1;
    return b.updatedAt - a.updatedAt;
  });
}

export default function App() {
  const [view, setView] = useState<AppView>('loading');
  const [notes, setNotes] = useState<PublicNote[]>([]);
  const [prefsBlob, setPrefsBlob] = useState<VaultPreferencesBlob | null>(null);

  // Decrypted vault state exists strictly in memory while unlocked
  const [vaultKey, setVaultKey] = useState<CryptoKey | null>(null);
  const [vaultSettings, setVaultSettings] = useState<VaultSettings | null>(
    null
  );
  const [vaultItems, setVaultItems] = useState<DecryptedVaultItem[]>([]);
  const [showFirstTimeHint, setShowFirstTimeHint] = useState(false);

  useEffect(() => {
    let active = true;
    const init = async () => {
      try {
        const [loadedNotes, loadedPrefs] = await Promise.all([
          loadPublicNotes(),
          loadVaultPreferences(),
        ]);
        if (!active) return;
        setNotes(loadedNotes);
        setPrefsBlob(loadedPrefs);
        setView(loadedPrefs ? 'notes' : 'setup');
      } catch {
        if (!active) return;
        setView('notes');
      }
    };
    void init();
    return () => {
      active = false;
    };
  }, []);

  const unlockVaultWithKey = useCallback(
    async (key: CryptoKey, blob: VaultPreferencesBlob) => {
      const [settings, records] = await Promise.all([
        decryptSettings(key, blob),
        loadEncryptedVaultRecords(),
      ]);
      const decryptedItems: DecryptedVaultItem[] = [];
      for (const rec of records) {
        try {
          const item = await decryptVaultItem(key, rec);
          decryptedItems.push(item);
        } catch {
          // Skip corrupted record cleanly without crashing vault
        }
      }
      setVaultKey(key);
      setVaultSettings(settings);
      setVaultItems(decryptedItems.sort((a, b) => b.updatedAt - a.updatedAt));
      setView('vault');
    },
    []
  );

  const lockVault = useCallback(() => {
    setVaultKey(null);
    setVaultSettings(null);
    setVaultItems([]);
    setShowFirstTimeHint(false);
    setView('notes');
  }, []);

  const handleSetupComplete = useCallback(
    (blob: VaultPreferencesBlob, key: CryptoKey, settings: VaultSettings) => {
      setPrefsBlob(blob);
      setVaultKey(key);
      setVaultSettings(settings);
      setVaultItems([]);
      setShowFirstTimeHint(true);
      setView('vault');
    },
    []
  );

  const handleSavePublicNote = useCallback(
    async (draft: {
      id: string | null;
      title: string;
      body: string;
      folder: NoteFolder;
      pinned: boolean;
    }): Promise<{ status: 'vault-opened' } | { status: 'saved'; id: string }> => {
      // Silent door check: only triggers when body is completely empty and title is 4 or 6 digits
      if (prefsBlob && isCandidatePinTitle(draft.title, draft.body)) {
        const derivedKey = await verifyPinAndDeriveKey(
          draft.title.trim(),
          prefsBlob
        );
        if (derivedKey) {
          if (prefsBlob.bioGate && prefsBlob.bioCredId) {
            setVaultKey(derivedKey);
            setView('biometric');
          } else {
            await unlockVaultWithKey(derivedKey, prefsBlob);
          }
          return { status: 'vault-opened' };
        }
      }

      // Wrong PIN or ordinary note: save silently with zero hint or error
      const now = Date.now();
      const existing = draft.id
        ? notes.find((n) => n.id === draft.id)
        : undefined;
      const savedNote: PublicNote = {
        id: existing?.id ?? `note-${crypto.randomUUID()}`,
        title: draft.title,
        body: draft.body,
        folder: draft.folder,
        pinned: draft.pinned,
        createdAt: existing?.createdAt ?? now,
        updatedAt: now,
      };
      await savePublicNote(savedNote);
      setNotes((prev) =>
        sortNotes([
          savedNote,
          ...prev.filter((note) => note.id !== savedNote.id),
        ])
      );
      return { status: 'saved', id: savedNote.id };
    },
    [notes, prefsBlob, unlockVaultWithKey]
  );

  const handleDeletePublicNote = useCallback(async (id: string) => {
    await deletePublicNote(id);
    setNotes((prev) => prev.filter((note) => note.id !== id));
  }, []);

  const handleTogglePin = useCallback(async (note: PublicNote) => {
    const updated: PublicNote = {
      ...note,
      pinned: !note.pinned,
      updatedAt: Date.now(),
    };
    await savePublicNote(updated);
    setNotes((prev) =>
      sortNotes(prev.map((item) => (item.id === updated.id ? updated : item)))
    );
  }, []);

  const handleBiometricVerified = useCallback(async () => {
    if (!vaultKey || !prefsBlob) {
      lockVault();
      return;
    }
    await unlockVaultWithKey(vaultKey, prefsBlob);
  }, [vaultKey, prefsBlob, unlockVaultWithKey, lockVault]);

  const handleSettingsUpdated = useCallback(
    (nextSettings: VaultSettings, nextBlob: VaultPreferencesBlob) => {
      setVaultSettings(nextSettings);
      setPrefsBlob(nextBlob);
    },
    []
  );

  const handlePinChanged = useCallback(
    (
      nextKey: CryptoKey,
      nextBlob: VaultPreferencesBlob,
      nextSettings: VaultSettings
    ) => {
      setVaultKey(nextKey);
      setPrefsBlob(nextBlob);
      setVaultSettings(nextSettings);
    },
    []
  );

  const handleWipeVault = useCallback(async () => {
    await wipeVaultCompletely();
    setVaultKey(null);
    setVaultSettings(null);
    setVaultItems([]);
    setPrefsBlob(null);
    setView('setup');
  }, []);

  if (view === 'loading') {
    return <div className="h-screen w-full bg-[#FAF9F7]" />;
  }

  if (view === 'setup') {
    return <SetupFlow onComplete={handleSetupComplete} />;
  }

  if (view === 'biometric' && prefsBlob?.bioCredId) {
    return (
      <BiometricGate
        credentialId={prefsBlob.bioCredId}
        onVerified={() => void handleBiometricVerified()}
        onCancel={lockVault}
      />
    );
  }

  if (view === 'vault' && vaultKey && prefsBlob && vaultSettings) {
    return (
      <VaultApp
        vaultKey={vaultKey}
        prefsBlob={prefsBlob}
        settings={vaultSettings}
        initialItems={vaultItems}
        showFirstTimeHint={showFirstTimeHint}
        onLock={lockVault}
        onSettingsUpdated={handleSettingsUpdated}
        onPinChanged={handlePinChanged}
        onWipeVault={handleWipeVault}
      />
    );
  }

  return (
    <NotesApp
      notes={notes}
      onSaveNote={handleSavePublicNote}
      onDeleteNote={handleDeletePublicNote}
      onTogglePin={handleTogglePin}
    />
  );
}
