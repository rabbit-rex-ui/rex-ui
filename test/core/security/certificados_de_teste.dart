// Certificados de TESTE gerados fora do Dart (Python `cryptography` 46) e
// conferidos com `openssl verify`. Cadeia: raiz → intermediária → leaf.
// Chaves de teste FIXAS e públicas — nunca usar fora de testes.
//
// - leaf: chave do RFC 6979 §A.2.5 (a mesma do vetor do CSR); CN = SHA-256
//   do SPKI em hex, como a CA do backend emite; série 0xABCDEF0123456789;
//   validade 2026-11-24T12:00:00Z → 2027-11-24T12:00:00Z (UTCTime).
// - leaf2050: mesma chave, fim da validade 2051-01-02T03:04:05Z
//   (GeneralizedTime, obrigatório a partir de 2050).
// - outro: emitido pela mesma intermediária para OUTRA chave.

/// Certificado do terminal (leaf).
const leafPem =
    '-----BEGIN CERTIFICATE-----\n'
    'MIIBdTCCARygAwIBAgIJAKvN7wEjRWeJMAoGCCqGSM49BAMCMCQxIjAgBgNVBAMM\n'
    'GVJleCBUZXN0ZSBJbnRlcm1lZGlhdGUgQ0EwHhcNMjYxMTI0MTIwMDAwWhcNMjcx\n'
    'MTI0MTIwMDAwWjBLMUkwRwYDVQQDDEA1YTdhNzhjY2E0YTBmNDIwZDliYzYyYmI2\n'
    'NjljM2MyNzU5ZTM5ZjcyM2QzYWUxMGRjYmUwZjA4MTVhMDdlY2Q0MFkwEwYHKoZI\n'
    'zj0CAQYIKoZIzj0DAQcDQgAEYP7UuiVanTHJYet0xjVtaMBJuJI7Yfps5mliLmDy\n'
    'n7Z5A/4QCLi8maQa6elWKLxk8vGyDC1+n1F3o8KU1EYimaMQMA4wDAYDVR0TAQH/\n'
    'BAIwADAKBggqhkjOPQQDAgNHADBEAiAHyUmjCeZXmlwvaLVPrxuLR7N+oRujJG75\n'
    'rGAXgnVl/gIgKNamwQY+NMyjyMRKnYhbr10Fw4j1+IQYTml19RyYT5s=\n'
    '-----END CERTIFICATE-----\n';

/// Intermediária que emitiu os leafs.
const intermediariaPem =
    '-----BEGIN CERTIFICATE-----\n'
    'MIIBQTCB6KADAgECAgECMAoGCCqGSM49BAMCMBwxGjAYBgNVBAMMEVJleCBUZXN0\n'
    'ZSBSb290IENBMB4XDTI2MTEyNDEyMDAwMFoXDTI3MTEyNDEyMDAwMFowJDEiMCAG\n'
    'A1UEAwwZUmV4IFRlc3RlIEludGVybWVkaWF0ZSBDQTBZMBMGByqGSM49AgEGCCqG\n'
    'SM49AwEHA0IABNZak5d8qj0bCBhS/1ennkZfFmBXcwS66tUF3TpIWJzzUBheiVNy\n'
    '32Ih6joTdVfkc/3bZ1XwW9UHw8Uz/OnJEoWjEzARMA8GA1UdEwEB/wQFMAMBAf8w\n'
    'CgYIKoZIzj0EAwIDSAAwRQIhAKhGDp/7SteJs0+u9kVpk6EwVMXcXnfPm3hzdfMJ\n'
    'HPfgAiB8SBK1qy5VGk9ikcKkPTiEhoKxihzB0baHb0Bgm/wUbw==\n'
    '-----END CERTIFICATE-----\n';

/// Raiz (o backend NÃO a envia; usada para testar cadeia errada).
const raizPem =
    '-----BEGIN CERTIFICATE-----\n'
    'MIIBOjCB4KADAgECAgEBMAoGCCqGSM49BAMCMBwxGjAYBgNVBAMMEVJleCBUZXN0\n'
    'ZSBSb290IENBMB4XDTI2MTEyNDEyMDAwMFoXDTI3MTEyNDEyMDAwMFowHDEaMBgG\n'
    'A1UEAwwRUmV4IFRlc3RlIFJvb3QgQ0EwWTATBgcqhkjOPQIBBggqhkjOPQMBBwNC\n'
    'AAQCF+YX8LZEOSgnj5aZnmmiOk8sFSvfbWzfZuW4AoLU7RlKfevLl3EtLdo8qFqo\n'
    'dlpW9F/HWFmWUvKJfGUwbleUoxMwETAPBgNVHRMBAf8EBTADAQH/MAoGCCqGSM49\n'
    'BAMCA0kAMEYCIQDs+U+8mRJS+16TdNJ9KWB+ULWuztrIOe9mvPXOA8704AIhAMDz\n'
    'CHDB/0sT11Hr2+qsfdBEOTTZeTSAKriK69sCToF/\n'
    '-----END CERTIFICATE-----\n';

/// Leaf com notAfter em GeneralizedTime.
const leaf2050Pem =
    '-----BEGIN CERTIFICATE-----\n'
    'MIIBcDCCARagAwIBAgIBBzAKBggqhkjOPQQDAjAkMSIwIAYDVQQDDBlSZXggVGVz\n'
    'dGUgSW50ZXJtZWRpYXRlIENBMCAXDTI2MTEyNDEyMDAwMFoYDzIwNTEwMTAyMDMw\n'
    'NDA1WjBLMUkwRwYDVQQDDEA1YTdhNzhjY2E0YTBmNDIwZDliYzYyYmI2NjljM2My\n'
    'NzU5ZTM5ZjcyM2QzYWUxMGRjYmUwZjA4MTVhMDdlY2Q0MFkwEwYHKoZIzj0CAQYI\n'
    'KoZIzj0DAQcDQgAEYP7UuiVanTHJYet0xjVtaMBJuJI7Yfps5mliLmDyn7Z5A/4Q\n'
    'CLi8maQa6elWKLxk8vGyDC1+n1F3o8KU1EYimaMQMA4wDAYDVR0TAQH/BAIwADAK\n'
    'BggqhkjOPQQDAgNIADBFAiAEK9hgiumfOLrudasV+n3jQAqljcN1+5+p9JCjZzXM\n'
    'gAIhAIGwR/qc6Bs4TrV47HHWVPm3o6IR+ygQh9M2nM+5DDnz\n'
    '-----END CERTIFICATE-----\n';

/// Leaf de outra chave.
const outroPem =
    '-----BEGIN CERTIFICATE-----\n'
    'MIIBbzCCARSgAwIBAgIBCDAKBggqhkjOPQQDAjAkMSIwIAYDVQQDDBlSZXggVGVz\n'
    'dGUgSW50ZXJtZWRpYXRlIENBMB4XDTI2MTEyNDEyMDAwMFoXDTI3MTEyNDEyMDAw\n'
    'MFowSzFJMEcGA1UEAwxANWE3YTc4Y2NhNGEwZjQyMGQ5YmM2MmJiNjY5YzNjMjc1\n'
    'OWUzOWY3MjNkM2FlMTBkY2JlMGYwODE1YTA3ZWNkNDBZMBMGByqGSM49AgEGCCqG\n'
    'SM49AwEHA0IABFGnWAgziY6hsYPL1zUKQJkHjG7xweGOlwzXaDA18l59ARBSJxKw\n'
    'tafP8IFoVIaYSpTmgx7axG5zYPqdg0p6gaGjEDAOMAwGA1UdEwEB/wQCMAAwCgYI\n'
    'KoZIzj0EAwIDSQAwRgIhAKzSw/T7OooSyugLPkHRCpZb0scchdVWUQjw+KJ3T5rr\n'
    'AiEAnZGHUjf4V3TxNnj77cVJHZP2exBv4ZWKmQ3/xJjMO2g=\n'
    '-----END CERTIFICATE-----\n';

/// SPKI DER da chave do leaf, em hex.
const spkiLeafHex =
    '3059301306072a8648ce3d020106082a8648ce3d030107034200'
    '0460fed4ba255a9d31c961eb74c6356d68c049b8923b61fa6ce669622e60f29fb6'
    '7903fe1008b8bc99a41ae9e95628bc64f2f1b20c2d7e9f5177a3c294d4462299';
