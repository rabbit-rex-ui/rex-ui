import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/domain/entities/atendimento.dart';
import 'package:rabbit_pdv/domain/entities/cliente.dart';
import 'package:rabbit_pdv/domain/entities/item_atendimento.dart';
import 'package:rabbit_pdv/domain/entities/pagamento.dart';
import 'package:rabbit_pdv/domain/entities/produto.dart';
import 'package:rabbit_pdv/domain/enums/atendimento_status.dart';
import 'package:rabbit_pdv/domain/repositories/produtos_repository.dart';

/// Resultado da operação de adicionar um item. A UI usa isso para
/// disparar feedback visual (flash verde / vermelho + toast).
class AddItemOutcome {
  final bool sucesso;
  final Produto? produto;
  final Failure? erro;

  const AddItemOutcome.ok(this.produto) : sucesso = true, erro = null;

  const AddItemOutcome.fail(this.erro) : sucesso = false, produto = null;
}

/// Controlador dos atendimentos abertos.
///
/// É um [ChangeNotifier] simples — sem libs de estado. A regra é: toda
/// mutação produz uma nova instância de [Atendimento] (imutável) e dispara
/// `notifyListeners`. A UI lê via [ListenableBuilder] ou widgets que
/// observam o controller diretamente.
///
/// **Invariantes:**
/// 1. Existe sempre ao menos um atendimento aberto (criado um vazio se
///    todos forem fechados).
/// 2. `activeId` aponta sempre para um atendimento existente em `sessions`.
/// 3. No máximo UM atendimento em status `digitando`. Quando outro é
///    selecionado, o anterior passa a `aguardando` (se estava `digitando`).
///
/// **Identidade do atendimento:** o `id` é um UUIDv7 local, gerado na abertura.
/// É o `cart_ref` usado por anulação de item e tomada de posse (assumir caixa),
/// e referência local da venda em curso (contrato assumir-caixa §5.1).
class SessionsController extends ChangeNotifier {
  SessionsController(this._repo, {String operadorId = 'op_demo'})
    : _operadorId = operadorId {
    _bootstrap();
  }

  final ProdutosRepository _repo;
  final String _operadorId;
  final _uuid = const Uuid();
  int _proximaOrdem = 1;
  bool _descartado = false;

  /// Termina quando a última leitura recebida terminar. Cada leitura espera a
  /// anterior, para os itens entrarem no carrinho na ordem em que foram lidos.
  Future<void> _fimDaFila = Future<void>.value();

  /// Leituras ainda sem resposta, por atendimento.
  final Map<String, int> _leiturasPendentes = {};

  /// Lista de atendimentos abertos (não inclui pagos/cancelados).
  final List<Atendimento> _sessions = [];
  List<Atendimento> get sessions => List.unmodifiable(_sessions);

  String? _activeId;
  String? get activeId => _activeId;

  Atendimento? get active {
    if (_activeId == null) return null;
    return _sessions.firstWhere(
      (s) => s.id == _activeId,
      orElse: () => _sessions.first,
    );
  }

  /// Atendimento aberto com este id, ou `null` se já saiu da lista.
  Atendimento? porId(String id) {
    final idx = _sessions.indexWhere((s) => s.id == id);
    return idx < 0 ? null : _sessions[idx];
  }

  // ---- Bootstrap -----------------------------------------------------------

  void _bootstrap() {
    // Atendimento inicial vazio com cliente anônimo. Em produção, isso
    // viria do estado salvo (atendimentos pendentes do operador).
    final a = Atendimento.novo(
      id: _uuid.v7(),
      ordem: _proximaOrdem++,
      operadorId: _operadorId,
    );
    _sessions.add(a);
    _activeId = a.id;
  }

  // ---- Atendimentos --------------------------------------------------------

  /// Cria um novo atendimento vazio e o torna ativo.
  void novoAtendimento({Cliente? cliente}) {
    _passivarAtivoSeDigitando();

    final a = Atendimento.novo(
      id: _uuid.v7(),
      ordem: _proximaOrdem++,
      operadorId: _operadorId,
      cliente: cliente ?? Cliente.anonimo,
    );
    _sessions.add(a);
    _activeId = a.id;
    notifyListeners();
  }

  /// Alterna para outra aba. Atualiza statuses de forma coerente.
  void alternarPara(String id) {
    if (id == _activeId) return;
    final alvo = _sessions.indexWhere((s) => s.id == id);
    if (alvo < 0) return;

    _passivarAtivoSeDigitando();

    _activeId = id;
    final s = _sessions[alvo];
    // Se estava aguardando, volta para digitando ao ativar.
    if (s.status == AtendimentoStatus.aguardando) {
      _sessions[alvo] = s.marcarComoStatus(AtendimentoStatus.digitando);
    }
    notifyListeners();
  }

  /// Fecha um atendimento VAZIO. Devolve `false`, sem fechar, se ainda há itens
  /// (descartá-los exige o supervisor: anule-os antes) ou se a venda está em
  /// pagamento ou a confirmar.
  bool fechar(String id) {
    final alvo = porId(id);
    if (alvo == null || alvo.travado || !alvo.estaVazio) return false;
    _remover(id);
    return true;
  }

  /// Tira o atendimento da lista e ativa o vizinho. Se sobrou nenhum, cria um
  /// novo vazio.
  void _remover(String id) {
    final idx = _sessions.indexWhere((s) => s.id == id);
    if (idx < 0) return;

    _sessions.removeAt(idx);

    if (_sessions.isEmpty) {
      // Garante invariante #1: sempre há ao menos um atendimento aberto.
      final novo = Atendimento.novo(
        id: _uuid.v7(),
        ordem: _proximaOrdem++,
        operadorId: _operadorId,
      );
      _sessions.add(novo);
      _activeId = novo.id;
    } else if (id == _activeId) {
      // Ativa o vizinho à esquerda (ou o primeiro se removeu o primeiro).
      final novoIdx = idx > 0 ? idx - 1 : 0;
      _activeId = _sessions[novoIdx].id;
      final s = _sessions[novoIdx];
      if (s.status == AtendimentoStatus.aguardando) {
        _sessions[novoIdx] = s.marcarComoStatus(AtendimentoStatus.digitando);
      }
    }

    notifyListeners();
  }

  /// Pausa o atendimento ativo (→ aguardando) e SAI dele: vai para o próximo
  /// atendimento aguardando, ou cria um novo vazio se este era o único.
  /// Libera o caixa para o próximo cliente.
  void pausarAtivo() {
    if (_activeId == null) return;
    final idx = _sessions.indexWhere((s) => s.id == _activeId);
    if (idx < 0) return;

    // Marca o atual como aguardando. O travado mantém o status: é ele que
    // impede mudar uma venda já enviada.
    if (!_sessions[idx].travado) {
      _sessions[idx] = _sessions[idx].marcarComoStatus(
        AtendimentoStatus.aguardando,
      );
    }

    // Procura outro atendimento para assumir o foco (qualquer um != atual).
    final proximoIdx = _sessions.indexWhere((s) => s.id != _activeId);

    if (proximoIdx >= 0) {
      _activeId = _sessions[proximoIdx].id;
      // Se o destino estava aguardando, reativa para digitação.
      final destino = _sessions[proximoIdx];
      if (destino.status == AtendimentoStatus.aguardando) {
        _sessions[proximoIdx] = destino.marcarComoStatus(
          AtendimentoStatus.digitando,
        );
      }
    } else {
      // Era o único atendimento → abre um novo vazio e foca nele.
      final novo = Atendimento.novo(
        id: _uuid.v7(),
        ordem: _proximaOrdem++,
        operadorId: _operadorId,
      );
      _sessions.add(novo);
      _activeId = novo.id;
    }

    notifyListeners();
  }

  /// Marca o ativo como pronto para pagamento. O modal de pagamento usa esse
  /// hook como gatilho.
  void marcarProntoParaPagamento() {
    _mutateActive((a) => a.marcarComoStatus(AtendimentoStatus.pronto));
  }

  /// O envio da venda terminou sem resposta: trava o atendimento até o reenvio.
  void marcarAConfirmar(String atendimentoId) {
    final idx = _sessions.indexWhere((s) => s.id == atendimentoId);
    if (idx < 0) return;
    _sessions[idx] = _sessions[idx].marcarComoStatus(
      AtendimentoStatus.aConfirmar,
    );
    notifyListeners();
  }

  /// Reabre para digitação um atendimento cujo pagamento não se concluiu.
  ///
  /// Recebe o id porque o operador pode ter trocado de aba enquanto a venda
  /// era enviada. Fora da aba ativa, volta como `aguardando` (invariante #3).
  void retomarDigitacao(String atendimentoId) {
    final idx = _sessions.indexWhere((s) => s.id == atendimentoId);
    if (idx < 0) return;
    _sessions[idx] = _sessions[idx].marcarComoStatus(
      atendimentoId == _activeId
          ? AtendimentoStatus.digitando
          : AtendimentoStatus.aguardando,
    );
    notifyListeners();
  }

  /// Conclui a venda de [atendimentoId]: remove da lista de abertos e abre um
  /// novo vazio se ficou nenhum. Recebe o id pelo mesmo motivo de
  /// [retomarDigitacao]: remover "o ativo" poderia apagar o carrinho de outro
  /// cliente.
  ///
  /// Os [pagamentos] são gerados pelo modal de pagamento; aqui eles ainda
  /// não são persistidos individualmente (Pagamento Repository virá no
  /// Passo de integração com backend). Por enquanto só sinalizamos.
  void finalizarVenda(String atendimentoId, List<Pagamento> pagamentos) {
    // TODO: persistir pagamentos via PagamentoRepository (futuro).
    // TODO: enviar comando de impressão de cupom (futuro).

    _remover(atendimentoId);
  }

  // ---- Itens ---------------------------------------------------------------

  /// Há leitura deste atendimento ainda sem resposta? Enquanto houver, a venda
  /// não pode ser finalizada: o item ficaria fora da cobrança.
  bool temLeituraPendente(String atendimentoId) =>
      _leiturasPendentes.containsKey(atendimentoId);

  /// Adiciona o produto do código lido. O item vai para o atendimento que
  /// estava ativo **na hora da leitura**, mesmo que o operador troque de aba
  /// antes da resposta. Retorna outcome para a UI fazer flash + toast.
  Future<AddItemOutcome> adicionarPorBarcode(String codigo) {
    final atendimentoId = _activeId;
    if (atendimentoId == null) {
      return Future.value(const AddItemOutcome.fail(_atendimentoFechado));
    }

    _leiturasPendentes.update(atendimentoId, (n) => n + 1, ifAbsent: () => 1);
    final leitura = _processarLeitura(codigo, atendimentoId, _fimDaFila);
    // Uma leitura que falhe de forma inesperada não pode travar as próximas.
    _fimDaFila = leitura.then<void>((_) {}, onError: (Object _) {});
    return leitura;
  }

  /// A consulta sai na hora; só a entrada no carrinho espera a vez. Assim uma
  /// resposta lenta não soma o seu tempo ao das leituras seguintes.
  Future<AddItemOutcome> _processarLeitura(
    String codigo,
    String atendimentoId,
    Future<void> anterior,
  ) async {
    try {
      final consulta = _consultar(codigo);
      await anterior;
      final resultado = await consulta;
      return resultado.fold<AddItemOutcome>(
        onOk: (produto) => _incluirProduto(atendimentoId, produto),
        onErr: AddItemOutcome.fail,
      );
    } finally {
      _baixarLeituraPendente(atendimentoId);
    }
  }

  /// Consulta que nunca lança: o erro inesperado também vira [Failure].
  Future<Result<Produto, Failure>> _consultar(String codigo) async {
    try {
      return await _repo.porBarcode(codigo);
    } on Object catch (e) {
      return Err<Produto, Failure>(
        UnknownFailure('Falha ao consultar o produto', cause: e),
      );
    }
  }

  void _baixarLeituraPendente(String atendimentoId) {
    final restantes = (_leiturasPendentes[atendimentoId] ?? 0) - 1;
    if (restantes > 0) {
      _leiturasPendentes[atendimentoId] = restantes;
    } else {
      _leiturasPendentes.remove(atendimentoId);
    }
  }

  /// Adiciona produto já resolvido (vindo do dropdown de busca ou do grid
  /// de atalhos).
  AddItemOutcome adicionarProduto(Produto produto, {double? qtd}) {
    final atendimentoId = _activeId;
    if (atendimentoId == null) {
      return const AddItemOutcome.fail(_atendimentoFechado);
    }
    if (!produto.ativo || !produto.temPreco) {
      return const AddItemOutcome.fail(
        BusinessRuleFailure('Produto não disponível', code: 'INDISPONIVEL'),
      );
    }
    return _incluirProduto(atendimentoId, produto, qtd: qtd);
  }

  void aumentarQtd(int itemId, double delta) {
    _mutateActive((a) => a.aumentarQtd(itemId, delta));
  }

  /// Única saída de item do carrinho: o servidor já registrou a anulação de
  /// [anulado], liberada pelo supervisor.
  void baixarAnulado(String atendimentoId, ItemAtendimento anulado) {
    final idx = _sessions.indexWhere((s) => s.id == atendimentoId);
    if (idx < 0) return;
    _sessions[idx] = _sessions[idx].baixarAnulado(anulado);
    notifyListeners();
  }

  // ---- Cliente / desconto --------------------------------------------------

  void setCliente(Cliente novo) {
    _mutateActive((a) => a.setCliente(novo));
  }

  void setDesconto(double valor) {
    _mutateActive((a) => a.setDesconto(valor));
  }

  // ---- Helpers privados ----------------------------------------------------

  static const _atendimentoFechado = BusinessRuleFailure(
    'O atendimento foi fechado. Item não incluído.',
    code: 'ATENDIMENTO_FECHADO',
  );

  static const _atendimentoEmPagamento = BusinessRuleFailure(
    'Atendimento em pagamento. Item não incluído.',
    code: 'ATENDIMENTO_EM_PAGAMENTO',
  );

  static const _vendaAConfirmar = BusinessRuleFailure(
    'Venda a confirmar. Item não incluído.',
    code: 'VENDA_A_CONFIRMAR',
  );

  /// Ponto único de entrada de produto no carrinho. Recusa atendimento travado:
  /// a venda já foi montada, e o item sairia sem ser cobrado.
  AddItemOutcome _incluirProduto(
    String atendimentoId,
    Produto produto, {
    double? qtd,
  }) {
    final idx = _sessions.indexWhere((s) => s.id == atendimentoId);
    if (idx < 0) return const AddItemOutcome.fail(_atendimentoFechado);

    final atendimento = _sessions[idx];
    if (atendimento.travado) {
      return atendimento.status == AtendimentoStatus.aConfirmar
          ? const AddItemOutcome.fail(_vendaAConfirmar)
          : const AddItemOutcome.fail(_atendimentoEmPagamento);
    }

    _sessions[idx] = atendimento.addProduto(produto, qtd: qtd);
    notifyListeners();
    return AddItemOutcome.ok(produto);
  }

  @override
  void dispose() {
    _descartado = true;
    super.dispose();
  }

  /// Uma resposta pode chegar depois do descarte (ex.: saída da tela).
  @override
  void notifyListeners() {
    if (!_descartado) super.notifyListeners();
  }

  void _mutateActive(Atendimento Function(Atendimento) f) {
    if (_activeId == null) return;
    final idx = _sessions.indexWhere((s) => s.id == _activeId);
    if (idx < 0 || _sessions[idx].travado) return;
    _sessions[idx] = f(_sessions[idx]);
    notifyListeners();
  }

  void _passivarAtivoSeDigitando() {
    if (_activeId == null) return;
    final idx = _sessions.indexWhere((s) => s.id == _activeId);
    if (idx < 0) return;
    final s = _sessions[idx];
    if (s.status == AtendimentoStatus.digitando) {
      _sessions[idx] = s.marcarComoStatus(AtendimentoStatus.aguardando);
    }
  }
}
