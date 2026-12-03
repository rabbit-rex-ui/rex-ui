import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';
import 'package:rabbit_pdv/core/security/pem.dart';
import 'package:rabbit_pdv/core/security/pkcs10_csr.dart';

/// Vetores de referência gerados FORA do Dart (Python `cryptography` 46 +
/// OpenSSL), com a chave P-256 do RFC 6979 §A.2.5 e assinatura determinística
/// (RFC 6979). `openssl req -verify` confirma o CSR de referência.
///
/// Se o builder ou o assinador desviarem de um bit, o teste quebra.
void main() {
  const dHex =
      'c9afa9d845ba75166b5c215767b1d6934e50c3db36e89b127b8a622b120f6721';

  const spkiHex =
      '3059301306072a8648ce3d020106082a8648ce3d030107034200'
      '0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29fb6'
      '7903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299';

  const csrPemReferencia =
      '-----BEGIN CERTIFICATE REQUEST-----\n'
      'MIG5MGICAQAwADBZMBMGByqGSM49AgEGCCqGSM49AwEHA0IABGD+1LolWp0xyWHr\n'
      'dMY1bWjASbiSO2H6bOZpYi5g8p+2eQP+EAi4vJmkGunpVii8ZPLxsgwtfp9Rd6PC\n'
      'lNRGIpmgADAKBggqhkjOPQQDAgNHADBEAiA9jWt2b4j/hEAeU35zLMoXOIzQxv7s\n'
      'w8QPKnH1S8PPFwIgBXfwEaj8OHyES2fy88SKHgfARXWUkm05SEUytX8SxAY=\n'
      '-----END CERTIFICATE REQUEST-----\n';

  final dominio = ECCurve_secp256r1();
  final privada = ECPrivateKey(BigInt.parse(dHex, radix: 16), dominio);

  /// Assinador igual ao do store de dev: ECDSA-SHA256 determinístico.
  Future<Uint8List> assinarDeterministico(Uint8List dados) async {
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(true, PrivateKeyParameter<ECPrivateKey>(privada));
    final sig = signer.generateSignature(dados) as ECSignature;
    return AssinaturaEcdsa.derDeRS(sig.r, sig.s);
  }

  group('Pkcs10Csr', () {
    test('gera exatamente o CSR de referência', () async {
      final pem = await Pkcs10Csr.gerarPem(
        spkiDer: _hex(spkiHex),
        assinar: assinarDeterministico,
      );
      expect(pem, csrPemReferencia);
    });

    test('assinatura confere com a chave pública', () async {
      final spki = _hex(spkiHex);
      final pem = await Pkcs10Csr.gerarPem(
        spkiDer: spki,
        assinar: assinarDeterministico,
      );
      final der = Pem.decodificarUnico('CERTIFICATE REQUEST', pem);
      final info = Pkcs10Csr.certificationRequestInfo(spki);

      // A assinatura DER é o fim do CSR: BIT STRING 0x03 0x47 0x00 + 70 bytes
      // (tamanho fixo neste vetor: a assinatura determinística tem 70 bytes).
      final sigDer = Uint8List.sublistView(der, der.length - 70);
      final seq = ASN1Parser(sigDer).nextObject() as ASN1Sequence;
      final r = (seq.elements![0] as ASN1Integer).integer!;
      final s = (seq.elements![1] as ASN1Integer).integer!;

      final publica = ECPublicKey(dominio.G * privada.d, dominio);
      final verificador = ECDSASigner(SHA256Digest())
        ..init(false, PublicKeyParameter<ECPublicKey>(publica));
      expect(verificador.verifySignature(info, ECSignature(r, s)), isTrue);
    });

    test('recusa chave que não é P-256', () {
      final p384Prefixo = _hex('3076301006072a8648ce3d020106052b81040022');
      expect(
        () => Pkcs10Csr.certificationRequestInfo(p384Prefixo),
        throwsArgumentError,
      );
      final truncada = Uint8List.sublistView(_hex(spkiHex), 0, 90);
      expect(
        () => Pkcs10Csr.certificationRequestInfo(truncada),
        throwsArgumentError,
      );
    });
  });

  group('AssinaturaEcdsa', () {
    test('bruta r‖s → DER: bit alto ganha 0x00, zeros à esquerda saem', () {
      final bruta = _hex(
        '8011111111111111111111111111111111111111111111111111111111111111'
        '00007f2222222222222222222222222222222222222222222222222222222222',
      );
      expect(
        AssinaturaEcdsa.derDeBruta(bruta),
        _hex(
          '304302210080111111111111111111111111111111111111111111111111111111'
          '11111111021e7f2222222222222222222222222222222222222222222222222222'
          '222222',
        ),
      );
    });

    test('bruta com tamanho errado é recusada', () {
      expect(
        () => AssinaturaEcdsa.derDeBruta(Uint8List(63)),
        throwsArgumentError,
      );
    });

    test('escalar nulo é recusado', () {
      expect(
        () => AssinaturaEcdsa.derDeRS(BigInt.zero, BigInt.one),
        throwsArgumentError,
      );
    });
  });

  group('Pem', () {
    test('ida e volta', () {
      final der = _hex(spkiHex);
      final pem = Pem.codificar('PUBLIC KEY', der);
      expect(Pem.decodificarUnico('PUBLIC KEY', pem), der);
    });

    test('vários blocos voltam em ordem; único exige exatamente um', () {
      final a = Uint8List.fromList([1, 2, 3]);
      final b = Uint8List.fromList([4, 5, 6]);
      final texto =
          Pem.codificar('CERTIFICATE', a) + Pem.codificar('CERTIFICATE', b);
      expect(Pem.decodificarTodos('CERTIFICATE', texto), [a, b]);
      expect(
        () => Pem.decodificarUnico('CERTIFICATE', texto),
        throwsFormatException,
      );
    });
  });
}

Uint8List _hex(String h) => Uint8List.fromList([
  for (var i = 0; i < h.length; i += 2)
    int.parse(h.substring(i, i + 2), radix: 16),
]);
