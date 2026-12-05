/// Formata datas e horas no padrão brasileiro (fuso local do terminal).
class TimeFormatter {
  TimeFormatter._();

  static String hms(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    final s = dt.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  /// `HH:mm` sem segundos. Útil em ticks menos críticos.
  static String hm(DateTime dt) {
    final h = dt.hour.toString().padLeft(2, '0');
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m';
  }

  /// Quanto esperar, para mensagens: `em 40 s`, `em 3 min`, `em instantes`.
  /// Ex.: o `Retry-After` de um 429 ou 503.
  static String espera(Duration? d) {
    if (d == null || d <= Duration.zero) return 'em instantes';
    if (d.inSeconds < 60) return 'em ${d.inSeconds} s';
    return 'em ${(d.inSeconds / 60).ceil()} min';
  }

  /// `dd/MM/yyyy HH:mm`. Ex.: carimbos de eventos e de notas fiscais.
  static String dataHora(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final mo = dt.month.toString().padLeft(2, '0');
    return '$d/$mo/${dt.year} ${hm(dt)}';
  }
}
