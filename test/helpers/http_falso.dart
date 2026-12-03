import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

/// Adapter HTTP falso para testes: registra cada requisição e responde com
/// [responder]. Plugue em `apiClient.raw.httpClientAdapter`.
class AdapterHttpFalso implements HttpClientAdapter {
  AdapterHttpFalso(this.responder);

  final ResponseBody Function(RequestOptions) responder;
  final pedidos = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    pedidos.add(options);
    return responder(options);
  }

  @override
  void close({bool force = false}) {}
}

/// Resposta JSON com [status] e [corpo].
ResponseBody respostaJson(int status, Map<String, Object?> corpo) =>
    ResponseBody.fromString(
      jsonEncode(corpo),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
