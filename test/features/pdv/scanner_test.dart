import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rabbit_pdv/core/failures/failure.dart';
import 'package:rabbit_pdv/core/theme/app_theme.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/sessions_controller.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/ui_controllers.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/scanner/scanner.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/scanner/search_results_dropdown.dart';

import '../../helpers/produtos_repository_falso.dart';

void main() {
  late ProdutosRepositoryFalso repo;
  late SessionsController sessions;
  late FocusNode foco;

  Future<void> montar(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    repo = ProdutosRepositoryFalso();
    sessions = SessionsController(repo);
    foco = FocusNode();
    addTearDown(foco.dispose);

    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(dark: false),
        home: Scaffold(
          body: Column(
            children: [
              Scanner(
                controller: ScannerController(),
                sessions: sessions,
                repo: repo,
                focusNode: foco,
                onAfterSubmit: foco.requestFocus,
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pump();
  }

  TextEditingController campo(WidgetTester tester) =>
      tester.widget<TextField>(find.byType(TextField)).controller!;

  Future<void> ler(WidgetTester tester, String codigo) async {
    await tester.enterText(find.byType(TextField), codigo);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
  }

  Future<void> buscar(WidgetTester tester, String texto) async {
    await tester.enterText(find.byType(TextField), texto);
    await tester.pump(const Duration(milliseconds: 200));
  }

  /// Deixa vencer os temporizadores do flash e da busca.
  Future<void> assentar(WidgetTester tester) =>
      tester.pump(const Duration(seconds: 1));

  testWidgets('duas leituras rápidas não se juntam', (tester) async {
    await montar(tester);

    await ler(tester, '111');
    expect(campo(tester).text, isEmpty);
    expect(foco.hasFocus, isTrue);
    await ler(tester, '222');

    expect(repo.leituras.map((l) => l.texto), ['111', '222']);
    repo.leituras[0].responder(produtoDeTeste('111'));
    repo.leituras[1].responder(produtoDeTeste('222'));
    await assentar(tester);
    expect(sessions.active!.itens.map((i) => i.sku), ['111', '222']);
  });

  testWidgets('busca atrasada não reabre a lista antiga', (tester) async {
    await montar(tester);

    await buscar(tester, 'arroz');
    await ler(tester, '111');
    repo.buscas.single.responder([produtoDeTeste('999')]);
    await tester.pump();
    expect(find.byType(SearchResultsDropdown), findsNothing);

    await ler(tester, '222');
    expect(repo.leituras.map((l) => l.texto), ['111', '222']);
    expect(sessions.active!.estaVazio, isTrue);
  });

  testWidgets('Enter ignora a lista de um texto anterior', (tester) async {
    await montar(tester);

    await buscar(tester, 'arroz');
    repo.buscas.single.responder([produtoDeTeste('999')]);
    await tester.pump();
    expect(find.byType(SearchResultsDropdown), findsOneWidget);

    await ler(tester, '111');

    expect(sessions.active!.estaVazio, isTrue);
    expect(repo.leituras.single.texto, '111');
  });

  testWidgets('Enter inclui o destacado quando a lista é do texto atual', (
    tester,
  ) async {
    await montar(tester);

    await buscar(tester, 'arroz');
    repo.buscas.single.responder([produtoDeTeste('999')]); // SKU curto
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await assentar(tester);

    expect(repo.leituras, isEmpty);
    expect(sessions.active!.itens.single.sku, '999');
    expect(campo(tester).text, isEmpty);
  });

  testWidgets('código recusado volta selecionado ao campo', (tester) async {
    await montar(tester);

    await ler(tester, '111');
    repo.leituras.single.falhar(const NotFoundFailure('Não cadastrado'));
    await assentar(tester);

    expect(campo(tester).text, '111');
    expect(campo(tester).selection.textInside('111'), '111');
    expect(find.textContaining('111: Não cadastrado'), findsOneWidget);
  });

  testWidgets('código recusado não atropela a digitação seguinte', (
    tester,
  ) async {
    await montar(tester);

    await ler(tester, '111');
    await tester.enterText(find.byType(TextField), '22');
    repo.leituras.single.falhar(const NotFoundFailure('Não cadastrado'));
    await assentar(tester);

    expect(campo(tester).text, '22');
  });
}
