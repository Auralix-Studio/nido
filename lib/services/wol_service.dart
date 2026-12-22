import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';

/// Enciende el servidor por la red local con un "magic packet" (Wake-on-LAN).
class WolService {
  static List<int>? parseMac(String mac) {
    final clean = mac.trim();
    if (!RegExp(r'^([0-9a-fA-F]{2}[:-]){5}[0-9a-fA-F]{2}$').hasMatch(clean)) return null;
    return [
      for (final part in clean.split(RegExp('[:-]'))) int.parse(part, radix: 16)
    ];
  }

  static Uint8List magicPacket(List<int> mac) => Uint8List.fromList([
        ...List.filled(6, 0xff),
        for (int i = 0; i < 16; i++) ...mac,
      ]);

  /// Mensaje firmado para el relé; mismo formato que wake_relay.go.
  static String signedMessage(String key, int timestamp) {
    final mac = Hmac(sha256, utf8.encode(key))
        .convert(utf8.encode('wake.$timestamp'));
    return 'wake.$timestamp.$mac';
  }

  /// Pide al relé de casa, a través de ntfy, que encienda el servidor.
  static Future<bool> wakeRemote(String url, String key) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final request = await client.postUrl(Uri.parse(url));
      request.write(signedMessage(
          key, DateTime.now().millisecondsSinceEpoch ~/ 1000));
      final response =
          await request.close().timeout(const Duration(seconds: 10));
      await response.drain<void>();
      return response.statusCode == 200;
    } catch (_) {
      return false;
    } finally {
      client.close(force: true);
    }
  }

  /// Devuelve false si no se pudo enviar. Que se envíe no garantiza que el
  /// equipo encienda: depende de su BIOS y de su tarjeta de red.
  static Future<bool> wake(String mac, {String? serverIp}) async {
    final parsed = parseMac(mac);
    if (parsed == null) return false;
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      final packet = magicPacket(parsed);
      final octets = (serverIp ?? '').split('.');
      final targets = [
        InternetAddress('255.255.255.255'),
        if (octets.length == 4)
          InternetAddress('${octets.take(3).join('.')}.255'),
      ];
      int sent = 0;
      for (int i = 0; i < 3; i++) {
        for (final target in targets) {
          sent += socket.send(packet, target, 9);
          sent += socket.send(packet, target, 7);
        }
        await Future.delayed(const Duration(milliseconds: 100));
      }
      return sent > 0;
    } catch (_) {
      return false;
    } finally {
      socket?.close();
    }
  }
}
