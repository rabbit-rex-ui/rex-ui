import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/auth/trusted_device_store.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/failures/failure_codes.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/network/relogio_servidor.dart';
import 'package:rabbit_pdv/core/network/token_store.dart';
import 'package:rabbit_pdv/features/provisionamento/data/device_activation_repository.dart';
import 'package:rabbit_pdv/features/provisionamento/data/dto/device_activation_dtos.dart';

import '../../helpers/http_falso.dart';

void main() {
  const pedido = DeviceActivationRequest(
    enrollmentToken: 'tok-secreto-123',
    csrPem: '-----BEGIN CERTIFICATE REQUEST-----\nAAAA\n'
        '-----END CERTIFICATE REQUEST-----\n',
  );

  const respostaOk = <String, Object?>{
    'deviceId': '0190a1b2-0000-7000-8000-000000000001',
    'tenantId': 'e0001064-2f7a-4b82-8ab7-0b839d6be1c0',
    'cashRegisterId': 'd636bba3-0bdb-35e0-90f9-713b04d19ce8',
    'credentialFingerprint': 'ab',
    'certPem': 'CERT',
    'caChainPem': 'CHAIN',
  };

  late AdapterHttpFalso adapter;
  late DeviceActivationRepository repo;

  Future<void> montar(ResponseBodyFn responder) async {
    FlutterSecureStorage.setMockInitialValues({});
    final tokens = InMemoryTokenStore();
    // Token do gestor esquecido em memória — não pode ir na ativação.
    await tokens.save(accessToken: 'token-gestor', refreshToken: 'r');
    final api = ApiClient(
      baseUrl: 'http://teste.invalid',
      tokens: tokens,
      trustedDevices: TrustedDeviceStore(),
      relogio: RelogioServidor(),
      onSessionExpired: () {},
    );
    adapter = AdapterHttpFalso(responder);
    api.raw.httpClientAdapter = adapter;
    repo = DeviceActivationRepositoryImpl(api);
  }

  Future<Failure> falha(int status, Map<String, Object?> corpo) async {
    await montar((_) => respostaJson(status, corpo));
    final r = await repo.ativar(pedido);
    return r.fold<Failure>(
      onOk: (_) => fail('esperava falha'),
      onErr: (f) => f,
    );
  }

  String? codeDe(Failure f) => f is BusinessRuleFailure ? f.code : null;

  test('envia só token + CSR, anônimo, e lê o 201', () async {
    await montar((_) => respostaJson(201, respostaOk));
    final r = await repo.ativar(pedido);

    final o = adapter.pedidos.single;
    expect(o.path, '/devices/activate');
    expect(o.headers['Authorization'], isNull);
    expect(o.data, {
      'enrollmentToken': 'tok-secreto-123',
      'csrPem': pedido.csrPem,
    });

    final resp = r.fold<DeviceActivationResponse?>(
      onOk: (v) => v,
      onErr: (_) => null,
    );
    expect(resp!.certPem, 'CERT');
    expect(resp.caChainPem, 'CHAIN');
  });

  test('201 sem certPem é resposta inválida', () async {
    final semCert = Map<String, Object?>.of(respostaOk)..remove('certPem');
    final f = await falha(201, semCert);
    expect(f, isA<UnknownFailure>());
  });

  test('404 → enrollment_invalid', () async {
    final f = await falha(404, {
      'type': 'urn:rex:device-enroll:token-invalid',
      'code': 'enrollment_invalid',
    });
    expect(codeDe(f), FailureCodes.enrollmentInvalid);
  });

  test('409 caixa ocupado → register_already_active', () async {
    final f = await falha(409, {
      'type': 'urn:rex:device-enroll:register-conflict',
      'code': 'register_already_active',
    });
    expect(codeDe(f), FailureCodes.registerAlreadyActive);
  });

  test('409 chave repetida → device_fingerprint_conflict', () async {
    final f = await falha(409, {
      'type': 'urn:rex:device-enroll:fingerprint-conflict',
      'code': 'device_fingerprint_conflict',
    });
    expect(codeDe(f), FailureCodes.deviceFingerprintConflict);
  });

  test('400 CSR recusado → device_key_invalid, detail só no cause', () async {
    final f = await falha(400, {
      'type': 'urn:rex:device-enroll:key-invalid',
      'code': 'device_key_invalid',
      'detail': 'CA recusou: CN não confere',
    });
    expect(codeDe(f), FailureCodes.deviceKeyInvalid);
    expect(f.message, isNot(contains('CN não confere')));
    expect((f.cause! as Failure).message, contains('CN não confere'));
  });

  test('400 requisicao_invalida mantém o code', () async {
    final f = await falha(400, {
      'type': 'https://errors.rabbit-rex.com/requisicao-invalida',
      'code': 'requisicao_invalida',
    });
    expect(codeDe(f), FailureCodes.requisicaoInvalida);
  });

  test('503 → certificate_authority_unavailable', () async {
    final f = await falha(503, {
      'type': 'urn:rex:device-enroll:ca-unavailable',
      'code': 'certificate_authority_unavailable',
    });
    expect(codeDe(f), FailureCodes.certificateAuthorityUnavailable);
  });

  test('toString do pedido não expõe o token', () {
    expect(pedido.toString(), isNot(contains('tok-secreto-123')));
  });
}

typedef ResponseBodyFn = ResponseBody Function(RequestOptions);
