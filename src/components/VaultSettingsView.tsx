import {
  AlertTriangle,
  Check,
  Fingerprint,
  KeyRound,
  Trash2,
} from 'lucide-react';
import { useEffect, useState } from 'react';
import {
  checkBiometricAvailability,
  registerBiometricCredential,
} from '../lib/biometric';
import {
  createVaultPreferencesBlob,
  encryptSettings,
  encryptVaultItem,
  verifyPinAndDeriveKey,
} from '../lib/crypto';
import {
  formatRelativeTime,
  replaceAllVaultRecordsAndPrefs,
  saveVaultPreferences,
} from '../lib/storage';
import type {
  AutoLockMinutes,
  BiometricAvailability,
  DecryptedVaultItem,
  PinLength,
  VaultPreferencesBlob,
  VaultSettings,
} from '../types';

interface VaultSettingsViewProps {
  vaultKey: CryptoKey;
  prefsBlob: VaultPreferencesBlob;
  settings: VaultSettings;
  items: DecryptedVaultItem[];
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

const AUTO_LOCK_OPTIONS: { value: AutoLockMinutes; label: string }[] = [
  { value: 1, label: '1 min' },
  { value: 5, label: '5 min' },
  { value: 15, label: '15 min' },
  { value: 0, label: 'Manual only' },
];

export function VaultSettingsView({
  vaultKey,
  prefsBlob,
  settings,
  items,
  onSettingsUpdated,
  onPinChanged,
  onWipeVault,
}: VaultSettingsViewProps) {
  // Change PIN form
  const [currentPin, setCurrentPin] = useState('');
  const [newPinLength, setNewPinLength] = useState<PinLength>(6);
  const [newPin, setNewPin] = useState('');
  const [confirmNewPin, setConfirmNewPin] = useState('');
  const [pinBusy, setPinBusy] = useState(false);
  const [pinMessage, setPinMessage] = useState<{
    type: 'ok' | 'err';
    text: string;
  } | null>(null);

  // Biometrics
  const [bioAvailability, setBioAvailability] = useState<BiometricAvailability>(
    { status: 'unavailable', reason: 'Checking device support…' }
  );
  const [bioBusy, setBioBusy] = useState(false);
  const [bioMessage, setBioMessage] = useState<string | null>(null);

  // Wipe confirmation
  const [wipeInput, setWipeInput] = useState('');
  const [wipeBusy, setWipeBusy] = useState(false);

  useEffect(() => {
    void checkBiometricAvailability().then(setBioAvailability);
  }, []);

  const persistSettings = async (nextSettings: VaultSettings) => {
    const encrypted = await encryptSettings(vaultKey, nextSettings);
    const nextBlob: VaultPreferencesBlob = {
      ...prefsBlob,
      settingsIv: encrypted.settingsIv,
      settingsCiphertext: encrypted.settingsCiphertext,
      bioGate: nextSettings.biometricEnabled,
      bioCredId: nextSettings.biometricCredentialId,
    };
    await saveVaultPreferences(nextBlob);
    onSettingsUpdated(nextSettings, nextBlob);
  };

  const handleChangePin = async (e: React.FormEvent) => {
    e.preventDefault();
    setPinMessage(null);

    if (!/^\d{4}$|^\d{6}$/.test(currentPin.trim())) {
      setPinMessage({ type: 'err', text: 'Enter your current 4 or 6-digit PIN.' });
      return;
    }

    const expectedRegex = newPinLength === 6 ? /^\d{6}$/ : /^\d{4}$/;
    if (!expectedRegex.test(newPin.trim())) {
      setPinMessage({
        type: 'err',
        text: `New PIN must be exactly ${newPinLength} digits.`,
      });
      return;
    }

    if (newPin !== confirmNewPin) {
      setPinMessage({ type: 'err', text: 'New PIN confirmation does not match.' });
      return;
    }

    setPinBusy(true);
    try {
      const verifiedKey = await verifyPinAndDeriveKey(currentPin, prefsBlob);
      if (!verifiedKey) {
        setPinMessage({ type: 'err', text: 'Current PIN is incorrect.' });
        return;
      }

      const nextSettings: VaultSettings = {
        ...settings,
        pinUpdatedAt: Date.now(),
      };
      const { blob: nextBlob, key: nextKey } =
        await createVaultPreferencesBlob(newPin, nextSettings);

      const reEncryptedRecords = await Promise.all(
        items.map((item) => encryptVaultItem(nextKey, item))
      );

      await replaceAllVaultRecordsAndPrefs(nextBlob, reEncryptedRecords);
      onPinChanged(nextKey, nextBlob, nextSettings);

      setCurrentPin('');
      setNewPin('');
      setConfirmNewPin('');
      setPinMessage({
        type: 'ok',
        text: `PIN updated and ${reEncryptedRecords.length} ${
          reEncryptedRecords.length === 1 ? 'item' : 'items'
        } re-encrypted.`,
      });
    } catch {
      setPinMessage({
        type: 'err',
        text: 'Could not update PIN. Your previous PIN is unchanged.',
      });
    } finally {
      setPinBusy(false);
    }
  };

  const handleToggleBiometric = async () => {
    setBioMessage(null);
    if (settings.biometricEnabled) {
      setBioBusy(true);
      try {
        await persistSettings({
          ...settings,
          biometricEnabled: false,
          biometricCredentialId: undefined,
        });
        setBioMessage('Fingerprint second lock disabled.');
      } finally {
        setBioBusy(false);
      }
      return;
    }

    setBioBusy(true);
    try {
      const res = await registerBiometricCredential();
      if (!res.ok) {
        setBioMessage(res.error);
        return;
      }
      await persistSettings({
        ...settings,
        biometricEnabled: true,
        biometricCredentialId: res.credentialId,
      });
      setBioMessage('Fingerprint second lock enabled.');
    } finally {
      setBioBusy(false);
    }
  };

  const handleAutoLockChange = (minutes: AutoLockMinutes) => {
    void persistSettings({
      ...settings,
      autoLockMinutes: minutes,
    });
  };

  const handleLockOnHiddenToggle = () => {
    void persistSettings({
      ...settings,
      lockOnHidden: !settings.lockOnHidden,
    });
  };

  const handleWipe = async () => {
    if (wipeInput.trim() !== 'DELETE' || wipeBusy) return;
    setWipeBusy(true);
    try {
      await onWipeVault();
    } finally {
      setWipeBusy(false);
    }
  };

  return (
    <div className="max-w-2xl mx-auto px-5 sm:px-8 py-8 space-y-8">
      <div>
        <h2 className="text-2xl font-semibold tracking-tight text-slate-50">
          Security settings
        </h2>
        <p className="text-sm text-slate-400 mt-1">
          Changes here apply immediately to your encrypted local storage.
        </p>
      </div>

      {/* Change PIN */}
      <section className="border border-[#262B36] bg-[#161920] rounded-2xl p-6">
        <div className="flex items-start justify-between gap-4 mb-5">
          <div className="flex items-start gap-3">
            <KeyRound className="w-5 h-5 text-blue-400 mt-0.5 shrink-0" />
            <div>
              <h3 className="text-base font-semibold text-slate-100">
                Change PIN
              </h3>
              <p className="text-xs text-slate-400 mt-0.5 tabular-nums">
                Last updated {formatRelativeTime(settings.pinUpdatedAt)} · Only
                editable inside the vault
              </p>
            </div>
          </div>
        </div>

        <form onSubmit={(e) => void handleChangePin(e)} className="space-y-4">
          <div>
            <label
              htmlFor="current-pin"
              className="block text-xs font-medium text-slate-300 mb-1.5"
            >
              Current PIN
            </label>
            <input
              id="current-pin"
              type="password"
              inputMode="numeric"
              maxLength={6}
              value={currentPin}
              onChange={(e) => setCurrentPin(e.target.value.replace(/\D/g, ''))}
              placeholder="Enter current PIN"
              className="w-full h-11 px-3.5 rounded-xl bg-[#0F1115] border border-[#2A3140] text-sm font-mono tracking-widest tabular-nums text-slate-100 placeholder:text-slate-500 placeholder:tracking-normal placeholder:font-sans focus:outline-none focus:border-blue-500"
            />
          </div>

          <div
            className="flex items-center gap-1 p-1 bg-[#0F1115] border border-[#262B36] rounded-xl"
            role="tablist"
            aria-label="New PIN length"
          >
            <button
              type="button"
              role="tab"
              aria-selected={newPinLength === 6}
              onClick={() => {
                setNewPinLength(6);
                setNewPin('');
                setConfirmNewPin('');
              }}
              className={`flex-1 py-2 text-xs font-medium rounded-lg transition-colors whitespace-nowrap ${
                newPinLength === 6
                  ? 'bg-[#222834] text-slate-100'
                  : 'text-slate-400 hover:text-slate-200'
              }`}
            >
              6-digit PIN
            </button>
            <button
              type="button"
              role="tab"
              aria-selected={newPinLength === 4}
              onClick={() => {
                setNewPinLength(4);
                setNewPin('');
                setConfirmNewPin('');
              }}
              className={`flex-1 py-2 text-xs font-medium rounded-lg transition-colors whitespace-nowrap ${
                newPinLength === 4
                  ? 'bg-[#222834] text-slate-100'
                  : 'text-slate-400 hover:text-slate-200'
              }`}
            >
              4-digit PIN
            </button>
          </div>

          <div className="grid grid-cols-1 sm:grid-cols-2 gap-3">
            <div>
              <label
                htmlFor="new-pin"
                className="block text-xs font-medium text-slate-300 mb-1.5"
              >
                New {newPinLength}-digit PIN
              </label>
              <input
                id="new-pin"
                type="password"
                inputMode="numeric"
                maxLength={newPinLength}
                value={newPin}
                onChange={(e) =>
                  setNewPin(
                    e.target.value.replace(/\D/g, '').slice(0, newPinLength)
                  )
                }
                placeholder={`${newPinLength} digits`}
                className="w-full h-11 px-3.5 rounded-xl bg-[#0F1115] border border-[#2A3140] text-sm font-mono tracking-widest tabular-nums text-slate-100 placeholder:text-slate-500 placeholder:tracking-normal placeholder:font-sans focus:outline-none focus:border-blue-500"
              />
            </div>

            <div>
              <label
                htmlFor="confirm-new-pin"
                className="block text-xs font-medium text-slate-300 mb-1.5"
              >
                Confirm new PIN
              </label>
              <input
                id="confirm-new-pin"
                type="password"
                inputMode="numeric"
                maxLength={newPinLength}
                value={confirmNewPin}
                onChange={(e) =>
                  setConfirmNewPin(
                    e.target.value.replace(/\D/g, '').slice(0, newPinLength)
                  )
                }
                placeholder="Repeat PIN"
                className="w-full h-11 px-3.5 rounded-xl bg-[#0F1115] border border-[#2A3140] text-sm font-mono tracking-widest tabular-nums text-slate-100 placeholder:text-slate-500 placeholder:tracking-normal placeholder:font-sans focus:outline-none focus:border-blue-500"
              />
            </div>
          </div>

          {pinMessage && (
            <p
              className={`text-xs flex items-center gap-1.5 ${
                pinMessage.type === 'ok' ? 'text-emerald-400' : 'text-red-400'
              }`}
              role="alert"
            >
              {pinMessage.type === 'ok' && <Check className="w-3.5 h-3.5" />}
              {pinMessage.text}
            </p>
          )}

          <button
            type="submit"
            disabled={pinBusy}
            className="px-4 py-2.5 rounded-xl bg-blue-600 text-white text-xs font-medium hover:bg-blue-500 disabled:opacity-50 transition-colors whitespace-nowrap min-h-[40px]"
          >
            {pinBusy ? 'Re-encrypting items…' : 'Update PIN and re-encrypt'}
          </button>
        </form>
      </section>

      {/* Biometric & Auto-Lock */}
      <section className="border border-[#262B36] bg-[#161920] rounded-2xl p-6 space-y-6">
        <div className="flex items-start justify-between gap-4">
          <div className="flex items-start gap-3">
            <Fingerprint className="w-5 h-5 text-blue-400 mt-0.5 shrink-0" />
            <div>
              <h3 className="text-base font-semibold text-slate-100">
                Fingerprint second lock
              </h3>
              <p className="text-xs text-slate-400 mt-0.5 leading-relaxed">
                Requires device biometrics after the note title unlocks the
                door.
              </p>
            </div>
          </div>
          <button
            type="button"
            onClick={() => void handleToggleBiometric()}
            disabled={
              bioBusy ||
              (!settings.biometricEnabled &&
                bioAvailability.status !== 'available')
            }
            className={`px-3.5 py-2 text-xs font-medium rounded-lg border transition-colors whitespace-nowrap shrink-0 min-h-[36px] ${
              settings.biometricEnabled
                ? 'bg-blue-600 border-blue-500 text-white hover:bg-blue-500'
                : 'bg-[#1D222D] border-[#2E3646] text-slate-200 hover:bg-[#252C3B] disabled:opacity-40 disabled:cursor-not-allowed'
            }`}
          >
            {bioBusy
              ? 'Working…'
              : settings.biometricEnabled
                ? 'Disable'
                : 'Enable'}
          </button>
        </div>

        {(bioMessage ||
          (!settings.biometricEnabled &&
            bioAvailability.status !== 'available')) && (
          <p className="text-xs text-slate-400 -mt-3">
            {bioMessage ??
              (bioAvailability.status === 'unavailable'
                ? bioAvailability.reason
                : '')}
          </p>
        )}

        <div className="h-px bg-[#232833]" />

        <div>
          <h3 className="text-sm font-semibold text-slate-100 mb-3">
            Auto-lock after inactivity
          </h3>
          <div className="grid grid-cols-2 sm:grid-cols-4 gap-2">
            {AUTO_LOCK_OPTIONS.map((opt) => {
              const active = settings.autoLockMinutes === opt.value;
              return (
                <button
                  key={opt.value}
                  type="button"
                  onClick={() => handleAutoLockChange(opt.value)}
                  className={`py-2.5 px-3 text-xs font-medium rounded-lg border transition-colors whitespace-nowrap ${
                    active
                      ? 'bg-[#222834] border-blue-500/70 text-slate-50'
                      : 'bg-[#0F1115] border-[#262B36] text-slate-400 hover:text-slate-200'
                  }`}
                >
                  {opt.label}
                </button>
              );
            })}
          </div>
        </div>

        <label className="flex items-center justify-between gap-4 cursor-pointer select-none min-h-[44px]">
          <div>
            <p className="text-sm font-medium text-slate-100">
              Lock immediately when tab is hidden
            </p>
            <p className="text-xs text-slate-400 mt-0.5">
              Returns straight to everyday Notes when switching apps or tabs.
            </p>
          </div>
          <input
            type="checkbox"
            checked={settings.lockOnHidden}
            onChange={handleLockOnHiddenToggle}
            className="h-5 w-5 accent-blue-500 rounded shrink-0"
          />
        </label>
      </section>

      {/* Danger Zone */}
      <section className="border border-red-500/30 bg-red-500/5 rounded-2xl p-6">
        <div className="flex items-start gap-3 mb-4">
          <AlertTriangle className="w-5 h-5 text-red-400 mt-0.5 shrink-0" />
          <div>
            <h3 className="text-base font-semibold text-red-200">
              Erase and reset vault
            </h3>
            <p className="text-xs text-red-200/75 mt-1 leading-relaxed">
              Permanently deletes all encrypted notes, files, and your PIN from
              this device. Public Notes are not affected. Type{' '}
              <span className="font-mono font-semibold text-red-200">
                DELETE
              </span>{' '}
              to confirm.
            </p>
          </div>
        </div>

        <div className="flex flex-col sm:flex-row gap-2.5">
          <input
            type="text"
            value={wipeInput}
            onChange={(e) => setWipeInput(e.target.value)}
            placeholder="Type DELETE"
            aria-label="Type DELETE to confirm erasing vault"
            className="flex-1 h-11 px-3.5 rounded-xl bg-[#0F1115] border border-red-500/30 text-sm font-mono text-slate-100 placeholder:text-slate-500 focus:outline-none focus:border-red-400"
          />
          <button
            type="button"
            onClick={() => void handleWipe()}
            disabled={wipeInput.trim() !== 'DELETE' || wipeBusy}
            className="h-11 px-4 rounded-xl bg-red-600 text-white text-xs font-medium hover:bg-red-500 disabled:opacity-35 disabled:cursor-not-allowed transition-colors inline-flex items-center justify-center gap-2 whitespace-nowrap"
          >
            <Trash2 className="w-3.5 h-3.5" />
            {wipeBusy ? 'Erasing…' : 'Erase vault'}
          </button>
        </div>
      </section>
    </div>
  );
}
