import 'package:flutter_modular/flutter_modular.dart';
import 'package:rabbit_pdv/core/auth/lock_controller.dart';
import 'package:rabbit_pdv/core/auth/trusted_device_store.dart';
import 'package:rabbit_pdv/core/config/env.dart';
import 'package:rabbit_pdv/core/network/api_client.dart';
import 'package:rabbit_pdv/core/network/relogio_servidor.dart';
import 'package:rabbit_pdv/core/network/tls_confianca.dart';
import 'package:rabbit_pdv/core/network/token_store.dart';
import 'package:rabbit_pdv/data/repositories/produtos_repository_impl.dart';
import 'package:rabbit_pdv/data/repositories/produtos_repository_mock.dart';
import 'package:rabbit_pdv/domain/repositories/produtos_repository.dart';
import 'package:rabbit_pdv/features/auth/data/auth_me_repository.dart';
import 'package:rabbit_pdv/features/auth/data/auth_repository_impl.dart';
import 'package:rabbit_pdv/features/auth/domain/auth_repository.dart';
import 'package:rabbit_pdv/core/security/dev_terminal_key_store.dart';
import 'package:rabbit_pdv/core/security/terminal_certificate_store.dart';
import 'package:rabbit_pdv/core/security/terminal_context_store.dart';
import 'package:rabbit_pdv/core/security/terminal_key_store.dart';
import 'package:rabbit_pdv/features/auth/domain/sessao_atual.dart';
import 'package:rabbit_pdv/features/provisionamento/data/caixa_fisico_repository.dart';

class CoreModule extends Module {
  @override
  void exportedBinds(Injector i) {
    i.addSingleton<TokenStore>(InMemoryTokenStore.new);
    i.addSingleton<LockController>(() => LockController(i.get<TokenStore>()));
    i.addSingleton<TrustedDeviceStore>(() => TrustedDeviceStore());

    i.addSingleton<TerminalContextStore>(() => TerminalContextStore());
    i.addSingleton<TerminalCertificateStore>(() => TerminalCertificateStore());
    // ⚠️ Trocar por CngTerminalKeyStore antes de release.
    i.addSingleton<TerminalKeyStore>(() => DevTerminalKeyStore());

    i.addSingleton<CaixaFisicoRepository>(
      () => CaixaFisicoRepositoryImpl(i.get<ApiClient>()),
    );

    i.addSingleton<RelogioServidor>(RelogioServidor.new);
    i.addSingleton<ApiClient>(
      () => ApiClient(
        baseUrl: Env.apiBaseUrl,
        tokens: i.get<TokenStore>(),
        trustedDevices: i.get<TrustedDeviceStore>(),
        relogio: i.get<RelogioServidor>(),
        onSessionExpired: () => i.get<LockController>().lock(),
        // D8: deviceId do terminal ativado em X-Terminal-Id (rastreabilidade).
        terminalIdAtual: () => i.get<TerminalContextStore>().atual?.deviceId,
        // Raízes do Windows (+ a CA de dev, só em debug com DEV_ROOT_CA).
        contextoTls: TlsConfianca.criarContexto(),
      ),
    );

    i.addSingleton<AuthRepository>(
      () => AuthRepositoryImpl(
        i.get<ApiClient>(),
        i.get<TokenStore>(),
        // Lê do disco se o cache ainda não foi carregado: o login pode chegar
        // antes de a tela terminar de carregar o contexto do terminal.
        tenantDoTerminal: () async {
          final store = i.get<TerminalContextStore>();
          return (store.atual ?? await store.carregar())?.tenantId;
        },
      ),
    );

    i.addSingleton<ProdutosRepository>(
      () =>
          ProdutosRepositoryImpl(i.get<ApiClient>(), ProdutosRepositoryMock()),
    );

    i.addSingleton<AuthMeRepository>(
      () => AuthMeRepositoryImpl(i.get<ApiClient>()),
    );
    i.addSingleton<SessaoAtual>(() => SessaoAtual(i.get<AuthMeRepository>()));
  }
}
