import 'dart:async';

import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/domain/entities/produto.dart';
import 'package:rabbit_pdv/domain/enums/unidade_medida.dart';
import 'package:rabbit_pdv/domain/repositories/produtos_repository.dart';

Produto produtoDeTeste(String codigo) => Produto(
  id: 'id-$codigo',
  sku: codigo,
  barcode: codigo,
  nome: 'Produto $codigo',
  categoria: 'Teste',
  preco: 10,
  un: UnidadeMedida.un,
);

/// Pedido em aberto: o teste decide quando, e em que ordem, cada um responde.
class ChamadaPendente<T> {
  ChamadaPendente(this.texto);

  final String texto;
  final _resposta = Completer<Result<T, Failure>>();

  Future<Result<T, Failure>> get futuro => _resposta.future;

  void responder(T valor) => _resposta.complete(Ok<T, Failure>(valor));

  void falhar(Failure falha) => _resposta.complete(Err<T, Failure>(falha));

  void lancar(Object erro) => _resposta.completeError(erro);
}

class ProdutosRepositoryFalso implements ProdutosRepository {
  final List<ChamadaPendente<Produto>> leituras = [];
  final List<ChamadaPendente<List<Produto>>> buscas = [];

  @override
  Future<Result<Produto, Failure>> porBarcode(String codigo) {
    final chamada = ChamadaPendente<Produto>(codigo);
    leituras.add(chamada);
    return chamada.futuro;
  }

  @override
  Future<Result<List<Produto>, Failure>> buscar(String query, {int limit = 8}) {
    final chamada = ChamadaPendente<List<Produto>>(query);
    buscas.add(chamada);
    return chamada.futuro;
  }

  @override
  Future<Result<List<String>, Failure>> categorias() =>
      throw UnimplementedError();

  @override
  Future<Result<List<Produto>, Failure>> porCategoria(String categoria) =>
      throw UnimplementedError();
}
