import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/auth/trusted_device_store.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/network/relogio_servidor.dart';
import 'package:rabbit_pdv/core/network/token_store.dart';
import 'package:rabbit_pdv/features/auth/data/auth_repository_impl.dart';
import 'package:rabbit_pdv/features/auth/data/dto/login_dtos.dart';

import '../../helpers/http_falso.dart';

/// Num terminal ativado o login vai sempre para a loja do terminal
/// (respostas de integração v1 §2.1).
void main() {
  late AdapterHttpFalso adapter;

  AuthRepositoryImpl criar({required String? tenantDoTerminal}) {
    final tokens = InMemoryTokenStore();
    final api = ApiClient(
      baseUrl: 'http://teste.invalid',
      tokens: tokens,
      trustedDevices: TrustedDeviceStore(),
      relogio: RelogioServidor(),
      onSessionExpired: () {},
    );
    adapter = AdapterHttpFalso(
      (_) => respostaJson(200, {
        'accessToken': 'token-opaco',
        'tokenType': 'Bearer',
        'expiresIn': 900,
        'refreshToken': 'refresh',
        'tenantId': 'loja-do-terminal',
        'passwordMustChange': false,
      }),
    );
    api.raw.httpClientAdapter = adapter;
    return AuthRepositoryImpl(
      api,
      tokens,
      tenantDoTerminal: () async => tenantDoTerminal,
    );
  }

  Map<String, dynamic> corpoEnviado() =>
      adapter.pedidos.single.data as Map<String, dynamic>;

  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('terminal ativado: o tenantId do terminal vai no corpo', () async {
    final repo = criar(tenantDoTerminal: 'loja-do-terminal');

    await repo.login(const LoginRequest(loginCode: '1001', password: 's'));

    expect(corpoEnviado()['tenantId'], 'loja-do-terminal');
  });

  test('terminal não ativado: login sem tenantId (gestor provisionando)',
      () async {
    final repo = criar(tenantDoTerminal: null);

    await repo.login(const LoginRequest(loginCode: '1001', password: 's'));

    expect(corpoEnviado().containsKey('tenantId'), isFalse);
  });

  test('tenantId explícito no pedido prevalece', () async {
    final repo = criar(tenantDoTerminal: 'loja-do-terminal');

    await repo.login(
      const LoginRequest(loginCode: '1001', password: 's', tenantId: 'outra'),
    );

    expect(corpoEnviado()['tenantId'], 'outra');
  });
}
