import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:rabbit_pdv/core/config/env.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/result/result.dart';

/// Telas do ERP web (`rex-web`) que o PDV abre no navegador padrão.
///
/// O PDV só abre o endereço: nenhum token ou dado da venda vai junto. A pessoa
/// entra no ERP web com o próprio login.
abstract final class ErpWeb {
  /// Lista de pedidos no `rex-web` (`Rotas.pedidos`).
  static const _caminhoDelivery = '/vendas/pedidos';

  /// Endereço do delivery, ou `null` se [base] não servir.
  ///
  /// Em release só vale `https`: a pessoa digita a senha nessa página. Isso
  /// também barra um build feito sem `ERP_WEB_URL`, que abriria o localhost.
  static Uri? enderecoDelivery({
    String base = Env.erpWebUrl,
    bool emRelease = kReleaseMode,
  }) {
    final uri = Uri.tryParse(base.trim());
    if (uri == null || uri.host.isEmpty) return null;

    final esquemaAceito =
        uri.isScheme('https') || (!emRelease && uri.isScheme('http'));
    if (!esquemaAceito) return null;

    return uri.resolve(_caminhoDelivery);
  }

  /// `Ok` quer dizer que o sistema recebeu o pedido de abrir; o PDV não tem
  /// como saber se a página carregou.
  static Future<Result<void, Failure>> abrirDelivery() async {
    final endereco = enderecoDelivery();
    if (endereco == null) {
      return const Err(
        UnknownFailure(
          'O endereço do delivery não está configurado neste terminal. '
          'Avise o suporte.',
        ),
      );
    }
    try {
      await _abrirNoSistema(endereco);
      return const Ok(null);
    } on ProcessException catch (e) {
      return Err(
        UnknownFailure('Não foi possível abrir o navegador.', cause: e),
      );
    }
  }

  /// Sem shell: o endereço vai como argumento, nunca numa linha de comando.
  static Future<void> _abrirNoSistema(Uri endereco) async {
    final comando = switch (Platform.operatingSystem) {
      'windows' => 'explorer.exe',
      'macos' => 'open',
      _ => 'xdg-open',
    };
    await Process.start(
      comando,
      [endereco.toString()],
      mode: ProcessStartMode.detached,
    );
  }
}
