import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/domain/entities/atendimento.dart';
import 'package:rabbit_pdv/domain/enums/atendimento_status.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/sessions_controller.dart';

import '../../helpers/produtos_repository_falso.dart';

void main() {
  late ProdutosRepositoryFalso repo;
  late SessionsController sessions;

  setUp(() {
    repo = ProdutosRepositoryFalso();
    sessions = SessionsController(repo);
  });

  Atendimento atendimento(String id) =>
      sessions.sessions.firstWhere((s) => s.id == id);

  List<String> skus(String id) =>
      atendimento(id).itens.map((i) => i.sku).toList();

  test('itens entram na ordem da leitura, não na da resposta', () async {
    final id = sessions.activeId!;
    final a = sessions.adicionarPorBarcode('A');
    final b = sessions.adicionarPorBarcode('B');
    expect(repo.leituras.map((l) => l.texto), ['A', 'B']);

    repo.leituras[1].responder(produtoDeTeste('B'));
    await pumpEventQueue();
    expect(skus(id), isEmpty);

    repo.leituras[0].responder(produtoDeTeste('A'));
    await Future.wait([a, b]);
    expect(skus(id), ['A', 'B']);
  });

  test('trocar de aba no meio não muda o cliente do item', () async {
    final primeiro = sessions.activeId!;
    final leitura = sessions.adicionarPorBarcode('A');
    sessions.novoAtendimento();
    final segundo = sessions.activeId!;

    repo.leituras.single.responder(produtoDeTeste('A'));

    expect((await leitura).sucesso, isTrue);
    expect(skus(primeiro), ['A']);
    expect(skus(segundo), isEmpty);
  });

  test('aba fechada antes da resposta: recusa e não toca nas outras', () async {
    final primeiro = sessions.activeId!;
    final leitura = sessions.adicionarPorBarcode('A');
    sessions.fechar(primeiro);

    repo.leituras.single.responder(produtoDeTeste('A'));

    final outcome = await leitura;
    expect(outcome.sucesso, isFalse);
    expect(
      (outcome.erro! as BusinessRuleFailure).code,
      'ATENDIMENTO_FECHADO',
    );
    expect(sessions.active!.estaVazio, isTrue);
  });

  test('leitura pendente só é baixada depois da última resposta', () async {
    final id = sessions.activeId!;
    final a = sessions.adicionarPorBarcode('A');
    final b = sessions.adicionarPorBarcode('B');
    expect(sessions.temLeituraPendente(id), isTrue);

    repo.leituras[0].responder(produtoDeTeste('A'));
    await a;
    expect(sessions.temLeituraPendente(id), isTrue);

    repo.leituras[1].falhar(const NotFoundFailure('Não cadastrado'));
    await b;
    expect(sessions.temLeituraPendente(id), isFalse);
  });

  test('erro inesperado numa leitura não trava as próximas', () async {
    final id = sessions.activeId!;
    final a = sessions.adicionarPorBarcode('A');
    final b = sessions.adicionarPorBarcode('B');

    repo.leituras[0].lancar(StateError('defeito'));
    repo.leituras[1].responder(produtoDeTeste('B'));

    expect((await a).erro, isA<UnknownFailure>());
    expect((await b).sucesso, isTrue);
    expect(skus(id), ['B']);
    expect(sessions.temLeituraPendente(id), isFalse);
  });

  test('atendimento em pagamento recusa item novo', () async {
    sessions.adicionarProduto(produtoDeTeste('A'));
    final id = sessions.activeId!;
    sessions.marcarProntoParaPagamento();

    final leitura = sessions.adicionarPorBarcode('B');
    repo.leituras.single.responder(produtoDeTeste('B'));

    expect(
      ((await leitura).erro! as BusinessRuleFailure).code,
      'ATENDIMENTO_EM_PAGAMENTO',
    );
    expect(sessions.adicionarProduto(produtoDeTeste('C')).sucesso, isFalse);
    expect(skus(id), ['A']);
  });

  test('concluir a venda remove o atendimento pago, não o ativo', () {
    final pago = sessions.activeId!;
    sessions.marcarProntoParaPagamento();
    sessions.novoAtendimento();
    final outro = sessions.activeId!;
    sessions.adicionarProduto(produtoDeTeste('A'));

    sessions.finalizarVenda(pago, const []);

    expect(sessions.sessions.map((s) => s.id), [outro]);
    expect(sessions.activeId, outro);
    expect(skus(outro), ['A']);
  });

  test('venda recusada com outra aba ativa volta como aguardando', () {
    final recusado = sessions.activeId!;
    sessions.marcarProntoParaPagamento();
    sessions.novoAtendimento();

    sessions.retomarDigitacao(recusado);

    expect(atendimento(recusado).status, AtendimentoStatus.aguardando);
    expect(sessions.active!.status, AtendimentoStatus.digitando);
  });

  test('resposta depois do descarte não lança', () async {
    final leitura = sessions.adicionarPorBarcode('A');
    sessions.dispose();
    repo.leituras.single.responder(produtoDeTeste('A'));
    await expectLater(leitura, completes);
  });
}
