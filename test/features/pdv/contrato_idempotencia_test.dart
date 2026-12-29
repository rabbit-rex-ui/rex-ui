import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/auth/trusted_device_store.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/network/relogio_servidor.dart';
import 'package:rabbit_pdv/core/network/token_store.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/features/fiscal/data/nota_fiscal_repository.dart';
import 'package:rabbit_pdv/features/pdv/data/anulacao_repository.dart';
import 'package:rabbit_pdv/features/pdv/data/caixa_repository.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/anular_item_dtos.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/caixa_dtos.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/envio_venda.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/movimento_caixa_dtos.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_request.dart';
import 'package:rabbit_pdv/features/pdv/data/vendas_repository.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/sangria_controller.dart';

import '../../helpers/http_falso.dart';

/// O que sai na rede e como os erros voltam (respostas do catálogo local v2
/// §3.3 e da contingência v2 §5.2).
void main() {
  late AdapterHttpFalso http;

  ApiClient criar(int status, Map<String, Object?> corpo) {
    http = AdapterHttpFalso((_) => respostaJson(status, corpo));
    final c = ApiClient(
      baseUrl: 'http://teste.invalid',
      tokens: InMemoryTokenStore(),
      trustedDevices: TrustedDeviceStore(),
      relogio: RelogioServidor(),
      onSessionExpired: () {},
    );
    c.raw.httpClientAdapter = http;
    return c;
  }

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('a venda leva a chave e o corpo exatamente como montados', () async {
    final envio = EnvioVenda(
      const RegistrarVendaRequest(
        terminalId: 'PDV-01',
        cashierId: 'op',
        defaultWarehouseId: 'w',
        itens: [VendaItemDto(produtoId: 'p', quantidade: 1)],
        pagamentos: [
          VendaPagamentoDto(methodType: PaymentMethodType.cash, amount: 10),
        ],
      ),
    );
    final repo = VendasRepositoryImpl(criar(503, const {}));
    await repo.registrar(envio);
    await repo.registrar(envio);

    for (final RequestOptions p in http.pedidos) {
      expect(p.headers['Idempotency-Key'], envio.chave);
      expect(p.data, envio.corpo);
      expect(p.contentType, startsWith('application/json'));
    }
  });

  test('abrir e fechar caixa levam a chave', () async {
    final repo = CaixaRepositoryImpl(criar(503, const {}));
    await repo.abrir(
      const AbrirCaixaRequest(
        cashRegisterId: 'c',
        openedBy: 'op',
        openingFloat: 0,
      ),
      idempotencyKey: 'k1',
    );
    await repo.fechar(
      's',
      const FecharCaixaRequest(blindClose: true),
      idempotencyKey: 'k2',
    );

    expect(
      http.pedidos.map((p) => p.headers['Idempotency-Key']),
      ['k1', 'k2'],
    );
  });

  test('consulta de nota espera 25 s', () async {
    await NotaFiscalRepositoryImpl(criar(503, const {})).consultar('n');
    expect(http.pedidos.single.receiveTimeout, const Duration(seconds: 25));
  });

  group('supervisor na anulação', () {
    Future<Failure> falha(int status, String code) async {
      final r = await AnulacaoRepositoryImpl(
        criar(status, {'code': code, 'detail': 'texto do servidor'}),
      ).anularItem(
        const AnularItemRequest(
          eventId: 'e',
          cashSessionId: 's',
          supervisorLoginCode: '1',
          supervisorPassword: 'x',
          sku: 'A',
          productName: 'A',
          quantity: 1,
          unitPrice: 1,
          reasonCategory: 'WRONG_SCAN',
        ),
      );
      return switch (r) {
        Ok() => fail('esperava falha'),
        Err(:final failure) => failure,
      };
    }

    test('aceita os nomes das duas rotas', () async {
      for (final code in [
        'stepup_credencial_invalida',
        'stepup-invalid-credential',
      ]) {
        expect(
          (await falha(401, code)).message,
          'Código ou senha do supervisor inválidos.',
        );
      }
      for (final code in ['stepup_bloqueado', 'stepup-locked']) {
        expect((await falha(403, code)).message, contains('bloqueado'));
      }
      for (final code in ['stepup_negado', 'stepup-denied']) {
        expect((await falha(403, code)).message, contains('permissão'));
      }
    });

    test('login vencido do operador não vira senha errada', () async {
      expect(
        (await falha(401, 'nao_autenticado')).message,
        contains('login do operador'),
      );
    });
  });

  test('chave reusada na sangria não manda refazer sem conferir', () async {
    final c = SangriaController(
      CaixaRepositoryImpl(criar(422, {'code': 'idempotency_key_reuse'})),
      sessionId: 's',
      tipo: MovimentoTipo.reinforcement,
    )..setAmount(10);

    expect(await c.registrar(), isNull);
    expect(c.errorMessage, contains('Confira os movimentos'));
  });
}
