import 'package:cryptography/cryptography.dart';
import 'package:flutter/material.dart';

import '../models/models.dart';
import '../services/biometric_service.dart';
import '../services/crypto_service.dart';
import '../services/storage_service.dart';
import '../widgets/pin_pad.dart';

class SetupScreen extends StatefulWidget {
  final CryptoService crypto;
  final StorageService storage;
  final BiometricService biometric;
  final void Function(
    VaultPreferencesBlob blob,
    SecretKey key,
    VaultSettings settings,
  ) onComplete;

  const SetupScreen({
    super.key,
    required this.crypto,
    required this.storage,
    required this.biometric,
    required this.onComplete,
  });

  @override
  State<SetupScreen> createState() => _SetupScreenState();
}

enum _SetupStep { createPin, confirmPin, safety }

class _SetupScreenState extends State<SetupScreen> {
  _SetupStep _step = _SetupStep.createPin;
  int _pinLength = 6;
  String _pin = '';
  String _confirmPin = '';
  String? _pinError;

  bool _bioAvailable = false;
  bool _bioEnabled = false;
  bool _bioBusy = false;
  String? _bioMessage;
  bool _acknowledged = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _checkBiometric();
  }

  Future<void> _checkBiometric() async {
    final available = await widget.biometric.isAvailable();
    if (!mounted) return;
    setState(() => _bioAvailable = available);
  }

  void _setPinLength(int len) {
    setState(() {
      _pinLength = len;
      _pin = '';
      _confirmPin = '';
      _pinError = null;
      _step = _SetupStep.createPin;
    });
  }

  void _handlePinComplete(String value) {
    Future.delayed(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      setState(() {
        _pin = value;
        _pinError = null;
        _step = _SetupStep.confirmPin;
      });
    });
  }

  void _handleConfirmComplete(String value) {
    if (value != _pin) {
      setState(() => _pinError = 'PINs do not match. Try again.');
      Future.delayed(const Duration(milliseconds: 280), () {
        if (!mounted) return;
        setState(() => _confirmPin = '');
      });
      return;
    }
    Future.delayed(const Duration(milliseconds: 120), () {
      if (!mounted) return;
      setState(() {
        _pinError = null;
        _step = _SetupStep.safety;
      });
    });
  }

  Future<void> _toggleBiometric() async {
    if (_bioEnabled) {
      setState(() {
        _bioEnabled = false;
        _bioMessage = null;
      });
      return;
    }
    setState(() {
      _bioBusy = true;
      _bioMessage = null;
    });
    final res = await widget.biometric.authenticate(
      reason: 'Confirm fingerprint or Face ID for second lock',
    );
    if (!mounted) return;
    setState(() {
      _bioBusy = false;
      _bioEnabled = res.ok;
      _bioMessage =
          res.ok ? 'Biometric second lock enabled.' : res.error;
    });
  }

  Future<void> _saveAndOpenVault() async {
    if (!_acknowledged || _saving) return;
    setState(() => _saving = true);
    final now = DateTime.now().millisecondsSinceEpoch;
    final settings = VaultSettings(
      autoLockMinutes: 5,
      lockOnBackground: true,
      biometricEnabled: _bioEnabled,
      createdAt: now,
      pinUpdatedAt: now,
    );
    final created = await widget.crypto.createPreferences(_pin, settings);
    await widget.storage.savePreferences(created.blob);
    if (!mounted) return;
    widget.onComplete(created.blob, created.key, settings);
  }

  @override
  Widget build(BuildContext context) {
    final stepNum = _step == _SetupStep.createPin
        ? '1'
        : _step == _SetupStep.confirmPin
            ? '2'
            : '3';

    return Scaffold(
      backgroundColor: const Color(0xFF0F1115),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 460),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.lock_outline,
                            size: 16,
                            color: Color(0xFF60A5FA),
                          ),
                          SizedBox(width: 8),
                          Text(
                            'First-time setup',
                            style: TextStyle(
                              color: Color(0xFFE2E8F0),
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ],
                      ),
                      Text(
                        'Step $stepNum of 3',
                        style: const TextStyle(
                          color: Color(0xFF94A3B8),
                          fontSize: 12,
                          fontFeatures: [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(24),
                    decoration: BoxDecoration(
                      color: const Color(0xFF161920),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: const Color(0xFF262B36)),
                    ),
                    child: _step == _SetupStep.createPin
                        ? Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              const Text(
                                'Create your PIN',
                                style: TextStyle(
                                  color: Color(0xFFF8FAFC),
                                  fontSize: 22,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              const SizedBox(height: 8),
                              const Text(
                                'After saving your PIN, you will go straight to where you can add pictures and videos. Once you close it, the app becomes a normal notepad.',
                                style: TextStyle(
                                  color: Color(0xFF94A3B8),
                                  fontSize: 13.5,
                                  height: 1.45,
                                ),
                              ),
                              const SizedBox(height: 20),
                              Container(
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF0F1115),
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(
                                    color: const Color(0xFF262B36),
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: _lengthTab(6, '6-digit · Stronger'),
                                    ),
                                    Expanded(
                                      child: _lengthTab(4, '4-digit · Faster'),
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 24),
                              PinPad(
                                value: _pin,
                                length: _pinLength,
                                error: _pinError,
                                label: 'Choose a $_pinLength-digit PIN',
                                onChanged: (v) => setState(() {
                                  _pinError = null;
                                  _pin = v;
                                }),
                                onComplete: _handlePinComplete,
                              ),
                            ],
                          )
                        : _step == _SetupStep.confirmPin
                            ? Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () => setState(() {
                                        _pin = '';
                                        _confirmPin = '';
                                        _pinError = null;
                                        _step = _SetupStep.createPin;
                                      }),
                                      icon: const Icon(
                                        Icons.arrow_back,
                                        size: 16,
                                      ),
                                      label: const Text('Change PIN'),
                                      style: TextButton.styleFrom(
                                        foregroundColor:
                                            const Color(0xFF94A3B8),
                                        padding: EdgeInsets.zero,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Confirm your PIN',
                                    style: TextStyle(
                                      color: Color(0xFFF8FAFC),
                                      fontSize: 22,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  Text(
                                    'Re-enter the same $_pinLength digits to lock in your private space.',
                                    style: const TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 24),
                                  PinPad(
                                    value: _confirmPin,
                                    length: _pinLength,
                                    error: _pinError,
                                    label: 'Enter PIN again',
                                    onChanged: (v) => setState(() {
                                      _pinError = null;
                                      _confirmPin = v;
                                    }),
                                    onComplete: _handleConfirmComplete,
                                  ),
                                ],
                              )
                            : Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Align(
                                    alignment: Alignment.centerLeft,
                                    child: TextButton.icon(
                                      onPressed: () => setState(() {
                                        _confirmPin = '';
                                        _step = _SetupStep.confirmPin;
                                      }),
                                      icon: const Icon(
                                        Icons.arrow_back,
                                        size: 16,
                                      ),
                                      label: const Text('Back'),
                                      style: TextButton.styleFrom(
                                        foregroundColor:
                                            const Color(0xFF94A3B8),
                                        padding: EdgeInsets.zero,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Finish setup',
                                    style: TextStyle(
                                      color: Color(0xFFF8FAFC),
                                      fontSize: 22,
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                  const SizedBox(height: 8),
                                  const Text(
                                    'Press Save to open your vault and add pictures and videos.',
                                    style: TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 13.5,
                                    ),
                                  ),
                                  const SizedBox(height: 20),
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFF11141B),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: const Color(0xFF262B36),
                                      ),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Row(
                                          children: [
                                            const Icon(
                                              Icons.fingerprint,
                                              color: Color(0xFF60A5FA),
                                              size: 22,
                                            ),
                                            const SizedBox(width: 12),
                                            const Expanded(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    'Fingerprint / Face ID lock',
                                                    style: TextStyle(
                                                      color: Color(0xFFF1F5F9),
                                                      fontSize: 13.5,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                                  ),
                                                  SizedBox(height: 2),
                                                  Text(
                                                    'Optional second lock after your PIN note.',
                                                    style: TextStyle(
                                                      color: Color(0xFF94A3B8),
                                                      fontSize: 12,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            ElevatedButton(
                                              onPressed:
                                                  (_bioBusy || !_bioAvailable)
                                                      ? null
                                                      : _toggleBiometric,
                                              style: ElevatedButton.styleFrom(
                                                backgroundColor: _bioEnabled
                                                    ? const Color(0xFF2563EB)
                                                    : const Color(0xFF1D222D),
                                                foregroundColor: Colors.white,
                                                elevation: 0,
                                                padding:
                                                    const EdgeInsets.symmetric(
                                                  horizontal: 12,
                                                  vertical: 8,
                                                ),
                                                textStyle: const TextStyle(
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w600,
                                                ),
                                              ),
                                              child: Text(
                                                _bioBusy
                                                    ? 'Checking…'
                                                    : _bioEnabled
                                                        ? 'Enabled'
                                                        : 'Enable',
                                              ),
                                            ),
                                          ],
                                        ),
                                        if (_bioMessage != null ||
                                            !_bioAvailable) ...[
                                          const SizedBox(height: 8),
                                          Text(
                                            _bioMessage ??
                                                'Biometrics not detected on this device.',
                                            style: const TextStyle(
                                              color: Color(0xFF94A3B8),
                                              fontSize: 11.5,
                                            ),
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  Container(
                                    padding: const EdgeInsets.all(14),
                                    decoration: BoxDecoration(
                                      color: const Color(0x1AF59E0B),
                                      borderRadius: BorderRadius.circular(12),
                                      border: Border.all(
                                        color: const Color(0x55F59E0B),
                                      ),
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        const Icon(
                                          Icons.warning_amber_rounded,
                                          color: Color(0xFFFBBF24),
                                          size: 20,
                                        ),
                                        const SizedBox(width: 10),
                                        Expanded(
                                          child: Text(
                                            'No PIN recovery exists. If you forget your $_pinLength-digit PIN, all encrypted pictures, videos, and notes are permanently gone.',
                                            style: const TextStyle(
                                              color: Color(0xFFFDE68A),
                                              fontSize: 12.5,
                                              height: 1.4,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  InkWell(
                                    borderRadius: BorderRadius.circular(8),
                                    onTap: () => setState(
                                      () => _acknowledged = !_acknowledged,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 4,
                                      ),
                                      child: Row(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.center,
                                        children: [
                                          Checkbox(
                                            value: _acknowledged,
                                            onChanged: (v) => setState(
                                              () => _acknowledged = v ?? false,
                                            ),
                                            activeColor:
                                                const Color(0xFF2563EB),
                                          ),
                                          const Expanded(
                                            child: Text(
                                              'I understand there is no recovery if I forget my PIN.',
                                              style: TextStyle(
                                                color: Color(0xFFCBD5E1),
                                                fontSize: 13,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  SizedBox(
                                    height: 48,
                                    child: ElevatedButton(
                                      onPressed: (!_acknowledged || _saving)
                                          ? null
                                          : _saveAndOpenVault,
                                      style: ElevatedButton.styleFrom(
                                        backgroundColor:
                                            const Color(0xFF2563EB),
                                        foregroundColor: Colors.white,
                                        disabledBackgroundColor:
                                            const Color(0xFF1E293B),
                                        shape: RoundedRectangleBorder(
                                          borderRadius:
                                              BorderRadius.circular(12),
                                        ),
                                        elevation: 0,
                                      ),
                                      child: Text(
                                        _saving
                                            ? 'Saving…'
                                            : 'Save & Add Pictures / Videos',
                                        style: const TextStyle(
                                          fontSize: 14,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _lengthTab(int len, String label) {
    final active = _pinLength == len;
    return GestureDetector(
      onTap: () => _setPinLength(len),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: active ? const Color(0xFF222834) : Colors.transparent,
          borderRadius: BorderRadius.circular(9),
        ),
        alignment: Alignment.center,
        child: Text(
          label,
          style: TextStyle(
            color: active ? const Color(0xFFF1F5F9) : const Color(0xFF94A3B8),
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    );
  }
}
