import {
  AlertTriangle,
  ArrowLeft,
  ArrowRight,
  Fingerprint,
  Lock,
} from 'lucide-react';
import { useEffect, useState } from 'react';
import {
  checkBiometricAvailability,
  registerBiometricCredential,
} from '../lib/biometric';
import { createVaultPreferencesBlob } from '../lib/crypto';
import { saveVaultPreferences } from '../lib/storage';
import type {
  BiometricAvailability,
  PinLength,
  VaultPreferencesBlob,
  VaultSettings,
} from '../types';
import { PinPad } from './PinPad';

interface SetupFlowProps {
  onComplete: (
    blob: VaultPreferencesBlob,
    key: CryptoKey,
    settings: VaultSettings
  ) => void;
}

type SetupStep = 'create-pin' | 'confirm-pin' | 'safety';

export function SetupFlow({ onComplete }: SetupFlowProps) {
  const [step, setStep] = useState<SetupStep>('create-pin');
  const [pinLength, setPinLength] = useState<PinLength>(6);
  const [pin, setPin] = useState('');
  const [confirmPin, setConfirmPin] = useState('');
  const [pinError, setPinError] = useState<string | null>(null);

  const [acknowledgedNoRecovery, setAcknowledgedNoRecovery] = useState(false);
  const [bioAvailability, setBioAvailability] = useState<BiometricAvailability>(
    { status: 'unavailable', reason: 'Checking device support…' }
  );
  const [bioEnabled, setBioEnabled] = useState(false);
  const [bioCredentialId, setBioCredentialId] = useState<string | undefined>(
    undefined
  );
  const [bioBusy, setBioBusy] = useState(false);
  const [bioNotice, setBioNotice] = useState<string | null>(null);
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    void checkBiometricAvailability().then(setBioAvailability);
  }, []);

  const handleLengthChange = (nextLen: PinLength) => {
    setPinLength(nextLen);
    setPin('');
    setConfirmPin('');
    setPinError(null);
    if (step === 'confirm-pin') {
      setStep('create-pin');
    }
  };

  const handlePinComplete = (value: string) => {
    setPinError(null);
    setTimeout(() => {
      setPin(value);
      setStep('confirm-pin');
    }, 120);
  };

  const handleConfirmComplete = (value: string) => {
    if (value !== pin) {
      setPinError('PINs do not match. Try again.');
      setTimeout(() => {
        setConfirmPin('');
      }, 250);
      return;
    }
    setPinError(null);
    setTimeout(() => {
      setStep('safety');
    }, 120);
  };

  const handleToggleBiometric = async () => {
    if (bioEnabled) {
      setBioEnabled(false);
      setBioCredentialId(undefined);
      setBioNotice(null);
      return;
    }

    setBioBusy(true);
    setBioNotice(null);
    const res = await registerBiometricCredential();
    setBioBusy(false);

    if (res.ok) {
      setBioEnabled(true);
      setBioCredentialId(res.credentialId);
      setBioNotice('Fingerprint lock registered for this device.');
    } else {
      setBioEnabled(false);
      setBioCredentialId(undefined);
      setBioNotice(res.error);
    }
  };

  const handleSaveAndOpenVault = async () => {
    if (!acknowledgedNoRecovery || saving) return;
    setSaving(true);
    try {
      const now = Date.now();
      const settings: VaultSettings = {
        autoLockMinutes: 5,
        lockOnHidden: true,
        biometricEnabled: bioEnabled && Boolean(bioCredentialId),
        biometricCredentialId: bioCredentialId,
        createdAt: now,
        pinUpdatedAt: now,
      };
      const { blob, key } = await createVaultPreferencesBlob(pin, settings);
      await saveVaultPreferences(blob);
      onComplete(blob, key, settings);
    } finally {
      setSaving(false);
    }
  };

  return (
    <div className="min-h-screen w-full bg-[#0F1115] text-slate-100 flex flex-col">
      <div className="flex-1 flex items-center justify-center p-4 sm:p-8">
        <div className="w-full max-w-lg">
          {/* Quiet step progress */}
          <div className="flex items-center justify-between mb-8 text-xs text-slate-400">
            <span className="font-medium text-slate-200 flex items-center gap-2">
              <Lock className="w-4 h-4 text-blue-400" />
              First-time setup
            </span>
            <span className="tabular-nums">
              {step === 'create-pin'
                ? 'Step 1 of 3'
                : step === 'confirm-pin'
                  ? 'Step 2 of 3'
                  : 'Step 3 of 3'}
            </span>
          </div>

          <div className="bg-[#161920] border border-[#262B36] rounded-2xl p-6 sm:p-8">
            {step === 'create-pin' && (
              <div>
                <h1 className="text-2xl font-semibold tracking-tight text-slate-50 mb-2">
                  Create your PIN
                </h1>
                <p className="text-sm text-slate-400 leading-relaxed mb-6">
                  After saving your PIN, you will go straight to where you can
                  add pictures and videos. Once you close it, the app becomes a
                  normal notepad.
                </p>

                <div
                  className="flex items-center gap-1 p-1 bg-[#0F1115] border border-[#262B36] rounded-xl mb-6"
                  role="tablist"
                  aria-label="PIN length"
                >
                  <button
                    type="button"
                    role="tab"
                    aria-selected={pinLength === 6}
                    onClick={() => handleLengthChange(6)}
                    className={`flex-1 py-2.5 px-3 text-xs font-medium rounded-lg transition-colors whitespace-nowrap ${
                      pinLength === 6
                        ? 'bg-[#222834] text-slate-100'
                        : 'text-slate-400 hover:text-slate-200'
                    }`}
                  >
                    6-digit PIN · Stronger
                  </button>
                  <button
                    type="button"
                    role="tab"
                    aria-selected={pinLength === 4}
                    onClick={() => handleLengthChange(4)}
                    className={`flex-1 py-2.5 px-3 text-xs font-medium rounded-lg transition-colors whitespace-nowrap ${
                      pinLength === 4
                        ? 'bg-[#222834] text-slate-100'
                        : 'text-slate-400 hover:text-slate-200'
                    }`}
                  >
                    4-digit PIN · Faster
                  </button>
                </div>

                <PinPad
                  value={pin}
                  length={pinLength}
                  onChange={(v) => {
                    setPinError(null);
                    setPin(v);
                  }}
                  onComplete={handlePinComplete}
                  error={pinError}
                  label={`Choose a ${pinLength}-digit PIN`}
                />
              </div>
            )}

            {step === 'confirm-pin' && (
              <div>
                <button
                  type="button"
                  onClick={() => {
                    setPin('');
                    setConfirmPin('');
                    setPinError(null);
                    setStep('create-pin');
                  }}
                  className="inline-flex items-center gap-1.5 text-xs text-slate-400 hover:text-slate-200 mb-5 min-h-[36px]"
                >
                  <ArrowLeft className="w-3.5 h-3.5" />
                  Change PIN
                </button>

                <h1 className="text-2xl font-semibold tracking-tight text-slate-50 mb-2">
                  Confirm your PIN
                </h1>
                <p className="text-sm text-slate-400 leading-relaxed mb-6">
                  Re-enter the same {pinLength} digits to lock in your private
                  space.
                </p>

                <PinPad
                  value={confirmPin}
                  length={pinLength}
                  onChange={(v) => {
                    setPinError(null);
                    setConfirmPin(v);
                  }}
                  onComplete={handleConfirmComplete}
                  error={pinError}
                  label="Enter PIN again"
                />
              </div>
            )}

            {step === 'safety' && (
              <div>
                <button
                  type="button"
                  onClick={() => {
                    setConfirmPin('');
                    setStep('confirm-pin');
                  }}
                  className="inline-flex items-center gap-1.5 text-xs text-slate-400 hover:text-slate-200 mb-5 min-h-[36px]"
                >
                  <ArrowLeft className="w-3.5 h-3.5" />
                  Back
                </button>

                <h1 className="text-2xl font-semibold tracking-tight text-slate-50 mb-2">
                  Finish setup
                </h1>
                <p className="text-sm text-slate-400 leading-relaxed mb-6">
                  Press Save to open your vault and add pictures and videos.
                </p>

                {/* Optional fingerprint second lock */}
                <div className="border border-[#262B36] bg-[#11141B] rounded-xl p-4 mb-5">
                  <div className="flex items-start justify-between gap-4">
                    <div className="flex items-start gap-3">
                      <Fingerprint className="w-5 h-5 text-blue-400 mt-0.5 shrink-0" />
                      <div>
                        <p className="text-sm font-medium text-slate-100">
                          Fingerprint second lock
                        </p>
                        <p className="text-xs text-slate-400 mt-1 leading-relaxed">
                          Optional. Asks for device biometrics after your note
                          title unlocks the vault.
                        </p>
                      </div>
                    </div>
                    <button
                      type="button"
                      onClick={() => void handleToggleBiometric()}
                      disabled={bioBusy || bioAvailability.status !== 'available'}
                      className={`px-3 py-2 text-xs font-medium rounded-lg border transition-colors whitespace-nowrap shrink-0 min-h-[36px] ${
                        bioEnabled
                          ? 'bg-blue-600 border-blue-500 text-white hover:bg-blue-500'
                          : 'bg-[#191D26] border-[#2E3545] text-slate-200 hover:bg-[#222834] disabled:opacity-45 disabled:cursor-not-allowed'
                      }`}
                    >
                      {bioBusy ? 'Checking…' : bioEnabled ? 'Enabled' : 'Enable'}
                    </button>
                  </div>
                  {(bioNotice || bioAvailability.status !== 'available') && (
                    <p className="text-xs text-slate-400 mt-3 pt-3 border-t border-[#222733]">
                      {bioNotice ??
                        (bioAvailability.status === 'unavailable'
                          ? bioAvailability.reason
                          : '')}
                    </p>
                  )}
                </div>

                {/* No recovery warning */}
                <div className="border border-amber-500/35 bg-amber-500/10 rounded-xl p-4 mb-6">
                  <div className="flex items-start gap-3">
                    <AlertTriangle className="w-5 h-5 text-amber-400 mt-0.5 shrink-0" />
                    <div className="text-xs text-amber-100/90 leading-relaxed">
                      <p className="font-semibold text-amber-200 mb-1">
                        No PIN recovery exists
                      </p>
                      There is no reset button, email backup, or backdoor. If
                      you forget your {pinLength}-digit PIN, every encrypted
                      picture, video, and note is permanently unrecoverable.
                    </div>
                  </div>
                </div>

                <label className="flex items-start gap-3 cursor-pointer mb-6 select-none min-h-[44px]">
                  <input
                    type="checkbox"
                    checked={acknowledgedNoRecovery}
                    onChange={(e) => setAcknowledgedNoRecovery(e.target.checked)}
                    className="mt-1 h-4 w-4 rounded border-slate-600 bg-[#0F1115] accent-blue-500"
                  />
                  <span className="text-sm text-slate-300 leading-snug">
                    I understand there is no recovery if I forget my PIN.
                  </span>
                </label>

                <button
                  type="button"
                  disabled={!acknowledgedNoRecovery || saving}
                  onClick={() => void handleSaveAndOpenVault()}
                  className="w-full h-12 rounded-xl bg-blue-600 text-white text-sm font-medium hover:bg-blue-500 disabled:opacity-40 disabled:cursor-not-allowed transition-colors flex items-center justify-center gap-2"
                >
                  {saving ? 'Saving…' : 'Save & Add Pictures / Videos'}
                  {!saving && <ArrowRight className="w-4 h-4" />}
                </button>
              </div>
            )}
          </div>
        </div>
      </div>
    </div>
  );
}
