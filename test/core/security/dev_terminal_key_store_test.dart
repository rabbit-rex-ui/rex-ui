import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/asn1.dart';
import 'package:pointycastle/export.dart';
import 'package:rabbit_pdv/core/security/dev_terminal_key_store.dart';
import 'package:rabbit_pdv/core/security/pem.dart';
import 'package:rabbit_pdv/core/security/pkcs10_csr.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  final dominio = ECCurve_secp256r1();
  late DevTerminalKeyStore store;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    store = DevTerminalKeyStore();
  });

  /// Reconstrói a pública a partir do SPKI P-256 (prefixo de 27 bytes + X‖Y).
  ECPublicKey publicaDoSpki(Uint8List spki) {
    BigInt big(Uint8List b) =>
        b.fold<BigInt>(BigInt.zero, (v, e) => (v << 8) | BigInt.from(e));
    final x = big(Uint8List.sublistView(spki, 27, 59));
    final y = big(Uint8List.sublistView(spki, 59, 91));
    return ECPublicKey(dominio.curve.createPoint(x, y), dominio);
  }

  bool confere(ECPublicKey pub, Uint8List dados, Uint8List sigDer) {
    final seq = ASN1Parser(sigDer).nextObject() as ASN1Sequence;
    final r = (seq.elements![0] as ASN1Integer).integer!;
    final s = (seq.elements![1] as ASN1Integer).integer!;
    final v = ECDSASigner(SHA256Digest())
      ..init(false, PublicKeyParameter<ECPublicKey>(pub));
    return v.verifySignature(dados, ECSignature(r, s));
  }

  test('sem par: consulta não existe e operações falham fechado', () async {
    expect(await store.hasKeyPair(), isFalse);
    await expectLater(store.publicKeySpkiDer, throwsStateError);
    await expectLater(store.gerarCsrPem, throwsStateError);
    await expectLater(() => store.sign(Uint8List(1)), throwsStateError);
  });

  test('gerarNovoPar cria par P-256 e fingerprint em hex minúsculo', () async {
    await store.gerarNovoPar();
    expect(await store.hasKeyPair(), isTrue);

    final spki = await store.publicKeySpkiDer();
    expect(spki.length, 91);

    final fp = await store.publicKeyFingerprint();
    expect(fp, matches(RegExp(r'^[0-9a-f]{64}$')));
    final esperado = SHA256Digest()
        .process(spki)
        .map((b) => b.toRadixString(16).padLeft(2, '0'))
        .join();
    expect(fp, esperado);
  });

  test('gerarNovoPar sempre troca a chave (D1)', () async {
    await store.gerarNovoPar();
    final antes = await store.publicKeyFingerprint();
    await store.gerarNovoPar();
    expect(await store.publicKeyFingerprint(), isNot(antes));
  });

  test('sign é determinístico e confere com a pública', () async {
    await store.gerarNovoPar();
    final dados = Uint8List.fromList(utf8.encode('rabbit'));
    final a = await store.sign(dados);
    final b = await store.sign(dados);
    expect(a, b); // RFC 6979: mesma chave + mesma mensagem = mesma assinatura
    final pub = publicaDoSpki(await store.publicKeySpkiDer());
    expect(confere(pub, dados, a), isTrue);
  });

  test('CSR: formato do contrato e assinatura válida', () async {
    await store.gerarNovoPar();
    final spki = await store.publicKeySpkiDer();
    final pem = await store.gerarCsrPem();

    expect(pem, startsWith('-----BEGIN CERTIFICATE REQUEST-----\n'));
    expect(pem.length, lessThanOrEqualTo(Pkcs10Csr.tamanhoMaximoPem));

    // CSR = SEQUENCE(0x30 0x81 len) { info, alg (12 bytes), BIT STRING }.
    final der = Pem.decodificarUnico('CERTIFICATE REQUEST', pem);
    final info = Pkcs10Csr.certificationRequestInfo(spki);
    expect(Uint8List.sublistView(der, 3, 3 + info.length), info);

    final inicioBitString = 3 + info.length + 12;
    expect(der[inicioBitString], 0x03); // tag BIT STRING
    expect(der[inicioBitString + 2], 0x00); // 0 bits não usados
    final sigDer = Uint8List.sublistView(der, inicioBitString + 3);
    expect(confere(publicaDoSpki(spki), info, sigDer), isTrue);
  });

  test('destroy apaga o par e as entradas do formato antigo', () async {
    FlutterSecureStorage.setMockInitialValues({
      'terminal_key_d': 'x',
      'terminal_key_x': 'y',
      'terminal_key_y': 'z',
    });
    store = DevTerminalKeyStore();
    await store.gerarNovoPar();
    await store.destroy();

    expect(await store.hasKeyPair(), isFalse);
    expect(await const FlutterSecureStorage().readAll(), isEmpty);
  });

  test('chave corrompida no armazenamento falha fechado', () async {
    FlutterSecureStorage.setMockInitialValues({
      'terminal_key_p256_d': base64.encode(Uint8List(32)), // d = 0
    });
    store = DevTerminalKeyStore();
    await expectLater(store.publicKeySpkiDer, throwsStateError);

    FlutterSecureStorage.setMockInitialValues({
      'terminal_key_p256_d': 'não é base64',
    });
    store = DevTerminalKeyStore();
    await expectLater(store.publicKeySpkiDer, throwsStateError);
  });

  test('operações concorrentes não se intercalam', () async {
    await store.gerarNovoPar();
    // Disparadas juntas: o CSR precisa sair com a chave vigente no momento
    // em que a operação dele começou, nunca com metade de outra.
    final csr = store.gerarCsrPem();
    final troca = store.gerarNovoPar();
    final spkiNova = store.publicKeySpkiDer();
    await Future.wait([csr, troca]);
    final der = Pem.decodificarUnico('CERTIFICATE REQUEST', await csr);
    // SPKI no CSR: cabeçalho do CSR (3) + do info (2) + versão (3) + nome (2).
    const inicioSpki = 3 + 2 + 3 + 2;
    final spkiDoCsr = Uint8List.sublistView(der, inicioSpki, inicioSpki + 91);
    expect(spkiDoCsr, isNot(await spkiNova));
  });
}
