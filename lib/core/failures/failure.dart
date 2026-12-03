import 'package:equatable/equatable.dart';

/// Falhas de domínio. Pareadas com [Result] para fluxo sem exceptions.
/// Agrupe por "como a UI reage" — não crie uma Failure por cenário.
sealed class Failure extends Equatable {
  final String message;
  final Object? cause;

  const Failure(this.message, {this.cause});

  @override
  List<Object?> get props => [runtimeType, message];
}

class NotFoundFailure extends Failure {
  const NotFoundFailure(super.message, {super.cause});
}

class ValidationFailure extends Failure {
  final Map<String, String> fieldErrors;

  /// `code` do ProblemDetail do 400, quando o servidor envia (ex.:
  /// `device_key_invalid`, `requisicao_invalida`, `json_invalido`). `null`
  /// em validações locais e em 400 sem `code` nem `type` reconhecível.
  final String? code;

  const ValidationFailure(
    super.message, {
    this.fieldErrors = const {},
    this.code,
    super.cause,
  });

  @override
  List<Object?> get props => [...super.props, fieldErrors, code];
}

class NetworkFailure extends Failure {
  final int? statusCode;
  const NetworkFailure(super.message, {this.statusCode, super.cause});

  @override
  List<Object?> get props => [...super.props, statusCode];
}

class StorageFailure extends Failure {
  const StorageFailure(super.message, {super.cause});
}

class BusinessRuleFailure extends Failure {
  /// Código curto pra roteamento na UI ("CAIXA_BLOQUEADO", "INDISPONIVEL").
  final String code;

  /// Membros extras do ProblemDetail (RFC 9457 §3.2), além de type/title/
  /// status/detail/instance/code. Ex.: as recusas de cancelamento de nota
  /// trazem `motivo` e `orientacao`. Vazio quando o corpo não tem extras.
  final Map<String, Object?> details;

  const BusinessRuleFailure(
    super.message, {
    required this.code,
    this.details = const {},
    super.cause,
  });

  /// Extra textual do ProblemDetail, ou `null` se ausente/vazio.
  String? detailText(String key) {
    final v = details[key];
    return v is String && v.trim().isNotEmpty ? v : null;
  }

  @override
  List<Object?> get props => [...super.props, code, details];
}

class HardwareFailure extends Failure {
  final String device;
  const HardwareFailure(super.message, {required this.device, super.cause});

  @override
  List<Object?> get props => [...super.props, device];
}

class UnknownFailure extends Failure {
  const UnknownFailure(super.message, {super.cause});
}
