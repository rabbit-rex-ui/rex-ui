import 'package:dio/dio.dart';

/// Injeta apenas o `X-Terminal-Id` (opcional), com o `deviceId` do terminal
/// ativado — decisão D8. É só rastreabilidade: aparece como `terminal=` no
/// log do backend e NÃO autentica nada (respostas mTLS v1 §6.5). Não
/// confundir com `TerminalContext.terminalId` (id do caixa físico).
///
/// O valor é lido A CADA requisição por [terminalIdAtual], então acompanha
/// ativação e revogação sem reiniciar o app. Sem terminal ativado (ou antes
/// de o contexto ser carregado), o cabeçalho simplesmente não vai.
///
/// X-Tenant-Id NÃO é mais enviado: no modelo atual o servidor resolve a filial
/// pelo JWT (claim tenant_id) — mandar tenant fixo do cliente quebra o login
/// quando o usuário não pertence àquele tenant (guia §1.1).
///
/// X-Actor-Id também não entra aqui — só o cancelamento de venda usa, setado
/// por requisição no VendasRepository.cancelar.
class TenantInterceptor extends Interceptor {
  TenantInterceptor({String? Function()? terminalIdAtual})
    : _terminalIdAtual = terminalIdAtual;

  final String? Function()? _terminalIdAtual;

  @override
  void onRequest(RequestOptions options, RequestInterceptorHandler handler) {
    final t = _terminalIdAtual?.call();
    if (t != null && t.isNotEmpty) {
      options.headers['X-Terminal-Id'] = t;
    }
    handler.next(options);
  }
}
