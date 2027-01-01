import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/navegador/erp_web.dart';

void main() {
  String? endereco(String base, {required bool emRelease}) =>
      ErpWeb.enderecoDelivery(base: base, emRelease: emRelease)?.toString();

  test('monta o endereço dos pedidos, com ou sem barra no fim', () {
    const esperado = 'https://app.exemplo.com.br/vendas/pedidos';
    expect(endereco('https://app.exemplo.com.br', emRelease: true), esperado);
    expect(endereco('https://app.exemplo.com.br/', emRelease: true), esperado);
  });

  test('http só fora de release', () {
    expect(
      endereco('http://localhost:5000', emRelease: false),
      'http://localhost:5000/vendas/pedidos',
    );
    expect(endereco('http://localhost:5000', emRelease: true), isNull);
  });

  test('recusa endereço vazio, sem esquema ou de outro tipo', () {
    for (final base in ['', 'app.exemplo.com.br', 'file:///C:/Windows']) {
      expect(endereco(base, emRelease: false), isNull, reason: base);
    }
  });
}
