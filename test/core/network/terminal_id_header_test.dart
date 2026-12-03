import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/auth/trusted_device_store.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/network/relogio_servidor.dart';
import 'package:rabbit_pdv/core/network/token_store.dart';

import '../../helpers/http_falso.dart';

/// D8: `X-Terminal-Id` leva o `deviceId` do terminal ativado e acompanha
/// ativação/revogação sem recriar o `ApiClient`.
void main() {
  String? deviceIdAtual;
  late ApiClient api;
  late AdapterHttpFalso adapter;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    deviceIdAtual = null;
    api = ApiClient(
      baseUrl: 'http://teste.invalid',
      tokens: InMemoryTokenStore(),
      trustedDevices: TrustedDeviceStore(),
      relogio: RelogioServidor(),
      onSessionExpired: () {},
      terminalIdAtual: () => deviceIdAtual,
    );
    adapter = AdapterHttpFalso((_) => respostaJson(200, {}));
    api.raw.httpClientAdapter = adapter;
  });

  Future<String?> cabecalhoEnviado() async {
    await api.send<Object?>(
      (dio) => dio.get<dynamic>('/qualquer'),
      decode: (d) => d,
    );
    return adapter.pedidos.last.headers['X-Terminal-Id'] as String?;
  }

  test('sem terminal ativado o cabeçalho não vai', () async {
    expect(await cabecalhoEnviado(), isNull);
  });

  test('acompanha ativação e revogação a cada requisição', () async {
    deviceIdAtual = 'device-1';
    expect(await cabecalhoEnviado(), 'device-1');

    deviceIdAtual = null; // revogado
    expect(await cabecalhoEnviado(), isNull);

    deviceIdAtual = 'device-2'; // reativado
    expect(await cabecalhoEnviado(), 'device-2');
  });
}
