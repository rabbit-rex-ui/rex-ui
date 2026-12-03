/// Corpo de `POST /devices/activate` (record `ConsumeDeviceEnrollmentRequest`,
/// respostas do backend, ativação mTLS v1 §1).
///
/// Rota ANÔNIMA: o próprio `enrollmentToken` é a autorização. O
/// `publicKeyPem` do modelo antigo não existe mais — o servidor tira a chave
/// pública do CSR.
class DeviceActivationRequest {
  const DeviceActivationRequest({
    required this.enrollmentToken,
    required this.csrPem,
  });

  /// Token de uso único emitido no back-office (válido por 30 min). Segredo:
  /// nunca logar — ver [toString].
  final String enrollmentToken;

  /// CSR PKCS#10 em PEM (`-----BEGIN CERTIFICATE REQUEST-----`), ≤ 8000
  /// caracteres.
  final String csrPem;

  Map<String, dynamic> toJson() => {
    'enrollmentToken': enrollmentToken,
    'csrPem': csrPem,
  };

  /// Não expõe o token: um `debugPrint(request)` acidental não vaza o segredo.
  @override
  String toString() =>
      'DeviceActivationRequest(enrollmentToken: ***, '
      'csrPem: ${csrPem.length} caracteres)';
}

/// Resposta `201 Created` da ativação (record
/// `ConsumeDeviceEnrollmentResponse`, §3.2). Todos os campos vêm preenchidos;
/// a falta de qualquer um é resposta inválida ([FormatException]).
///
/// Os dados ainda NÃO estão conferidos: o controller confere
/// [credentialFingerprint] e a chave do [certPem] contra a chave local antes
/// de gravar qualquer coisa (decisão D5).
class DeviceActivationResponse {
  const DeviceActivationResponse({
    required this.deviceId,
    required this.tenantId,
    required this.cashRegisterId,
    required this.credentialFingerprint,
    required this.certPem,
    required this.caChainPem,
  });

  final String deviceId;
  final String tenantId;
  final String cashRegisterId;

  /// SHA-256 do DER SPKI da chave pública, hex minúsculo (64 caracteres).
  final String credentialFingerprint;

  /// Certificado do terminal (só o leaf), PEM.
  final String certPem;

  /// Intermediária(s), PEM. A raiz não vem.
  final String caChainPem;

  factory DeviceActivationResponse.fromJson(Map<String, dynamic> j) =>
      DeviceActivationResponse(
        deviceId: _texto(j, 'deviceId'),
        tenantId: _texto(j, 'tenantId'),
        cashRegisterId: _texto(j, 'cashRegisterId'),
        credentialFingerprint: _texto(j, 'credentialFingerprint'),
        certPem: _texto(j, 'certPem'),
        caChainPem: _texto(j, 'caChainPem'),
      );

  static String _texto(Map<String, dynamic> j, String campo) {
    final v = j[campo];
    if (v is String && v.trim().isNotEmpty) return v;
    throw FormatException('Ativação: campo "$campo" ausente ou vazio.');
  }
}
