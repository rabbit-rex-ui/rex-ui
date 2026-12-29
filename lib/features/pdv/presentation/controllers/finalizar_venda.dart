import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/failures/failure_codes.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/domain/entities/pagamento.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/envio_venda.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_request.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_response.dart';
import 'package:rabbit_pdv/features/pdv/data/vendas_repository.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/sessions_controller.dart';

sealed class FinalizarVendaOutcome {
  const FinalizarVendaOutcome();
}

/// Venda concluída. A UI lê `venda.cashCeilingStatus` para o indicador de teto.
final class VendaConcluida extends FinalizarVendaOutcome {
  const VendaConcluida(this.venda);
  final RegistrarVendaResponse venda;
}

/// 409 `venda_ja_registrada`: o servidor já tem a venda, mas não devolve os
/// dados dela.
final class VendaJaRegistrada extends FinalizarVendaOutcome {
  const VendaJaRegistrada();
}

/// O app não sabe se a venda foi registrada. O atendimento fica travado até um
/// reenvio (mesma chave, mesmo corpo) responder.
final class VendaAConfirmar extends FinalizarVendaOutcome {
  const VendaAConfirmar(this.failure);
  final Failure failure;
}

/// 409: teto Imediata estourou na venda anterior — exige sangria (§6.3).
final class CaixaBloqueado extends FinalizarVendaOutcome {
  const CaixaBloqueado(this.mensagem);
  final String mensagem;
}

/// 401: sessão inválida. A venda não foi registrada.
final class SessaoExpirada extends FinalizarVendaOutcome {
  const SessaoExpirada();
}

/// O servidor recusou e nada foi registrado: o operador corrige e refaz.
final class VendaRejeitada extends FinalizarVendaOutcome {
  const VendaRejeitada(this.failure);
  final Failure failure;
}

/// Envia vendas sem duplicar (plano do catálogo local, §8.2).
///
/// Guarda, por atendimento, a tentativa ainda sem desfecho e atualiza o
/// carrinho conforme a resposta: conclui, libera para edição ou deixa "a
/// confirmar".
///
/// Limite conhecido: a tentativa vive só na memória. Se o app cair antes da
/// resposta, ela se perde. O passo C7a passa a gravá-la no `operacao.db`.
class FinalizadorVendas {
  FinalizadorVendas(this._repo, this._sessions);

  final VendasRepository _repo;
  final SessionsController _sessions;
  final Map<String, _Tentativa> _emAberto = {};

  /// Há um envio deste atendimento esperando resposta?
  bool enviando(String atendimentoId) =>
      _emAberto[atendimentoId]?.enviando ?? false;

  /// Primeiro envio. Se já existe tentativa sem desfecho, é ela que segue: uma
  /// chave nova poderia registrar a venda duas vezes.
  Future<FinalizarVendaOutcome?> enviar(
    String atendimentoId,
    RegistrarVendaRequest request,
    List<Pagamento> pagamentos,
  ) {
    _emAberto.putIfAbsent(
      atendimentoId,
      () => _Tentativa(EnvioVenda(request), pagamentos),
    );
    return reenviar(atendimentoId);
  }

  /// Repete a tentativa em aberto. `null` se não há nenhuma, ou se ela já está
  /// a caminho.
  Future<FinalizarVendaOutcome?> reenviar(String atendimentoId) async {
    final tentativa = _emAberto[atendimentoId];
    if (tentativa == null || tentativa.enviando) return null;

    tentativa.enviando = true;
    final Result<RegistrarVendaResponse, Failure> resultado;
    try {
      resultado = await _repo.registrar(tentativa.envio);
    } finally {
      tentativa.enviando = false;
    }

    final outcome = switch (resultado) {
      Ok(:final value) => VendaConcluida(value),
      Err(:final failure) => _classificar(
        failure,
        reenvio: tentativa.semResposta,
      ),
    };

    // Sempre pelo id: o operador pode ter trocado de aba durante o envio.
    switch (outcome) {
      case VendaConcluida() || VendaJaRegistrada():
        _emAberto.remove(atendimentoId);
        _sessions.finalizarVenda(atendimentoId, tentativa.pagamentos);
      case VendaAConfirmar():
        tentativa.semResposta = true;
        _sessions.marcarAConfirmar(atendimentoId);
      case CaixaBloqueado() || SessaoExpirada() || VendaRejeitada():
        _emAberto.remove(atendimentoId);
        _sessions.retomarDigitacao(atendimentoId);
    }
    return outcome;
  }

  static FinalizarVendaOutcome _classificar(Failure f, {required bool reenvio}) {
    if (f is BusinessRuleFailure && f.code == FailureCodes.vendaJaRegistrada) {
      return const VendaJaRegistrada();
    }
    if (!_nadaFoiRegistrado(f, reenvio: reenvio)) return VendaAConfirmar(f);
    if (f is NetworkFailure && f.statusCode == 401) {
      return const SessaoExpirada();
    }
    if (f is BusinessRuleFailure && f.code == FailureCodes.caixaBloqueado) {
      return CaixaBloqueado(f.message);
    }
    return VendaRejeitada(f);
  }

  /// A falha garante que a venda NÃO existe no servidor?
  ///
  /// No [reenvio], só a recusa da própria venda garante. As demais (sessão
  /// vencida, certificado, limite de pedidos) barram o reenvio antes de o
  /// servidor olhar a chave, e nada dizem sobre o primeiro envio.
  static bool _nadaFoiRegistrado(Failure f, {required bool reenvio}) =>
      switch (f) {
        BusinessRuleFailure(
          code: FailureCodes.idempotencyInProgress ||
              FailureCodes.idempotencyKeyReuse,
        ) =>
          false,
        BusinessRuleFailure(code: FailureCodes.caixaBloqueado) => true,
        BusinessRuleFailure(statusCode: 422) => true,
        ValidationFailure() => true, // 400
        BusinessRuleFailure() || NotFoundFailure() => !reenvio,
        // O handshake falhou: o pedido nem saiu do terminal.
        NetworkFailure(code: FailureCodes.tlsServidorNaoConfiavel) => !reenvio,
        NetworkFailure(statusCode: final status?) when status < 500 => !reenvio,
        // Sem resposta, 5xx ou sucesso ilegível: a venda pode existir.
        _ => false,
      };
}

class _Tentativa {
  _Tentativa(this.envio, this.pagamentos);

  final EnvioVenda envio;
  final List<Pagamento> pagamentos;

  bool enviando = false;

  /// Algum envio desta tentativa terminou sem resposta conclusiva.
  bool semResposta = false;
}
