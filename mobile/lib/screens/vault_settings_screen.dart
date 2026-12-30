import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/biometric_service.dart';
import '../services/crypto_service.dart';
import '../services/storage_service.dart';

class VaultSettingsScreen extends StatefulWidget {
  final CryptoService crypto;
  final StorageService storage;
  final BiometricService biometric;
  final SecretKey vaultKey;
  final VaultPreferencesBlob prefsBlob;
  final VaultSettings settings;
  final List<VaultItem> items;
  final void Function(VaultSettings nextSettings, VaultPreferencesBlob nextBlob)
      onSettingsUpdated;
  final void Function(
    SecretKey nextKey,
    VaultPreferencesBlob nextBlob,
    VaultSettings nextSettings,
  ) onPinChanged;
  final Future<void> Function() onWipeVault;

  const VaultSettingsScreen({
    super.key,
    required this.crypto,
    required this.storage,
    required this.biometric,
    required this.vaultKey,
    required this.prefsBlob,
    required this.settings,
    required this.items,
    required this.onSettingsUpdated,
    required this.onPinChanged,
    required this.onWipeVault,
  });

  @override
  State<VaultSettingsScreen> createState() => _VaultSettingsScreenState();
}

class _VaultSettingsScreenState extends State<VaultSettingsScreen> {
  final _currentPinCtrl = TextEditingController();
  final _newPinCtrl = TextEditingController();
  final _confirmPinCtrl = TextEditingController();
  final _wipeCtrl = TextEditingController();

  int _newPinLength = 6;
  bool _pinBusy = false;
  String? _pinMessage;
  bool _pinOk = false;

  bool _bioAvailable = false;
  bool _bioBusy = false;
  String? _bioMessage;
  bool _wipeBusy = false;

  @override
  void initState() {
    super.initState();
    _checkBio();
  }

  @override
  void dispose() {
    _currentPinCtrl.dispose();
    _newPinCtrl.dispose();
    _confirmPinCtrl.dispose();
    _wipeCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkBio() async {
    final available = await widget.biometric.isAvailable();
    if (!mounted) return;
    setState(() => _bioAvailable = available);
  }

  Future<void> _persistSettings(VaultSettings next) async {
    final enc = await widget.crypto.encryptSettings(widget.vaultKey, next);
    final nextBlob = widget.prefsBlob.copyWith(
      settings: enc,
      bioGate: next.biometricEnabled,
    );
    await widget.storage.savePreferences(nextBlob);
    widget.onSettingsUpdated(next, nextBlob);
  }

  Future<void> _changePin() async {
    final cur = _currentPinCtrl.text.trim();
    final nxt = _newPinCtrl.text.trim();
    final cnf = _confirmPinCtrl.text.trim();

    if (!RegExp(r'^(\d{4}|\d{6})$').hasMatch(cur)) {
      setState(() {
        _pinOk = false;
        _pinMessage = 'Enter your current 4 or 6-digit PIN.';
      });
      return;
    }
    if (!RegExp('^\\d{$_newPinLength}\$').hasMatch(nxt)) {
      setState(() {
        _pinOk = false;
        _pinMessage = 'New PIN must be exactly $_newPinLength digits.';
      });
      return;
    }
    if (nxt != cnf) {
      setState(() {
        _pinOk = false;
        _pinMessage = 'New PIN confirmation does not match.';
      });
      return;
    }

    setState(() {
      _pinBusy = true;
      _pinMessage = null;
    });

    try {
      final verified = await widget.crypto.verifyPin(cur, widget.prefsBlob);
      if (verified == null) {
        if (!mounted) return;
        setState(() {
          _pinBusy = false;
          _pinOk = false;
          _pinMessage = 'Current PIN is incorrect.';
        });
        return;
      }

      final nextSettings = widget.settings.copyWith(
        pinUpdatedAt: DateTime.now().millisecondsSinceEpoch,
      );
      final created = await widget.crypto.createPreferences(nxt, nextSettings);
      await widget.storage.reEncryptAllItems(
        oldKey: verified,
        newKey: created.key,
        newPrefs: created.blob,
        items: widget.items,
      );
      widget.onPinChanged(created.key, created.blob, nextSettings);
      _currentPinCtrl.clear();
      _newPinCtrl.clear();
      _confirmPinCtrl.clear();
      if (!mounted) return;
      setState(() {
        _pinBusy = false;
        _pinOk = true;
        _pinMessage =
            'PIN updated and ${widget.items.length} ${widget.items.length == 1 ? 'item' : 'items'} re-encrypted.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _pinBusy = false;
        _pinOk = false;
        _pinMessage = 'Could not update PIN. Previous PIN is unchanged.';
      });
    }
  }

  Future<void> _toggleBiometric() async {
    setState(() {
      _bioBusy = true;
      _bioMessage = null;
    });

    if (widget.settings.biometricEnabled) {
      await _persistSettings(
        widget.settings.copyWith(biometricEnabled: false),
      );
      if (!mounted) return;
      setState(() {
        _bioBusy = false;
        _bioMessage = 'Biometric second lock disabled.';
      });
      return;
    }

    final res = await widget.biometric.authenticate(
      reason: 'Confirm fingerprint or Face ID to enable second lock',
    );
    if (!mounted) return;
    if (!res.ok) {
      setState(() {
        _bioBusy = false;
        _bioMessage = res.error;
      });
      return;
    }
    await _persistSettings(widget.settings.copyWith(biometricEnabled: true));
    if (!mounted) return;
    setState(() {
      _bioBusy = false;
      _bioMessage = 'Biometric second lock enabled.';
    });
  }

  Future<void> _handleWipe() async {
    if (_wipeCtrl.text.trim() != 'DELETE' || _wipeBusy) return;
    setState(() => _wipeBusy = true);
    await widget.onWipeVault();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Security settings',
          style: TextStyle(
            color: Color(0xFFF8FAFC),
            fontSize: 22,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        const Text(
          'Changes apply immediately to your encrypted local storage.',
          style: TextStyle(color: Color(0xFF94A3B8), fontSize: 13),
        ),
        const SizedBox(height: 20),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.key_outlined,
                    color: Color(0xFF60A5FA),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text(
                          'Change PIN',
                          style: TextStyle(
                            color: Color(0xFFF1F5F9),
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          'Updated ${formatRelativeTime(widget.settings.pinUpdatedAt)}',
                          style: const TextStyle(
                            color: Color(0xFF94A3B8),
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              _darkInput(
                controller: _currentPinCtrl,
                hint: 'Current PIN',
                maxLength: 6,
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: _lengthChip(6, '6-digit PIN'),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _lengthChip(4, '4-digit PIN'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _darkInput(
                controller: _newPinCtrl,
                hint: 'New $_newPinLength-digit PIN',
                maxLength: _newPinLength,
              ),
              const SizedBox(height: 10),
              _darkInput(
                controller: _confirmPinCtrl,
                hint: 'Confirm new PIN',
                maxLength: _newPinLength,
              ),
              if (_pinMessage != null) ...[
                const SizedBox(height: 10),
                Text(
                  _pinMessage!,
                  style: TextStyle(
                    color: _pinOk
                        ? const Color(0xFF34D399)
                        : const Color(0xFFF87171),
                    fontSize: 12.5,
                  ),
                ),
              ],
              const SizedBox(height: 14),
              SizedBox(
                height: 44,
                child: ElevatedButton(
                  onPressed: _pinBusy ? null : _changePin,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFF2563EB),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  child: Text(
                    _pinBusy
                        ? 'Re-encrypting items…'
                        : 'Update PIN & Re-encrypt',
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _card(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.fingerprint,
                    color: Color(0xFF60A5FA),
                    size: 20,
                  ),
                  const SizedBox(width: 10),
                  const Expanded(
                    child: Text(
                      'Fingerprint / Face ID lock',
                      style: TextStyle(
                        color: Color(0xFFF1F5F9),
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  ElevatedButton(
                    onPressed: (_bioBusy ||
                            (!widget.settings.biometricEnabled &&
                                !_bioAvailable))
                        ? null
                        : _toggleBiometric,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: widget.settings.biometricEnabled
                          ? const Color(0xFF2563EB)
                          : const Color(0xFF1D222D),
                      foregroundColor: Colors.white,
                      elevation: 0,
                    ),
                    child: Text(
                      _bioBusy
                          ? 'Working…'
                          : widget.settings.biometricEnabled
                              ? 'Disable'
                              : 'Enable',
                    ),
                  ),
                ],
              ),
              if (_bioMessage != null ||
                  (!widget.settings.biometricEnabled && !_bioAvailable)) ...[
                const SizedBox(height: 8),
                Text(
                  _bioMessage ??
                      'Biometrics not detected on this device.',
                  style: const TextStyle(
                    color: Color(0xFF94A3B8),
                    fontSize: 12,
                  ),
                ),
              ],
              const Divider(height: 28, color: Color(0xFF232833)),
              const Text(
                'Auto-lock after inactivity',
                style: TextStyle(
                  color: Color(0xFFF1F5F9),
                  fontSize: 13.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  _autoLockChip(1, '1 min'),
                  _autoLockChip(5, '5 min'),
                  _autoLockChip(15, '15 min'),
                  _autoLockChip(0, 'Manual'),
                ],
              ),
              const SizedBox(height: 14),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text(
                  'Lock when leaving app',
                  style: TextStyle(color: Color(0xFFF1F5F9), fontSize: 13.5),
                ),
                subtitle: const Text(
                  'Returns straight to normal Notes when backgrounded.',
                  style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
                ),
                value: widget.settings.lockOnBackground,
                activeColor: const Color(0xFF3B82F6),
                onChanged: (v) => _persistSettings(
                  widget.settings.copyWith(lockOnBackground: v),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            color: const Color(0x14EF4444),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0x4DEF4444)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'Erase and reset vault',
                style: TextStyle(
                  color: Color(0xFFFECACA),
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              const Text(
                'Permanently deletes all encrypted pictures, videos, notes, and your PIN. Type DELETE to confirm.',
                style: TextStyle(
                  color: Color(0xFFFCA5A5),
                  fontSize: 12.5,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _wipeCtrl,
                onChanged: (_) => setState(() {}),
                style: const TextStyle(color: Colors.white, fontSize: 14),
                decoration: InputDecoration(
                  hintText: 'Type DELETE',
                  hintStyle: const TextStyle(color: Color(0xFF64748B)),
                  filled: true,
                  fillColor: const Color(0xFF0F1115),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(10),
                    borderSide: const BorderSide(color: Color(0x4DEF4444)),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              SizedBox(
                height: 44,
                child: ElevatedButton(
                  onPressed:
                      (_wipeCtrl.text.trim() != 'DELETE' || _wipeBusy)
                          ? null
                          : _handleWipe,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: const Color(0xFFDC2626),
                    foregroundColor: Colors.white,
                    elevation: 0,
                  ),
                  child: Text(_wipeBusy ? 'Erasing…' : 'Erase vault'),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF161920),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF262B36)),
      ),
      child: child,
    );
  }

  Widget _darkInput({
    required TextEditingController controller,
    required String hint,
    required int maxLength,
  }) {
    return TextField(
      controller: controller,
      obscureText: true,
      keyboardType: TextInputType.number,
      maxLength: maxLength,
      style: const TextStyle(
        color: Color(0xFFF1F5F9),
        fontSize: 14,
        letterSpacing: 3,
      ),
      decoration: InputDecoration(
        counterText: '',
        hintText: hint,
        hintStyle: const TextStyle(
          color: Color(0xFF64748B),
          letterSpacing: 0,
        ),
        filled: true,
        fillColor: const Color(0xFF0F1115),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF2A3140)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(10),
          borderSide: const BorderSide(color: Color(0xFF2A3140)),
        ),
      ),
    );
  }

  Widget _lengthChip(int len, String label) {
    final active = _newPinLength == len;
    return GestureDetector(
      onTap: () => setState(() {
        _newPinLength = len;
        _newPinCtrl.clear();
        _confirmPinCtrl.clear();
      }),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF222834) : const Color(0xFF0F1115),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: active
                ? const Color(0xFF3B82F6)
                : const Color(0xFF262B36),
          ),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: active ? const Color(0xFFF8FAFC) : const Color(0xFF94A3B8),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }

  Widget _autoLockChip(int minutes, String label) {
    final active = widget.settings.autoLockMinutes == minutes;
    return GestureDetector(
      onTap: () => _persistSettings(
        widget.settings.copyWith(autoLockMinutes: minutes),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF222834) : const Color(0xFF0F1115),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: active
                ? const Color(0xFF3B82F6)
                : const Color(0xFF262B36),
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            color: active ? const Color(0xFFF8FAFC) : const Color(0xFF94A3B8),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
