import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/app/abertura.dart';
import 'package:rabbit_pdv/app/tela_abertura.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Widget app(SharedPreferences _) =>
      const Text('app', textDirection: TextDirection.ltr);

  Future<void> janelaVisivel() async {}

  testWidgets('o tempo mínimo só conta com a janela visível', (tester) async {
    final janela = Completer<void>();
    await tester.pumpWidget(
      Abertura(construirApp: app, esperarJanela: () => janela.future),
    );
    await tester.pump(const Duration(seconds: 3));
    expect(find.byType(TelaAbertura), findsOneWidget);

    janela.complete();
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TelaAbertura), findsOneWidget);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('app'), findsOneWidget);
  });

  testWidgets('mostra a abertura e depois o app', (tester) async {
    await tester.pumpWidget(
      Abertura(construirApp: app, esperarJanela: janelaVisivel),
    );
    await tester.pump();
    expect(find.byType(TelaAbertura), findsOneWidget);
    expect(find.text('app'), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.byType(TelaAbertura), findsNothing);
    expect(find.text('app'), findsOneWidget);
  });

  testWidgets('falha ao ler as preferências: avisa e deixa tentar de novo', (
    tester,
  ) async {
    var leituras = 0;
    Future<SharedPreferences> ler() {
      leituras++;
      return leituras == 1
          ? Future.error(const FormatException('arquivo corrompido'))
          : SharedPreferences.getInstance();
    }

    await tester.pumpWidget(
      Abertura(
        construirApp: app,
        lerPreferencias: ler,
        esperarJanela: janelaVisivel,
      ),
    );
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('app'), findsNothing);

    await tester.tap(find.text('Tentar de novo'));
    await tester.pump();
    expect(find.text('Tentar de novo'), findsNothing);

    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(leituras, 2);
    expect(find.text('app'), findsOneWidget);
  });

  testWidgets('a tela cheia só começa quando o app aparece', (tester) async {
    var pedidos = 0;
    await tester.pumpWidget(
      Abertura(
        construirApp: app,
        esperarJanela: janelaVisivel,
        entrarEmTelaCheia: () async => pedidos++,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TelaAbertura), findsOneWidget);
    expect(pedidos, 0);

    await tester.pump(const Duration(seconds: 1));
    await tester.pump();
    expect(find.text('app'), findsOneWidget);
    expect(pedidos, 1);
  });

  testWidgets('tela cheia sem resposta não segura o app', (tester) async {
    await tester.pumpWidget(
      Abertura(
        construirApp: app,
        esperarJanela: janelaVisivel,
        entrarEmTelaCheia: () => Completer<void>().future,
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(seconds: 2));
    await tester.pump();
    expect(find.text('app'), findsOneWidget);
  });
}
