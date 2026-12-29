import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:rabbit_pdv/core/config/env.dart';
import 'package:rabbit_pdv/core/security/certificado_x509.dart';

/// Em quem o app confia para o certificado do **servidor** (TLS).
///
/// - **Produção:** as raízes do Windows. O certificado do servidor é do Let's
///   Encrypt e nunca é fixado (*pinning*), porque muda a cada poucas semanas
///   (`INFRA-PARA-FRONT-FLUTTER-v3` §2).
/// - **Desenvolvimento:** as raízes do Windows **mais** a raiz da CA de dev
///   da infra, lida do arquivo em `--dart-define=DEV_ROOT_CA=<caminho>`. Nada
///   é instalado no Windows.
///
/// Regras de segurança:
/// - build de **release** com `DEV_ROOT_CA` não sobe: confiar numa CA de dev
///   em produção permitiria a quem tem a chave dela se passar pelo servidor;
/// - o arquivo tem de conter só certificados. Um arquivo com chave privada é
///   recusado (proteção contra apontar para o `.key` errado da mesma pasta);
/// - o app nunca aceita "qualquer certificado" (`badCertificateCallback`).
abstract final class TlsConfianca {
  /// Monta o contexto TLS dos clientes HTTP do app.
  ///
  /// Lança [StateError] se [caminhoRaizDev] vier num build de release, e
  /// [FormatException] / [FileSystemException] se o arquivo não for um
  /// certificado legível. Falhar aqui é de propósito: um app de dev que não
  /// confia no servidor só daria "Sem conexão com o servidor" depois.
  static SecurityContext criarContexto({
    String caminhoRaizDev = Env.devRootCa,
    bool emRelease = kReleaseMode,
  }) {
    final contexto = SecurityContext(withTrustedRoots: true);

    final caminho = caminhoRaizDev.trim();
    if (caminho.isEmpty) return contexto;

    if (emRelease) {
      throw StateError(
        'DEV_ROOT_CA não é aceito em build de release: o app de produção '
        'confia só nas raízes do Windows.',
      );
    }

    final bytes = File(caminho).readAsBytesSync();
    _exigirSoCertificados(bytes, caminho);
    contexto.setTrustedCertificatesBytes(bytes);
    return contexto;
  }

  /// Confere que o arquivo é PEM com pelo menos um certificado X.509 legível
  /// e nenhuma chave privada.
  static void _exigirSoCertificados(List<int> bytes, String caminho) {
    final String texto;
    try {
      texto = utf8.decode(bytes);
    } on FormatException {
      throw FormatException('DEV_ROOT_CA: "$caminho" não é um arquivo PEM.');
    }
    if (texto.contains('PRIVATE KEY')) {
      throw FormatException(
        'DEV_ROOT_CA: "$caminho" contém uma chave privada. Aponte para o '
        'root_ca.crt (só o certificado).',
      );
    }
    try {
      CertificadoX509.todosDoPem(texto);
    } on FormatException catch (e) {
      throw FormatException(
        'DEV_ROOT_CA: "$caminho" não tem um certificado válido (${e.message}).',
      );
    }
  }
}
