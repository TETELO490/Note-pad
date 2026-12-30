import type {
  DecryptedVaultItem,
  EncryptedVaultRecord,
  SerializedVaultPayload,
  VaultPreferencesBlob,
  VaultSettings,
} from '../types';

const PBKDF2_ITERATIONS = 250_000;
const VERIFIER_PLAINTEXT = 'notes-local-verifier-v1';

export function isCandidatePinTitle(title: string, body: string): boolean {
  if (body.trim().length > 0) {
    return false;
  }
  const trimmed = title.trim();
  return /^\d{4}$|^\d{6}$/.test(trimmed);
}

export function generateSalt(): Uint8Array<ArrayBuffer> {
  const salt = new Uint8Array(new ArrayBuffer(16));
  crypto.getRandomValues(salt);
  return salt;
}

function generateIv(): Uint8Array<ArrayBuffer> {
  const iv = new Uint8Array(new ArrayBuffer(12));
  crypto.getRandomValues(iv);
  return iv;
}

export function bytesToBase64(bytes: Uint8Array): string {
  const chunkSize = 0x8000;
  let binary = '';
  for (let i = 0; i < bytes.length; i += chunkSize) {
    const slice = bytes.subarray(i, i + chunkSize);
    binary += String.fromCharCode(...slice);
  }
  return btoa(binary);
}

export function base64ToBytes(base64: string): Uint8Array<ArrayBuffer> {
  const binary = atob(base64);
  const buffer = new ArrayBuffer(binary.length);
  const bytes = new Uint8Array(buffer);
  for (let i = 0; i < binary.length; i++) {
    bytes[i] = binary.charCodeAt(i);
  }
  return bytes;
}

const textEncoder = new TextEncoder();
const textDecoder = new TextDecoder();

export async function deriveKeyFromPin(
  pin: string,
  salt: Uint8Array<ArrayBuffer>
): Promise<CryptoKey> {
  const encodedPin = textEncoder.encode(pin);
  const baseKey = await crypto.subtle.importKey(
    'raw',
    encodedPin,
    'PBKDF2',
    false,
    ['deriveKey']
  );

  return crypto.subtle.deriveKey(
    {
      name: 'PBKDF2',
      salt,
      iterations: PBKDF2_ITERATIONS,
      hash: 'SHA-256',
    },
    baseKey,
    {
      name: 'AES-GCM',
      length: 256,
    },
    false,
    ['encrypt', 'decrypt']
  );
}

export async function encryptBytes(
  key: CryptoKey,
  plaintext: Uint8Array<ArrayBuffer>
): Promise<{ iv: string; ciphertext: string }> {
  const iv = generateIv();
  const encrypted = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv },
    key,
    plaintext
  );
  return {
    iv: bytesToBase64(iv),
    ciphertext: bytesToBase64(new Uint8Array(encrypted)),
  };
}

export async function decryptBytes(
  key: CryptoKey,
  ivBase64: string,
  ciphertextBase64: string
): Promise<Uint8Array<ArrayBuffer>> {
  const iv = base64ToBytes(ivBase64);
  const ciphertext = base64ToBytes(ciphertextBase64);
  const decrypted = await crypto.subtle.decrypt(
    { name: 'AES-GCM', iv },
    key,
    ciphertext
  );
  return new Uint8Array(decrypted);
}

function stringToBytes(str: string): Uint8Array<ArrayBuffer> {
  const raw = textEncoder.encode(str);
  const buf = new ArrayBuffer(raw.byteLength);
  const out = new Uint8Array(buf);
  out.set(raw);
  return out;
}

export async function createVaultPreferencesBlob(
  pin: string,
  settings: VaultSettings
): Promise<{ blob: VaultPreferencesBlob; key: CryptoKey }> {
  const salt = generateSalt();
  const key = await deriveKeyFromPin(pin, salt);
  const verifier = await encryptBytes(key, stringToBytes(VERIFIER_PLAINTEXT));
  const encryptedSettings = await encryptBytes(
    key,
    stringToBytes(JSON.stringify(settings))
  );

  const blob: VaultPreferencesBlob = {
    v: 1,
    salt: bytesToBase64(salt),
    verifierIv: verifier.iv,
    verifierCiphertext: verifier.ciphertext,
    settingsIv: encryptedSettings.iv,
    settingsCiphertext: encryptedSettings.ciphertext,
    bioGate: settings.biometricEnabled,
    bioCredId: settings.biometricCredentialId,
  };

  return { blob, key };
}

export async function verifyPinAndDeriveKey(
  pin: string,
  blob: VaultPreferencesBlob
): Promise<CryptoKey | null> {
  try {
    const salt = base64ToBytes(blob.salt);
    const key = await deriveKeyFromPin(pin, salt);
    const decrypted = await decryptBytes(
      key,
      blob.verifierIv,
      blob.verifierCiphertext
    );
    const text = textDecoder.decode(decrypted);
    if (text === VERIFIER_PLAINTEXT) {
      return key;
    }
    return null;
  } catch {
    return null;
  }
}

export async function encryptSettings(
  key: CryptoKey,
  settings: VaultSettings
): Promise<{ settingsIv: string; settingsCiphertext: string }> {
  const res = await encryptBytes(key, stringToBytes(JSON.stringify(settings)));
  return {
    settingsIv: res.iv,
    settingsCiphertext: res.ciphertext,
  };
}

export async function decryptSettings(
  key: CryptoKey,
  blob: VaultPreferencesBlob
): Promise<VaultSettings> {
  const decrypted = await decryptBytes(
    key,
    blob.settingsIv,
    blob.settingsCiphertext
  );
  return JSON.parse(textDecoder.decode(decrypted)) as VaultSettings;
}

export async function encryptVaultItem(
  key: CryptoKey,
  item: DecryptedVaultItem
): Promise<EncryptedVaultRecord> {
  if (item.type === 'note') {
    const metaPayload: SerializedVaultPayload = {
      type: 'note',
      title: item.title,
      body: item.body,
      createdAt: item.createdAt,
      updatedAt: item.updatedAt,
    };
    const metaEnc = await encryptBytes(
      key,
      stringToBytes(JSON.stringify(metaPayload))
    );
    return {
      id: item.id,
      v: 2,
      metaIv: metaEnc.iv,
      metaCiphertext: metaEnc.ciphertext,
    };
  }

  const metaPayload: SerializedVaultPayload = {
    type: 'file',
    name: item.name,
    mimeType: item.mimeType,
    size: item.size,
    createdAt: item.createdAt,
    updatedAt: item.updatedAt,
  };
  const metaEnc = await encryptBytes(
    key,
    stringToBytes(JSON.stringify(metaPayload))
  );
  const dataIv = generateIv();
  const dataCiphertext = await crypto.subtle.encrypt(
    { name: 'AES-GCM', iv: dataIv },
    key,
    item.data
  );

  return {
    id: item.id,
    v: 2,
    metaIv: metaEnc.iv,
    metaCiphertext: metaEnc.ciphertext,
    dataIv: bytesToBase64(dataIv),
    dataCiphertext,
  };
}

export async function decryptVaultItem(
  key: CryptoKey,
  record: EncryptedVaultRecord
): Promise<DecryptedVaultItem> {
  if (record.v === 2 && record.metaIv && record.metaCiphertext) {
    const metaBytes = await decryptBytes(
      key,
      record.metaIv,
      record.metaCiphertext
    );
    const payload = JSON.parse(
      textDecoder.decode(metaBytes)
    ) as SerializedVaultPayload;

    if (payload.type === 'note') {
      return {
        id: record.id,
        type: 'note',
        title: payload.title ?? '',
        body: payload.body ?? '',
        createdAt: payload.createdAt,
        updatedAt: payload.updatedAt,
      };
    }

    let bytes = new Uint8Array(new ArrayBuffer(0));
    if (record.dataIv && record.dataCiphertext) {
      const dataIv = base64ToBytes(record.dataIv);
      const plainBuf = await crypto.subtle.decrypt(
        { name: 'AES-GCM', iv: dataIv },
        key,
        record.dataCiphertext
      );
      bytes = new Uint8Array(plainBuf);
    }

    return {
      id: record.id,
      type: 'file',
      name: payload.name ?? 'file',
      mimeType: payload.mimeType ?? 'application/octet-stream',
      size: payload.size ?? bytes.byteLength,
      data: bytes,
      createdAt: payload.createdAt,
      updatedAt: payload.updatedAt,
    };
  }

  // Legacy v1 compatibility
  if (!record.iv || !record.ciphertext) {
    throw new Error('Invalid encrypted record');
  }
  const decrypted = await decryptBytes(key, record.iv, record.ciphertext);
  const payload = JSON.parse(
    textDecoder.decode(decrypted)
  ) as SerializedVaultPayload;

  if (payload.type === 'note') {
    return {
      id: record.id,
      type: 'note',
      title: payload.title ?? '',
      body: payload.body ?? '',
      createdAt: payload.createdAt,
      updatedAt: payload.updatedAt,
    };
  }

  return {
    id: record.id,
    type: 'file',
    name: payload.name ?? 'file',
    mimeType: payload.mimeType ?? 'application/octet-stream',
    size: payload.size ?? 0,
    data: base64ToBytes(payload.dataBase64 ?? ''),
    createdAt: payload.createdAt,
    updatedAt: payload.updatedAt,
  };
}
