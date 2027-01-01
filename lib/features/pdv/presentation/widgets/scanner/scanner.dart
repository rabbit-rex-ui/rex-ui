import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:rabbit_pdv/core/theme/app_colors.dart';
import 'package:rabbit_pdv/core/theme/app_text.dart';
import 'package:rabbit_pdv/domain/entities/produto.dart';
import 'package:rabbit_pdv/domain/repositories/produtos_repository.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/sessions_controller.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/ui_controllers.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/scanner/search_results_dropdown.dart';

class Scanner extends StatefulWidget {
  final ScannerController controller;
  final SessionsController sessions;
  final ProdutosRepository repo;
  final FocusNode focusNode;
  final VoidCallback onAfterSubmit;

  const Scanner({
    super.key,
    required this.controller,
    required this.sessions,
    required this.repo,
    required this.focusNode,
    required this.onAfterSubmit,
  });

  @override
  State<Scanner> createState() => _ScannerState();
}

class _ScannerState extends State<Scanner> {
  late final TextEditingController _input;
  Timer? _debounce;
  List<Produto> _results = const [];
  bool _showDropdown = false;
  int _highlightedIdx = 0;

  /// Último texto tratado. O [TextEditingController] também avisa quando só o
  /// cursor se move, e isso não deve refazer a busca.
  late String _textoAtual;

  /// Muda a cada alteração do texto. A resposta de uma busca só vale se a
  /// versão ainda for a mesma de quando ela saiu.
  int _versaoTexto = 0;

  /// Versão do texto a que [_results] corresponde.
  int _versaoResultados = -1;

  /// A lista está aberta e é do texto que está no campo? Sem isso, o Enter
  /// poderia incluir um produto da busca anterior.
  bool get _listaValeParaOTexto =>
      _showDropdown && _results.isNotEmpty && _versaoResultados == _versaoTexto;

  @override
  void initState() {
    super.initState();
    _textoAtual = widget.controller.query;
    _input = TextEditingController(text: _textoAtual);
    _input.addListener(_onInputChanged);
    widget.controller.addListener(_syncFromController);
  }

  void _syncFromController() {
    if (_input.text != widget.controller.query) {
      _input.text = widget.controller.query;
    }
    if (mounted) setState(() {});
  }

  void _onInputChanged() {
    final q = _input.text;
    if (q == _textoAtual) return;
    _textoAtual = q;
    _versaoTexto++;
    _debounce?.cancel();
    widget.controller.setQuery(q);

    if (q.trim().isEmpty) {
      _fecharLista();
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 150), _runSearch);
  }

  /// Fecha a lista e descarta a busca que estiver em andamento.
  void _fecharLista() {
    _debounce?.cancel();
    _versaoTexto++;
    setState(() {
      _results = const [];
      _showDropdown = false;
      _highlightedIdx = 0;
    });
  }

  Future<void> _runSearch() async {
    final versao = _versaoTexto;
    final r = await widget.repo.buscar(_input.text);
    // Resposta atrasada: o texto já é outro (ou o campo já foi enviado).
    if (!mounted || versao != _versaoTexto) return;

    final encontrados = r.fold<List<Produto>>(
      onOk: (list) => list.take(SearchResultsDropdown.maxVisiveis).toList(),
      onErr: (_) => const [],
    );
    setState(() {
      _results = encontrados;
      _versaoResultados = versao;
      _showDropdown = encontrados.isNotEmpty;
      _highlightedIdx = 0;
    });
  }

  void _onSubmit() {
    final codigo = _input.text.trim();
    if (codigo.isEmpty) return;

    // Lista aberta para este texto: o Enter escolhe o item destacado.
    if (_listaValeParaOTexto) {
      _commitProduto(_results[_highlightedIdx.clamp(0, _results.length - 1)]);
      return;
    }
    _lerCodigo(codigo);
  }

  /// Consulta o código sem prender o leitor: o campo é liberado na hora, para
  /// a próxima leitura não se juntar a esta.
  Future<void> _lerCodigo(String codigo) async {
    final atendimento = widget.sessions.active;
    final leitura = widget.sessions.adicionarPorBarcode(codigo);
    _input.clear();
    widget.onAfterSubmit();

    final outcome = await leitura;
    if (!mounted) return;
    if (outcome.sucesso) {
      widget.controller.flashSuccess();
      return;
    }

    widget.controller.flashError();
    final mesmaAba = widget.sessions.activeId == atendimento?.id;
    if (mesmaAba) _devolverCodigo(codigo);

    final aba = mesmaAba || atendimento == null
        ? ''
        : 'Atendimento #${atendimento.ordem.toString().padLeft(2, '0')} · ';
    _showToast(
      '$aba$codigo: ${outcome.erro?.message ?? 'Produto não cadastrado'}',
      duracao: const Duration(seconds: 4),
    );
  }

  /// Devolve ao campo um código recusado, para o operador corrigir. Vai todo
  /// selecionado: a próxima leitura o substitui em vez de se somar a ele. Se o
  /// operador já começou outra digitação, não mexe no campo.
  void _devolverCodigo(String codigo) {
    if (_input.text.isNotEmpty) return;
    _input.value = TextEditingValue(
      text: codigo,
      selection: TextSelection(baseOffset: 0, extentOffset: codigo.length),
    );
  }

  void _commitProduto(Produto p) {
    final outcome = widget.sessions.adicionarProduto(p);
    if (outcome.sucesso) {
      widget.controller.flashSuccess();
      _input.clear();
    } else {
      widget.controller.flashError();
      _showToast(outcome.erro?.message ?? 'Não foi possível adicionar');
    }
    widget.onAfterSubmit();
  }

  void _showToast(
    String msg, {
    Duration duracao = const Duration(seconds: 2),
  }) {
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(content: Text(msg), duration: duracao),
    );
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent) return KeyEventResult.ignored;

    final key = event.logicalKey.keyLabel;
    if (key == 'Arrow Down' && _showDropdown) {
      setState(() {
        _highlightedIdx = (_highlightedIdx + 1).clamp(0, _results.length - 1);
      });
      return KeyEventResult.handled;
    }
    if (key == 'Arrow Up' && _showDropdown) {
      setState(() {
        _highlightedIdx = (_highlightedIdx - 1).clamp(0, _results.length - 1);
      });
      return KeyEventResult.handled;
    }
    if (key == 'Escape') {
      _fecharLista();
      return KeyEventResult.handled;
    }
    return KeyEventResult.ignored;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _input.removeListener(_onInputChanged);
    _input.dispose();
    widget.controller.removeListener(_syncFromController);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final flash = widget.controller.flash;

    final borderColor = switch (flash) {
      ScannerFlash.success => c.success,
      ScannerFlash.error => c.danger,
      ScannerFlash.none => c.border,
    };

    final iconBg = switch (flash) {
      ScannerFlash.success => c.success,
      ScannerFlash.error => c.danger,
      ScannerFlash.none => c.surface2,
    };

    final iconColor = switch (flash) {
      ScannerFlash.none => c.text,
      _ => Colors.white,
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          height: 58,
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: borderColor, width: 2),
          ),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: iconBg,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Icon(
                  LucideIcons.barcode,
                  size: 22,
                  color: iconColor,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Focus(
                  onKeyEvent: _handleKey,
                  child: TextField(
                    controller: _input,
                    focusNode: widget.focusNode,
                    autofocus: true,
                    // Sem isto o Enter tira o foco do campo, e a leitura
                    // seguinte se perde.
                    onEditingComplete: () {},
                    onSubmitted: (_) => _onSubmit(),
                    style: AppText.monoMd.copyWith(
                      fontSize: 15,
                      fontWeight: FontWeight.w500,
                      color: c.text,
                    ),
                    decoration: InputDecoration(
                      isCollapsed: true,
                      border: InputBorder.none,
                      hintText: 'Leitor, código, SKU ou nome do produto…',
                      hintStyle: AppText.body.copyWith(
                        color: c.textDim,
                        fontSize: 14,
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              _ScannerIconButton(
                icon: LucideIcons.qrCode,
                tooltip: 'Ler QR (F4)',
                onTap: () {
                  // TODO: abrir modal QR ou aguardar leitor 2D.
                },
              ),
              const SizedBox(width: 4),
              _ScannerIconButton(
                icon: LucideIcons.scale,
                tooltip: 'Balança',
                onTap: () {
                  // TODO: BalancaService.lerPeso() — futuro.
                },
              ),
            ],
          ),
        ),
        if (_showDropdown)
          SearchResultsDropdown(
            results: _results,
            query: _input.text,
            highlightedIdx: _highlightedIdx,
            onSelect: _commitProduto,
            onHover: (i) => setState(() => _highlightedIdx = i),
          ),
      ],
    );
  }
}

class _ScannerIconButton extends StatefulWidget {
  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;

  const _ScannerIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
  });

  @override
  State<_ScannerIconButton> createState() => _ScannerIconButtonState();
}

class _ScannerIconButtonState extends State<_ScannerIconButton> {
  bool _hover = false;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Tooltip(
      message: widget.tooltip,
      child: MouseRegion(
        cursor: SystemMouseCursors.click,
        onEnter: (_) => setState(() => _hover = true),
        onExit: (_) => setState(() => _hover = false),
        child: GestureDetector(
          onTap: widget.onTap,
          behavior: HitTestBehavior.opaque,
          child: Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: _hover ? c.surface3 : c.surface2,
              borderRadius: BorderRadius.circular(7),
              border: Border.all(color: c.border),
            ),
            child: Icon(widget.icon, size: 18, color: c.text),
          ),
        ),
      ),
    );
  }
}
