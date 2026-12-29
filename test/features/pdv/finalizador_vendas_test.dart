import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/failures/failure_codes.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/domain/enums/atendimento_status.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/envio_venda.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_request.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_response.dart';
import 'package:rabbit_pdv/features/pdv/data/vendas_repository.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/finalizar_venda.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/sessions_controller.dart';

import '../../helpers/produtos_repository_falso.dart';

class _VendasFalso implements VendasRepository {
  final envios = <EnvioVenda>[];
  final respostas = <Result<RegistrarVendaResponse, Failure>>[];

  @override
  Future<Result<RegistrarVendaResponse, Failure>> registrar(
    EnvioVenda envio,
  ) async {
    envios.add(envio);
    return respostas.removeAt(0);
  }
}

final _ok = Ok<RegistrarVendaResponse, Failure>(
  RegistrarVendaResponse(
    vendaId: 'v1',
    saleNumber: 1,
    subtotal: 10,
    discountAmount: 0,
    total: 10,
    paidAmount: 10,
    change: 0,
    finalizedAt: DateTime.utc(2026, 12, 29),
  ),
);

Err<RegistrarVendaResponse, Failure> _erro(Failure f) => Err(f);

const _semResposta = NetworkFailure('Tempo de conexão esgotado.');

RegistrarVendaRequest _venda({num quantidade = 1}) => RegistrarVendaRequest(
  terminalId: 'PDV-01',
  cashierId: 'op',
  defaultWarehouseId: 'w',
  itens: [VendaItemDto(produtoId: 'p', quantidade: quantidade)],
  pagamentos: const [
    VendaPagamentoDto(methodType: PaymentMethodType.cash, amount: 10),
  ],
);

void main() {
  late _VendasFalso repo;
  late SessionsController sessions;
  late FinalizadorVendas vendas;
  late String id;

  setUp(() {
    repo = _VendasFalso();
    sessions = SessionsController(ProdutosRepositoryFalso());
    vendas = FinalizadorVendas(repo, sessions);
    id = sessions.activeId!;
    sessions.adicionarProduto(produtoDeTeste('A'));
    sessions.marcarProntoParaPagamento();
  });

  test('sem resposta: trava, e o reenvio repete a chave e o corpo', () async {
    repo.respostas.addAll([_erro(_semResposta), _ok]);

    expect(
      await vendas.enviar(id, _venda(), const []),
      isA<VendaAConfirmar>(),
    );
    expect(sessions.porId(id)!.status, AtendimentoStatus.aConfirmar);
    expect(sessions.adicionarProduto(produtoDeTeste('B')).sucesso, isFalse);
    expect(sessions.fechar(id), isFalse);

    expect(await vendas.reenviar(id), isA<VendaConcluida>());
    expect(repo.envios[1].chave, repo.envios[0].chave);
    expect(repo.envios[1].corpo, repo.envios[0].corpo);
    expect(sessions.porId(id), isNull);
  });

  test('enviar de novo com tentativa em aberto não cria outra venda', () async {
    repo.respostas.addAll([_erro(_semResposta), _ok]);
    await vendas.enviar(id, _venda(), const []);
    await vendas.enviar(id, _venda(quantidade: 9), const []);

    expect(repo.envios[1].chave, repo.envios[0].chave);
    expect(repo.envios[1].corpo, repo.envios[0].corpo);
  });

  test('recusa clara: libera a edição, e a próxima tem chave nova', () async {
    repo.respostas.addAll([
      _erro(
        const BusinessRuleFailure(
          'Pagamento não cobre o total',
          code: 'venda_invalida',
          statusCode: 422,
        ),
      ),
      _ok,
    ]);

    expect(await vendas.enviar(id, _venda(), const []), isA<VendaRejeitada>());
    expect(sessions.porId(id)!.travado, isFalse);

    await vendas.enviar(id, _venda(), const []);
    expect(repo.envios[1].chave, isNot(repo.envios[0].chave));
  });

  group('primeiro envio que não alcançou a venda libera a edição:', () {
    final casos = <String, Failure>{
      '400': const ValidationFailure('inválido'),
      '401': const NetworkFailure('Sessão expirada.', statusCode: 401),
      '403': const BusinessRuleFailure(
        'negado',
        code: FailureCodes.acessoNegado,
        statusCode: 403,
      ),
      '429': const NetworkFailure('Muitas tentativas.', statusCode: 429),
      'caixa bloqueado': const BusinessRuleFailure(
        'teto',
        code: FailureCodes.caixaBloqueado,
        statusCode: 409,
      ),
    };
    casos.forEach((nome, falha) {
      test(nome, () async {
        repo.respostas.add(_erro(falha));
        await vendas.enviar(id, _venda(), const []);
        expect(sessions.porId(id)!.travado, isFalse);
      });
    });
  });

  group('primeiro envio de resultado incerto trava:', () {
    final casos = <String, Failure>{
      '500': const NetworkFailure('erro', statusCode: 500),
      '503': const NetworkFailure('erro', statusCode: 503),
      '201 ilegível': const UnknownFailure('Resposta inválida do servidor.'),
      'em processamento': const BusinessRuleFailure(
        'em andamento',
        code: FailureCodes.idempotencyInProgress,
        statusCode: 409,
      ),
      'chave reusada': const BusinessRuleFailure(
        'reuso',
        code: FailureCodes.idempotencyKeyReuse,
        statusCode: 422,
      ),
    };
    casos.forEach((nome, falha) {
      test(nome, () async {
        repo.respostas.add(_erro(falha));
        await vendas.enviar(id, _venda(), const []);
        expect(sessions.porId(id)!.status, AtendimentoStatus.aConfirmar);
      });
    });
  });

  group('reenvio barrado antes da venda continua a confirmar:', () {
    final casos = <String, Failure>{
      '401': const NetworkFailure('Sessão expirada.', statusCode: 401),
      '403': const BusinessRuleFailure(
        'negado',
        code: FailureCodes.acessoNegado,
        statusCode: 403,
      ),
      '429': const NetworkFailure('Muitas tentativas.', statusCode: 429),
    };
    casos.forEach((nome, falha) {
      test(nome, () async {
        repo.respostas.addAll([_erro(_semResposta), _erro(falha), _ok]);
        await vendas.enviar(id, _venda(), const []);
        expect(await vendas.reenviar(id), isA<VendaAConfirmar>());
        expect(sessions.porId(id)!.status, AtendimentoStatus.aConfirmar);

        await vendas.reenviar(id);
        expect(repo.envios.map((e) => e.chave).toSet(), hasLength(1));
      });
    });
  });

  test('venda_ja_registrada conta como enviada', () async {
    repo.respostas.add(
      _erro(
        const BusinessRuleFailure(
          'já registrada',
          code: FailureCodes.vendaJaRegistrada,
          statusCode: 409,
        ),
      ),
    );
    expect(
      await vendas.enviar(id, _venda(), const []),
      isA<VendaJaRegistrada>(),
    );
    expect(sessions.porId(id), isNull);
  });

  test('pausar uma venda a confirmar não a destrava', () async {
    repo.respostas.add(_erro(_semResposta));
    await vendas.enviar(id, _venda(), const []);

    sessions.pausarAtivo();
    sessions.alternarPara(id);

    expect(sessions.porId(id)!.status, AtendimentoStatus.aConfirmar);
  });
}
