import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:rabbit_pdv/core/security/certificado_x509.dart';

/// O certificado do terminal emitido na ativação, já conferido.
///
/// Só é construído por [ler] / [validar] — nunca existe uma instância com
/// PEM que não foi lido com sucesso.
@immutable
class TerminalCertificado {
  const TerminalCertificado._({
    required this.certPem,
    required this.caChainPem,
    required this.folha,
    required this.cadeia,
  });

  /// Certificado do terminal (só o leaf), como veio do backend.
  final String certPem;

  /// Intermediária(s), como vieram do backend. A raiz não vem (§3.3).
  final String caChainPem;

  final CertificadoX509 folha;
  final List<CertificadoX509> cadeia;

  /// Fim da validade, lido do certificado (a política é da CA — §7.1).
  DateTime get validoAte => folha.naoDepois;

  /// Leaf + cadeia, leaf primeiro — o que se apresenta no handshake (§3.3).
  String get cadeiaCompletaPem => '${certPem.trimRight()}\n'
      '${caChainPem.trimRight()}\n';

  /// Lê e confere a ESTRUTURA: leaf com exatamente um bloco, cadeia com pelo
  /// menos um, e o emissor do leaf igual ao titular da primeira
  /// intermediária. Lança [CertificadoInvalido].
  ///
  /// Usado ao recarregar do armazenamento. Para a resposta da ativação, use
  /// [validar], que também confere a chave.
  static TerminalCertificado ler({
    required String certPem,
    required String caChainPem,
  }) {
    final CertificadoX509 folha;
    final List<CertificadoX509> cadeia;
    try {
      folha = CertificadoX509.doPem(certPem);
      cadeia = CertificadoX509.todosDoPem(caChainPem);
    } on FormatException catch (e) {
      throw CertificadoInvalido('certificado ilegível (${e.message})');
    }
    if (!listEquals(folha.emissorDer, cadeia.first.titularDer)) {
      throw const CertificadoInvalido(
        'o emissor do certificado não é a intermediária recebida',
      );
    }
    if (!folha.naoDepois.isAfter(folha.naoAntes)) {
      throw const CertificadoInvalido('validade do certificado incoerente');
    }
    return TerminalCertificado._(
      certPem: certPem,
      caChainPem: caChainPem,
      folha: folha,
      cadeia: List.unmodifiable(cadeia),
    );
  }

  /// [ler] + conferência de que a chave pública do certificado é a do
  /// terminal ([spkiEsperada], do `TerminalKeyStore`). Um certificado para
  /// outra chave seria inútil no handshake — e indica resposta adulterada ou
  /// trocada. Lança [CertificadoInvalido].
  static TerminalCertificado validar({
    required String certPem,
    required String caChainPem,
    required Uint8List spkiEsperada,
  }) {
    final c = ler(certPem: certPem, caChainPem: caChainPem);
    if (!listEquals(c.folha.spkiDer, spkiEsperada)) {
      throw const CertificadoInvalido(
        'o certificado não é da chave deste terminal',
      );
    }
    return c;
  }
}

/// Certificado recebido ou armazenado que não passou na conferência.
class CertificadoInvalido implements Exception {
  const CertificadoInvalido(this.motivo);

  final String motivo;

  @override
  String toString() => 'CertificadoInvalido: $motivo';
}

/// Guarda o certificado do terminal no `flutter_secure_storage` (decisão D4).
///
/// Entrada única (`certPem` + `caChainPem` num só JSON) e ordem
/// grava-depois-cacheia: o cache nunca afirma algo que o disco não tem.
///
/// Na ativação, o certificado é gravado ANTES do `TerminalContext` — o
/// contexto é o marcador de "ativação concluída".
class TerminalCertificateStore {
  TerminalCertificateStore([FlutterSecureStorage? storage])
    : _storage =
          storage ??
          const FlutterSecureStorage(
            wOptions: WindowsOptions(useBackwardCompatibility: false),
          );

  final FlutterSecureStorage _storage;
  static const _chave = 'terminal_certificate';

  TerminalCertificado? _cache;
  TerminalCertificado? get atual => _cache;

  /// Carrega do armazenamento. `null` se não houver certificado.
  ///
  /// Lança [CertificadoInvalido] se o que está gravado estiver corrompido —
  /// não apaga em silêncio: quem chama decide (ex.: pedir reprovisionamento).
  Future<TerminalCertificado?> carregar() async {
    final raw = await _storage.read(key: _chave);
    if (raw == null || raw.isEmpty) return _cache = null;

    final String certPem;
    final String caChainPem;
    try {
      final j = json.decode(raw) as Map<String, dynamic>;
      certPem = j['certPem'] as String;
      caChainPem = j['caChainPem'] as String;
    } on Object {
      throw const CertificadoInvalido('registro do certificado corrompido');
    }
    return _cache = TerminalCertificado.ler(
      certPem: certPem,
      caChainPem: caChainPem,
    );
  }

  Future<void> salvar(TerminalCertificado c) async {
    await _storage.write(
      key: _chave,
      value: json.encode({'certPem': c.certPem, 'caChainPem': c.caChainPem}),
    );
    _cache = c;
  }

  Future<void> limpar() async {
    await _storage.delete(key: _chave);
    _cache = null;
  }
}
