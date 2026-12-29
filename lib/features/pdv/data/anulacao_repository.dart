import 'package:dio/dio.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/failures/failure_codes.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/anular_item_dtos.dart';

abstract interface class AnulacaoRepository {
  /// POST /pdv/itens/anular — síncrono e bloqueante. Sucesso (201/200) só
  /// deve disparar a remoção do item no carrinho local.
  Future<Result<AnularItemResponse, Failure>> anularItem(
    AnularItemRequest request,
  );
}

class AnulacaoRepositoryImpl implements AnulacaoRepository {
  AnulacaoRepositoryImpl(this._api);

  final ApiClient _api;

  @override
  Future<Result<AnularItemResponse, Failure>> anularItem(
    AnularItemRequest request,
  ) async {
    final res = await _api.send<AnularItemResponse>(
      (dio) => dio.post<dynamic>(
        '/pdv/itens/anular',
        data: request.toJson(),
        // O 401 aqui é credencial do SUPERVISOR no corpo, não a sessão do
        // operador. NÃO acionar refresh/logout do token do operador.
        options: Options(extra: const {'skipAuthRefresh': true}),
      ),
      decode: (data) =>
          AnularItemResponse.fromJson(data as Map<String, dynamic>),
    );

    return res.fold(
      onOk: (r) => Ok<AnularItemResponse, Failure>(r),
      onErr: (f) => Err<AnularItemResponse, Failure>(_traduzir(f)),
    );
  }

  static const _supervisorInvalido = BusinessRuleFailure(
    'Código ou senha do supervisor inválidos.',
    code: 'SUPERVISOR_INVALIDO',
  );

  /// Reescreve as falhas do supervisor e da sessão. O resto já chega com a
  /// mensagem do servidor, e a UI mostra `failure.message` direto.
  ///
  /// Aceita os nomes de step-up desta rota e os das rotas de caixa: a situação
  /// e o tratamento são os mesmos (respostas da contingência v2 §5.2).
  Failure _traduzir(Failure f) {
    if (f is NetworkFailure && f.statusCode == 401) {
      // Sem `code` (legado): era assim que vinha a senha errada do supervisor.
      // Com `code`, é o login do operador que venceu, e esta rota não o renova.
      if (f.code == null) return _supervisorInvalido;
      return NetworkFailure(
        'O login do operador venceu. Cancele, bloqueie e desbloqueie o '
        'terminal e tente de novo.',
        statusCode: 401,
        code: f.code,
        cause: f,
      );
    }
    if (f is! BusinessRuleFailure) return f;

    return switch (f.code) {
      FailureCodes.stepupCredencialInvalida ||
      FailureCodes.stepupInvalidCredential => _supervisorInvalido,
      FailureCodes.stepupBloqueado ||
      FailureCodes.stepupLocked => BusinessRuleFailure(
        'Supervisor bloqueado por tentativas. Chame outro ou tente mais tarde.',
        code: f.code,
        cause: f,
      ),
      FailureCodes.stepupNegado ||
      FailureCodes.stepupDenied => BusinessRuleFailure(
        'Este supervisor não tem permissão para liberar.',
        code: f.code,
        cause: f,
      ),
      _ => f,
    };
  }
}
