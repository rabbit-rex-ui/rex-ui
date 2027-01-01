import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_modular/flutter_modular.dart';

import 'package:rabbit_pdv/core/format/brl_formatter.dart';
import 'package:rabbit_pdv/core/theme/app_colors.dart';
import 'package:rabbit_pdv/domain/entities/atendimento.dart';
import 'package:rabbit_pdv/domain/enums/atendimento_status.dart';
import 'package:rabbit_pdv/domain/enums/cliente_tipo.dart';
import 'package:rabbit_pdv/domain/repositories/produtos_repository.dart';
import 'package:rabbit_pdv/features/pagamento/presentation/controllers/payment_session_store.dart';
import 'package:rabbit_pdv/features/pagamento/presentation/pages/payment_modal.dart';
import 'package:rabbit_pdv/features/pdv/data/caixa_repository.dart';
import 'package:rabbit_pdv/features/pdv/data/dto/movimento_caixa_dtos.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/anulacoes.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/caixa_session_controller.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/sessions_controller.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/ui_controllers.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/dialogs/sangria_dialog.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/items/anular_item_dialog.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/items/items_panel.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/scanner/scanner.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/semaforo_teto.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/side_panel/action_row.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/side_panel/side_panel.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/tabs/tabs_bar.dart';
import 'package:rabbit_pdv/features/pdv/presentation/widgets/topbar/topbar.dart';
import 'package:rabbit_pdv/features/pdv/data/mappers/venda_request_mapper.dart';
import 'package:rabbit_pdv/features/pdv/presentation/controllers/finalizar_venda.dart';

/// Tela completa do PDV. Layout 1280×800 conforme `docs/03-layout.md`.
///
/// Responsabilidades:
/// - Compor as regiões (Topbar / TabsBar / LeftPanel / RightPanel).
/// - Capturar atalhos globais de teclado (F-keys, Ctrl+N etc.).
/// - Manter o foco no scanner como prioridade.
class PdvPage extends StatefulWidget {
  const PdvPage({super.key});

  @override
  State<PdvPage> createState() => _PdvPageState();
}

class _PdvPageState extends State<PdvPage> {
  late final CaixaSessionController caixaSession;
  late final FinalizadorVendas vendas;
  late final SessionsController sessions;
  late final ViewController view;
  late final ScannerController scanner;
  late final ClockController clock;
  late final ThemeController theme;
  late final ProdutosRepository repo;

  final _scannerFocus = FocusNode(debugLabel: 'scanner');
  late final PaymentSessionStore paymentStore;

  @override
  void initState() {
    super.initState();
    sessions = Modular.get<SessionsController>();
    view = Modular.get<ViewController>();
    scanner = Modular.get<ScannerController>();
    clock = Modular.get<ClockController>();
    theme = Modular.get<ThemeController>();
    repo = Modular.get<ProdutosRepository>();
    caixaSession = Modular.get<CaixaSessionController>();
    vendas = Modular.get<FinalizadorVendas>();
    paymentStore = Modular.get<PaymentSessionStore>();

    // Dispara login + abertura de caixa (auto-bootstrap do controller).
    Modular.get<CaixaSessionController>();

    HardwareKeyboard.instance.addHandler(_onKey);
    WidgetsBinding.instance.addPostFrameCallback((_) => _focusScanner());
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _scannerFocus.dispose();
    super.dispose();
  }

  void _focusScanner() {
    if (mounted) _scannerFocus.requestFocus();
  }

  /// Retorna `true` quando consome o evento (impede propagação a widgets
  /// focados), `false` quando ignora (evento segue normalmente).
  ///
  /// Quando há um modal/dialog em cima da página (rota não é a corrente),
  /// não interceptamos nada — o modal cuida dos próprios atalhos.
  bool _onKey(KeyEvent event) {
    if (!mounted) return false;
    if (event is! KeyDownEvent) return false;

    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;

    final key = event.logicalKey;
    final isCtrl = HardwareKeyboard.instance.isControlPressed;

    if (key == LogicalKeyboardKey.f1) {
      _focusScanner();
      return true;
    }
    if (key == LogicalKeyboardKey.f5) {
      _finalizar();
      return true;
    }
    if (key == LogicalKeyboardKey.f8) {
      _sangria();
      return true;
    }
    if (key == LogicalKeyboardKey.f9) {
      sessions.pausarAtivo();
      return true;
    }
    if (isCtrl && key == LogicalKeyboardKey.keyN) {
      sessions.novoAtendimento();
      _focusScanner();
      return true;
    }

    return false;
  }

  /// Abre o diálogo de movimento de caixa (sangria por padrão, ou reforço).
  /// Ao concluir, atualiza o semáforo de teto (`aplicarTeto` ignora ausência).
  Future<void> _sangria({MovimentoTipo tipo = MovimentoTipo.withdrawal}) async {
    if (!caixaSession.pronto || caixaSession.caixaSessao == null) {
      _toast('Caixa não está pronto. ${caixaSession.erro ?? "Aguarde."}');
      return;
    }

    final resp = await showSangriaDialog(
      context,
      repo: Modular.get<CaixaRepository>(),
      session: caixaSession,
      tipo: tipo,
    );
    if (!mounted || resp == null) {
      _focusScanner();
      return;
    }

    caixaSession.aplicarTeto(resp.cashCeilingStatus);
    final label = tipo == MovimentoTipo.withdrawal ? 'Sangria' : 'Reforço';
    _toast('$label registrado: ${BrlFormatter.format(resp.amount)}');
    _focusScanner();
  }

  Future<void> _finalizar() async {
    final ativo = sessions.active;
    if (ativo == null) return;

    if (vendas.enviando(ativo.id)) {
      _toast('Aguarde: a venda está sendo enviada.');
      return;
    }
    // Sem resposta no envio anterior: repete a MESMA venda, sem reabrir o
    // pagamento.
    if (ativo.status == AtendimentoStatus.aConfirmar) {
      _toast('Confirmando a venda…');
      _mostrarResultado(ativo.id, await vendas.reenviar(ativo.id));
      return;
    }

    // Fechar agora deixaria o item ainda em consulta fora da cobrança.
    if (sessions.temLeituraPendente(ativo.id)) {
      _toast('Aguarde: ainda há uma leitura em andamento.');
      return;
    }
    if (ativo.estaVazio) return;

    // Guard: sem caixa/login pronto, não dá pra vender.
    if (!caixaSession.pronto || caixaSession.cashierId == null) {
      _toast(
        'Caixa não está pronto. ${caixaSession.erro ?? "Aguarde o login."}',
      );
      return;
    }

    if (caixaSession.terminalId.isEmpty) {
      _toast('Terminal não identificado. Reinicie o PDV.');
      return;
    }

    sessions.marcarProntoParaPagamento();
    final alvo = sessions.active!;

    final controller = paymentStore.controllerFor(alvo);
    final pagamentos = await showPaymentModal(
      context,
      controller: controller,
      onCancelSave: () => paymentStore.save(alvo.id, controller),
    );

    if (!mounted || pagamentos == null) {
      sessions.retomarDigitacao(alvo.id);
      _focusScanner();
      return;
    }

    final cliente = alvo.cliente;
    final identificado = cliente.tipo != ClienteTipo.anonimo;

    final req = montarVendaRequest(
      terminalId: caixaSession.terminalId,
      cashierId: caixaSession.cashierId!,
      defaultWarehouseId: caixaSession.defaultWarehouseId,
      itens: alvo.itens,
      pagamentos: pagamentos,
      // Anônimo → tudo null. Só identificado vai pra nota.
      customerId: cliente.id, // já é null se não cadastrado
      customerDoc: identificado ? cliente.doc : null,
      customerName: identificado ? cliente.nome : null,
      headerDiscount: alvo.desconto, // ⚠️ último a confirmar (ver abaixo)
    );

    _mostrarResultado(alvo.id, await vendas.enviar(alvo.id, req, pagamentos));
  }

  /// O carrinho já foi atualizado pelo [FinalizadorVendas]; aqui só a tela.
  void _mostrarResultado(String atendimentoId, FinalizarVendaOutcome? outcome) {
    if (outcome is VendaConcluida || outcome is VendaJaRegistrada) {
      paymentStore.descartar(atendimentoId); // limpa a config de pagamento
    }
    if (!mounted || outcome == null) return;

    switch (outcome) {
      case VendaConcluida(:final venda):
        // Atualiza o semáforo com o teto pós-venda (ignora ausência).
        caixaSession.aplicarTeto(venda.cashCeilingStatus);
        _focusScanner();
        _toast(
          'Venda #${venda.saleNumber} · '
          'Total R\$ ${venda.total.toStringAsFixed(2)}'
          '${venda.change > 0 ? " · Troco R\$ ${venda.change.toStringAsFixed(2)}" : ""}',
        );
      case VendaJaRegistrada():
        _focusScanner();
        _toast('Venda confirmada: ela já estava registrada no servidor.');
      case VendaAConfirmar(:final failure):
        _toast(
          'Venda a confirmar. ${failure.message} '
          'Não refaça a venda: use F5 para confirmar.',
          duracao: const Duration(seconds: 8),
        );
      case CaixaBloqueado(:final mensagem):
        // §6.3 — caixa Imediata no teto: oferece a sangria para desbloquear.
        _focusScanner();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Caixa no limite: $mensagem'),
            duration: const Duration(seconds: 5),
            action: SnackBarAction(label: 'Fazer sangria', onPressed: _sangria),
          ),
        );
      case SessaoExpirada():
        _toast('Sessão expirada. Refaça o login.');
      case VendaRejeitada(:final failure):
        _toast('Venda recusada: ${failure.message}');
    }
  }

  /// Fecha uma aba. Com itens, o supervisor libera a anulação de todos antes:
  /// fechar a aba é outra forma de tirar item do carrinho.
  Future<void> _fecharAtendimento(Atendimento alvo) async {
    if (alvo.travado) {
      _toast(
        alvo.status == AtendimentoStatus.aConfirmar
            ? 'Confirme a venda (F5) antes de fechar este atendimento.'
            : 'Aguarde: a venda está sendo enviada.',
      );
      return;
    }
    if (sessions.temLeituraPendente(alvo.id)) {
      _toast('Aguarde: ainda há uma leitura em andamento.');
      return;
    }

    if (!alvo.estaVazio) {
      final controller = Modular.get<Anulacoes>().iniciar(alvo, alvo.itens);
      if (controller == null) {
        _toast('Caixa não está pronto. Aguarde a abertura.');
        return;
      }
      final anulouTudo = await showAnularItens(context, controller: controller);
      if (!mounted) return;
      if (!anulouTudo) {
        _focusScanner();
        return;
      }
    }
    sessions.fechar(alvo.id);
    _focusScanner();
  }

  void _toast(
    String msg, {
    Duration duracao = const Duration(seconds: 3),
  }) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(msg), duration: duracao),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;

    return Scaffold(
      backgroundColor: c.bg,
      body: SafeArea(
        child: Column(
          children: [
            Topbar(clock: clock, theme: theme),
            TabsBar(sessions: sessions, onFechar: _fecharAtendimento),
            Expanded(
              child: ListenableBuilder(
                listenable: sessions,
                builder: (_, _) {
                  final ativo = sessions.active;
                  if (ativo == null) return const SizedBox.shrink();
                  return Row(
                    children: [
                      // ---- LEFT PANEL ----
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(14),
                          child: Column(
                            children: [
                              Align(
                                alignment: Alignment.centerRight,
                                child: SemaforoTeto(session: caixaSession),
                              ),
                              const SizedBox(height: 10),
                              Scanner(
                                controller: scanner,
                                sessions: sessions,
                                repo: repo,
                                focusNode: _scannerFocus,
                                onAfterSubmit: _focusScanner,
                              ),
                              const SizedBox(height: 12),
                              Expanded(
                                child: ItemsPanel(
                                  session: ativo,
                                  sessions: sessions,
                                  view: view,
                                  repo: repo,
                                ),
                              ),
                              const SizedBox(height: 12),
                              ActionRow(
                                onDesconto: () {
                                  // TODO modal de desconto
                                },
                                onPausar: sessions.pausarAtivo,
                                onDevolucao: () {},
                                onHistorico: () {},
                              ),
                            ],
                          ),
                        ),
                      ),
                      // ---- RIGHT PANEL ----
                      SidePanel(
                        session: ativo,
                        onTapCliente: () {
                          // TODO modal cliente
                        },
                        onFinalizar: _finalizar,
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}
