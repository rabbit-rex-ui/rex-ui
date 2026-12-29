import 'package:equatable/equatable.dart';

import 'package:rabbit_pdv/domain/enums/unidade_medida.dart';
import 'package:rabbit_pdv/domain/entities/produto.dart';

class ItemAtendimento extends Equatable {
  final int id;

  /// UUID do produto no backend. Necessário para registrar a venda (§5.4).
  final String produtoId;

  final String sku;
  final String nome;
  final double qtd;
  final double preco;
  final UnidadeMedida un;
  final double? descontoLinha;
  final String? observacao;

  double get total => (qtd * preco) - (descontoLinha ?? 0);

  const ItemAtendimento({
    required this.id,
    required this.produtoId,
    required this.sku,
    required this.nome,
    required this.qtd,
    required this.preco,
    required this.un,
    this.descontoLinha,
    this.observacao,
  });

  factory ItemAtendimento.fromProduto(
    Produto produto, {
    required int id,
    double? qtdInicial,
  }) {
    final qtd = qtdInicial ?? (produto.un == UnidadeMedida.kg ? 0.5 : 1.0);
    return ItemAtendimento(
      id: id,
      produtoId: produto.id, // ⚠️ confirmar nome do campo em produto.dart
      sku: produto.sku,
      nome: produto.nome,
      qtd: qtd,
      preco: produto.preco,
      un: produto.un,
    );
  }

  /// A parte desta linha a anular: [quantidade] e o desconto proporcional a ela.
  /// Pedir a quantidade toda, ou mais, devolve a linha inteira.
  ItemAtendimento parte(double quantidade) {
    if (quantidade >= qtd) return this;
    final desconto = descontoLinha;
    return copyWith(
      qtd: _arredondar(quantidade, 4),
      descontoLinha: desconto == null
          ? null
          : _arredondar(desconto * quantidade / qtd, 2),
    );
  }

  /// O que sobra da linha depois de tirar a [parte] anulada.
  ItemAtendimento menos(ItemAtendimento parte) {
    final desconto = descontoLinha;
    return copyWith(
      qtd: _arredondar(qtd - parte.qtd, 4),
      descontoLinha: desconto == null
          ? null
          : _arredondar(desconto - (parte.descontoLinha ?? 0), 2),
    );
  }

  /// Tira o resíduo do `double` (0,5 − 0,1 − 0,1…), que deixaria uma linha com
  /// quantidade quase zero.
  static double _arredondar(double v, int casas) =>
      double.parse(v.toStringAsFixed(casas));

  ItemAtendimento copyWith({
    double? qtd,
    double? preco,
    double? descontoLinha,
    String? observacao,
  }) {
    return ItemAtendimento(
      id: id,
      produtoId: produtoId,
      sku: sku,
      nome: nome,
      qtd: qtd ?? this.qtd,
      preco: preco ?? this.preco,
      un: un,
      descontoLinha: descontoLinha ?? this.descontoLinha,
      observacao: observacao ?? this.observacao,
    );
  }

  @override
  List<Object?> get props => [
    id,
    produtoId,
    sku,
    nome,
    qtd,
    preco,
    un,
    descontoLinha,
  ];
}
