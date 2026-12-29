import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/network/tls_confianca.dart';

import '../security/certificados_de_teste.dart';

void main() {
  late Directory pasta;

  setUp(() => pasta = Directory.systemTemp.createTempSync('tls_confianca_'));
  tearDown(() => pasta.deleteSync(recursive: true));

  String arquivo(String nome, String conteudo) {
    final f = File('${pasta.path}${Platform.pathSeparator}$nome')
      ..writeAsStringSync(conteudo);
    return f.path;
  }

  test('sem DEV_ROOT_CA: só as raízes do sistema', () {
    expect(
      () => TlsConfianca.criarContexto(caminhoRaizDev: '', emRelease: true),
      returnsNormally,
    );
  });

  test('debug com a raiz de dev: aceita', () {
    final caminho = arquivo('root_ca.crt', raizPem);
    expect(
      () => TlsConfianca.criarContexto(caminhoRaizDev: caminho, emRelease: false),
      returnsNormally,
    );
  });

  test('release com DEV_ROOT_CA: recusa subir', () {
    final caminho = arquivo('root_ca.crt', raizPem);
    expect(
      () => TlsConfianca.criarContexto(caminhoRaizDev: caminho, emRelease: true),
      throwsStateError,
    );
  });

  test('arquivo com chave privada: recusa', () {
    final caminho = arquivo(
      'server.key',
      '-----BEGIN EC PRIVATE KEY-----\nAAAA\n-----END EC PRIVATE KEY-----\n',
    );
    expect(
      () => TlsConfianca.criarContexto(caminhoRaizDev: caminho, emRelease: false),
      throwsFormatException,
    );
  });

  test('arquivo sem certificado: recusa', () {
    final caminho = arquivo('vazio.crt', 'não é PEM');
    expect(
      () => TlsConfianca.criarContexto(caminhoRaizDev: caminho, emRelease: false),
      throwsFormatException,
    );
  });

  test('arquivo inexistente: recusa', () {
    expect(
      () => TlsConfianca.criarContexto(
        caminhoRaizDev: '${pasta.path}${Platform.pathSeparator}nao-existe.crt',
        emRelease: false,
      ),
      throwsA(isA<FileSystemException>()),
    );
  });
}
