import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/format/time_formatter.dart';
import 'package:rabbit_pdv/core/json/valores_api.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_request.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_response.dart';

void main() {
  group('ValoresApi', () {
    test('dinheiro sai com no máximo 2 casas, sem resíduo de double', () {
      expect(ValoresApi.dinheiro(0.1 + 0.2), 0.3);
      expect(ValoresApi.dinheiro(19.999), 20.0);
      expect(ValoresApi.dinheiro(9.9), 9.9);
    });

    test('quantidade sai com no máximo 4 casas (limite da NFC-e)', () {
      expect(ValoresApi.quantidade(0.123456), 0.1235);
      expect(ValoresApi.quantidade(1.5), 1.5);
    });

    test('inteiro continua inteiro no JSON', () {
      expect(ValoresApi.quantidade(2), isA<int>());
      expect(ValoresApi.dinheiro(10), isA<int>());
    });

    test('opcionais preservam null', () {
      expect(ValoresApi.dinheiroOuNulo(null), isNull);
      expect(ValoresApi.quantidadeOuNula(null), isNull);
    });

    test('a venda serializa quantidade e valores já arredondados', () {
      final json = const RegistrarVendaRequest(
        terminalId: 'PDV-01',
        cashierId: 'op',
        defaultWarehouseId: 'dep',
        headerDiscount: 0.1 + 0.2,
        itens: [VendaItemDto(produtoId: 'p', quantidade: 0.333333)],
        pagamentos: [
          VendaPagamentoDto(methodType: PaymentMethodType.cash, amount: 20.005),
        ],
      ).toJson();

      expect(json['headerDiscount'], 0.3);
      final item = (json['itens'] as List).single as Map<String, dynamic>;
      expect(item['quantidade'], 0.3333);
      final pagamento =
          (json['pagamentos'] as List).single as Map<String, dynamic>;
      expect(pagamento['amount'], closeTo(20.0, 0.011));
    });
  });

  group('TimeFormatter.espera', () {
    test('formata o tempo de espera do Retry-After', () {
      expect(TimeFormatter.espera(null), 'em instantes');
      expect(TimeFormatter.espera(Duration.zero), 'em instantes');
      expect(TimeFormatter.espera(const Duration(seconds: 40)), 'em 40 s');
      expect(TimeFormatter.espera(const Duration(seconds: 61)), 'em 2 min');
    });
  });

  group('CashCeilingStatus', () {
    test('lê a previsão e o aviso preventivo', () {
      final s = CashCeilingStatus.tryParse({
        'nivel': 'AMARELO',
        'mode': 'IMMEDIATE',
        'ceiling': 2000,
        'currentCash': 1650.5,
        'minutosParaTeto': 12.5,
        'taxaCashPorMinuto': 28,
        'avisoPreventivo': true,
      })!;

      expect(s.nivel, NivelTeto.amarelo);
      expect(s.minutosParaTeto, 12.5);
      expect(s.taxaCashPorMinuto, 28);
      expect(s.avisoPreventivo, isTrue);
    });

    test('previsão ausente vira null e o aviso fica desligado', () {
      final s = CashCeilingStatus.tryParse({'nivel': 'VERDE'})!;
      expect(s.minutosParaTeto, isNull);
      expect(s.avisoPreventivo, isFalse);
    });

    test('campo ausente na resposta → null', () {
      expect(CashCeilingStatus.tryParse(null), isNull);
    });
  });
}
