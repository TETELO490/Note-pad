import type { BiometricAvailability } from '../types';
import { base64ToBytes, bytesToBase64 } from './crypto';

export async function checkBiometricAvailability(): Promise<BiometricAvailability> {
  if (
    typeof window === 'undefined' ||
    typeof window.PublicKeyCredential === 'undefined' ||
    !navigator.credentials
  ) {
    return {
      status: 'unavailable',
      reason: 'This browser does not support device biometrics.',
    };
  }

  if (!window.isSecureContext) {
    return {
      status: 'unavailable',
      reason: 'Biometric lock requires a secure HTTPS connection.',
    };
  }

  try {
    const available =
      await PublicKeyCredential.isUserVerifyingPlatformAuthenticatorAvailable();
    if (!available) {
      return {
        status: 'unavailable',
        reason: 'No fingerprint or device biometric sensor detected.',
      };
    }
    return { status: 'available' };
  } catch {
    return {
      status: 'unavailable',
      reason: 'Biometric authentication is unavailable in this window.',
    };
  }
}

export async function registerBiometricCredential(): Promise<{
  ok: true;
  credentialId: string;
} | {
  ok: false;
  error: string;
}> {
  const availability = await checkBiometricAvailability();
  if (availability.status !== 'available') {
    return { ok: false, error: availability.reason };
  }

  try {
    const challenge = new Uint8Array(new ArrayBuffer(32));
    crypto.getRandomValues(challenge);
    const userId = new Uint8Array(new ArrayBuffer(16));
    crypto.getRandomValues(userId);

    const credential = (await navigator.credentials.create({
      publicKey: {
        challenge,
        rp: {
          name: 'Note pad',
          id: window.location.hostname,
        },
        user: {
          id: userId,
          name: 'device-owner',
          displayName: 'Device Owner',
        },
        pubKeyCredParams: [
          { type: 'public-key', alg: -7 }, // ES256
          { type: 'public-key', alg: -257 }, // RS256
        ],
        authenticatorSelection: {
          authenticatorAttachment: 'platform',
          userVerification: 'required',
          residentKey: 'preferred',
        },
        timeout: 60_000,
      },
    })) as PublicKeyCredential | null;

    if (!credential) {
      return { ok: false, error: 'Biometric enrollment was cancelled.' };
    }

    return {
      ok: true,
      credentialId: bytesToBase64(new Uint8Array(credential.rawId)),
    };
  } catch (err) {
    const message =
      err instanceof DOMException && err.name === 'SecurityError'
        ? 'Blocked by browser security policy in this embedded frame. Open the app in its own tab to use device biometrics.'
        : err instanceof DOMException && err.name === 'NotAllowedError'
          ? 'Biometric prompt was cancelled or denied.'
          : 'Could not register device biometrics on this device.';
    return { ok: false, error: message };
  }
}

export async function verifyBiometricCredential(
  credentialIdBase64: string
): Promise<{ ok: true } | { ok: false; error: string }> {
  try {
    const challenge = new Uint8Array(new ArrayBuffer(32));
    crypto.getRandomValues(challenge);

    const assertion = await navigator.credentials.get({
      publicKey: {
        challenge,
        allowCredentials: [
          {
            id: base64ToBytes(credentialIdBase64),
            type: 'public-key',
            transports: ['internal'],
          },
        ],
        userVerification: 'required',
        timeout: 60_000,
      },
    });

    if (!assertion) {
      return { ok: false, error: 'Verification was cancelled.' };
    }

    return { ok: true };
  } catch (err) {
    const message =
      err instanceof DOMException && err.name === 'SecurityError'
        ? 'Biometric check is blocked inside this embedded preview.'
        : err instanceof DOMException && err.name === 'NotAllowedError'
          ? 'Fingerprint verification cancelled.'
          : 'Biometric verification failed.';
    return { ok: false, error: message };
  }
}
