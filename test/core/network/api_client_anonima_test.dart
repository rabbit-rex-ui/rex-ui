import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/auth/trusted_device_store.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/network/relogio_servidor.dart';
import 'package:rabbit_pdv/core/network/token_store.dart';
import 'package:rabbit_pdv/core/result/result.dart';

import '../../helpers/http_falso.dart';

void main() {
  late InMemoryTokenStore tokens;
  late ApiClient api;
  late int sessoesExpiradas;

  ApiClient criar(ResponseBody Function(RequestOptions) responder) {
    final c = ApiClient(
      baseUrl: 'http://teste.invalid',
      tokens: tokens,
      trustedDevices: TrustedDeviceStore(),
      relogio: RelogioServidor(),
      onSessionExpired: () => sessoesExpiradas++,
    );
    c.raw.httpClientAdapter = AdapterHttpFalso(responder);
    return c;
  }

  AdapterHttpFalso adapter() => api.raw.httpClientAdapter as AdapterHttpFalso;

  Future<Failure?> falhaDe(Future<Result<Object?, Failure>> r) async =>
      (await r).fold<Failure?>(onOk: (_) => null, onErr: (f) => f);

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    tokens = InMemoryTokenStore();
    await tokens.save(accessToken: 'token-gestor', refreshToken: 'refresh');
    sessoesExpiradas = 0;
  });

  group('requisição anônima (skipAuth)', () {
    test('sai sem Authorization mesmo com token em memória', () async {
      api = criar((_) => respostaJson(201, {}));
      await api.send<Object?>(
        (dio) => dio.post<dynamic>(
          '/devices/activate',
          data: const {},
          options: ApiClient.anonima(),
        ),
        decode: (d) => d,
      );
      expect(adapter().pedidos.single.headers['Authorization'], isNull);
    });

    test('requisição comum continua levando o Bearer', () async {
      api = criar((_) => respostaJson(200, {}));
      await api.send<Object?>(
        (dio) => dio.get<dynamic>('/qualquer'),
        decode: (d) => d,
      );
      expect(
        adapter().pedidos.single.headers['Authorization'],
        'Bearer token-gestor',
      );
    });

    test('401 não dispara refresh nem bloqueio de sessão', () async {
      api = criar((_) => respostaJson(401, {'code': 'nao_autenticado'}));
      final f = await falhaDe(
        api.send<Object?>(
          (dio) => dio.post<dynamic>(
            '/devices/activate',
            data: const {},
            options: ApiClient.anonima(),
          ),
          decode: (d) => d,
        ),
      );
      expect(f, isA<NetworkFailure>());
      expect(sessoesExpiradas, 0);
      expect(adapter().pedidos, hasLength(1)); // sem replay
      expect(tokens.accessToken, 'token-gestor'); // nada foi renovado
    });
  });

  group('400 preserva o code', () {
    Future<Failure?> post400(Map<String, Object?> corpo) {
      api = criar((_) => respostaJson(400, corpo));
      return falhaDe(
        api.send<Object?>(
          (dio) => dio.post<dynamic>('/x', data: const {}),
          decode: (d) => d,
        ),
      );
    }

    test('code do corpo, mesmo com type URN', () async {
      final f = await post400({
        'type': 'urn:rex:device-enroll:key-invalid',
        'code': 'device_key_invalid',
        'detail': 'CSR inválido',
      });
      expect(f, isA<ValidationFailure>());
      expect((f! as ValidationFailure).code, 'device_key_invalid');
    });

    test('sem code: sufixo do type HTTP em UPPER_SNAKE', () async {
      final f = await post400({
        'type': 'https://errors.rabbit-rex.com/json-invalido',
      });
      expect((f! as ValidationFailure).code, 'JSON_INVALIDO');
    });

    test('sem code e com type URN: code nulo', () async {
      final f = await post400({'type': 'urn:rex:device-enroll:key-invalid'});
      expect((f! as ValidationFailure).code, isNull);
    });
  });
}
