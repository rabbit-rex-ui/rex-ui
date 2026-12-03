import 'dart:typed_data';

import 'package:rabbit_pdv/core/security/pem.dart';

/// Assina [dados] com a chave privada do terminal e devolve a assinatura
/// ECDSA-SHA256 em DER (`Ecdsa-Sig-Value ::= SEQUENCE { r, s }`, RFC 3279).
///
/// Quem implementa é o `TerminalKeyStore` — a chave privada nunca sai dele.
/// Um store que receba a assinatura no formato bruto `r‖s` (ex.: Windows
/// CNG, `NCryptSignHash`) converte com [AssinaturaEcdsa.derDeBruta].
typedef AssinadorDer = Future<Uint8List> Function(Uint8List dados);

/// CSR PKCS#10 (RFC 2986) do terminal, no formato exigido por
/// `POST /devices/activate` (respostas do backend, ativação mTLS v1 §1–§2):
///
/// - subject **vazio** — a CA define o `CN`; um `CN` preenchido é recusado
///   com `device_key_invalid`;
/// - **nenhum** atributo nem extensão (`[0]` vazio) — SAN no CSR também é
///   recusado;
/// - assinatura `ecdsa-with-SHA256` com o AlgorithmIdentifier **sem**
///   parâmetros (RFC 5758 §3.2);
/// - chave EC P-256 (contrato do PDV);
/// - PEM `CERTIFICATE REQUEST` em linhas de 64 colunas.
abstract final class Pkcs10Csr {
  /// Teto do contrato para `csrPem` (`@Size(max = 8000)`). Um CSR P-256
  /// tem ~350 caracteres; passar disso indica bug, não entrada legítima.
  static const tamanhoMaximoPem = 8000;

  /// Monta o CSR, pede a assinatura a [assinar] e devolve o PEM.
  ///
  /// Lança [ArgumentError] se [spkiDer] não for uma chave pública EC P-256
  /// não comprimida — outra curva seria recusada pelo contrato do PDV.
  static Future<String> gerarPem({
    required Uint8List spkiDer,
    required AssinadorDer assinar,
  }) async {
    final info = certificationRequestInfo(spkiDer);
    final assinatura = await assinar(info);
    final der = _Der.sequencia([
      info,
      _algoritmoEcdsaSha256,
      _Der.bitString(assinatura),
    ]);
    final pem = Pem.codificar('CERTIFICATE REQUEST', der);
    if (pem.length > tamanhoMaximoPem) {
      throw StateError(
        'CSR com ${pem.length} caracteres excede o limite do contrato '
        '($tamanhoMaximoPem).',
      );
    }
    return pem;
  }

  /// Os bytes que são assinados: o `CertificationRequestInfo` DER
  /// (RFC 2986 §4.1) — versão 0, subject vazio, a [spkiDer] e `[0]` vazio.
  ///
  /// Exposto para que o store possa conferir a própria assinatura antes de
  /// devolver o CSR.
  static Uint8List certificationRequestInfo(Uint8List spkiDer) {
    _validarSpkiP256(spkiDer);
    return _Der.sequencia([
      _versaoZero,
      _nomeVazio,
      spkiDer,
      _atributosVazios,
    ]);
  }

  /// SPKI de EC P-256 com ponto não comprimido: cabeçalho fixo (OIDs
  /// `id-ecPublicKey` + `prime256v1`) seguido de `X‖Y`.
  static final _prefixoSpkiP256 = Uint8List.fromList(const [
    0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, //
    0x02, 0x01, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, //
    0x07, 0x03, 0x42, 0x00, 0x04,
  ]);
  static const _tamanhoSpkiP256 = 91; // 27 de prefixo + 32 (X) + 32 (Y)

  static void _validarSpkiP256(Uint8List spki) {
    var ok = spki.length == _tamanhoSpkiP256;
    for (var i = 0; ok && i < _prefixoSpkiP256.length; i++) {
      ok = spki[i] == _prefixoSpkiP256[i];
    }
    if (!ok) {
      throw ArgumentError.value(
        '${spki.length} bytes',
        'spkiDer',
        'Chave pública não é EC P-256 não comprimida.',
      );
    }
  }

  /// `INTEGER 0` — versão v1 (RFC 2986).
  static final _versaoZero = Uint8List.fromList(const [0x02, 0x01, 0x00]);

  /// `Name` vazio: `SEQUENCE {}`.
  static final _nomeVazio = Uint8List.fromList(const [0x30, 0x00]);

  /// `attributes [0] IMPLICIT SET OF Attribute` vazio.
  static final _atributosVazios = Uint8List.fromList(const [0xa0, 0x00]);

  /// `SEQUENCE { OID 1.2.840.10045.4.3.2 }` — sem o campo de parâmetros
  /// (nem `NULL`), como manda o RFC 5758 §3.2.
  static final _algoritmoEcdsaSha256 = Uint8List.fromList(const [
    0x30, 0x0a, 0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x04, 0x03, 0x02,
  ]);
}

/// Conversões da assinatura ECDSA para o DER que vai no CSR.
abstract final class AssinaturaEcdsa {
  /// Tamanho de `r` e de `s` na curva P-256.
  static const tamanhoEscalarP256 = 32;

  /// `SEQUENCE { INTEGER r, INTEGER s }` a partir dos escalares (ex.: o
  /// `ECSignature` do pointycastle).
  ///
  /// Lança [ArgumentError] se `r` ou `s` não forem positivos — uma
  /// assinatura com escalar nulo ou negativo é inválida por definição.
  static Uint8List derDeRS(BigInt r, BigInt s) =>
      _Der.sequencia([_Der.inteiro(r, 'r'), _Der.inteiro(s, 's')]);

  /// Converte a assinatura bruta `r‖s` (64 bytes na P-256, formato do
  /// Windows CNG e do WebCrypto) para DER.
  static Uint8List derDeBruta(Uint8List bruta) {
    if (bruta.length != 2 * tamanhoEscalarP256) {
      throw ArgumentError.value(
        '${bruta.length} bytes',
        'bruta',
        'Assinatura P-256 bruta deve ter ${2 * tamanhoEscalarP256} bytes.',
      );
    }
    return derDeRS(
      _bigIntDeBytes(Uint8List.sublistView(bruta, 0, tamanhoEscalarP256)),
      _bigIntDeBytes(Uint8List.sublistView(bruta, tamanhoEscalarP256)),
    );
  }

  static BigInt _bigIntDeBytes(Uint8List bytes) {
    var v = BigInt.zero;
    for (final b in bytes) {
      v = (v << 8) | BigInt.from(b);
    }
    return v;
  }
}

/// Codificador DER mínimo — só os tipos que o CSR usa. Comprimentos em forma
/// curta (< 128) ou longa, como exige o DER (X.690 §10.1).
abstract final class _Der {
  static const _tagInteiro = 0x02;
  static const _tagBitString = 0x03;
  static const _tagSequencia = 0x30;

  static Uint8List sequencia(List<Uint8List> elementos) {
    final conteudo = BytesBuilder(copy: false);
    elementos.forEach(conteudo.add);
    return _tlv(_tagSequencia, conteudo.takeBytes());
  }

  /// `BIT STRING` sem bits não usados (byte inicial `0x00`).
  static Uint8List bitString(Uint8List bytes) =>
      _tlv(_tagBitString, Uint8List.fromList([0x00, ...bytes]));

  /// `INTEGER` positivo, big-endian, na forma mínima: sem zeros à esquerda e
  /// com `0x00` à frente quando o bit mais alto é 1 (senão seria negativo).
  static Uint8List inteiro(BigInt v, String nome) {
    if (v <= BigInt.zero) {
      throw ArgumentError.value(v, nome, 'Deve ser positivo.');
    }
    final bytes = <int>[];
    var n = v;
    while (n > BigInt.zero) {
      bytes.insert(0, (n & _byte).toInt());
      n = n >> 8;
    }
    if (bytes.first >= 0x80) bytes.insert(0, 0x00);
    return _tlv(_tagInteiro, Uint8List.fromList(bytes));
  }

  static final _byte = BigInt.from(0xff);

  static Uint8List _tlv(int tag, Uint8List conteudo) {
    final out = BytesBuilder(copy: false)
      ..addByte(tag)
      ..add(_comprimento(conteudo.length))
      ..add(conteudo);
    return out.takeBytes();
  }

  static Uint8List _comprimento(int n) {
    if (n < 0x80) return Uint8List.fromList([n]);
    final bytes = <int>[];
    var r = n;
    while (r > 0) {
      bytes.insert(0, r & 0xff);
      r >>= 8;
    }
    return Uint8List.fromList([0x80 | bytes.length, ...bytes]);
  }
}
