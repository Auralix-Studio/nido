import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nido/services/api_service.dart';
import 'package:nido/services/wol_service.dart';

void main() {
  test('parseMac acepta : y -, y rechaza el resto', () {
    const mac = [0, 0x11, 0x22, 0xaa, 0xbb, 0xcc];
    expect(WolService.parseMac('00:11:22:aa:bb:cc'), mac);
    expect(WolService.parseMac(' 00-11-22-AA-BB-CC '), mac);
    for (final bad in ['', '00:11:22:aa:bb', '00:11:22:aa:bb:cg', '00:11:22:aa:bb:cc:']) {
      expect(WolService.parseMac(bad), isNull, reason: bad);
    }
  });

  test('magicPacket: 6 bytes FF y la MAC 16 veces', () {
    final packet = WolService.magicPacket([0, 1, 2, 3, 4, 5]);
    expect(packet.length, 102);
    expect(packet.take(6), everyElement(0xff));
    expect(packet.sublist(96), [0, 1, 2, 3, 4, 5]);
  });

  test('el mensaje para el relé coincide con el del servidor', () {
    // Vector calculado con signWake de nido-server (features_test.go).
    expect(WolService.signedMessage('clave', 1800000000),
        'wake.1800000000.02c03ea49452848cd80f81dc5da5d6f4b08f4909cdccedfbe57da08288f626cd');
  });

  test('solo se acepta el certificado fijado y nunca para el dominio', () async {
    FlutterSecureStorage.setMockInitialValues({'server_cert': 'bueno'});
    final api = ApiService.instance;
    await api.loadSavedConfig();
    expect(api.acceptCertificate(ApiService.defaultIp, 'bueno'), isTrue);
    expect(api.acceptCertificate(ApiService.defaultIp, 'otro'), isFalse);
    expect(api.acceptCertificate(ApiService.defaultRemote, 'bueno'), isFalse);
    await api.forgetCertificate();
    expect(api.acceptCertificate(ApiService.defaultIp, 'otro'), isTrue);
    expect(api.acceptCertificate('192.168.1.99', 'otro'), isFalse);
  });
}
