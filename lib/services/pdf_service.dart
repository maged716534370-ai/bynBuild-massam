import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:crypto/crypto.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';

class PdfService {
  /// Encodes ZATCA-compliant Phase 1 TLV Base64 QR Payload
  static String encodeZatcaTlvQr({
    required String sellerName,
    required String vatNumber,
    required String timestampIso,
    required double totalWithVat,
    required double vatAmount,
  }) {
    final builder = BytesBuilder();
    void addTag(int tag, String value) {
      final valBytes = utf8.encode(value);
      builder.addByte(tag);
      builder.addByte(valBytes.length.clamp(0, 255));
      builder.add(valBytes.take(255).toList());
    }

    addTag(1, sellerName.isEmpty ? 'ASM Store' : sellerName);
    addTag(2, vatNumber.isEmpty ? '000000000000000' : vatNumber);
    addTag(3, timestampIso);
    addTag(4, totalWithVat.toStringAsFixed(2));
    addTag(5, vatAmount.toStringAsFixed(2));
    return base64Encode(builder.toBytes());
  }

  /// Decodes ZATCA Phase 1 TLV Base64 QR Payload into tags 1..5
  static Map<int, String> decodeZatcaTlvQr(String base64Input) {
    final cleaned = base64Input.trim();
    if (cleaned.isEmpty) return {};
    try {
      final bytes = base64Decode(cleaned);
      final out = <int, String>{};
      var idx = 0;
      while (idx + 2 <= bytes.length) {
        final tag = bytes[idx];
        final len = bytes[idx + 1];
        idx += 2;
        if (idx + len > bytes.length) break;
        final val = utf8.decode(bytes.sublist(idx, idx + len), allowMalformed: true);
        out[tag] = val;
        idx += len;
      }
      return out;
    } catch (_) {
      return {};
    }
  }

  /// Generates a structured UBL 2.1 Electronic Invoice XML (ZATCA Phase 2 / ETA compatible structure)
  static String generateZatcaPhase2UblXml({
    required CompanyModel company,
    required InvoiceModel invoice,
    required List<Map<String, Object?>> items,
    String previousInvoiceHash = 'NWZlY2ViNjZmZmM4NmYzOGQ5NTI3ODZjNmQ2OTZjNzljMmRiYzIzOWRkNGU5MWI0NjcyOWQ3M2EyN2ZiNTdlOQ==',
  }) {
    String esc(String v) => v
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');

    final qr = encodeZatcaTlvQr(
      sellerName: company.name,
      vatNumber: company.taxNumber,
      timestampIso: invoice.createdAt,
      totalWithVat: invoice.total,
      vatAmount: invoice.taxAmount,
    );
    final issueDate = invoice.createdAt.length >= 10 ? invoice.createdAt.substring(0, 10) : AsmFormatters.date(DateTime.now());
    final issueTime = invoice.createdAt.length >= 19 ? invoice.createdAt.substring(11, 19) : '12:00:00';
    final uuidSeed = '${company.taxNumber}|${invoice.invoiceNo}|${invoice.createdAt}|${invoice.total}';
    final hashDigest = base64Encode(sha256.convert(utf8.encode(uuidSeed)).bytes);
    final hexHash = sha256.convert(utf8.encode(uuidSeed)).toString();
    final uuid = '${hexHash.substring(0, 8)}-${hexHash.substring(8, 12)}-4${hexHash.substring(13, 16)}-a${hexHash.substring(17, 20)}-${hexHash.substring(20, 32)}';

    final linesXml = StringBuffer();
    for (var i = 0; i < items.length; i++) {
      final it = items[i];
      final qty = ((it['quantity'] as num?) ?? 1).toDouble();
      final price = ((it['unit_price'] as num?) ?? 0).toDouble();
      final lineTotal = ((it['line_total'] as num?) ?? (qty * price)).toDouble();
      linesXml.writeln('''  <cac:InvoiceLine>
    <cbc:ID>${i + 1}</cbc:ID>
    <cbc:InvoicedQuantity unitCode="PCE">${qty.toStringAsFixed(2)}</cbc:InvoicedQuantity>
    <cbc:LineExtensionAmount currencyID="${esc(invoice.currency)}">${lineTotal.toStringAsFixed(2)}</cbc:LineExtensionAmount>
    <cac:Item>
      <cbc:Name>${esc('${it['product_name'] ?? 'Item'}')}</cbc:Name>
    </cac:Item>
    <cac:Price>
      <cbc:PriceAmount currencyID="${esc(invoice.currency)}">${price.toStringAsFixed(2)}</cbc:PriceAmount>
    </cac:Price>
  </cac:InvoiceLine>''');
    }

    return '''<?xml version="1.0" encoding="UTF-8"?>
<Invoice xmlns="urn:oasis:names:specification:ubl:schema:xsd:Invoice-2"
         xmlns:cac="urn:oasis:names:specification:ubl:schema:xsd:CommonAggregateComponents-2"
         xmlns:cbc="urn:oasis:names:specification:ubl:schema:xsd:CommonBasicComponents-2">
  <cbc:ProfileID>reporting:1.0</cbc:ProfileID>
  <cbc:ID>${esc(invoice.invoiceNo)}</cbc:ID>
  <cbc:UUID>$uuid</cbc:UUID>
  <cbc:IssueDate>$issueDate</cbc:IssueDate>
  <cbc:IssueTime>$issueTime</cbc:IssueTime>
  <cbc:InvoiceTypeCode name="0200000">${invoice.type == 'sale_return' ? '381' : '388'}</cbc:InvoiceTypeCode>
  <cbc:DocumentCurrencyCode>${esc(invoice.currency)}</cbc:DocumentCurrencyCode>
  <cbc:TaxCurrencyCode>${esc(invoice.currency)}</cbc:TaxCurrencyCode>
  <cac:AdditionalDocumentReference>
    <cbc:ID>ICV</cbc:ID>
    <cbc:UUID>${invoice.id}</cbc:UUID>
  </cac:AdditionalDocumentReference>
  <cac:AdditionalDocumentReference>
    <cbc:ID>PIH</cbc:ID>
    <cac:Attachment>
      <cbc:EmbeddedDocumentBinaryObject mimeCode="text/plain">$previousInvoiceHash</cbc:EmbeddedDocumentBinaryObject>
    </cac:Attachment>
  </cac:AdditionalDocumentReference>
  <cac:AdditionalDocumentReference>
    <cbc:ID>QR</cbc:ID>
    <cac:Attachment>
      <cbc:EmbeddedDocumentBinaryObject mimeCode="text/plain">$qr</cbc:EmbeddedDocumentBinaryObject>
    </cac:Attachment>
  </cac:AdditionalDocumentReference>
  <cac:AdditionalDocumentReference>
    <cbc:ID>INVOICE_HASH_SHA256</cbc:ID>
    <cac:Attachment>
      <cbc:EmbeddedDocumentBinaryObject mimeCode="text/plain">$hashDigest</cbc:EmbeddedDocumentBinaryObject>
    </cac:Attachment>
  </cac:AdditionalDocumentReference>
  <cac:AccountingSupplierParty>
    <cac:Party>
      <cac:PartyLegalEntity>
        <cbc:RegistrationName>${esc(company.name)}</cbc:RegistrationName>
      </cac:PartyLegalEntity>
      <cac:PartyTaxScheme>
        <cbc:CompanyID>${esc(company.taxNumber.isEmpty ? '000000000000000' : company.taxNumber)}</cbc:CompanyID>
        <cac:TaxScheme><cbc:ID>VAT</cbc:ID></cac:TaxScheme>
      </cac:PartyTaxScheme>
    </cac:Party>
  </cac:AccountingSupplierParty>
  <cac:AccountingCustomerParty>
    <cac:Party>
      <cac:PartyLegalEntity>
        <cbc:RegistrationName>${esc(invoice.partyName)}</cbc:RegistrationName>
      </cac:PartyLegalEntity>
    </cac:Party>
  </cac:AccountingCustomerParty>
  <cac:TaxTotal>
    <cbc:TaxAmount currencyID="${esc(invoice.currency)}">${invoice.taxAmount.toStringAsFixed(2)}</cbc:TaxAmount>
  </cac:TaxTotal>
  <cac:LegalMonetaryTotal>
    <cbc:LineExtensionAmount currencyID="${esc(invoice.currency)}">${invoice.subtotal.toStringAsFixed(2)}</cbc:LineExtensionAmount>
    <cbc:TaxExclusiveAmount currencyID="${esc(invoice.currency)}">${(invoice.subtotal - invoice.discount).toStringAsFixed(2)}</cbc:TaxExclusiveAmount>
    <cbc:TaxInclusiveAmount currencyID="${esc(invoice.currency)}">${invoice.total.toStringAsFixed(2)}</cbc:TaxInclusiveAmount>
    <cbc:AllowanceTotalAmount currencyID="${esc(invoice.currency)}">${invoice.discount.toStringAsFixed(2)}</cbc:AllowanceTotalAmount>
    <cbc:PayableAmount currencyID="${esc(invoice.currency)}">${invoice.total.toStringAsFixed(2)}</cbc:PayableAmount>
  </cac:LegalMonetaryTotal>
$linesXml</Invoice>''';
  }

  /// Formats thermal receipt text for direct Bluetooth ESC/POS printing
  static String buildEscPosPlainReceipt({
    required CompanyModel company,
    required InvoiceModel invoice,
    required List<Map<String, Object?>> items,
    required bool isAr,
    int widthChars = 32,
    String footerNote = '',
  }) {
    final sep = '=' * widthChars;
    final dash = '-' * widthChars;
    final b = StringBuffer();
    b.writeln(company.name);
    if (company.phone.isNotEmpty) b.writeln('Tel: ${company.phone}');
    if (company.taxNumber.isNotEmpty) b.writeln('VAT: ${company.taxNumber}');
    b.writeln(sep);
    b.writeln('${invoice.invoiceNo} | ${invoice.createdAt.substring(0, 16)}');
    b.writeln('${isAr ? 'العميل' : 'Client'}: ${invoice.partyName}');
    b.writeln(dash);
    for (final it in items) {
      b.writeln('${it['product_name']}');
      final qty = AsmFormatters.number(((it['quantity'] as num?) ?? 0).toDouble());
      final tot = AsmFormatters.number(((it['line_total'] as num?) ?? 0).toDouble());
      b.writeln('  x$qty  =>  $tot');
    }
    b.writeln(dash);
    b.writeln('${isAr ? 'الضريبة' : 'VAT'}: ${AsmFormatters.number(invoice.taxAmount)}');
    b.writeln('${isAr ? 'الإجمالي' : 'TOTAL'}: ${AsmFormatters.money(invoice.total, currency: invoice.currency)}');
    b.writeln('${isAr ? 'المدفوع' : 'PAID'}: ${AsmFormatters.number(invoice.paidAmount)}');
    b.writeln('${isAr ? 'المتبقي' : 'DUE'}: ${AsmFormatters.number(invoice.remainingAmount)}');
    if (footerNote.isNotEmpty) {
      b.writeln(sep);
      b.writeln(footerNote);
    }
    return b.toString();
  }

  static Future<pw.Font> _loadArabicSafeFont() async {
    const systemCandidates = [
      '/system/fonts/NotoNaskhArabic-Regular.ttf',
      '/system/fonts/NotoSansArabic-Regular.ttf',
      '/system/fonts/DroidSansArabic.ttf',
      '/system/fonts/Roboto-Regular.ttf',
    ];
    for (final path in systemCandidates) {
      try {
        final f = File(path);
        if (await f.exists()) {
          final bytes = await f.readAsBytes();
          return pw.Font.ttf(ByteData.sublistView(bytes));
        }
      } catch (_) {}
    }
    try {
      return await PdfGoogleFonts.cairoRegular().timeout(const Duration(seconds: 3));
    } catch (_) {
      return pw.Font.helvetica();
    }
  }

  static Future<void> printOrShareInvoice({
    required CompanyModel company,
    required InvoiceModel invoice,
    required List<Map<String, Object?>> items,
    required bool isAr,
    bool thermal80mm = false,
    String footerNote = '',
  }) async {
    final font = await _loadArabicSafeFont();
    final doc = pw.Document();
    final dir = isAr ? pw.TextDirection.rtl : pw.TextDirection.ltr;
    final qrPayload = encodeZatcaTlvQr(
      sellerName: company.name,
      vatNumber: company.taxNumber,
      timestampIso: invoice.createdAt,
      totalWithVat: invoice.total,
      vatAmount: invoice.taxAmount,
    );

    if (thermal80mm) {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.roll80,
          theme: pw.ThemeData.withFont(base: font, bold: font),
          textDirection: dir,
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.center,
            children: [
              pw.Text(company.name, style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold)),
              if (company.phone.isNotEmpty) pw.Text(company.phone, style: const pw.TextStyle(fontSize: 9)),
              if (company.taxNumber.isNotEmpty) pw.Text('VAT: ${company.taxNumber}', style: const pw.TextStyle(fontSize: 8)),
              pw.Divider(),
              pw.Text('${invoice.invoiceNo} | ${invoice.partyName}', style: const pw.TextStyle(fontSize: 9)),
              pw.Text(invoice.createdAt.substring(0, 16), style: const pw.TextStyle(fontSize: 8)),
              pw.Divider(),
              ...items.map((it) => pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      pw.Expanded(child: pw.Text('${it['product_name']} x${it['quantity']}', style: const pw.TextStyle(fontSize: 8))),
                      pw.Text(AsmFormatters.number(((it['line_total'] as num?) ?? 0).toDouble()), style: const pw.TextStyle(fontSize: 8)),
                    ],
                  )),
              pw.Divider(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(isAr ? 'الإجمالي:' : 'Total:', style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                  pw.Text(AsmFormatters.money(invoice.total, currency: invoice.currency), style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold)),
                ],
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(isAr ? 'المدفوع:' : 'Paid:', style: const pw.TextStyle(fontSize: 9)),
                  pw.Text(AsmFormatters.number(invoice.paidAmount), style: const pw.TextStyle(fontSize: 9)),
                ],
              ),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(isAr ? 'المتبقي:' : 'Due:', style: const pw.TextStyle(fontSize: 9)),
                  pw.Text(AsmFormatters.number(invoice.remainingAmount), style: const pw.TextStyle(fontSize: 9)),
                ],
              ),
              pw.SizedBox(height: 8),
              pw.BarcodeWidget(barcode: pw.Barcode.qrCode(), data: qrPayload, width: 72, height: 72),
              if (footerNote.isNotEmpty) ...[
                pw.SizedBox(height: 6),
                pw.Text(footerNote, style: const pw.TextStyle(fontSize: 8), textAlign: pw.TextAlign.center),
              ],
            ],
          ),
        ),
      );
    } else {
      doc.addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a4,
          theme: pw.ThemeData.withFont(base: font, bold: font),
          textDirection: dir,
          build: (context) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(company.name, style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold)),
                      if (company.phone.isNotEmpty) pw.Text(company.phone),
                      if (company.address.isNotEmpty) pw.Text(company.address),
                      if (company.taxNumber.isNotEmpty) pw.Text('VAT: ${company.taxNumber}'),
                    ],
                  ),
                  pw.BarcodeWidget(
                    barcode: pw.Barcode.qrCode(),
                    data: qrPayload,
                    width: 72,
                    height: 72,
                  ),
                ],
              ),
              pw.Divider(),
              pw.SizedBox(height: 8),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text('${isAr ? 'رقم الفاتورة' : 'Invoice #'}: ${invoice.invoiceNo}'),
                  pw.Text('${isAr ? 'التاريخ' : 'Date'}: ${invoice.createdAt.substring(0, 10)}'),
                ],
              ),
              pw.Text('${isAr ? 'الطرف' : 'Party'}: ${invoice.partyName}'),
              pw.SizedBox(height: 12),
              pw.TableHelper.fromTextArray(
                headers: isAr
                    ? ['الصنف', 'الوحدة', 'الكمية', 'السعر', 'الخصم', 'الإجمالي']
                    : ['Item', 'Unit', 'Qty', 'Price', 'Disc', 'Total'],
                data: items
                    .map((it) => [
                          '${it['product_name']}',
                          '${it['unit_label']}',
                          AsmFormatters.number(((it['quantity'] as num?) ?? 0).toDouble()),
                          AsmFormatters.number(((it['unit_price'] as num?) ?? 0).toDouble()),
                          AsmFormatters.number(((it['discount'] as num?) ?? 0).toDouble()),
                          AsmFormatters.number(((it['line_total'] as num?) ?? 0).toDouble()),
                        ])
                    .toList(),
              ),
              pw.SizedBox(height: 14),
              pw.Align(
                alignment: pw.Alignment.centerLeft,
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('${isAr ? 'المجموع الفرعي' : 'Subtotal'}: ${AsmFormatters.money(invoice.subtotal, currency: invoice.currency)}'),
                    pw.Text('${isAr ? 'الخصم' : 'Discount'}: ${AsmFormatters.money(invoice.discount, currency: invoice.currency)}'),
                    pw.Text('${isAr ? 'الضريبة' : 'Tax'}: ${AsmFormatters.money(invoice.taxAmount, currency: invoice.currency)}'),
                    pw.Text('${isAr ? 'الإجمالي' : 'Total'}: ${AsmFormatters.money(invoice.total, currency: invoice.currency)}',
                        style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold)),
                    pw.Text('${isAr ? 'المدفوع' : 'Paid'}: ${AsmFormatters.money(invoice.paidAmount, currency: invoice.currency)}'),
                    pw.Text('${isAr ? 'المتبقي' : 'Remaining'}: ${AsmFormatters.money(invoice.remainingAmount, currency: invoice.currency)}'),
                    if (footerNote.isNotEmpty) ...[
                      pw.SizedBox(height: 10),
                      pw.Text(footerNote, style: const pw.TextStyle(fontSize: 10)),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }

    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: '${invoice.invoiceNo}${thermal80mm ? '_thermal' : ''}.pdf',
    );
  }

  static Future<void> shareStatementPdf({
    required CompanyModel company,
    required String title,
    required List<String> headers,
    required List<List<String>> rows,
    required String footerSummary,
    required bool isAr,
  }) async {
    final font = await _loadArabicSafeFont();
    final doc = pw.Document();
    final dir = isAr ? pw.TextDirection.rtl : pw.TextDirection.ltr;

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        theme: pw.ThemeData.withFont(base: font, bold: font),
        textDirection: dir,
        build: (context) => [
          pw.Text(company.name, style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold)),
          pw.Text(title, style: pw.TextStyle(fontSize: 14)),
          pw.Text('${isAr ? 'تاريخ التصدير' : 'Exported'}: ${AsmFormatters.dateTime(DateTime.now())}'),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(headers: headers, data: rows),
          pw.SizedBox(height: 12),
          pw.Text(footerSummary, style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
        ],
      ),
    );

    await Printing.sharePdf(
      bytes: await doc.save(),
      filename: 'asm_report_${DateTime.now().millisecondsSinceEpoch}.pdf',
    );
  }

  static Future<void> printInvoiceById(
    int invoiceId,
    CompanyModel company,
    bool isAr, {
    bool thermal80mm = false,
    String footerNote = '',
  }) async {
    final d = await AsmDatabase.instance.db;
    final invRows = await d.query('invoices', where: 'id = ?', whereArgs: [invoiceId]);
    if (invRows.isEmpty) return;
    final items = await d.query('invoice_items', where: 'invoice_id = ?', whereArgs: [invoiceId]);
    await printOrShareInvoice(
      company: company,
      invoice: InvoiceModel.fromMap(invRows.first),
      items: items,
      isAr: isAr,
      thermal80mm: thermal80mm,
      footerNote: footerNote,
    );
  }
}
