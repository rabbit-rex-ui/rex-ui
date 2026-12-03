import 'dart:typed_data';

/// Identidade criptográfica do terminal: um par EC P-256 cuja chave privada
/// NUNCA sai do store.
///
/// Em produção (Windows) a implementação deve ser CNG via FFI, com a chave
/// NÃO-EXPORTÁVEL. Por isso esta interface só expõe operações com a chave
/// (assinar, montar o CSR), nunca os bytes dela. O fallback em Dart puro
/// (`DevTerminalKeyStore`) existe só para desenvolvimento.
///
/// Política de chave (decisão D1): cada tentativa de ativação começa com
/// [gerarNovoPar]. Uma chave já registrada no backend fica bloqueada para
/// sempre (`device_fingerprint_conflict`), então nunca é reaproveitada.
abstract interface class TerminalKeyStore {
  /// Já existe par de chaves neste terminal?
  Future<bool> hasKeyPair();

  /// Descarta o par atual (se houver) e gera um novo.
  Future<void> gerarNovoPar();

  /// Chave pública em DER SPKI (X.509), EC P-256 não comprimida.
  ///
  /// Lança [StateError] se não houver par.
  Future<Uint8List> publicKeySpkiDer();

  /// SHA-256 do DER SPKI da pública, em hex minúsculo (64 caracteres) — a
  /// mesma conta do `credentialFingerprint` devolvido pelo backend.
  ///
  /// Lança [StateError] se não houver par.
  Future<String> publicKeyFingerprint();

  /// CSR PKCS#10 em PEM, no formato de `POST /devices/activate` (subject
  /// vazio, sem atributos, `ecdsa-with-SHA256`). A implementação confere a
  /// própria assinatura antes de devolver.
  ///
  /// Lança [StateError] se não houver par.
  Future<String> gerarCsrPem();

  /// Assina [dados] com ECDSA-SHA256 e devolve a assinatura em DER
  /// (`SEQUENCE { r, s }`).
  ///
  /// Lança [StateError] se não houver par.
  Future<Uint8List> sign(Uint8List dados);

  /// Descarta a identidade local (revogação / re-provisionamento).
  Future<void> destroy();
}
