import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/security/certificado_x509.dart';
import 'package:rabbit_pdv/core/security/pem.dart';
import 'package:rabbit_pdv/core/security/terminal_certificate_store.dart';

import 'certificados_de_teste.dart';

void main() {
  final spkiLeaf = _hex(spkiLeafHex);

  group('CertificadoX509', () {
    test('lê série, validade (UTCTime) e chave do leaf', () {
      final c = CertificadoX509.doPem(leafPem);
      expect(c.serialHex, 'abcdef0123456789');
      expect(c.naoAntes, DateTime.utc(2026, 11, 24, 12));
      expect(c.naoDepois, DateTime.utc(2027, 11, 24, 12));
      expect(c.spkiDer, spkiLeaf);
    });

    test('lê notAfter em GeneralizedTime (>= 2050)', () {
      final c = CertificadoX509.doPem(leaf2050Pem);
      expect(c.naoDepois, DateTime.utc(2051, 1, 2, 3, 4, 5));
    });

    test('emissor do leaf = titular da intermediária', () {
      final leaf = CertificadoX509.doPem(leafPem);
      final inter = CertificadoX509.doPem(intermediariaPem);
      expect(leaf.emissorDer, inter.titularDer);
    });

    test('vários blocos em ordem; nenhum bloco é erro', () {
      final todos = CertificadoX509.todosDoPem(intermediariaPem + raizPem);
      expect(todos, hasLength(2));
      expect(
        () => CertificadoX509.todosDoPem('sem certificado'),
        throwsFormatException,
      );
    });

    test('DER truncado, com sobra ou adulterado é recusado', () {
      final der = Pem.decodificarUnico('CERTIFICATE', leafPem);

      final truncado = Uint8List.sublistView(der, 0, der.length - 1);
      expect(() => CertificadoX509.doDer(truncado), throwsFormatException);

      final comSobra = Uint8List.fromList([...der, 0x00]);
      expect(() => CertificadoX509.doDer(comSobra), throwsFormatException);

      // Troca a tag do serialNumber (INTEGER → OCTET STRING). No leaf de
      // teste o serialNumber fica no offset 13 (`openssl asn1parse`).
      final adulterado = Uint8List.fromList(der);
      expect(adulterado[13], 0x02);
      adulterado[13] = 0x04;
      expect(() => CertificadoX509.doDer(adulterado), throwsFormatException);
    });
  });

  group('TerminalCertificado', () {
    test('validar aceita leaf da nossa chave emitido pela intermediária', () {
      final c = TerminalCertificado.validar(
        certPem: leafPem,
        caChainPem: intermediariaPem,
        spkiEsperada: spkiLeaf,
      );
      expect(c.validoAte, DateTime.utc(2027, 11, 24, 12));
      expect(
        Pem.decodificarTodos('CERTIFICATE', c.cadeiaCompletaPem),
        hasLength(2),
      );
    });

    test('validar recusa certificado de outra chave', () {
      expect(
        () => TerminalCertificado.validar(
          certPem: outroPem,
          caChainPem: intermediariaPem,
          spkiEsperada: spkiLeaf,
        ),
        throwsA(isA<CertificadoInvalido>()),
      );
    });

    test('recusa cadeia que não emitiu o leaf', () {
      expect(
        () => TerminalCertificado.ler(certPem: leafPem, caChainPem: raizPem),
        throwsA(isA<CertificadoInvalido>()),
      );
    });

    test('recusa leaf com dois blocos ou cadeia vazia', () {
      expect(
        () => TerminalCertificado.ler(
          certPem: leafPem + leafPem,
          caChainPem: intermediariaPem,
        ),
        throwsA(isA<CertificadoInvalido>()),
      );
      expect(
        () => TerminalCertificado.ler(certPem: leafPem, caChainPem: ''),
        throwsA(isA<CertificadoInvalido>()),
      );
    });
  });

  group('TerminalCertificateStore', () {
    setUp(() => FlutterSecureStorage.setMockInitialValues({}));

    test('salvar → carregar devolve o mesmo certificado', () async {
      final c = TerminalCertificado.ler(
        certPem: leafPem,
        caChainPem: intermediariaPem,
      );
      await TerminalCertificateStore().salvar(c);

      final novo = TerminalCertificateStore();
      final lido = await novo.carregar();
      expect(lido, isNotNull);
      expect(lido!.certPem, leafPem);
      expect(lido.caChainPem, intermediariaPem);
      expect(novo.atual, same(lido));
    });

    test('sem certificado: carregar devolve null', () async {
      expect(await TerminalCertificateStore().carregar(), isNull);
    });

    test('limpar remove do armazenamento e do cache', () async {
      final store = TerminalCertificateStore();
      await store.salvar(
        TerminalCertificado.ler(certPem: leafPem, caChainPem: intermediariaPem),
      );
      await store.limpar();
      expect(store.atual, isNull);
      expect(await TerminalCertificateStore().carregar(), isNull);
    });

    test('registro corrompido falha fechado, sem apagar', () async {
      FlutterSecureStorage.setMockInitialValues({
        'terminal_certificate': '{"certPem": 1}',
      });
      await expectLater(
        TerminalCertificateStore().carregar,
        throwsA(isA<CertificadoInvalido>()),
      );
      expect(
        await const FlutterSecureStorage().read(key: 'terminal_certificate'),
        isNotNull,
      );
    });
  });
}

Uint8List _hex(String h) => Uint8List.fromList([
  for (var i = 0; i < h.length; i += 2)
    int.parse(h.substring(i, i + 2), radix: 16),
]);
