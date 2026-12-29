/// Estado de vida de um [Atendimento].
///
/// Transições normais:
/// ```
/// digitando ⇄ aguardando
///   ↓
/// pronto → pago
///   ↓
/// cancelado
/// ```
/// Envio da venda sem resposta: `pronto → aConfirmar`, e daí para `pago` ou de
/// volta para `digitando`, conforme o reenvio.
enum AtendimentoStatus {
  /// Aba ativa onde o operador adiciona itens. Apenas UM por vez.
  digitando,

  /// Pausado/suspenso. Operador atendendo outro cliente.
  aguardando,

  /// Fechado, aguardando pagamento (modal aberto ou voltado).
  pronto,

  /// Venda enviada e sem resposta: pode ou não estar registrada. Fica travado
  /// até o reenvio responder.
  aConfirmar,

  /// Finalizado com sucesso. Sai da lista de abertos.
  pago,

  /// Cancelado. Sai da lista.
  cancelado,
}
