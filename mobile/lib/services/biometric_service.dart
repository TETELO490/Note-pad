import 'package:local_auth/local_auth.dart';

class BiometricService {
  final LocalAuthentication _auth = LocalAuthentication();

  Future<bool> isAvailable() async {
    try {
      final supported = await _auth.isDeviceSupported();
      final canCheck = await _auth.canCheckBiometrics;
      return supported && canCheck;
    } catch (_) {
      return false;
    }
  }

  Future<({bool ok, String? error})> authenticate({
    String reason = 'Verify your identity to open your private items',
  }) async {
    try {
      final available = await isAvailable();
      if (!available) {
        return (
          ok: false,
          error: 'No fingerprint or Face ID sensor is available on this device.',
        );
      }
      final didAuth = await _auth.authenticate(
        localizedReason: reason,
        options: const AuthenticationOptions(
          biometricOnly: true,
          stickyAuth: true,
        ),
      );
      if (!didAuth) {
        return (ok: false, error: 'Verification was cancelled.');
      }
      return (ok: true, error: null);
    } catch (_) {
      return (
        ok: false,
        error: 'Biometric verification failed. Please try again.',
      );
    }
  }
}
