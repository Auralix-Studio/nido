import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Cliente del servidor Nido (HTTPS con certificado auto-firmado en LAN o dominio remoto).
class ApiService {
  static final ApiService instance = ApiService._();
  ApiService._();

  static const int defaultPort = 8443;
  static const int discoveryPort = 8444;
  static const String defaultIp = '192.168.1.6';
  static const String defaultRemote = 'nido.aurx.pro';

  final _storage = const FlutterSecureStorage();
  late final HttpClient _http = HttpClient()
    ..badCertificateCallback = ((cert, host, port) =>
        acceptCertificate(host, sha256.convert(cert.der).toString()))
    ..connectionTimeout = const Duration(seconds: 4)
    // Menor que el keep-alive del servidor (30 s): nunca se reutiliza una
    // conexión que el servidor ya cerró.
    ..idleTimeout = const Duration(seconds: 10);

  String? _ip = defaultIp;
  int _port = defaultPort;
  String? _token;
  String? _mac;
  String? _wakeUrl;
  String? _wakeKey;
  bool _wakeSynced = false;

  /// Huella del certificado del servidor, fijada en el primer login correcto.
  String? _pinnedCert;
  String? _seenCert;

  /// Dominio para entrar desde fuera de casa (p. ej. nido.aurx.pro).
  String? _remote = defaultRemote;
  bool _useRemote = false;

  /// Se invoca cuando el servidor rechaza el token (sesión caducada).
  void Function()? onUnauthorized;

  String? get ip => _ip;
  int get port => _port;
  String? get mac => _mac;

  /// Datos para pedir el encendido desde fuera de casa, si está configurado.
  ({String url, String key})? get remoteWake =>
      _wakeUrl == null || _wakeKey == null
          ? null
          : (url: _wakeUrl!, key: _wakeKey!);
  String? get pinnedCertificate => _pinnedCert;
  String? get remoteHost => _remote;
  bool get usingRemote => _useRemote;
  bool get hasConfig => _ip != null || _remote != null;

  /// Dirección en uso, para mostrarla en pantalla.
  String get address =>
      _useRemote || _ip == null ? '$_remote' : '$_ip:$_port';
  String get _base =>
      _useRemote || _ip == null ? 'https://$_remote' : 'https://$_ip:$_port';
  bool get _hasAlternative => _ip != null && _remote != null;
  bool get hasToken => _token != null;

  Future<bool> loadSavedConfig() async {
    final savedIp = await _storage.read(key: 'server_ip');
    final savedRemote = await _storage.read(key: 'remote_host');
    _ip = (savedIp == null || savedIp.isEmpty) ? defaultIp : savedIp;
    _port = int.tryParse(await _storage.read(key: 'server_port') ?? '') ??
        defaultPort;
    _token = await _storage.read(key: 'jwt_token');
    _remote = (savedRemote == null || savedRemote.isEmpty)
        ? defaultRemote
        : savedRemote;
    _mac = await _storage.read(key: 'server_mac');
    _wakeUrl = await _storage.read(key: 'wake_url');
    _wakeKey = await _storage.read(key: 'wake_key');
    _pinnedCert = await _storage.read(key: 'server_cert');
    return hasConfig;
  }

  /// El certificado auto-firmado solo vale en la red local y, tras el primer
  /// login, solo si es el mismo: así otro equipo que tome la IP del servidor
  /// no puede hacerse pasar por él. El dominio externo necesita uno válido.
  bool acceptCertificate(String host, String fingerprint) {
    if (host == _remote || host != _ip) return false;
    if (_pinnedCert != null) return fingerprint == _pinnedCert;
    _seenCert = fingerprint;
    return true;
  }

  /// Olvida el certificado fijado (p. ej. tras reinstalar el servidor).
  Future<void> forgetCertificate() async {
    _pinnedCert = null;
    _seenCert = null;
    await _storage.delete(key: 'server_cert');
  }

  Future<void> saveMac(String? mac) async {
    _mac = (mac == null || mac.isEmpty) ? null : mac;
    await _storage.write(key: 'server_mac', value: _mac);
  }

  /// Guarda en el móvil los datos del encendido remoto, una vez por arranque:
  /// harán falta justo cuando el servidor no responda.
  Future<void> syncWakeConfig() async {
    if (_wakeSynced) return;
    final result = await get('/wake/config');
    if (!result.success) return;
    _wakeSynced = true;
    final url = '${result.data['url'] ?? ''}', key = '${result.data['key'] ?? ''}';
    final usable = url.startsWith('https://') && key.isNotEmpty;
    _wakeUrl = usable ? url : null;
    _wakeKey = usable ? key : null;
    await _storage.write(key: 'wake_url', value: _wakeUrl);
    await _storage.write(key: 'wake_key', value: _wakeKey);
  }

  Future<String> _deviceName() async {
    try {
      final name = await const MethodChannel('dev.auralix.nido/device')
          .invokeMethod<String>('name');
      if (name != null) return name;
    } catch (_) {
      // Solo Android lo implementa.
    }
    return Platform.operatingSystem;
  }

  /// Comprueba el servidor y, si no está en la IP guardada, lo busca en la
  /// red local: el router puede haberle dado otra.
  Future<bool> findServer() async {
    final reachable = await isServerReachable();
    if (reachable && !_useRemote) return true;
    final found = await discoverServer();
    if (found == null || (found.ip == _ip && found.port == _port)) {
      return reachable;
    }
    final (oldIp, oldPort) = (_ip, _port);
    await configure(found.ip, found.port);
    if (await isServerReachable() && !_useRemote) return true;
    await configure(oldIp, oldPort);
    _useRemote = reachable;
    return reachable;
  }

  Future<void> configure(String? ip, int port, {String? remote}) async {
    _ip = (ip == null || ip.isEmpty) ? null : ip;
    _port = port;
    _remote = remote == null
        ? (_remote ?? defaultRemote)
        : (remote.isEmpty ? null : remote);
    _useRemote = false;
    await _storage.write(key: 'server_ip', value: _ip);
    await _storage.write(key: 'server_port', value: port.toString());
    await _storage.write(key: 'remote_host', value: _remote);
  }

  /// Busca el servidor en la red local por broadcast UDP.
  Future<({String ip, int port})?> discoverServer() async {
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final found = Completer<({String ip, int port})?>();
      socket.listen((event) {
        if (event != RawSocketEvent.read) return;
        final datagram = socket!.receive();
        if (datagram == null) return;
        final message = utf8.decode(datagram.data, allowMalformed: true);
        final prefix = message.startsWith('NIDO_HERE:')
            ? 'NIDO_HERE:'
            : message.startsWith('AURAHOME_HERE:')
                ? 'AURAHOME_HERE:'
                : null;
        if (prefix == null) return;
        final parts = message.substring(prefix.length).split(':');
        final port = int.tryParse(parts.length > 1 ? parts[1] : '');
        final ip = parts[0].isEmpty ? datagram.address.address : parts[0];
        if (port != null && !found.isCompleted) {
          found.complete((ip: ip, port: port));
        }
      });
      socket.send(utf8.encode('NIDO_DISCOVER'),
          InternetAddress('255.255.255.255'), discoveryPort);
      return await found.future
          .timeout(const Duration(seconds: 3), onTimeout: () => null);
    } catch (_) {
      return null;
    } finally {
      socket?.close();
    }
  }

  Future<ApiResult> _send(String method, String path,
      {Map<String, dynamic>? body,
      bool auth = true,
      int timeout = 12,
      bool retry = true}) async {
    if (!hasConfig) {
      return const ApiResult(success: false, message: 'server_not_configured');
    }
    try {
      final request = await _http
          .openUrl(method, Uri.parse('$_base$path'))
          .timeout(Duration(seconds: timeout));
      request.headers.contentType = ContentType.json;
      if (auth && _token != null) {
        request.headers.set(HttpHeaders.authorizationHeader, 'Bearer $_token');
      }
      if (body != null) request.add(utf8.encode(jsonEncode(body)));
      final response =
          await request.close().timeout(Duration(seconds: timeout));
      final text = await response.transform(utf8.decoder).join();
      final dynamic data = text.isEmpty ? null : jsonDecode(text);

      if (response.statusCode >= 200 && response.statusCode < 300) {
        return ApiResult(success: true, data: data);
      }
      if (response.statusCode == 401 && auth) {
        await _clearSession();
        onUnauthorized?.call();
      }
      final detail = data is Map ? data['detail'] : null;
      return ApiResult(
        success: false,
        message: detail is String ? detail : 'server_error',
        statusCode: response.statusCode,
      );
    } on TimeoutException {
      if (retry && _hasAlternative) {
        _useRemote = !_useRemote;
        return _send(method, path,
            body: body, auth: auth, timeout: timeout, retry: false);
      }
      return const ApiResult(success: false, message: 'timeout');
    } on SocketException {
      // Sin conexión por esta vía: probar la otra (casa <-> fuera de casa).
      // No se llegó a enviar nada, así que repetir es seguro.
      if (retry && _hasAlternative) {
        _useRemote = !_useRemote;
        return _send(method, path,
            body: body, auth: auth, timeout: timeout, retry: false);
      }
      return const ApiResult(success: false, message: 'server_unreachable');
    } on HttpException catch (e) {
      // Conexión cortada a medias: las lecturas se pueden repetir sin riesgo.
      if (retry && method == 'GET') {
        return _send(method, path, auth: auth, timeout: timeout, retry: false);
      }
      return ApiResult(success: false, message: e.message);
    } on HandshakeException {
      // Se rechazó el certificado antes de enviar nada.
      if (retry && _hasAlternative) {
        _useRemote = !_useRemote;
        return _send(method, path,
            body: body, auth: auth, timeout: timeout, retry: false);
      }
      return const ApiResult(success: false, message: 'certificate_rejected');
    } catch (e) {
      return ApiResult(success: false, message: e.toString());
    }
  }

  Future<ApiResult> get(String path, {int timeout = 12}) =>
      _send('GET', path, timeout: timeout);
  Future<ApiResult> post(String path,
          [Map<String, dynamic>? body, int timeout = 12]) =>
      _send('POST', path, body: body, timeout: timeout);
  Future<ApiResult> patch(String path, Map<String, dynamic> body) =>
      _send('PATCH', path, body: body);
  Future<ApiResult> put(String path, Map<String, dynamic> body) =>
      _send('PUT', path, body: body);
  Future<ApiResult> delete(String path) => _send('DELETE', path);

  Future<ApiResult> login(String pin) async {
    final result =
        await _send('POST', '/auth/login',
            body: {'pin': pin, 'device': await _deviceName()}, auth: false);
    if (result.success) {
      _token = result.data['token'] as String?;
      await _storage.write(key: 'jwt_token', value: _token);
      if (!_useRemote && _pinnedCert == null && _seenCert != null) {
        _pinnedCert = _seenCert;
        await _storage.write(key: 'server_cert', value: _pinnedCert);
      }
    }
    return result;
  }

  /// Comprueba el servidor empezando por la red local.
  Future<bool> isServerReachable() async {
    _useRemote = false;
    final result = await _send('GET', '/ping', auth: false, timeout: 6);
    final service = result.data?['service'];
    return result.success && (service == 'nido' || service == 'aura-home');
  }

  /// Cierra la sesión también en el servidor, si responde.
  Future<void> logout() async {
    if (_token != null) {
      await _send('POST', '/auth/logout', timeout: 3, retry: false);
    }
    await _clearSession();
  }

  Future<void> _clearSession() async {
    _token = null;
    await _storage.delete(key: 'jwt_token');
  }

  Future<void> resetApp() async {
    _token = null;
    _mac = null;
    _wakeUrl = null;
    _wakeKey = null;
    _wakeSynced = false;
    _pinnedCert = null;
    _seenCert = null;
    _ip = defaultIp;
    _remote = defaultRemote;
    _useRemote = false;
    _port = defaultPort;
    await _storage.deleteAll();
  }
}

class ApiResult {
  final bool success;
  final dynamic data;
  final String? message;
  final int? statusCode;
  const ApiResult(
      {required this.success, this.data, this.message, this.statusCode});
}
