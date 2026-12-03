import 'package:flutter/foundation.dart';

import 'package:rabbit_pdv/core/resilience/error_reporter.dart';
import 'package:rabbit_pdv/core/security/terminal_certificate_store.dart';
import 'package:rabbit_pdv/core/security/terminal_context_store.dart';
import 'package:rabbit_pdv/core/security/terminal_key_store.dart';
import 'package:rabbit_pdv/features/provisionamento/data/device_enrollment_repository.dart';

/// Revogação do terminal ativado NESTA máquina. Ação destrutiva: o caixa fica
/// livre para receber outro terminal e esta máquina precisa ser reativada.
///
/// Após revogar no servidor, descarta toda a identidade local: contexto,
/// certificado e par de chaves. A chave antiga não serve mais de qualquer
/// forma — a fingerprint de uma chave já registrada fica bloqueada para
/// sempre no backend (`device_fingerprint_conflict`, respostas mTLS v1 §7.6).
class RevogarTerminalController extends ChangeNotifier {
  RevogarTerminalController(
    this._repo,
    this._contexto,
    this._keys,
    this._certificados,
  );

  final DeviceEnrollmentRepository _repo;
  final TerminalContextStore _contexto;
  final TerminalKeyStore _keys;
  final TerminalCertificateStore _certificados;

  TerminalContext? _terminal;
  TerminalContext? get terminal => _terminal;

  bool _loading = false;
  bool get loading => _loading;

  String? _erro;
  String? get erro => _erro;

  bool _revogado = false;
  bool get revogado => _revogado;

  bool _descartado = false;

  /// Carrega a identidade local. Sem contexto salvo, não há o que revogar.
  Future<void> carregar() async {
    _terminal = await _contexto.carregar();
    _notificar();
  }

  void clearError() {
    if (_erro == null) return;
    _erro = null;
    _notificar();
  }

  Future<void> revogar({String? motivo}) async {
    if (_loading) return;

    final ctx = _terminal;
    if (ctx == null) {
      _erro = 'Nenhum terminal ativado nesta máquina.';
      _notificar();
      return;
    }

    _loading = true;
    _erro = null;
    _notificar();

    final r = await _repo.revogar(ctx.deviceId, motivo: motivo);

    await r.fold(
      onOk: (_) async {
        await _descartarIdentidadeLocal(ctx.deviceId);
        _terminal = null;
        _revogado = true;
        _loading = false;
        _notificar();
      },
      onErr: (f) async {
        _erro = f.message;
        _loading = false;
        _notificar();
      },
    );
  }

  /// Contexto primeiro (deixa de constar como ativado), depois certificado e
  /// chave. Cada passo é independente: uma falha é registrada e não impede os
  /// seguintes — a revogação no servidor já aconteceu.
  Future<void> _descartarIdentidadeLocal(String deviceId) async {
    final passos = <String, Future<void> Function()>{
      'contexto': _contexto.limpar,
      'certificado': _certificados.limpar,
      'chave': _keys.destroy,
    };
    for (final MapEntry(key: nome, value: passo) in passos.entries) {
      try {
        await passo();
      } catch (e, st) {
        ErrorReporter.instance.capture(
          e,
          st,
          message: 'revogacao_terminal_limpeza_falhou',
          context: {'passo': nome, 'deviceId': deviceId},
        );
      }
    }
  }

  void _notificar() {
    if (!_descartado) notifyListeners();
  }

  @override
  void dispose() {
    _descartado = true;
    super.dispose();
  }
}
