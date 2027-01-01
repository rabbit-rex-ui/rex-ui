import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:rabbit_pdv/app/tela_abertura.dart';
import 'package:rabbit_pdv/core/janela/janela.dart';
import 'package:rabbit_pdv/core/resilience/error_reporter.dart';
import 'package:rabbit_pdv/core/theme/app_theme.dart';

/// Raiz do app: mostra a [TelaAbertura] enquanto prepara o que o app precisa
/// para montar e depois dá lugar a ele.
///
/// A abertura aparece em janela; a tela cheia começa junto com o app.
///
/// O progresso só avança com etapas concluídas. Uma etapa nova (ex.: carregar
/// o catálogo local) entra em [_AberturaState._carregar].
class Abertura extends StatefulWidget {
  const Abertura({
    required this.construirApp,
    this.lerPreferencias = SharedPreferences.getInstance,
    this.esperarJanela = _primeiroQuadroNaTela,
    this.entrarEmTelaCheia = Janela.entrarEmTelaCheia,
    super.key,
  });

  /// Monta o app com as preferências já lidas. Chamado uma única vez.
  final Widget Function(SharedPreferences prefs) construirApp;

  /// Trocado só nos testes.
  final Future<SharedPreferences> Function() lerPreferencias;

  /// Completa quando a janela já mostra a abertura. Trocado só nos testes, em
  /// que nenhum quadro chega à tela.
  final Future<void> Function() esperarJanela;

  /// Chamado uma única vez, quando o app toma o lugar da abertura. Trocado só
  /// nos testes.
  final Future<void> Function() entrarEmTelaCheia;

  /// O limite impede que um problema de vídeo prenda o caixa na abertura.
  static Future<void> _primeiroQuadroNaTela() => WidgetsBinding
      .instance
      .waitUntilFirstFrameRasterized
      .timeout(const Duration(seconds: 5), onTimeout: () {});

  @override
  State<Abertura> createState() => _AberturaState();
}

class _AberturaState extends State<Abertura> {
  /// Conta a partir de a abertura estar visível: o começo do app (imagens e
  /// primeiro quadro) pode levar mais que isso com a janela ainda escondida.
  static const _tempoMinimo = Duration(milliseconds: 1200);

  bool _imagensPedidas = false;
  double _progresso = 0;
  String _status = 'Lendo as configurações';
  String? _erro;
  Widget? _app;

  @override
  void initState() {
    super.initState();
    _carregar();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_imagensPedidas) return;
    _imagensPedidas = true;
    // No Windows, a janela só aparece no primeiro quadro: ele espera as
    // imagens para a abertura surgir completa. Imagem com erro não trava a
    // espera: o `precacheImage` só registra a falha.
    final binding = WidgetsBinding.instance..deferFirstFrame();
    TelaAbertura.carregarImagens(context).whenComplete(binding.allowFirstFrame);
  }

  Future<void> _carregar() async {
    final SharedPreferences prefs;
    try {
      prefs = await widget.lerPreferencias();
    } on Object catch (erro, pilha) {
      ErrorReporter.instance.capture(erro, pilha);
      if (!mounted) return;
      setState(() {
        _erro =
            'Não foi possível ler as configurações deste caixa. '
            'Se continuar, chame o suporte.';
      });
      return;
    }

    await widget.esperarJanela();
    if (!mounted) return;
    setState(() {
      _progresso = 1;
      _status = 'Abrindo o sistema';
    });

    await Future<void>.delayed(_tempoMinimo);
    if (!mounted) return;
    setState(() => _app = widget.construirApp(prefs));
    // Depois do setState, para a janela crescer já com o app. Sem await: se o
    // pedido falhar ou demorar, o app abre em janela.
    unawaited(widget.entrarEmTelaCheia());
    TelaAbertura.liberarImagens();
  }

  void _tentarDeNovo() {
    setState(() => _erro = null);
    _carregar();
  }

  @override
  Widget build(BuildContext context) =>
      _app ??
      MaterialApp(
        title: 'Rabbit PDV',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(dark: true),
        home: TelaAbertura(
          progresso: _progresso,
          status: _status,
          erro: _erro,
          onTentarDeNovo: _tentarDeNovo,
        ),
      );
}
