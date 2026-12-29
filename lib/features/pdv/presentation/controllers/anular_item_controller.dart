import 'package:flutter/foundation.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/domain/entities/item_atendimento.dart';
import 'package:rabbit_pdv/features/pdv/data/anulacao_repository.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/anular_item_dtos.dart';
import 'package:uuid/uuid.dart';

/// Motivos da anulação. `wire` é o valor de contrato enviado ao backend.
enum ReasonCategory {
  wrongScan('WRONG_SCAN', 'Bipagem errada'),
  duplicateScan('DUPLICATE_SCAN', 'Item duplicado'),
  customerGaveUp('CUSTOMER_GAVE_UP', 'Cliente desistiu'),
  priceDisagreement('PRICE_DISAGREEMENT', 'Discordância de preço'),
  other('OTHER', 'Outro');

  const ReasonCategory(this.wire, this.label);
  final String wire;
  final String label;
}

/// `eventId` das anulações ainda sem confirmação.
///
/// Fica fora do diálogo de propósito. Se a resposta se perde e o operador
/// cancela e tenta de novo, o `eventId` precisa ser o mesmo; senão o servidor
/// registraria duas anulações do mesmo item.
class EventosAnulacao {
  final Map<(String, int), Map<double, String>> _emAberto = {};

  /// A quantidade entra na chave: anular 1 de 3 e anular os 3 são operações
  /// diferentes.
  String idPara(String cartRef, ItemAtendimento item) => _emAberto
      .putIfAbsent((cartRef, item.id), () => {})
      .putIfAbsent(item.qtd, () => const Uuid().v7());

  /// Anulação confirmada: a próxima, na mesma linha, é outra operação.
  void concluir(String cartRef, ItemAtendimento item) =>
      _emAberto.remove((cartRef, item.id));
}

/// Orquestra UMA liberação do fiscal/gerente, para um item ou vários.
///
/// Não existe rota para anular o atendimento inteiro: com vários itens, vai uma
/// anulação por linha, em sequência, com a mesma credencial e o mesmo motivo.
/// Se parar no meio, só as linhas confirmadas saem do carrinho, e a próxima
/// tentativa continua das que faltam.
///
/// Descartável: um controller por liberação. Crie por `Anulacoes.iniciar`.
class AnularItensController extends ChangeNotifier {
  AnularItensController(
    this._repo,
    this._eventos, {
    required this.cashSessionId,
    required this.cartRef,
    required List<ItemAtendimento> itens,
    required this.aoAnular,
  }) : assert(itens.isNotEmpty, 'nada a anular'),
       total = itens.length,
       _restantes = [...itens];

  final AnulacaoRepository _repo;
  final EventosAnulacao _eventos;

  final String cashSessionId;
  final String cartRef;

  /// Chamado a cada item confirmado pelo servidor, e só então.
  final void Function(ItemAtendimento item) aoAnular;

  /// Quantos itens a liberação cobre.
  final int total;

  final List<ItemAtendimento> _restantes;
  List<ItemAtendimento> get restantes => List.unmodifiable(_restantes);
  int get anulados => total - _restantes.length;

  bool _descartado = false;

  bool _loading = false;
  bool get loading => _loading;

  bool _obscurePassword = true;
  bool get obscurePassword => _obscurePassword;

  String? _errorMessage;
  String? get errorMessage => _errorMessage;

  ReasonCategory? _reason;
  ReasonCategory? get reason => _reason;

  String _reasonNote = '';
  String get reasonNote => _reasonNote;

  bool get _reasonOk =>
      _reason != null &&
      (_reason != ReasonCategory.other || _reasonNote.trim().isNotEmpty);

  /// Habilita a CTA "Autorizar". Credenciais vazias são validadas no submit.
  bool get podeAutorizar => _reasonOk && !_loading;

  void toggleObscure() {
    _obscurePassword = !_obscurePassword;
    notifyListeners();
  }

  void setReason(ReasonCategory r) {
    _reason = r;
    _errorMessage = null;
    notifyListeners();
  }

  void setReasonNote(String v) {
    _reasonNote = v;
    _errorMessage = null;
    notifyListeners();
  }

  void clearError() {
    if (_errorMessage == null) return;
    _errorMessage = null;
    notifyListeners();
  }

  /// `true` quando todos os itens foram anulados; `false` em falha, com
  /// [errorMessage] preenchido. A senha não é guardada: vive só nesta chamada.
  Future<bool> autorizar({
    required String loginCode,
    required String password,
  }) async {
    if (_loading) return false;

    final code = loginCode.trim();
    if (code.isEmpty || password.isEmpty) {
      return _falhar('Informe o código e a senha do supervisor.');
    }
    if (_reason == null) {
      return _falhar('Selecione o motivo da anulação.');
    }
    if (!_reasonOk) {
      return _falhar('Descreva o motivo (obrigatório para "Outro").');
    }

    _loading = true;
    _errorMessage = null;
    notifyListeners();

    while (_restantes.isNotEmpty) {
      final item = _restantes.first;
      final result = await _repo.anularItem(_montar(item, code, password));
      switch (result) {
        case Err(:final failure):
          return _falhar(failure.message);
        case Ok():
          _eventos.concluir(cartRef, item);
          _restantes.removeAt(0);
          aoAnular(item);
          notifyListeners();
      }
    }

    _loading = false;
    notifyListeners();
    return true;
  }

  bool _falhar(String mensagem) {
    _loading = false;
    _errorMessage = mensagem;
    notifyListeners();
    return false;
  }

  AnularItemRequest _montar(
    ItemAtendimento item,
    String loginCode,
    String password,
  ) => AnularItemRequest(
    eventId: _eventos.idPara(cartRef, item),
    cartRef: cartRef,
    cashSessionId: cashSessionId,
    supervisorLoginCode: loginCode,
    supervisorPassword: password,
    productId: _uuidOrNull(item.produtoId),
    sku: item.sku,
    productName: item.nome,
    quantity: item.qtd,
    unitPrice: item.preco,
    lineDiscountAmount: item.descontoLinha ?? 0,
    reasonCategory: _reason!.wire,
    reasonNote: _reason == ReasonCategory.other ? _reasonNote.trim() : null,
    clientReportedAt: DateTime.now().toUtc().toIso8601String(),
  );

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
}

/// Produto de catálogo real traz UUID; produto de mock traz "mock-...".
/// O contrato pede `productId: uuid|null` — então mandamos null quando não for
/// um UUID, evitando 400 por id malformado.
String? _uuidOrNull(String s) {
  final re = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-'
    r'[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );
  return re.hasMatch(s) ? s : null;
}
