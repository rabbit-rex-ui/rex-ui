/// Corpo de `POST /auth/login`.
///
/// [tenantId] é a loja do token emitido. No terminal ativado ele é SEMPRE a
/// loja do terminal: sem ele, o backend escolhe o vínculo padrão do usuário,
/// que pode ser outra loja (respostas de integração v1 §2.1). Quem preenche é
/// o `AuthRepositoryImpl`; a tela não precisa saber disso.
class LoginRequest {
  final String loginCode;
  final String password;
  final String? tenantId;

  const LoginRequest({
    required this.loginCode,
    required this.password,
    this.tenantId,
  });

  /// Cópia para a loja [tenant]. `null` mantém o pedido como está.
  LoginRequest paraLoja(String? tenant) => tenant == null
      ? this
      : LoginRequest(
          loginCode: loginCode,
          password: password,
          tenantId: tenant,
        );

  Map<String, dynamic> toJson() => {
    'loginCode': loginCode,
    'password': password,
    if (tenantId != null) 'tenantId': tenantId,
  };
}

class LoginResponse {
  const LoginResponse({
    required this.accessToken,
    required this.tokenType,
    required this.expiresIn,
    required this.tenantId,
    required this.passwordMustChange,
    this.refreshToken,
  });
  final String accessToken;
  final String tokenType;
  final int expiresIn;
  final String tenantId;
  final bool passwordMustChange;
  final String? refreshToken;

  factory LoginResponse.fromJson(Map<String, dynamic> j) => LoginResponse(
    accessToken: j['accessToken'] as String,
    tokenType: (j['tokenType'] as String?) ?? 'Bearer',
    expiresIn: (j['expiresIn'] as num?)?.toInt() ?? 0,
    tenantId: (j['tenantId'] as String?) ?? '',
    passwordMustChange: (j['passwordMustChange'] as bool?) ?? false,
    refreshToken: j['refreshToken'] as String?,
  );
}

class TrocarSenhaRequest {
  const TrocarSenhaRequest({required this.senhaAtual, required this.novaSenha});
  final String senhaAtual;
  final String novaSenha;

  Map<String, dynamic> toJson() => {
    'senhaAtual': senhaAtual,
    'novaSenha': novaSenha,
  };
}
