import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:pointycastle/export.dart';

import 'package:rabbit_pdv/core/security/pkcs10_csr.dart';
import 'package:rabbit_pdv/core/security/terminal_key_store.dart';

/// ⚠️⚠️ IMPLEMENTAÇÃO DE DESENVOLVIMENTO — NÃO USAR EM PRODUÇÃO ⚠️⚠️
///
/// Gera EC P-256 em Dart puro (pointycastle) e guarda o escalar privado no
/// `flutter_secure_storage` (no Windows: arquivo cifrado com DPAPI do
/// usuário). A chave É EXPORTÁVEL: qualquer processo rodando como o mesmo
/// usuário do Windows consegue decifrá-la. Produção exige Windows CNG via FFI
/// (`NCryptCreatePersistedKey` sem a flag de exportação).
///
/// Práticas aplicadas (revisão de segurança, `docs/seguranca`):
/// - **Entrada única**: só o escalar `d` é gravado, num único `write`. A
///   pública é derivada (`Q = d·G`), então não há par parcial possível.
/// - **ECDSA determinístico (RFC 6979)**: o nonce vem de HMAC-SHA256 sobre a
///   chave e a mensagem; um gerador aleatório ruim na hora de assinar não
///   vaza a chave.
/// - **Autoverificação** da assinatura do CSR antes de devolvê-lo.
/// - **Operações serializadas**: gerar/assinar/destruir nunca se intercalam.
/// - **Memória (melhor esforço)**: os bytes do escalar são zerados depois do
///   uso. O Dart não garante apagar o `BigInt` nem cópias feitas pelo GC — a
///   garantia real só vem da chave CNG não exportável.
class DevTerminalKeyStore implements TerminalKeyStore {
  DevTerminalKeyStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            wOptions: WindowsOptions(useBackwardCompatibility: false),
          ) {
    assert(() {
      debugPrint(
        '[SEGURANÇA] DevTerminalKeyStore em uso — chave EXPORTÁVEL. '
        'Trocar por CNG/FFI antes de release.',
      );
      return true;
    }());
  }

  final FlutterSecureStorage _storage;

  /// Escalar privado `d` (32 bytes, base64).
  static const _chave = 'terminal_key_p256_d';

  /// Formato anterior (três entradas `d`/`x`/`y`). Só é apagado — terminais
  /// ativados no modelo antigo precisam ser reprovisionados (respostas do
  /// backend v1, §8).
  static const _chavesLegadas = [
    'terminal_key_d',
    'terminal_key_x',
    'terminal_key_y',
  ];

  static const _tamanhoEscalar = 32;
  static final _dominio = ECCurve_secp256r1();

  /// Fila que serializa as operações deste store.
  Future<void> _fila = Future<void>.value();

  // ---- TerminalKeyStore -------------------------------------------------

  @override
  Future<bool> hasKeyPair() =>
      _serializar(() async => (await _storage.read(key: _chave)) != null);

  @override
  Future<void> gerarNovoPar() => _serializar(() async {
    await _apagarTudo();
    final d = _gerarEscalar();
    final bytes = _bigIntPara32(d);
    try {
      await _storage.write(key: _chave, value: base64.encode(bytes));
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  });

  @override
  Future<Uint8List> publicKeySpkiDer() =>
      _serializar(() async => _spkiDe(_publicaDe(await _lerEscalar())));

  @override
  Future<String> publicKeyFingerprint() => _serializar(() async {
    final spki = _spkiDe(_publicaDe(await _lerEscalar()));
    return _hex(SHA256Digest().process(spki));
  });

  @override
  Future<Uint8List> sign(Uint8List dados) => _serializar(() async {
    final d = await _lerEscalar();
    final sig = _assinar(d, dados);
    return AssinaturaEcdsa.derDeRS(sig.r, sig.s);
  });

  @override
  Future<String> gerarCsrPem() => _serializar(() async {
    final d = await _lerEscalar();
    final publica = _publicaDe(d);
    return Pkcs10Csr.gerarPem(
      spkiDer: _spkiDe(publica),
      assinar: (dados) async {
        final sig = _assinar(d, dados);
        if (!_confere(publica, dados, sig)) {
          throw StateError(
            'A assinatura do CSR não confere com a chave pública do terminal.',
          );
        }
        return AssinaturaEcdsa.derDeRS(sig.r, sig.s);
      },
    );
  });

  @override
  Future<void> destroy() => _serializar(_apagarTudo);

  // ---- interno ------------------------------------------------------------

  /// Encadeia [op] na fila: começa só depois que a anterior terminar (com
  /// sucesso ou erro) e não deixa o erro de uma contaminar a próxima.
  Future<T> _serializar<T>(Future<T> Function() op) {
    final resultado = _fila.then((_) => op());
    _fila = resultado.then<void>((_) {}, onError: (Object _) {});
    return resultado;
  }

  Future<void> _apagarTudo() async {
    await _storage.delete(key: _chave);
    for (final k in _chavesLegadas) {
      await _storage.delete(key: k);
    }
  }

  /// Lê e valida o escalar. Lança [StateError] se ausente ou corrompido
  /// (fora de `[1, n-1]`) — nunca assina com uma chave inválida.
  Future<BigInt> _lerEscalar() async {
    final b64 = await _storage.read(key: _chave);
    if (b64 == null) {
      throw StateError('Terminal sem par de chaves. Gere um novo par.');
    }
    final Uint8List bytes;
    try {
      bytes = base64.decode(b64);
    } on FormatException {
      throw StateError('Chave do terminal corrompida no armazenamento.');
    }
    try {
      if (bytes.length != _tamanhoEscalar) {
        throw StateError('Chave do terminal com tamanho inválido.');
      }
      final d = _bigIntDe(bytes);
      if (d <= BigInt.zero || d >= _dominio.n) {
        throw StateError('Chave do terminal fora do intervalo da curva.');
      }
      return d;
    } finally {
      bytes.fillRange(0, bytes.length, 0);
    }
  }

  /// Gera `d` uniforme em `[1, n-1]` com fonte criptográfica do SO.
  static BigInt _gerarEscalar() {
    final semente = Uint8List(32);
    final so = Random.secure();
    for (var i = 0; i < semente.length; i++) {
      semente[i] = so.nextInt(256);
    }
    final rnd = FortunaRandom()..seed(KeyParameter(semente));
    semente.fillRange(0, semente.length, 0);

    final gerador = ECKeyGenerator()
      ..init(
        ParametersWithRandom(ECKeyGeneratorParameters(_dominio), rnd),
      );
    return gerador.generateKeyPair().privateKey.d!;
  }

  static ECPoint _publicaDe(BigInt d) {
    final q = _dominio.G * d;
    if (q == null || q.isInfinity) {
      throw StateError('Falha ao derivar a chave pública do terminal.');
    }
    return q;
  }

  /// ECDSA-SHA256 determinístico (RFC 6979: HMAC com o mesmo digest).
  static ECSignature _assinar(BigInt d, Uint8List dados) {
    final signer = ECDSASigner(SHA256Digest(), HMac(SHA256Digest(), 64))
      ..init(
        true,
        PrivateKeyParameter<ECPrivateKey>(ECPrivateKey(d, _dominio)),
      );
    return signer.generateSignature(dados) as ECSignature;
  }

  static bool _confere(ECPoint q, Uint8List dados, ECSignature sig) {
    final verificador = ECDSASigner(SHA256Digest())
      ..init(
        false,
        PublicKeyParameter<ECPublicKey>(ECPublicKey(q, _dominio)),
      );
    return verificador.verifySignature(dados, sig);
  }

  /// SPKI DER de chave P-256: cabeçalho fixo (OIDs `id-ecPublicKey` +
  /// `prime256v1`) seguido do ponto não comprimido `0x04‖X‖Y`.
  static Uint8List _spkiDe(ECPoint q) {
    const cabecalho = <int>[
      0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, //
      0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, //
      0x07, 0x03, 0x42, 0x00, 0x04,
    ];
    return Uint8List.fromList([
      ...cabecalho,
      ..._bigIntPara32(q.x!.toBigInteger()!),
      ..._bigIntPara32(q.y!.toBigInteger()!),
    ]);
  }

  static Uint8List _bigIntPara32(BigInt v) {
    final out = Uint8List(_tamanhoEscalar);
    var n = v;
    for (var i = _tamanhoEscalar - 1; i >= 0; i--) {
      out[i] = (n & BigInt.from(0xff)).toInt();
      n = n >> 8;
    }
    return out;
  }

  static BigInt _bigIntDe(Uint8List bytes) {
    var v = BigInt.zero;
    for (final b in bytes) {
      v = (v << 8) | BigInt.from(b);
    }
    return v;
  }

  static String _hex(Uint8List bytes) =>
      bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
}
