import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_request.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/registrar_venda_response.dart';

/// `POST /pdv/vendas`. O cancelamento de venda ainda não tem tela; quando
/// tiver, entra aqui sem `X-Actor-Id` (cabeçalho só do perfil dev — guia de
/// integração, "Padrões gerais"): quem cancela é o operador do JWT.
abstract interface class VendasRepository {
  Future<Result<RegistrarVendaResponse, Failure>> registrar(
    RegistrarVendaRequest req,
  );
}

class VendasRepositoryImpl implements VendasRepository {
  VendasRepositoryImpl(this._api);
  final ApiClient _api;

  @override
  Future<Result<RegistrarVendaResponse, Failure>> registrar(
    RegistrarVendaRequest req,
  ) {
    return _api.send<RegistrarVendaResponse>(
      (dio) => dio.post<dynamic>('/pdv/vendas', data: req.toJson()),
      decode: (data) =>
          RegistrarVendaResponse.fromJson(data as Map<String, dynamic>),
    );
  }
}
