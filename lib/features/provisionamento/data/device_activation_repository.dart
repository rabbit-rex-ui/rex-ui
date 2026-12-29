import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/failures/failure_codes.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/features/provisionamento/data/dto/device_activation_dtos.dart';

abstract interface class DeviceActivationRepository {
  /// Consome o token de ativação com o CSR do terminal.
  ///
  /// Falhas conhecidas voltam como [BusinessRuleFailure] com o `code` literal
  /// do backend (ver `FailureCodes`, bloco "Ativação de terminal") e mensagem
  /// pronta para a tela. O texto original do servidor fica em `cause`, só
  /// para log.
  Future<Result<DeviceActivationResponse, Failure>> ativar(
    DeviceActivationRequest request,
  );
}

class DeviceActivationRepositoryImpl implements DeviceActivationRepository {
  DeviceActivationRepositoryImpl(this._api);
  final ApiClient _api;

  @override
  Future<Result<DeviceActivationResponse, Failure>> ativar(
    DeviceActivationRequest request,
  ) async {
    final r = await _api.send<DeviceActivationResponse>(
      (dio) => dio.post<dynamic>(
        '/devices/activate',
        data: request.toJson(),
        // Rota anônima: sem Bearer nem refresh (respostas mTLS v1 §5.3).
        options: ApiClient.anonima(receiveTimeout: ApiClient.tempoRotaLenta),
      ),
      decode: (data) =>
          DeviceActivationResponse.fromJson(data as Map<String, dynamic>),
    );
    return r.fold(onOk: Ok.new, onErr: (f) => Err(_traduzir(f)));
  }

  /// Decide pelo `code` (ou pelo status, onde o backend não manda `code`),
  /// nunca pelo texto do `detail` (respostas mTLS v1 §4).
  static Failure _traduzir(Failure f) => switch (f) {
    NotFoundFailure() => BusinessRuleFailure(
      'Token de ativação inválido, já utilizado ou expirado. Emita um novo '
      'no back-office.',
      code: FailureCodes.enrollmentInvalid,
      cause: f,
    ),
    BusinessRuleFailure(code: FailureCodes.registerAlreadyActive) =>
      BusinessRuleFailure(
        'Este caixa já possui um terminal ativo. Revogue o terminal anterior '
        'no back-office e tente de novo com o mesmo token (válido por 30 '
        'minutos).',
        code: FailureCodes.registerAlreadyActive,
        cause: f,
      ),
    BusinessRuleFailure(code: FailureCodes.deviceFingerprintConflict) =>
      BusinessRuleFailure(
        'A identidade gerada para este terminal já estava registrada. Tente '
        'ativar de novo — uma identidade nova será gerada.',
        code: FailureCodes.deviceFingerprintConflict,
        cause: f,
      ),
    ValidationFailure(code: FailureCodes.deviceKeyInvalid) =>
      BusinessRuleFailure(
        'O servidor recusou a identidade gerada por este terminal. Tente de '
        'novo; se persistir, contate o suporte.',
        code: FailureCodes.deviceKeyInvalid,
        cause: f,
      ),
    ValidationFailure(code: final c?)
        when c == FailureCodes.requisicaoInvalida ||
            c == FailureCodes.jsonInvalido =>
      BusinessRuleFailure(
        'O terminal enviou uma ativação inválida. Contate o suporte.',
        code: c,
        cause: f,
      ),
    NetworkFailure(statusCode: 503) => BusinessRuleFailure(
      'Autoridade certificadora indisponível. Tente de novo em instantes — o '
      'token continua válido.',
      code: FailureCodes.certificateAuthorityUnavailable,
      cause: f,
    ),
    // 429 já vem com "Aguarde Ns." (Retry-After); rede/timeout seguem iguais.
    _ => f,
  };
}
