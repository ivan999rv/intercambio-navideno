abstract final class ExchangeBudget {
  static const maxCents = 100000000;

  static int? parse(String raw) {
    final value = raw.trim();
    if (value.isEmpty) return null;
    if (!RegExp(r'^\d{1,7}([.,]\d{1,2})?$').hasMatch(value)) {
      throw const FormatException(
        'Introduce un importe en pesos con hasta dos decimales.',
      );
    }
    final parts = value.split(RegExp(r'[.,]'));
    final pesos = int.parse(parts.first);
    final cents = parts.length == 1
        ? 0
        : int.parse(parts.last.padRight(2, '0'));
    final total = pesos * 100 + cents;
    if (total <= 0 || total > maxCents) {
      throw const FormatException(
        'Usa un importe mayor a cero y hasta \$1,000,000 MXN.',
      );
    }
    return total;
  }

  static String label(int? cents) {
    if (cents == null) return 'Sin presupuesto establecido';
    final pesos = (cents ~/ 100).toString().replaceAllMapped(
      RegExp(r'\B(?=(\d{3})+(?!\d))'),
      (_) => ',',
    );
    final change = (cents % 100).toString().padLeft(2, '0');
    return '\$$pesos.$change MXN';
  }

  static String input(int? cents) => cents == null
      ? ''
      : '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';
}
