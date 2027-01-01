import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:rabbit_pdv/core/resilience/error_reporter.dart';

/// Pedidos à janela do Windows, atendidos em `windows/runner/flutter_window.cpp`.
abstract final class Janela {
  static const _canal = MethodChannel('rabbit_pdv/janela');

  /// Cobre o monitor inteiro, com a barra de tarefas. Não faz nada fora do
  /// Windows.
  ///
  /// Nunca lança: se o pedido falhar, o caixa segue em janela e a falha vai
  /// para o log.
  static Future<void> entrarEmTelaCheia() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.windows) return;
    try {
      await _canal.invokeMethod<void>('entrarEmTelaCheia');
    } on Object catch (erro, pilha) {
      ErrorReporter.instance.capture(erro, pilha);
    }
  }
}
