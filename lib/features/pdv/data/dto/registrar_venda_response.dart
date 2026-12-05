import 'package:rabbit_pdv/core/json/json_read.dart';

class RegistrarVendaResponse {
  const RegistrarVendaResponse({
    required this.vendaId,
    required this.saleNumber,
    required this.subtotal,
    required this.discountAmount,
    required this.total,
    required this.paidAmount,
    required this.change,
    required this.finalizedAt,
    this.cashCeilingStatus,
  });

  final String vendaId;
  final int saleNumber;
  final double subtotal;
  final double discountAmount;
  final double total;
  final double paidAmount;
  final double change;
  final DateTime finalizedAt;
  final CashCeilingStatus? cashCeilingStatus;

  factory RegistrarVendaResponse.fromJson(Map<String, dynamic> json) =>
      RegistrarVendaResponse(
        vendaId: json['vendaId'] as String,
        saleNumber: (json['saleNumber'] as num).toInt(),
        subtotal: JsonRead.decimal(json['subtotal']),
        discountAmount: JsonRead.decimal(json['discountAmount']),
        total: JsonRead.decimal(json['total']),
        paidAmount: JsonRead.decimal(json['paidAmount']),
        change: JsonRead.decimal(json['change']),
        finalizedAt: JsonRead.instant(json['finalizedAt']),
        cashCeilingStatus: CashCeilingStatus.tryParse(
          json['cashCeilingStatus'],
        ),
      );
}

enum NivelTeto { verde, amarelo, vermelho, desconhecido }

/// Situação do caixa diante do teto de sangria. Vem na resposta de venda e de
/// movimento; ausente quando o caixa não tem teto ou sessão (guia de
/// integração, "Teto de sangria").
class CashCeilingStatus {
  const CashCeilingStatus({
    required this.nivel,
    this.mode,
    this.ceiling,
    this.currentCash,
    this.minutosParaTeto,
    this.taxaCashPorMinuto,
    this.avisoPreventivo = false,
  });

  final NivelTeto nivel;
  final String? mode; // EXPRESS (avisa) / IMMEDIATE (bloqueia)
  final double? ceiling;
  final double? currentCash;

  /// Previsão de quando o teto será atingido. Ausente quando o backend não
  /// consegue estimar.
  final double? minutosParaTeto;
  final double? taxaCashPorMinuto;

  /// A previsão ficou abaixo do limiar: sugerir a sangria antes do teto.
  final bool avisoPreventivo;

  /// Exibir indicador a partir do amarelo (decisão de UX, §6.1).
  bool get exibeAlerta =>
      nivel == NivelTeto.amarelo || nivel == NivelTeto.vermelho;

  /// Objeto `{nivel, mode, ceiling, currentCash, ...}` ou `null` (ausente).
  static CashCeilingStatus? tryParse(Object? v) {
    if (v is! Map<String, dynamic>) return null;
    return CashCeilingStatus(
      nivel: _nivel(v['nivel']),
      mode: v['mode'] as String?,
      ceiling: JsonRead.decimalOrNull(v['ceiling']),
      currentCash: JsonRead.decimalOrNull(v['currentCash']),
      minutosParaTeto: JsonRead.decimalOrNull(v['minutosParaTeto']),
      taxaCashPorMinuto: JsonRead.decimalOrNull(v['taxaCashPorMinuto']),
      avisoPreventivo: v['avisoPreventivo'] == true,
    );
  }
}

// ── helpers ──
NivelTeto _nivel(dynamic v) => switch ((v ?? '').toString().toUpperCase()) {
  'VERDE' => NivelTeto.verde,
  'AMARELO' => NivelTeto.amarelo,
  'VERMELHO' => NivelTeto.vermelho,
  _ => NivelTeto.desconhecido,
};
