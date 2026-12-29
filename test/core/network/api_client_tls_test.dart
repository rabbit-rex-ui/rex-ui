import 'dart:io';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/auth/trusted_device_store.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/failures/failure_codes.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/network/relogio_servidor.dart';
import 'package:rabbit_pdv/core/network/token_store.dart';

/// Adapter que falha como o transporte real falharia.
class _AdapterQueFalha implements HttpClientAdapter {
  _AdapterQueFalha(this.erro);

  final Object erro;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => throw erro;

  @override
  void close({bool force = false}) {}
}

void main() {
  Future<Failure> falhaCom(Object erro) async {
    FlutterSecureStorage.setMockInitialValues({});
    final api = ApiClient(
      baseUrl: 'https://teste.invalid',
      tokens: InMemoryTokenStore(),
      trustedDevices: TrustedDeviceStore(),
      relogio: RelogioServidor(),
      onSessionExpired: () {},
    );
    api.raw.httpClientAdapter = _AdapterQueFalha(erro);
    final r = await api.send<Object?>(
      (dio) => dio.get<dynamic>('/qualquer'),
      decode: (d) => d,
    );
    return r.fold<Failure>(onOk: (_) => fail('esperava falha'), onErr: (f) => f);
  }

  test('handshake recusado não vira "sem conexão"', () async {
    final f = await falhaCom(
      const HandshakeException('CERTIFICATE_VERIFY_FAILED'),
    );
    expect(f, isA<NetworkFailure>());
    expect((f as NetworkFailure).code, FailureCodes.tlsServidorNaoConfiavel);
    expect(f.message, isNot(contains('Sem conexão')));
  });

  test('socket recusado continua "sem conexão"', () async {
    final f = await falhaCom(const SocketException('Connection refused'));
    expect(f, isA<NetworkFailure>());
    expect((f as NetworkFailure).code, isNull);
    expect(f.message, 'Sem conexão com o servidor.');
  });
}
