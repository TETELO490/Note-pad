import { Fingerprint, Lock } from 'lucide-react';
import { useState } from 'react';
import { verifyBiometricCredential } from '../lib/biometric';

interface BiometricGateProps {
  credentialId: string;
  onVerified: () => void;
  onCancel: () => void;
}

export function BiometricGate({
  credentialId,
  onVerified,
  onCancel,
}: BiometricGateProps) {
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);

  const handleVerify = async () => {
    setBusy(true);
    setError(null);
    const res = await verifyBiometricCredential(credentialId);
    setBusy(false);

    if (res.ok) {
      onVerified();
    } else {
      setError(res.error);
    }
  };

  return (
    <div className="min-h-screen w-full bg-[#0F1115] text-slate-100 flex items-center justify-center p-4">
      <div className="w-full max-w-sm bg-[#161920] border border-[#262B36] rounded-2xl p-8 text-center">
        <div className="w-14 h-14 mx-auto rounded-2xl bg-[#1D2330] border border-[#2E3646] flex items-center justify-center mb-5">
          <Fingerprint className="w-7 h-7 text-blue-400" />
        </div>

        <h1 className="text-xl font-semibold tracking-tight text-slate-50 mb-2">
          Confirm fingerprint
        </h1>
        <p className="text-sm text-slate-400 leading-relaxed mb-6">
          Second lock is enabled. Verify with your device biometric sensor to
          decrypt and open your items.
        </p>

        {error && (
          <p className="text-xs text-amber-400 mb-4 leading-relaxed" role="alert">
            {error}
          </p>
        )}

        <div className="space-y-2.5">
          <button
            type="button"
            onClick={() => void handleVerify()}
            disabled={busy}
            className="w-full h-12 rounded-xl bg-blue-600 text-white text-sm font-medium hover:bg-blue-500 disabled:opacity-50 transition-colors flex items-center justify-center gap-2"
          >
            <Fingerprint className="w-4 h-4" />
            {busy ? 'Waiting for sensor…' : 'Verify identity'}
          </button>

          <button
            type="button"
            onClick={onCancel}
            className="w-full h-11 rounded-xl border border-[#262B36] text-slate-300 text-sm font-medium hover:bg-[#1E232D] transition-colors flex items-center justify-center gap-2"
          >
            <Lock className="w-3.5 h-3.5" />
            Return to Note pad
          </button>
        </div>
      </div>
    </div>
  );
}
