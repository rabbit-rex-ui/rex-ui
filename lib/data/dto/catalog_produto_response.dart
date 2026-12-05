import 'package:rabbit_pdv/core/json/json_read.dart';
import 'package:rabbit_pdv/domain/entities/produto.dart';
import 'package:rabbit_pdv/domain/enums/unidade_medida.dart';

/// Mapeia a resposta de /catalog/produtos (Swagger) para o domínio Produto.
/// O campo central é `id` (UUID) — é ele que a venda manda como `produtoId`.
Produto produtoFromCatalogJson(Map<String, dynamic> j) {
  return Produto(
    id: j['id'] as String,
    sku: (j['sku'] as String?) ?? '',
    barcode:
        (j['sku'] as String?) ?? '', // catálogo não traz barcode; usa o sku
    nome: (j['name'] as String?) ?? 'Produto',
    categoria: (j['categoryPath'] as String?) ?? '',
    preco: JsonRead.decimal(j['currentPrice']),
    un: _un(j['unitOfMeasure'] as String?),
    estoque: 0, // resposta não traz estoque atual
    ativo: (j['active'] as bool?) ?? true,
  );
}

/// ⚠️ Confirme os valores reais de `unitOfMeasure` do backend.
/// "KG" → pesável; qualquer outro → unitário.
UnidadeMedida _un(String? s) {
  final v = (s ?? '').toUpperCase();
  if (v == 'KG' || v == 'KGM' || v.contains('KILO')) return UnidadeMedida.kg;
  return UnidadeMedida.un;
}
