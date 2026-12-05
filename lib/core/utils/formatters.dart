import 'package:intl/intl.dart';

class AsmFormatters {
  static String money(
    double value, {
    String currency = 'YER',
    int decimals = 2,
    bool hide = false,
  }) {
    if (hide) return '•••••• $currency';
    final pattern = decimals > 0 ? '#,##0.${'0' * decimals}' : '#,##0';
    final formatted = NumberFormat(pattern, 'en_US').format(value);
    return '$formatted $currency';
  }

  static String number(double value, {int decimals = 2}) {
    if (value == value.roundToDouble()) {
      return NumberFormat('#,##0', 'en_US').format(value);
    }
    final pattern = decimals > 0 ? '#,##0.${'0' * decimals}' : '#,##0';
    return NumberFormat(pattern, 'en_US').format(value);
  }

  static String date(DateTime dt) => DateFormat('yyyy-MM-dd').format(dt);

  static String dateTime(DateTime dt) =>
      DateFormat('yyyy-MM-dd HH:mm').format(dt);

  static String isoNow() => DateTime.now().toIso8601String();

  static DateTime parseDate(String? raw) {
    if (raw == null || raw.isEmpty) return DateTime.now();
    return DateTime.tryParse(raw) ?? DateTime.now();
  }
}

T? asmFirstOrNull<T>(Iterable<T> items, bool Function(T) test) {
  for (final item in items) {
    if (test(item)) return item;
  }
  return null;
}

