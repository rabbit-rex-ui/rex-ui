import 'dart:convert';

import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_request.dart';
import 'package:uuid/uuid.dart';

/// Uma tentativa de venda: a chave de idempotência e o corpo, montados UMA vez.
///
/// O servidor confere o SHA-256 do corpo. Por isso o reenvio manda este mesmo
/// texto, e nunca um JSON montado de novo: corpo diferente com a mesma chave dá
/// `422 idempotency_key_reuse`, e chave diferente registra outra venda.
class EnvioVenda {
  EnvioVenda(RegistrarVendaRequest request)
    : chave = const Uuid().v7(),
      corpo = jsonEncode(request.toJson());

  final String chave;
  final String corpo;
}
