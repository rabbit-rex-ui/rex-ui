import 'package:flutter/foundation.dart';

import 'package:rabbit_pdv/core/security/pem.dart';

/// Leitura ESTRITA de um certificado X.509 (RFC 5280) — só os campos que a
/// ativação do terminal confere: série, emissor, titular, validade e chave
/// pública.
///
/// Não valida a assinatura nem a cadeia até uma raiz: o terminal não recebe a
/// raiz da CA (respostas do backend v1, §3.5). A confiança vem do canal TLS
/// com o servidor e da conferência da chave pública (ver
/// `TerminalCertificado.validar`).
///
/// O leitor DER é deliberadamente mínimo e estrito: recusa comprimento
/// indefinido, comprimento não-mínimo, bytes sobrando e estrutura fora do
/// esperado — um certificado "quase certo" é tratado como inválido.
@immutable
class CertificadoX509 {
  const CertificadoX509._({
    required this.der,
    required this.serialHex,
    required this.emissorDer,
    required this.titularDer,
    required this.naoAntes,
    required this.naoDepois,
    required this.spkiDer,
  });

  /// O certificado inteiro, em DER.
  final Uint8List der;

  /// Número de série em hex minúsculo, sem zeros de preenchimento.
  final String serialHex;

  /// `issuer` em DER — comparado byte a byte com o `subject` da cadeia.
  final Uint8List emissorDer;

  /// `subject` em DER.
  final Uint8List titularDer;

  /// Início da validade (UTC).
  final DateTime naoAntes;

  /// Fim da validade (UTC). Nunca fixar no front: a política é da CA.
  final DateTime naoDepois;

  /// `subjectPublicKeyInfo` em DER — comparado com o SPKI do terminal.
  final Uint8List spkiDer;

  /// Lê um único certificado de um PEM com exatamente um bloco
  /// `CERTIFICATE`. Lança [FormatException] se algo não estiver conforme.
  factory CertificadoX509.doPem(String pem) =>
      CertificadoX509.doDer(Pem.decodificarUnico('CERTIFICATE', pem));

  /// Lê todos os blocos `CERTIFICATE` de [pem], na ordem. Lança
  /// [FormatException] se não houver nenhum ou se algum for inválido.
  static List<CertificadoX509> todosDoPem(String pem) {
    final blocos = Pem.decodificarTodos('CERTIFICATE', pem);
    if (blocos.isEmpty) {
      throw const FormatException('Nenhum bloco PEM "CERTIFICATE".');
    }
    return [for (final b in blocos) CertificadoX509.doDer(b)];
  }

  /// Lê o certificado de [der]. Lança [FormatException] se algo não estiver
  /// conforme.
  factory CertificadoX509.doDer(Uint8List der) {
    // Certificate ::= SEQUENCE { tbsCertificate, signatureAlgorithm, sig }
    final cert = _Tlv.unico(der, _tagSequencia, 'Certificate');
    final partes = cert.filhos();
    if (partes.length != 3) {
      throw const FormatException('Certificate deve ter 3 elementos.');
    }
    final tbs = partes[0].exigir(_tagSequencia, 'tbsCertificate').filhos();

    // TBSCertificate ::= SEQUENCE { [0] version OPTIONAL, serialNumber,
    //   signature, issuer, validity, subject, subjectPublicKeyInfo, ... }
    var i = 0;
    _Tlv proximo(int tag, String nome) {
      if (i >= tbs.length) {
        throw FormatException('tbsCertificate sem o campo $nome.');
      }
      return tbs[i++].exigir(tag, nome);
    }

    if (tbs.isNotEmpty && tbs.first.tag == _tagVersao) i++;
    final serial = proximo(_tagInteiro, 'serialNumber');
    proximo(_tagSequencia, 'signature');
    final emissor = proximo(_tagSequencia, 'issuer');
    final validade = proximo(_tagSequencia, 'validity').filhos();
    final titular = proximo(_tagSequencia, 'subject');
    final spki = proximo(_tagSequencia, 'subjectPublicKeyInfo');

    if (validade.length != 2) {
      throw const FormatException('validity deve ter 2 elementos.');
    }

    return CertificadoX509._(
      der: Uint8List.fromList(der),
      serialHex: _serialHex(serial.conteudo),
      emissorDer: Uint8List.fromList(emissor.codificado),
      titularDer: Uint8List.fromList(titular.codificado),
      naoAntes: _instante(validade[0], 'notBefore'),
      naoDepois: _instante(validade[1], 'notAfter'),
      spkiDer: Uint8List.fromList(spki.codificado),
    );
  }

  static const _tagInteiro = 0x02;
  static const _tagSequencia = 0x30;
  static const _tagVersao = 0xa0; // [0] EXPLICIT
  static const _tagUtcTime = 0x17;
  static const _tagGeneralizedTime = 0x18;

  static String _serialHex(Uint8List bytes) {
    if (bytes.isEmpty) {
      throw const FormatException('serialNumber vazio.');
    }
    var inicio = 0;
    while (inicio < bytes.length - 1 && bytes[inicio] == 0) {
      inicio++;
    }
    return [
      for (var k = inicio; k < bytes.length; k++)
        bytes[k].toRadixString(16).padLeft(2, '0'),
    ].join();
  }

  /// `Time ::= CHOICE { UTCTime, GeneralizedTime }` no perfil DER do
  /// RFC 5280 §4.1.2.5: sempre em UTC (`Z`) e com segundos.
  static DateTime _instante(_Tlv t, String nome) {
    final texto = String.fromCharCodes(t.conteudo);
    final int ano;
    final String resto;
    if (t.tag == _tagUtcTime && texto.length == 13) {
      // YYMMDDHHMMSSZ — YY >= 50 → 19YY; senão 20YY (RFC 5280).
      final yy = _digitos(texto.substring(0, 2), nome);
      ano = yy >= 50 ? 1900 + yy : 2000 + yy;
      resto = texto.substring(2);
    } else if (t.tag == _tagGeneralizedTime && texto.length == 15) {
      // YYYYMMDDHHMMSSZ
      ano = _digitos(texto.substring(0, 4), nome);
      resto = texto.substring(4);
    } else {
      throw FormatException('$nome com formato de data não suportado.');
    }
    if (!resto.endsWith('Z')) {
      throw FormatException('$nome deve estar em UTC (Z).');
    }
    final mes = _digitos(resto.substring(0, 2), nome);
    final dia = _digitos(resto.substring(2, 4), nome);
    final hora = _digitos(resto.substring(4, 6), nome);
    final minuto = _digitos(resto.substring(6, 8), nome);
    final segundo = _digitos(resto.substring(8, 10), nome);

    final dt = DateTime.utc(ano, mes, dia, hora, minuto, segundo);
    // DateTime.utc normaliza estouros (mês 13 vira janeiro): recusar.
    if (dt.year != ano ||
        dt.month != mes ||
        dt.day != dia ||
        dt.hour != hora ||
        dt.minute != minuto ||
        dt.second != segundo) {
      throw FormatException('$nome com data inexistente.');
    }
    return dt;
  }

  static int _digitos(String s, String nome) {
    if (!RegExp(r'^\d+$').hasMatch(s)) {
      throw FormatException('$nome com caracteres inválidos.');
    }
    return int.parse(s);
  }
}

/// Um elemento DER: tag, conteúdo e a codificação completa (tag + tamanho +
/// conteúdo). As listas são vistas sobre o buffer original.
class _Tlv {
  _Tlv(this.tag, this.conteudo, this.codificado);

  final int tag;
  final Uint8List conteudo;
  final Uint8List codificado;

  /// Maior conteúdo aceito: um certificado de terminal tem < 2 KB; 64 KB já
  /// é folga de sobra e barra comprimentos absurdos.
  static const _maxComprimento = 0xffff;

  /// [bytes] tem de ser exatamente UM elemento com [tag] — sem sobra.
  static _Tlv unico(Uint8List bytes, int tag, String nome) {
    final lista = _todos(bytes);
    if (lista.length != 1) {
      throw FormatException('$nome: esperado 1 elemento DER, há ${lista.length}.');
    }
    return lista.single.exigir(tag, nome);
  }

  _Tlv exigir(int esperada, String nome) {
    if (tag != esperada) {
      throw FormatException(
        '$nome: tag 0x${tag.toRadixString(16)}, esperada '
        '0x${esperada.toRadixString(16)}.',
      );
    }
    return this;
  }

  /// Os elementos dentro deste (só para tipos construídos).
  List<_Tlv> filhos() {
    if (tag & 0x20 == 0) {
      throw const FormatException('Elemento primitivo não tem filhos.');
    }
    return _todos(conteudo);
  }

  static List<_Tlv> _todos(Uint8List bytes) {
    final out = <_Tlv>[];
    var pos = 0;
    while (pos < bytes.length) {
      final (tlv, proximo) = _ler(bytes, pos);
      out.add(tlv);
      pos = proximo;
    }
    return out;
  }

  static (_Tlv, int) _ler(Uint8List b, int pos) {
    if (pos + 2 > b.length) throw const FormatException('DER truncado.');
    final tag = b[pos];
    if (tag & 0x1f == 0x1f) {
      throw const FormatException('Tag DER multi-byte não suportada.');
    }
    var tamanho = b[pos + 1];
    var p = pos + 2;
    if (tamanho & 0x80 != 0) {
      final n = tamanho & 0x7f;
      if (n == 0) {
        throw const FormatException('Comprimento indefinido não é DER.');
      }
      if (n > 2 || p + n > b.length) {
        throw const FormatException('Comprimento DER inválido.');
      }
      if (b[p] == 0) {
        throw const FormatException('Comprimento DER não-mínimo.');
      }
      tamanho = 0;
      for (var k = 0; k < n; k++) {
        tamanho = (tamanho << 8) | b[p + k];
      }
      p += n;
      if (tamanho < 0x80) {
        throw const FormatException('Comprimento DER não-mínimo.');
      }
    }
    final fim = p + tamanho;
    if (tamanho > _maxComprimento || fim > b.length) {
      throw const FormatException('DER truncado.');
    }
    return (
      _Tlv(
        tag,
        Uint8List.sublistView(b, p, fim),
        Uint8List.sublistView(b, pos, fim),
      ),
      fim,
    );
  }
}
