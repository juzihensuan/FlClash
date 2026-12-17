import 'dart:typed_data';

import 'package:fl_clash/features/workspace/services/warp_service.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _hexToBytes(String hex) {
  final out = Uint8List(hex.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(hex.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}

String _bytesToHex(Uint8List bytes) {
  return bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}

void main() {
  group('warp_service', () {
    test('matches RFC 7748 Section 6.1 X25519 test vector', () {
      final alicePriv = _hexToBytes(
        '77076d0a7318a57d3c16c17251b26645df4c2f87ebc0992ab177fba51db92c2a',
      );
      final base = Uint8List(32)..[0] = 9;
      final alicePub = x25519ScalarMult(alicePriv, base);
      expect(
        _bytesToHex(alicePub),
        '8520f0098930a754748b7ddcb43ef75a0dbf3a0d26381af4eba4a98eaa9b4e6a',
      );

      final bobPriv = _hexToBytes(
        '5dab087e624a8a4b79e17f8b83800ee66f3bb1292618b6fd1c2f8b27ff88e0eb',
      );
      final shared = x25519ScalarMult(bobPriv, alicePub);
      expect(
        _bytesToHex(shared),
        '4a5d9d5ba4ce2de1728e3bf480350f25e07e21c947d19e3376f09b3c1e161742',
      );
    });

    test('decodes reserved bytes from base64 client_id', () {
      expect(reservedFromClientId('AQID'), [1, 2, 3]);
      expect(reservedFromClientId(''), isNull);
    });

    test('splits IPv4, IPv6, and host-only WARP endpoints', () {
      expect(splitWarpEndpoint('engage.cloudflareclient.com:2408'), (
        host: 'engage.cloudflareclient.com',
        port: 2408,
      ));
      expect(splitWarpEndpoint('[2606:4700:d0::a29f:c001]:2408'), (
        host: '2606:4700:d0::a29f:c001',
        port: 2408,
      ));
      expect(splitWarpEndpoint('engage.cloudflareclient.com'), (
        host: 'engage.cloudflareclient.com',
        port: 2408,
      ));
    });
  });
}
