import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';

/// Bloqueo de la app con huella, rostro o el bloqueo de pantalla del móvil.
class AppLock with ChangeNotifier {
  static final AppLock instance = AppLock._();
  AppLock._();

  static const _grace = Duration(minutes: 1);
  final _storage = const FlutterSecureStorage();
  final _auth = LocalAuthentication();

  bool _loaded = false;
  bool _enabled = false;
  bool _locked = false;
  bool _asking = false;
  DateTime? _pausedAt;

  bool get loaded => _loaded;
  bool get enabled => _enabled;
  bool get locked => _locked;

  Future<void> load() async {
    try {
      _enabled = await _storage.read(key: 'app_lock') == 'on';
    } catch (_) {
      _enabled = false;
    }
    _locked = _enabled;
    _loaded = true;
    notifyListeners();
  }

  Future<bool> isAvailable() async {
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  Future<bool> _ask(String reason) async {
    if (_asking) return false;
    _asking = true;
    try {
      return await _auth.authenticate(
          localizedReason: reason, persistAcrossBackgrounding: true);
    } catch (_) {
      return false; // cancelado o sin huella ni bloqueo configurados
    } finally {
      _asking = false;
      _pausedAt = null;
    }
  }

  /// Activar y desactivar piden identificarse. Devuelve si se aplicó.
  Future<bool> setEnabled(bool on) async {
    if (!await _ask(on ? 'Activar el bloqueo de Nido' : 'Quitar el bloqueo de Nido')) {
      return false;
    }
    await _storage.write(key: 'app_lock', value: on ? 'on' : 'off');
    _enabled = on;
    _locked = false;
    notifyListeners();
    return true;
  }

  Future<void> unlock() async {
    if (await _ask('Desbloquear Nido')) release();
  }

  /// Quita el bloqueo: tras identificarse, o al salir al login con PIN.
  void release() {
    _locked = false;
    notifyListeners();
  }

  void onPaused() {
    if (!_asking) _pausedAt ??= DateTime.now();
  }

  void onResumed() {
    final since = _pausedAt;
    _pausedAt = null;
    if (_enabled && since != null && DateTime.now().difference(since) > _grace) {
      _locked = true;
      notifyListeners();
    }
  }
}
