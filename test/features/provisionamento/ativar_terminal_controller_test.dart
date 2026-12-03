import 'dart:async';
import 'dart:typed_data';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/failures/failure_codes.dart';
import 'package:rabbit_pdv/core/network/token_store.dart';
import 'package:rabbit_pdv/core/result/result.dart';
import 'package:rabbit_pdv/core/security/terminal_certificate_store.dart';
import 'package:rabbit_pdv/core/security/terminal_context_store.dart';
import 'package:rabbit_pdv/core/security/terminal_key_store.dart';
import 'package:rabbit_pdv/features/provisionamento/data/device_activation_repository.dart';
import 'package:rabbit_pdv/features/provisionamento/data/dto/device_activation_dtos.dart';
import 'package:rabbit_pdv/features/provisionamento/presentation/ativar_terminal_controller.dart';

import '../../core/security/certificados_de_teste.dart';

/// Fingerprint (SHA-256 hex do SPKI) da chave dos certificados de teste.
const _fingerprintLeaf =
    '5a7a78cca4a0f420d9bc62bb669c3c2759e39f723d3ae10dcbe0f0815a07ecd4';

/// Key store falso com a chave FIXA dos certificados de teste — permite
/// montar respostas cujo certificado é "da nossa chave".
class _KeyStoreFixo implements TerminalKeyStore {
  int novosPares = 0;
  int destruicoes = 0;
  Object? erroAoGerar;

  @override
  Future<void> gerarNovoPar() async {
    if (erroAoGerar != null) throw erroAoGerar!;
    novosPares++;
  }

  @override
  Future<String> gerarCsrPem() async => 'CSR-PEM';

  @override
  Future<Uint8List> publicKeySpkiDer() async => _hex(spkiLeafHex);

  @override
  Future<String> publicKeyFingerprint() async => _fingerprintLeaf;

  @override
  Future<bool> hasKeyPair() async => true;

  @override
  Future<Uint8List> sign(Uint8List dados) async => Uint8List(0);

  @override
  Future<void> destroy() async => destruicoes++;
}

class _RepoFalso implements DeviceActivationRepository {
  _RepoFalso(this.resposta);

  Future<Result<DeviceActivationResponse, Failure>> Function() resposta;
  final pedidos = <DeviceActivationRequest>[];

  @override
  Future<Result<DeviceActivationResponse, Failure>> ativar(
    DeviceActivationRequest request,
  ) {
    pedidos.add(request);
    return resposta();
  }
}

DeviceActivationResponse _resposta({
  String fingerprint = _fingerprintLeaf,
  String certPem = leafPem,
}) => DeviceActivationResponse(
  deviceId: 'device-1',
  tenantId: 'tenant-1',
  cashRegisterId: 'caixa-1',
  credentialFingerprint: fingerprint,
  certPem: certPem,
  caChainPem: intermediariaPem,
);

void main() {
  late _KeyStoreFixo keys;
  late _RepoFalso repo;
  late TerminalContextStore contexto;
  late TerminalCertificateStore certificados;
  late InMemoryTokenStore tokens;
  late AtivarTerminalController ctrl;

  setUp(() async {
    FlutterSecureStorage.setMockInitialValues({});
    keys = _KeyStoreFixo();
    repo = _RepoFalso(() async => Ok(_resposta()));
    contexto = TerminalContextStore();
    certificados = TerminalCertificateStore();
    tokens = InMemoryTokenStore();
    await tokens.save(accessToken: 'token-gestor', refreshToken: 'r');
    ctrl = AtivarTerminalController(
      repo,
      keys,
      contexto,
      certificados,
      tokens,
    );
  });

  Future<void> nadaGravado() async {
    expect(await TerminalContextStore().carregar(), isNull);
    expect(await TerminalCertificateStore().carregar(), isNull);
  }

  test('sucesso: chave nova, CSR enviado, grava tudo e encerra a sessão',
      () async {
    expect(await ctrl.ativar('  tok-123  '), isTrue);

    expect(keys.novosPares, 1);
    expect(repo.pedidos.single.enrollmentToken, 'tok-123');
    expect(repo.pedidos.single.csrPem, 'CSR-PEM');

    expect((await TerminalCertificateStore().carregar())!.certPem, leafPem);
    expect((await TerminalContextStore().carregar())!.deviceId, 'device-1');
    expect(tokens.accessToken, isNull);
    expect(ctrl.sucesso, isTrue);
    expect(ctrl.erro, isNull);
  });

  test('fingerprint divergente: nada é gravado e a sessão fica', () async {
    repo.resposta = () async => Ok(_resposta(fingerprint: 'ff' * 32));
    expect(await ctrl.ativar('tok'), isFalse);
    await nadaGravado();
    expect(tokens.accessToken, 'token-gestor');
    expect(ctrl.erro, contains('Nada foi gravado'));
  });

  test('certificado de outra chave: nada é gravado', () async {
    repo.resposta = () async => Ok(_resposta(certPem: outroPem));
    expect(await ctrl.ativar('tok'), isFalse);
    await nadaGravado();
  });

  test('device_fingerprint_conflict descarta a chave local', () async {
    repo.resposta = () async => const Err(
      BusinessRuleFailure(
        'mensagem do repo',
        code: FailureCodes.deviceFingerprintConflict,
      ),
    );
    expect(await ctrl.ativar('tok'), isFalse);
    expect(keys.destruicoes, 1);
    expect(ctrl.erro, 'mensagem do repo');
    await nadaGravado();
  });

  test('token vazio ou gigante não chama o backend', () async {
    expect(await ctrl.ativar('   '), isFalse);
    expect(
      await ctrl.ativar('x' * (AtivarTerminalController.tamanhoMaximoToken + 1)),
      isFalse,
    );
    expect(repo.pedidos, isEmpty);
    expect(keys.novosPares, 0);
  });

  test('erro interno mostra mensagem genérica, sem a exceção', () async {
    keys.erroAoGerar = StateError('detalhe-interno-secreto');
    expect(await ctrl.ativar('tok'), isFalse);
    expect(ctrl.erro, isNot(contains('detalhe-interno-secreto')));
    expect(ctrl.loading, isFalse);
  });

  test('segunda chamada durante a primeira é ignorada', () async {
    final pendente = Completer<Result<DeviceActivationResponse, Failure>>();
    repo.resposta = () => pendente.future;

    final primeira = ctrl.ativar('tok');
    await Future<void>.delayed(Duration.zero);
    expect(await ctrl.ativar('tok'), isFalse);

    pendente.complete(Ok(_resposta()));
    expect(await primeira, isTrue);
    expect(repo.pedidos, hasLength(1));
    expect(keys.novosPares, 1);
  });

  test('dispose no meio do fluxo não quebra', () async {
    final pendente = Completer<Result<DeviceActivationResponse, Failure>>();
    repo.resposta = () => pendente.future;

    final fluxo = ctrl.ativar('tok');
    await Future<void>.delayed(Duration.zero);
    ctrl.dispose();
    pendente.complete(Ok(_resposta()));
    expect(await fluxo, isTrue);
  });
}

Uint8List _hex(String h) => Uint8List.fromList([
  for (var i = 0; i < h.length; i += 2)
    int.parse(h.substring(i, i + 2), radix: 16),
]);
