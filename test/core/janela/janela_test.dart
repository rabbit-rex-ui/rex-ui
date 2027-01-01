import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/janela/janela.dart';

void main() {
  const canal = MethodChannel('rabbit_pdv/janela');
  final mensageiro =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  final chamadas = <String>[];

  setUp(() {
    chamadas.clear();
    debugDefaultTargetPlatformOverride = TargetPlatform.windows;
    mensageiro.setMockMethodCallHandler(canal, (chamada) async {
      chamadas.add(chamada.method);
      return null;
    });
  });

  tearDown(() {
    debugDefaultTargetPlatformOverride = null;
    mensageiro.setMockMethodCallHandler(canal, null);
  });

  test('no Windows, pede a tela cheia ao runner', () async {
    await Janela.entrarEmTelaCheia();
    expect(chamadas, ['entrarEmTelaCheia']);
  });

  test('fora do Windows, não pede nada', () async {
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    await Janela.entrarEmTelaCheia();
    expect(chamadas, isEmpty);
  });

  test('falha do runner não chega a quem chamou', () async {
    mensageiro.setMockMethodCallHandler(
      canal,
      (_) async => throw PlatformException(code: 'post_failed'),
    );
    await expectLater(Janela.entrarEmTelaCheia(), completes);
  });

  test('runner sem o canal não impede o app de seguir', () async {
    mensageiro.setMockMethodCallHandler(canal, null);
    await expectLater(Janela.entrarEmTelaCheia(), completes);
  });
}
