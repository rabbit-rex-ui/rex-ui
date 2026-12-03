import 'dart:convert';
import 'dart:typed_data';

/// Codificação PEM (RFC 7468) dos objetos da identidade do terminal: CSR,
/// certificado e cadeia.
///
/// Só lida com o envelope texto ↔ DER. Não interpreta o conteúdo ASN.1.
abstract final class Pem {
  /// Largura de linha do base64 — a de RFC 7468 e do OpenSSL.
  static const _colunas = 64;

  /// Envolve [der] em um bloco `-----BEGIN [rotulo]-----`, base64 em linhas
  /// de 64 colunas, terminando em quebra de linha.
  static String codificar(String rotulo, Uint8List der) {
    _validarRotulo(rotulo);
    final b64 = base64.encode(der);
    final out = StringBuffer('-----BEGIN $rotulo-----\n');
    for (var i = 0; i < b64.length; i += _colunas) {
      final fim = i + _colunas < b64.length ? i + _colunas : b64.length;
      out
        ..write(b64.substring(i, fim))
        ..write('\n');
    }
    out.write('-----END $rotulo-----\n');
    return out.toString();
  }

  /// Todos os blocos com [rotulo] em [texto], na ordem em que aparecem.
  ///
  /// Espaços e quebras de linha dentro do bloco são descartados antes do
  /// decode. Lança [FormatException] se um bloco tiver base64 inválido.
  /// Texto fora dos blocos é ignorado.
  static List<Uint8List> decodificarTodos(String rotulo, String texto) {
    _validarRotulo(rotulo);
    final r = RegExp(
      '-----BEGIN ${RegExp.escape(rotulo)}-----'
      r'([\s\S]*?)'
      '-----END ${RegExp.escape(rotulo)}-----',
    );
    return [
      for (final m in r.allMatches(texto))
        base64.decode(m.group(1)!.replaceAll(RegExp(r'\s'), '')),
    ];
  }

  /// O único bloco com [rotulo] em [texto].
  ///
  /// Lança [FormatException] se não houver exatamente um — um PEM de
  /// certificado do terminal com dois blocos é resposta inesperada, não algo
  /// a "escolher" em silêncio.
  static Uint8List decodificarUnico(String rotulo, String texto) {
    final blocos = decodificarTodos(rotulo, texto);
    if (blocos.length != 1) {
      throw FormatException(
        'Esperado exatamente 1 bloco PEM "$rotulo"; encontrados '
        '${blocos.length}.',
      );
    }
    return blocos.single;
  }

  static void _validarRotulo(String rotulo) {
    if (rotulo.isEmpty || rotulo.contains('-')) {
      throw ArgumentError.value(rotulo, 'rotulo', 'Rótulo PEM inválido.');
    }
  }
}
