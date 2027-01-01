import 'package:material_ui/material_ui.dart';

/// Logo da barra superior: com o nome ao lado quando a janela comporta, só o
/// símbolo nas menores.
class AppBrand extends StatelessWidget {
  const AppBrand({super.key});

  static const _larguraComNome = 1200;

  @override
  Widget build(BuildContext context) {
    final comNome = MediaQuery.sizeOf(context).width >= _larguraComNome;
    return Image.asset(
      _arquivo(context, comNome ? 'horizontal' : 'simbolo'),
      width: comNome ? 167 : 44,
      height: comNome ? 36 : 37,
      semanticLabel: 'Rabbit Rex',
    );
  }
}

/// Logo com o nome embaixo, para as telas de acesso.
class AppBrandVertical extends StatelessWidget {
  const AppBrandVertical({super.key});

  @override
  Widget build(BuildContext context) => Image.asset(
    _arquivo(context, 'vertical'),
    width: 123,
    height: 96,
    semanticLabel: 'Rabbit Rex',
  );
}

/// Versão do logo que combina com o tema. Os PNG têm exatamente o tamanho em
/// que aparecem (1x, 2x e 3x): se o tamanho mudar, gere-os de novo dos SVG.
String _arquivo(BuildContext context, String formato) {
  final escuro = Theme.of(context).brightness == Brightness.dark;
  return 'assets/logo/$formato-fundo-${escuro ? 'escuro' : 'claro'}.png';
}
