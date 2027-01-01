import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

/// Desenho da tela de abertura (`web theme/rabbit-rex-frontend`), sem lógica
/// de carga: quem a controla é a `Abertura`.
///
/// As medidas são as do desenho original (1344 × 756), multiplicadas por uma
/// escala que depende da janela. As cores são fixas: a abertura é igual nos
/// temas claro e escuro.
///
/// Diferenças do design, para pesar menos em máquina fraca:
/// - o vidro do cartão mostra uma cópia já desfocada do fundo, em vez de um
///   `BackdropFilter`, que a GPU refaria a cada quadro da barra;
/// - o logo é um PNG com a sombra pronta, sem `flutter_svg`.
class TelaAbertura extends StatelessWidget {
  const TelaAbertura({
    required this.progresso,
    required this.status,
    required this.onTentarDeNovo,
    this.erro,
    super.key,
  });

  /// De 0 a 1.
  final double progresso;

  /// Etapa atual do carregamento.
  final String status;

  /// Com erro, a mensagem e o botão ocupam o lugar da barra.
  final String? erro;
  final VoidCallback onTentarDeNovo;

  static const _fundo = AssetImage('assets/splash/fundo.jpg');
  static const _fundoDesfocado = AssetImage(
    'assets/splash/fundo_desfocado.png',
  );
  static const _logo = AssetImage('assets/splash/logo.png');
  static const _imagens = [_fundo, _fundoDesfocado, _logo];

  static const _corBase = Color(0xFF091022);
  static const _corTexto = Color(0xFFE3E8F0);

  /// Para a tela já surgir completa.
  static Future<void> carregarImagens(BuildContext context) => Future.wait([
    for (final imagem in _imagens) precacheImage(imagem, context),
  ]);

  /// Tira as imagens da memória (~12 MB): a abertura aparece uma vez só.
  static void liberarImagens() {
    for (final imagem in _imagens) {
      imagem.evict();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Material(
      color: _corBase,
      // Com o texto muito ampliado no Windows, a mensagem sairia da janela.
      child: MediaQuery.withClampedTextScaling(
        maxScaleFactor: 1.3,
        child: LayoutBuilder(
          builder: (context, box) => _desenho(box.maxWidth, box.maxHeight),
        ),
      ),
    );
  }

  Widget _desenho(double w, double h) {
    // Igual ao desenho em 16:9; em janela estreita, o cartão ocupa a largura.
    final s = math.max(
      math.min(w / 1344, h / 756),
      math.min((w - 40) / 674, h / 1000),
    );
    // Em pé, o fundo se ajusta à janela para manter os dois focos de luz.
    final ajuste = w < h ? BoxFit.fill : BoxFit.cover;
    final cartao = Rect.fromLTWH(
      (w - 674 * s) / 2,
      h / 2 - 244 * s,
      674 * s,
      487 * s,
    );
    final barra = Rect.fromLTWH(
      (w - 396 * s) / 2,
      h / 2 + 295 * s,
      396 * s,
      22 * s,
    );
    final estilo = TextStyle(
      fontFamily: 'Inter',
      fontSize: math.max(12, 15 * s),
      height: 1.35,
      color: _corTexto,
    );
    final erro = this.erro;

    return Stack(
      children: [
        Positioned.fill(
          child: Image(
            image: _fundo,
            fit: ajuste,
            excludeFromSemantics: true,
          ),
        ),
        Positioned.fromRect(
          rect: cartao,
          child: _CartaoVidro(
            escala: s,
            // Mesmo tamanho e posição do fundo da janela, recortado no cartão.
            fundo: Positioned(
              left: -cartao.left,
              top: -cartao.top,
              width: w,
              height: h,
              child: Image(
                image: _fundoDesfocado,
                fit: ajuste,
                excludeFromSemantics: true,
              ),
            ),
          ),
        ),
        // O PNG tem 20 de folga em cada lado, por causa da sombra.
        Positioned(
          left: cartao.left + 100.5 * s,
          top: cartao.top + 40.5 * s,
          width: 473.4 * s,
          height: 379.4 * s,
          child: const Image(image: _logo, semanticLabel: 'Rabbit Rex'),
        ),
        if (erro != null)
          Positioned(
            left: 16,
            right: 16,
            top: barra.top,
            child: _Erro(
              mensagem: erro,
              estilo: estilo,
              onTentarDeNovo: onTentarDeNovo,
            ),
          )
        else ...[
          Positioned.fromRect(
            rect: barra,
            child: _Barra(valor: progresso, escala: s),
          ),
          Positioned(
            left: 16,
            right: 16,
            top: barra.bottom + math.max(6, 10 * s),
            child: Semantics(
              liveRegion: true,
              child: Text(
                status,
                style: estilo,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _Erro extends StatelessWidget {
  const _Erro({
    required this.mensagem,
    required this.estilo,
    required this.onTentarDeNovo,
  });

  final String mensagem;
  final TextStyle estilo;
  final VoidCallback onTentarDeNovo;

  @override
  Widget build(BuildContext context) => Wrap(
    alignment: WrapAlignment.center,
    crossAxisAlignment: WrapCrossAlignment.center,
    spacing: 12,
    runSpacing: 8,
    children: [
      Semantics(
        liveRegion: true,
        child: Text(mensagem, style: estilo, textAlign: TextAlign.center),
      ),
      OutlinedButton(
        // O caixa pode não ter mouse: Enter já tenta de novo.
        autofocus: true,
        onPressed: onTentarDeNovo,
        style: OutlinedButton.styleFrom(
          foregroundColor: estilo.color,
          backgroundColor: const Color(0xFF16264D),
          side: const BorderSide(color: Color(0xFF8CC4FF)),
          textStyle: estilo,
        ),
        child: const Text('Tentar de novo'),
      ),
    ],
  );
}

class _CartaoVidro extends StatelessWidget {
  const _CartaoVidro({required this.escala, required this.fundo});

  final double escala;

  /// Cópia desfocada do fundo da janela, já posicionada.
  final Positioned fundo;

  @override
  Widget build(BuildContext context) => CustomPaint(
    painter: _Brilho(escala, fora: true),
    foregroundPainter: _Brilho(escala, fora: false),
    child: ClipRRect(
      borderRadius: BorderRadius.circular(31 * escala),
      child: Stack(
        children: [
          fundo,
          const Positioned.fill(child: ColoredBox(color: Color(0x24FFFFFF))),
        ],
      ),
    ),
  );
}

/// Sombra e halos em volta do cartão ([fora]) ou borda iluminada (dentro).
class _Brilho extends CustomPainter {
  const _Brilho(this.s, {required this.fora});

  final double s;
  final bool fora;

  @override
  void paint(Canvas canvas, Size size) {
    final cartao = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(31 * s),
    );
    if (fora) {
      _pintarFora(canvas, size, cartao);
    } else {
      _pintarBorda(canvas, size, cartao);
    }
  }

  void _pintarFora(Canvas canvas, Size size, RRect cartao) {
    final w = size.width;
    final h = size.height;
    canvas.save();
    // Só em volta: dentro, o vidro é translúcido e mostraria a sombra.
    canvas.clipPath(
      Path()
        ..fillType = PathFillType.evenOdd
        ..addRect((Offset.zero & size).inflate(120 * s))
        ..addRRect(cartao),
    );
    canvas.drawRRect(
      cartao.shift(Offset(0, 6 * s)),
      Paint()
        ..color = const Color(0x59030818)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 16 * s),
    );
    const azul = Color(0xA63E86F0);
    _halo(canvas, Offset(w / 2, 0), Size(190 * s, 26 * s), azul);
    _halo(canvas, Offset(w / 2, h), Size(190 * s, 26 * s), azul);
    final lateral = Size(14 * s, 180 * s);
    _halo(canvas, Offset(0, h * .52), lateral, const Color(0x733B8BF5));
    _halo(canvas, Offset(w, h * .45), lateral, const Color(0x733FA0F5));
    canvas.restore();
  }

  void _halo(Canvas canvas, Offset centro, Size raios, Color cor) {
    canvas.save();
    canvas.translate(centro.dx, centro.dy);
    canvas.scale(raios.width, raios.height);
    canvas.drawCircle(
      Offset.zero,
      1,
      Paint()
        ..shader = ui.Gradient.radial(
          Offset.zero,
          1,
          [
            cor,
            cor.withValues(alpha: cor.a * .3),
            cor.withValues(alpha: 0),
          ],
          const [0, .4, 1],
        ),
    );
    canvas.restore();
  }

  void _pintarBorda(Canvas canvas, Size size, RRect cartao) {
    final w = size.width;
    final h = size.height;
    canvas.save();
    canvas.clipRRect(cartao);
    canvas.drawRRect(
      cartao,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 30 * s
        ..color = const Color(0x2EFFFFFF)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 15 * s),
    );
    canvas.restore();

    canvas.drawRRect(
      cartao.deflate(.8 * s),
      _traco(
        1.6,
        ui.Gradient.linear(
          Offset.zero,
          Offset(0, h),
          const [Color(0x61DCE6F5), Color(0x52C8D6EC)],
        ),
      ),
    );

    // Focos de luz: centro do topo e da base, meio das laterais.
    final d = .8 * s;
    _foco(canvas, Offset(w * .28, d), Offset(w * .72, d));
    _foco(canvas, Offset(w * .28, h - d), Offset(w * .72, h - d));
    _foco(canvas, Offset(d, h * .16), Offset(d, h * .88));
    _foco(canvas, Offset(w - d, h * .12), Offset(w - d, h * .82));
  }

  void _foco(Canvas canvas, Offset de, Offset ate) => canvas.drawLine(
    de,
    ate,
    _traco(
      2,
      ui.Gradient.linear(
        de,
        ate,
        const [Color(0x008CC4FF), Color(0xD98CC4FF), Color(0x008CC4FF)],
        const [0, .5, 1],
      ),
    ),
  );

  Paint _traco(double largura, ui.Shader cor) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = math.max(1, largura * s)
    ..shader = cor;

  @override
  bool shouldRepaint(_Brilho antigo) => antigo.s != s || antigo.fora != fora;
}

class _Barra extends StatelessWidget {
  const _Barra({required this.valor, required this.escala});

  final double valor;
  final double escala;

  @override
  Widget build(BuildContext context) => Semantics(
    label: 'Carregando',
    value: '${(valor * 100).round()}%',
    // Isola a animação: sem isto, cada quadro redesenharia também o cartão.
    child: RepaintBoundary(
      child: TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: valor),
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 450),
        curve: Curves.easeOutCubic,
        builder: (_, atual, _) => CustomPaint(
          size: Size.infinite,
          painter: _PintorBarra(atual, escala),
        ),
      ),
    ),
  );
}

class _PintorBarra extends CustomPainter {
  const _PintorBarra(this.valor, this.s);

  final double valor;
  final double s;

  @override
  void paint(Canvas canvas, Size size) {
    final moldura = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(size.height / 2),
    );
    canvas.drawRRect(moldura, Paint()..color = const Color(0x2EFFFFFF));
    canvas.drawRRect(
      moldura.deflate(.5 * s),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = math.max(1, 1.2 * s)
        ..color = const Color(0x4DDCE6F5),
    );

    final trilho = Rect.fromLTRB(
      8 * s,
      7 * s,
      size.width - 8 * s,
      size.height - 7 * s,
    );
    final raio = Radius.circular(trilho.height / 2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(trilho, raio),
      Paint()..color = const Color(0xB30B1226),
    );
    if (valor <= 0) return;

    // No mínimo um círculo, para as pontas não deformarem.
    final largura = math.max(trilho.height, trilho.width * valor);
    final carga = Rect.fromLTWH(
      trilho.left,
      trilho.top,
      largura,
      trilho.height,
    );
    canvas.drawCircle(
      Offset(carga.right - 6 * s, carga.center.dy),
      9 * s,
      Paint()
        ..color = const Color(0xB33FB4FF)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 7 * s),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(carga, raio),
      Paint()
        ..shader = ui.Gradient.linear(
          carga.centerLeft,
          carga.centerRight,
          const [Color(0xFF2145CF), Color(0xFF3F86EA), Color(0xFF6FF0FF)],
          const [0, .5, 1],
        ),
    );
  }

  @override
  bool shouldRepaint(_PintorBarra antigo) =>
      antigo.valor != valor || antigo.s != s;
}
