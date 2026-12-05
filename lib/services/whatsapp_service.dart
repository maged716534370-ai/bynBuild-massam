import 'package:url_launcher/url_launcher.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';

class WhatsappService {
  static String renderTemplate({
    required String templateBody,
    required String name,
    double amount = 0,
    double remaining = 0,
    String currency = 'YER',
    String invoiceNo = '',
    String dueDate = '',
  }) {
    return templateBody
        .replaceAll('{name}', name)
        .replaceAll('{amount}', AsmFormatters.number(amount))
        .replaceAll('{remaining}', AsmFormatters.number(remaining))
        .replaceAll('{currency}', currency)
        .replaceAll('{invoice_no}', invoiceNo)
        .replaceAll('{due_date}', dueDate.isEmpty ? AsmFormatters.date(DateTime.now()) : dueDate);
  }

  static Future<bool> sendWhatsAppMessage({
    int? partyId,
    required String partyName,
    required String phone,
    required String templateCode,
    required String messageText,
  }) async {
    final cleanedPhone = phone.replaceAll(RegExp(r'[^0-9+]'), '');
    final d = await AsmDatabase.instance.db;

    if (cleanedPhone.isEmpty) {
      await d.insert('whatsapp_logs', {
        'party_id': partyId,
        'party_name': partyName,
        'phone': phone,
        'template_code': templateCode,
        'message_text': messageText,
        'status': 'failed_no_phone',
        'created_at': AsmFormatters.isoNow(),
      });
      return false;
    }

    final waPhone = cleanedPhone.startsWith('+') ? cleanedPhone.substring(1) : cleanedPhone;
    final uri = Uri.parse('https://wa.me/$waPhone?text=${Uri.encodeComponent(messageText)}');
    final launched = await launchUrl(uri, mode: LaunchMode.externalApplication);

    await d.insert('whatsapp_logs', {
      'party_id': partyId,
      'party_name': partyName,
      'phone': phone,
      'template_code': templateCode,
      'message_text': messageText,
      'status': launched ? 'sent' : 'failed_launch',
      'created_at': AsmFormatters.isoNow(),
    });
    return launched;
  }
}
