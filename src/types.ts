export type NoteFolder = 'Personal' | 'Work' | 'Ideas';

export interface PublicNote {
  id: string;
  title: string;
  body: string;
  folder: NoteFolder;
  pinned: boolean;
  createdAt: number;
  updatedAt: number;
}

export type PinLength = 4 | 6;

export type AutoLockMinutes = 1 | 5 | 15 | 0; // 0 = while open

export interface VaultPreferencesBlob {
  v: 1;
  salt: string; // base64
  verifierIv: string; // base64
  verifierCiphertext: string; // base64
  // Encrypted JSON containing biometric credential ID & auto-lock preferences
  settingsIv: string;
  settingsCiphertext: string;
  // Unencrypted boolean flag only so the biometric gate knows to prompt after PIN unlocks
  bioGate: boolean;
  bioCredId?: string;
}

export interface VaultSettings {
  autoLockMinutes: AutoLockMinutes;
  lockOnHidden: boolean;
  biometricEnabled: boolean;
  biometricCredentialId?: string;
  createdAt: number;
  pinUpdatedAt: number;
}

export interface EncryptedVaultRecord {
  id: string;
  v?: 2;
  // v2 format: encrypted JSON metadata + optional raw encrypted binary bytes
  metaIv?: string;
  metaCiphertext?: string;
  dataIv?: string;
  dataCiphertext?: ArrayBuffer;
  // legacy v1 format
  iv?: string;
  ciphertext?: string;
}

export type VaultItemType = 'note' | 'file';

export interface DecryptedVaultNote {
  id: string;
  type: 'note';
  title: string;
  body: string;
  createdAt: number;
  updatedAt: number;
}

export interface DecryptedVaultFile {
  id: string;
  type: 'file';
  name: string;
  mimeType: string;
  size: number;
  data: Uint8Array<ArrayBuffer>;
  createdAt: number;
  updatedAt: number;
}

export type DecryptedVaultItem = DecryptedVaultNote | DecryptedVaultFile;

export interface SerializedVaultPayload {
  type: VaultItemType;
  title?: string;
  body?: string;
  name?: string;
  mimeType?: string;
  size?: number;
  dataBase64?: string;
  createdAt: number;
  updatedAt: number;
}

export type BiometricAvailability =
  | { status: 'available' }
  | { status: 'unavailable'; reason: string };
