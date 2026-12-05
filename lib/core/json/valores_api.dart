/// Arredondamento dos números ENVIADOS ao backend, num lugar só.
///
/// O backend aceita dinheiro com 2 casas e quantidade com 4 (o limite da
/// NFC-e) e vai recusar com 400 o que vier com mais (respostas de integração
/// v1 §7.1). Contas em `double` deixam resíduo (`0.1 + 0.2` vira
/// `0.30000000000000004`), então todo `toJson` passa os números por aqui.
///
/// Inteiros saem como estão: `2` continua `2` no JSON, não `2.0`.
abstract final class ValoresApi {
  /// Valor monetário com no máximo 2 casas.
  static num dinheiro(num v) => _arredondar(v, 2);

  /// Como [dinheiro], mas preserva `null` (campo opcional, omitido do JSON).
  static num? dinheiroOuNulo(num? v) => v == null ? null : dinheiro(v);

  /// Quantidade (inclusive peso em kg) com no máximo 4 casas.
  static num quantidade(num v) => _arredondar(v, 4);

  /// Como [quantidade], mas preserva `null`.
  static num? quantidadeOuNula(num? v) => v == null ? null : quantidade(v);

  static num _arredondar(num v, int casas) =>
      v is int ? v : double.parse(v.toStringAsFixed(casas));
}
