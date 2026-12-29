import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/domain/entities/item_atendimento.dart';
import 'package:rabbit_pdv/domain/enums/unidade_medida.dart';
import 'package:rabbit_pdv/features/pdv/data/anulacao_repository.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/anular_item_dtos.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/anular_item_controller.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/anulacoes.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/sessions_controller.dart';

import '../../helpers/produtos_repository_falso.dart';

class _AnulacaoFalso implements AnulacaoRepository {
  final pedidos = <AnularItemRequest>[];

  /// Falha por número de chamada (a partir de 0). Fora do mapa: sucesso.
  final falhas = <int, Failure>{};

  @override
  Future<Result<AnularItemResponse, Failure>> anularItem(
    AnularItemRequest request,
  ) async {
    final falha = falhas[pedidos.length];
    pedidos.add(request);
    if (falha != null) return Err(falha);
    return Ok(
      AnularItemResponse(
        id: 'a',
        eventId: request.eventId,
        voidedAt: '',
        authorizedByEmployeeId: 'sup',
        idempotent: false,
      ),
    );
  }
}

void main() {
  late _AnulacaoFalso repo;
  late SessionsController sessions;
  late Anulacoes anulacoes;
  late String id;

  setUp(() {
    repo = _AnulacaoFalso();
    sessions = SessionsController(ProdutosRepositoryFalso());
    anulacoes = Anulacoes(repo, sessions, caixaId: () => 'caixa');
    id = sessions.activeId!;
  });

  AnularItensController iniciar(List<ItemAtendimento> itens) =>
      anulacoes.iniciar(sessions.porId(id)!, itens)!
        ..setReason(ReasonCategory.wrongScan);

  Future<bool> autorizar(AnularItensController c) =>
      c.autorizar(loginCode: '10000001', password: 'segredo');

  List<ItemAtendimento> itens() => sessions.porId(id)!.itens;

  test('"−" anula só a parte e deixa o resto na linha', () async {
    sessions.adicionarProduto(produtoDeTeste('A'), qtd: 3);

    expect(await autorizar(iniciar([itens().single.parte(1)])), isTrue);

    expect(repo.pedidos.single.quantity, 1);
    expect(repo.pedidos.single.cartRef, id);
    expect(itens().single.qtd, 2);
  });

  test('recusa do supervisor não mexe no carrinho', () async {
    sessions.adicionarProduto(produtoDeTeste('A'), qtd: 3);
    repo.falhas[0] = const BusinessRuleFailure('Senha errada', code: 'x');
    final c = iniciar([itens().single.parte(1)]);

    expect(await autorizar(c), isFalse);
    expect(c.errorMessage, 'Senha errada');
    expect(itens().single.qtd, 3);
  });

  test('sem resposta: outro diálogo repete o mesmo eventId', () async {
    sessions.adicionarProduto(produtoDeTeste('A'), qtd: 3);
    repo.falhas[0] = const NetworkFailure('Tempo de conexão esgotado.');

    await autorizar(iniciar([itens().single.parte(1)]));
    await autorizar(iniciar([itens().single.parte(1)]));
    await autorizar(iniciar([itens().single.parte(1)]));

    final eventos = repo.pedidos.map((p) => p.eventId).toList();
    expect(eventos[1], eventos[0], reason: 'mesma operação');
    expect(eventos[2], isNot(eventos[1]), reason: 'a anterior foi confirmada');
    expect(itens().single.qtd, 1);
  });

  test('vários itens: para no erro e continua dos que faltam', () async {
    for (final sku in ['A', 'B', 'C']) {
      sessions.adicionarProduto(produtoDeTeste(sku));
    }
    repo.falhas[1] = const NetworkFailure('Tempo de conexão esgotado.');
    final c = iniciar(itens());

    expect(await autorizar(c), isFalse);
    expect(c.anulados, 1);
    expect(itens().map((i) => i.sku), ['B', 'C']);
    expect(sessions.fechar(id), isFalse, reason: 'ainda há itens');

    expect(await autorizar(c), isTrue);
    expect(repo.pedidos.map((p) => p.sku), ['A', 'B', 'B', 'C']);
    expect(repo.pedidos[2].eventId, repo.pedidos[1].eventId);
    expect(repo.pedidos.map((p) => p.cartRef).toSet(), {id});
    expect(sessions.fechar(id), isTrue);
  });

  test('unidade lida durante a liberação continua no carrinho', () async {
    sessions.adicionarProduto(produtoDeTeste('A'));
    final c = iniciar(itens());
    sessions.adicionarProduto(produtoDeTeste('A'));

    await autorizar(c);

    expect(itens().single.qtd, 1);
  });

  test('sem caixa aberto não há anulação', () {
    sessions.adicionarProduto(produtoDeTeste('A'));
    final semCaixa = Anulacoes(repo, sessions, caixaId: () => null);
    expect(semCaixa.iniciar(sessions.porId(id)!, itens()), isNull);
  });

  group('ItemAtendimento.parte', () {
    const linha = ItemAtendimento(
      id: 1,
      produtoId: 'p',
      sku: 'A',
      nome: 'A',
      qtd: 3,
      preco: 10,
      un: UnidadeMedida.un,
      descontoLinha: 1,
    );

    test('divide o desconto sem perder centavo', () {
      final parte = linha.parte(1);
      expect(parte.descontoLinha, 0.33);
      expect(linha.menos(parte).descontoLinha, 0.67);
    });

    test('pedir mais do que há devolve a linha inteira', () {
      expect(linha.parte(5), linha);
    });

    test('peso não deixa resíduo de double', () {
      const peso = ItemAtendimento(
        id: 1,
        produtoId: 'p',
        sku: 'A',
        nome: 'A',
        qtd: 0.5,
        preco: 10,
        un: UnidadeMedida.kg,
      );
      var resto = peso;
      for (var i = 0; i < 4; i++) {
        resto = resto.menos(resto.parte(0.1));
      }
      expect(resto.qtd, 0.1);
      expect(resto.parte(0.1), resto, reason: 'o último "−" leva a linha');
    });
  });
}
