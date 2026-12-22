import 'dart:io';
import 'dart:typed_data';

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
