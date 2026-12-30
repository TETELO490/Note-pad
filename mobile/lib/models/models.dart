enum NoteFolder { personal, work, ideas }

extension NoteFolderX on NoteFolder {
  String get label {
    switch (this) {
      case NoteFolder.personal:
        return 'Personal';
      case NoteFolder.work:
        return 'Work';
      case NoteFolder.ideas:
        return 'Ideas';
    }
  }

  static NoteFolder fromString(String? value) {
    switch (value) {
      case 'Work':
        return NoteFolder.work;
      case 'Ideas':
        return NoteFolder.ideas;
      default:
        return NoteFolder.personal;
    }
  }
}

class PublicNote {
  final String id;
  final String title;
  final String body;
  final NoteFolder folder;
  final bool pinned;
  final int createdAt;
  final int updatedAt;

  const PublicNote({
    required this.id,
    required this.title,
    required this.body,
    required this.folder,
    required this.pinned,
    required this.createdAt,
    required this.updatedAt,
  });

  PublicNote copyWith({
    String? id,
    String? title,
    String? body,
    NoteFolder? folder,
    bool? pinned,
    int? createdAt,
    int? updatedAt,
  }) {
    return PublicNote(
      id: id ?? this.id,
      title: title ?? this.title,
      body: body ?? this.body,
      folder: folder ?? this.folder,
      pinned: pinned ?? this.pinned,
      createdAt: createdAt ?? this.createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'title': title,
        'body': body,
        'folder': folder.label,
        'pinned': pinned,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory PublicNote.fromJson(Map<String, dynamic> json) => PublicNote(
        id: json['id'] as String? ?? '',
        title: json['title'] as String? ?? '',
        body: json['body'] as String? ?? '',
        folder: NoteFolderX.fromString(json['folder'] as String?),
        pinned: json['pinned'] as bool? ?? false,
        createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
        updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
      );
}

class VaultSettings {
  final int autoLockMinutes; // 0 = manual only
  final bool lockOnBackground;
  final bool biometricEnabled;
  final int createdAt;
  final int pinUpdatedAt;

  const VaultSettings({
    required this.autoLockMinutes,
    required this.lockOnBackground,
    required this.biometricEnabled,
    required this.createdAt,
    required this.pinUpdatedAt,
  });

  VaultSettings copyWith({
    int? autoLockMinutes,
    bool? lockOnBackground,
    bool? biometricEnabled,
    int? createdAt,
    int? pinUpdatedAt,
  }) {
    return VaultSettings(
      autoLockMinutes: autoLockMinutes ?? this.autoLockMinutes,
      lockOnBackground: lockOnBackground ?? this.lockOnBackground,
      biometricEnabled: biometricEnabled ?? this.biometricEnabled,
      createdAt: createdAt ?? this.createdAt,
      pinUpdatedAt: pinUpdatedAt ?? this.pinUpdatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'autoLockMinutes': autoLockMinutes,
        'lockOnBackground': lockOnBackground,
        'biometricEnabled': biometricEnabled,
        'createdAt': createdAt,
        'pinUpdatedAt': pinUpdatedAt,
      };

  factory VaultSettings.fromJson(Map<String, dynamic> json) => VaultSettings(
        autoLockMinutes: (json['autoLockMinutes'] as num?)?.toInt() ?? 5,
        lockOnBackground: json['lockOnBackground'] as bool? ?? true,
        biometricEnabled: json['biometricEnabled'] as bool? ?? false,
        createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
        pinUpdatedAt: (json['pinUpdatedAt'] as num?)?.toInt() ?? 0,
      );
}

class VaultPreferencesBlob {
  final int v;
  final String salt; // base64
  final String verifier; // base64 concatenated SecretBox
  final String settings; // base64 concatenated SecretBox
  final bool bioGate;

  const VaultPreferencesBlob({
    required this.v,
    required this.salt,
    required this.verifier,
    required this.settings,
    required this.bioGate,
  });

  VaultPreferencesBlob copyWith({
    String? settings,
    bool? bioGate,
  }) {
    return VaultPreferencesBlob(
      v: v,
      salt: salt,
      verifier: verifier,
      settings: settings ?? this.settings,
      bioGate: bioGate ?? this.bioGate,
    );
  }

  Map<String, dynamic> toJson() => {
        'v': v,
        'salt': salt,
        'verifier': verifier,
        'settings': settings,
        'bioGate': bioGate,
      };

  factory VaultPreferencesBlob.fromJson(Map<String, dynamic> json) =>
      VaultPreferencesBlob(
        v: (json['v'] as num?)?.toInt() ?? 1,
        salt: json['salt'] as String,
        verifier: json['verifier'] as String,
        settings: json['settings'] as String,
        bioGate: json['bioGate'] as bool? ?? false,
      );
}

enum VaultItemType { note, picture, video }

class VaultItem {
  final String id;
  final VaultItemType type;
  final String title; // note title or original filename
  final String body; // note text
  final String mimeType;
  final int sizeBytes;
  final int createdAt;
  final int updatedAt;

  const VaultItem({
    required this.id,
    required this.type,
    required this.title,
    required this.body,
    required this.mimeType,
    required this.sizeBytes,
    required this.createdAt,
    required this.updatedAt,
  });

  VaultItem copyWith({
    String? title,
    String? body,
    int? updatedAt,
  }) {
    return VaultItem(
      id: id,
      type: type,
      title: title ?? this.title,
      body: body ?? this.body,
      mimeType: mimeType,
      sizeBytes: sizeBytes,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toJson() => {
        'type': type.name,
        'title': title,
        'body': body,
        'mimeType': mimeType,
        'sizeBytes': sizeBytes,
        'createdAt': createdAt,
        'updatedAt': updatedAt,
      };

  factory VaultItem.fromJson(String id, Map<String, dynamic> json) {
    final typeName = json['type'] as String? ?? 'note';
    final itemType = typeName == 'picture'
        ? VaultItemType.picture
        : typeName == 'video'
            ? VaultItemType.video
            : VaultItemType.note;
    return VaultItem(
      id: id,
      type: itemType,
      title: json['title'] as String? ?? '',
      body: json['body'] as String? ?? '',
      mimeType: json['mimeType'] as String? ?? '',
      sizeBytes: (json['sizeBytes'] as num?)?.toInt() ?? 0,
      createdAt: (json['createdAt'] as num?)?.toInt() ?? 0,
      updatedAt: (json['updatedAt'] as num?)?.toInt() ?? 0,
    );
  }
}

class EncryptedVaultIndexEntry {
  final String id;
  final String metaBox; // base64 concatenated AES-GCM SecretBox

  const EncryptedVaultIndexEntry({
    required this.id,
    required this.metaBox,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'metaBox': metaBox,
      };

  factory EncryptedVaultIndexEntry.fromJson(Map<String, dynamic> json) =>
      EncryptedVaultIndexEntry(
        id: json['id'] as String,
        metaBox: json['metaBox'] as String,
      );
}

String formatRelativeTime(int timestampMs) {
  final diffSec =
      ((DateTime.now().millisecondsSinceEpoch - timestampMs) ~/ 1000).clamp(0, 1 << 31);
  if (diffSec < 45) return 'Just now';
  final diffMin = diffSec ~/ 60;
  if (diffMin < 60) return '${diffMin}m ago';
  final diffHr = diffMin ~/ 60;
  if (diffHr < 24) return '${diffHr}h ago';
  final diffDays = diffHr ~/ 24;
  if (diffDays == 1) return 'Yesterday';
  if (diffDays < 7) return '${diffDays}d ago';
  final dt = DateTime.fromMillisecondsSinceEpoch(timestampMs);
  return '${dt.day}/${dt.month}/${dt.year}';
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
  if (bytes < 1024 * 1024 * 1024) {
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }
  return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
}

int countWords(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return 0;
  return trimmed.split(RegExp(r'\s+')).length;
}
