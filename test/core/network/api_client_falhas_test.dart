import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/auth/trusted_device_store.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/failures/failure_codes.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/network/relogio_servidor.dart';
import 'package:rabbit_pdv/core/network/token_store.dart';
import 'package:rabbit_pdv/core/result/result.dart';

import '../../helpers/http_falso.dart';

/// Mapeamento status/corpo → Failure (guia de integração, "Padrões gerais").
void main() {
  late int sessoesExpiradas;

  ApiClient criar(ResponseBody resposta) {
    // Sem refresh token: o 401 não dispara renovação (nada de rede real).
    final c = ApiClient(
      baseUrl: 'http://teste.invalid',
      tokens: InMemoryTokenStore(),
      trustedDevices: TrustedDeviceStore(),
      relogio: RelogioServidor(),
      onSessionExpired: () => sessoesExpiradas++,
    );
    c.raw.httpClientAdapter = AdapterHttpFalso((_) => resposta);
    return c;
  }

  Future<Failure> falhaDe(ResponseBody resposta) async {
    final r = await criar(resposta).send<Object?>(
      (dio) => dio.post<dynamic>('/fis/notas/1/cancelar'),
      decode: (d) => d,
    );
    return switch (r) {
      Ok() => fail('esperava falha'),
      Err(:final failure) => failure,
    };
  }

  ResponseBody problema(
    int status,
    Map<String, Object?> corpo, {
    Map<String, List<String>> cabecalhos = const {},
  }) => ResponseBody.fromString(
    '{${corpo.entries.map((e) => '"${e.key}":"${e.value}"').join(',')}}',
    status,
    headers: {
      Headers.contentTypeHeader: ['application/problem+json'],
      ...cabecalhos,
    },
  );

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    sessoesExpiradas = 0;
  });

  group('503', () {
    test('sem cota: code pelo sufixo do type e Retry-After em segundos', () async {
      final f = await falhaDe(
        problema(
          503,
          {'type': 'https://errors.rabbit-rex.com/provedor-fiscal-sem-cota'},
          cabecalhos: {
            'retry-after': ['120'],
          },
        ),
      ) as NetworkFailure;

      expect(f.statusCode, 503);
      expect(f.code, FailureCodes.provedorFiscalSemCota);
      expect(f.retryAfter, const Duration(seconds: 120));
    });

    test('indisponível: outro code, mesmo status', () async {
      final f = await falhaDe(
        problema(503, {
          'type': 'https://errors.rabbit-rex.com/provedor-fiscal-indisponivel',
        }),
      ) as NetworkFailure;

      expect(f.code, FailureCodes.provedorFiscalIndisponivel);
      expect(f.retryAfter, isNull);
    });

    test('Retry-After como data HTTP é medido contra o Date da resposta',
        () async {
      final f = await falhaDe(
        problema(
          503,
          {'type': 'https://errors.rabbit-rex.com/provedor-fiscal-sem-cota'},
          cabecalhos: {
            'date': ['Thu, 03 Dec 2026 13:00:00 GMT'],
            'retry-after': ['Thu, 03 Dec 2026 13:05:00 GMT'],
          },
        ),
      ) as NetworkFailure;

      expect(f.retryAfter, const Duration(minutes: 5));
    });
  });

  test('429 preserva code e Retry-After', () async {
    final f = await falhaDe(
      problema(
        429,
        {'code': 'rate_limited'},
        cabecalhos: {
          'retry-after': ['30'],
        },
      ),
    ) as NetworkFailure;

    expect(f.statusCode, 429);
    expect(f.code, 'rate_limited');
    expect(f.retryAfter, const Duration(seconds: 30));
  });

  test('página HTML do nginx não vira mensagem para o operador', () async {
    final f = await falhaDe(
      ResponseBody.fromString(
        '<html><body><h1>502 Bad Gateway</h1></body></html>',
        502,
        headers: {
          Headers.contentTypeHeader: ['text/html'],
        },
      ),
    ) as NetworkFailure;

    expect(f.statusCode, 502);
    expect(f.message, isNot(contains('<')));
  });

  group('401', () {
    test('refresh_invalido é sessão inválida', () async {
      final f = await falhaDe(problema(401, {'code': 'refresh_invalido'}));

      expect(f, isA<NetworkFailure>());
      expect((f as NetworkFailure).statusCode, 401);
    });

    test('credenciais_invalidas é credencial errada, não sessão', () async {
      final f = await falhaDe(problema(401, {'code': 'credenciais_invalidas'}));

      expect(f, isA<BusinessRuleFailure>());
      expect((f as BusinessRuleFailure).code, FailureCodes.credenciaisInvalidas);
    });
  });
}
