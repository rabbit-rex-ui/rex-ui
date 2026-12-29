import 'package:rabbit_pdv/domain/entities/atendimento.dart';
import 'package:rabbit_pdv/domain/entities/item_atendimento.dart';
import 'package:rabbit_pdv/features/pdv/data/anulacao_repository.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/anular_item_controller.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/sessions_controller.dart';

/// Porta única para tirar itens do carrinho: "−", remover linha e descartar um
/// atendimento. Todas passam pelo supervisor.
class Anulacoes {
  Anulacoes(this._repo, this._sessions, {required String? Function() caixaId})
    : _caixaId = caixaId;

  final AnulacaoRepository _repo;
  final SessionsController _sessions;

  /// Sessão de caixa aberta, lida a cada anulação: muda na troca de turno.
  final String? Function() _caixaId;

  final _eventos = EventosAnulacao();

  /// Prepara a anulação de [itens] de [atendimento]. Cada item sai do carrinho
  /// assim que o servidor confirma. `null` se o caixa não está aberto.
  AnularItensController? iniciar(
    Atendimento atendimento,
    List<ItemAtendimento> itens,
  ) {
    final cashSessionId = _caixaId();
    if (cashSessionId == null) return null;
    return AnularItensController(
      _repo,
      _eventos,
      cashSessionId: cashSessionId,
      cartRef: atendimento.id,
      itens: itens,
      aoAnular: (item) => _sessions.baixarAnulado(atendimento.id, item),
    );
  }
}
