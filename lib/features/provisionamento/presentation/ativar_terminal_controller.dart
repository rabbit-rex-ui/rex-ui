import 'package:flutter/foundation.dart';

import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/failures/failure_codes.dart';
import 'package:rabbit_pdv/core/network/token_store.dart';
import 'package:rabbit_pdv/core/resilience/error_reporter.dart';
import 'package:rabbit_pdv/core/security/terminal_certificate_store.dart';
import 'package:rabbit_pdv/core/security/terminal_context_store.dart';
import 'package:rabbit_pdv/core/security/terminal_key_store.dart';
import 'package:rabbit_pdv/features/provisionamento/data/device_activation_repository.dart';
import 'package:rabbit_pdv/features/provisionamento/data/dto/device_activation_dtos.dart';

/// Ativação do terminal com CSR (Nível 3 — respostas do backend, ativação
/// mTLS v1; revisão de segurança em `docs/seguranca`).
///
/// Fluxo:
/// 1. chave NOVA a cada tentativa (D1) e CSR assinado por ela;
/// 2. `POST /devices/activate` anônimo;
/// 3. confere a resposta ANTES de gravar qualquer coisa (D5): fingerprint
///    igual ao local e certificado da nossa chave, emitido pela cadeia
///    recebida;
/// 4. grava o certificado e, POR ÚLTIMO, o contexto — o contexto é o
///    marcador de "ativação concluída" (D4);
/// 5. encerra a sessão que estiver em memória (ex.: a do gestor que emitiu o
///    token): o terminal vai para o operador sem identidade de ninguém.
class AtivarTerminalController extends ChangeNotifier {
  AtivarTerminalController(
    this._repo,
    this._keys,
    this._context,
    this._certificados,
    this._tokens,
  );

  final DeviceActivationRepository _repo;
  final TerminalKeyStore _keys;
  final TerminalContextStore _context;
  final TerminalCertificateStore _certificados;
  final TokenStore _tokens;

  /// Um token de ativação real tem bem menos que isso; acima é colagem
  /// errada — recusado antes de gastar uma chamada.
  static const tamanhoMaximoToken = 2048;

  static const _msgErroInterno =
      'Não foi possível concluir a ativação neste terminal. Tente de novo; '
      'se persistir, contate o suporte.';

  static const _msgRespostaInvalida =
      'O servidor devolveu uma identidade que não confere com este terminal. '
      'Nada foi gravado. Revogue este terminal no back-office e ative de '
      'novo com um token novo.';

  bool _loading = false;
  bool get loading => _loading;

  String? _erro;
  String? get erro => _erro;

  bool _sucesso = false;
  bool get sucesso => _sucesso;

  bool _descartado = false;

  TerminalContext? get contexto => _context.atual;

  void clearError() {
    if (_erro == null) return;
    _erro = null;
    _notificar();
  }

  /// Ativa o terminal com [token]. Devolve `true` em sucesso.
  ///
  /// Chamadas enquanto outra está em andamento são ignoradas (`false`): com
  /// chave nova por tentativa, uma segunda execução apagaria a chave da
  /// primeira no meio do caminho.
  Future<bool> ativar(String token) async {
    if (_loading) return false;

    final t = token.trim();
    if (t.isEmpty) {
      return _falhar('Cole o token de ativação gerado no back-office.');
    }
    if (t.length > tamanhoMaximoToken) {
      return _falhar(
        'O texto colado não parece um token de ativação. Copie de novo o '
        'token gerado no back-office.',
      );
    }

    _loading = true;
    _erro = null;
    _notificar();

    var etapa = 'gerar_chave';
    try {
      await _keys.gerarNovoPar();
      etapa = 'gerar_csr';
      final csr = await _keys.gerarCsrPem();

      etapa = 'chamar_backend';
      final r = await _repo.ativar(
        DeviceActivationRequest(enrollmentToken: t, csrPem: csr),
      );

      etapa = 'concluir';
      return await r.fold(onOk: _concluir, onErr: _tratarFalha);
    } catch (e, st) {
      // Nunca mostra a exceção crua na tela; o detalhe vai para o log.
      ErrorReporter.instance.capture(
        e,
        st,
        message: 'ativacao_terminal_erro_interno',
        context: {'etapa': etapa},
      );
      return _falhar(_msgErroInterno);
    }
  }

  /// Confere a resposta e só então grava (D4, D5).
  Future<bool> _concluir(DeviceActivationResponse resp) async {
    final fingerprintLocal = await _keys.publicKeyFingerprint();
    if (resp.credentialFingerprint != fingerprintLocal) {
      _registrarRespostaInvalida('fingerprint_divergente', resp);
      return _falhar(_msgRespostaInvalida);
    }

    final TerminalCertificado certificado;
    try {
      certificado = TerminalCertificado.validar(
        certPem: resp.certPem,
        caChainPem: resp.caChainPem,
        spkiEsperada: await _keys.publicKeySpkiDer(),
      );
    } on CertificadoInvalido catch (e) {
      _registrarRespostaInvalida(e.motivo, resp);
      return _falhar(_msgRespostaInvalida);
    }

    // Certificado primeiro, contexto por último (marcador de conclusão).
    await _certificados.salvar(certificado);
    await _context.salvar(
      TerminalContext(
        deviceId: resp.deviceId,
        tenantId: resp.tenantId,
        cashRegisterId: resp.cashRegisterId,
      ),
    );

    // Sessão em memória (ex.: do gestor) não pode sobreviver à ativação.
    await _tokens.clear();

    ErrorReporter.instance.captureInfo(
      'ativacao_terminal_concluida',
      context: {
        'deviceId': resp.deviceId,
        'cashRegisterId': resp.cashRegisterId,
        'certificadoValidoAte': certificado.validoAte.toIso8601String(),
      },
    );

    _sucesso = true;
    _loading = false;
    _notificar();
    return true;
  }

  Future<bool> _tratarFalha(Failure f) async {
    final code = f is BusinessRuleFailure ? f.code : null;

    // Chave já registrada (bloqueio permanente no backend): descarta a local.
    // A próxima tentativa gera outra de qualquer forma (D1); apagar agora
    // evita deixar no disco uma chave que nunca mais serve.
    if (code == FailureCodes.deviceFingerprintConflict) {
      await _keys.destroy();
    }

    // O texto do servidor (`cause`) só vai para o log, nunca para a tela.
    final cause = f.cause;
    ErrorReporter.instance.captureWarning(
      'ativacao_terminal_recusada',
      context: {
        'tipo': f.runtimeType.toString(),
        'code': ?code,
        if (cause is Failure) 'detalhe': cause.message,
        if (f is NetworkFailure && f.statusCode != null)
          'status': f.statusCode,
      },
    );
    return _falhar(f.message);
  }

  void _registrarRespostaInvalida(
    String motivo,
    DeviceActivationResponse resp,
  ) {
    ErrorReporter.instance.captureWarning(
      'ativacao_terminal_resposta_invalida',
      context: {
        'code': FailureCodes.ativacaoRespostaInvalida,
        'motivo': motivo,
        'deviceId': resp.deviceId,
      },
    );
  }

  bool _falhar(String mensagem) {
    _erro = mensagem;
    _loading = false;
    _notificar();
    return false;
  }

  /// Não notifica depois do `dispose` — o fluxo é assíncrono e a página pode
  /// sair da tela no meio dele.
  void _notificar() {
    if (!_descartado) notifyListeners();
  }

  @override
  void dispose() {
    _descartado = true;
    super.dispose();
  }
}
