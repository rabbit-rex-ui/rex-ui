import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/envio_venda.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_response.dart';

/// `POST /pdv/vendas`. O cancelamento de venda ainda não tem tela; quando
/// tiver, entra aqui sem `X-Actor-Id` (cabeçalho só do perfil dev — guia de
/// integração, "Padrões gerais"): quem cancela é o operador do JWT.
abstract interface class VendasRepository {
  /// Registra a venda. Chamar de novo com o MESMO [envio] é seguro: o servidor
  /// devolve a venda já gravada em vez de criar outra.
  Future<Result<RegistrarVendaResponse, Failure>> registrar(EnvioVenda envio);
}

class VendasRepositoryImpl implements VendasRepository {
  VendasRepositoryImpl(this._api);
  final ApiClient _api;

  @override
  Future<Result<RegistrarVendaResponse, Failure>> registrar(EnvioVenda envio) {
    return _api.send<RegistrarVendaResponse>(
      (dio) => dio.post<dynamic>(
        '/pdv/vendas',
        data: envio.corpo, // texto pronto: o Dio não o codifica de novo
        options: ApiClient.idempotent(envio.chave),
      ),
      decode: (data) =>
          RegistrarVendaResponse.fromJson(data as Map<String, dynamic>),
    );
  }
}
