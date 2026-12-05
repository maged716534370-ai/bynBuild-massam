import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';
import '../services/native_hardware_service.dart';
import '../services/pdf_service.dart';
import '../services/sound_service.dart';
import '../services/whatsapp_service.dart';
import '../state/asm_controller.dart';
import '../widgets/asm_widgets.dart';

class PartiesScreen extends StatefulWidget {
  final AsmController ctrl;
  final String partyType; // 'customer' or 'supplier'
  const PartiesScreen({super.key, required this.ctrl, required this.partyType});

  @override
  State<PartiesScreen> createState() => _PartiesScreenState();
}

class _PartiesScreenState extends State<PartiesScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final _searchCtrl = TextEditingController();
  List<PartyModel> _parties = [];
  List<Map<String, Object?>> _installments = [];
  List<CashAccountModel> _cashAccounts = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _load();
  }

  @override
  void didUpdateWidget(covariant PartiesScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.partyType != widget.partyType) {
      _load();
    }
  }

  Future<void> _load() async {
    final d = await AsmDatabase.instance.db;
    final list = await AsmDatabase.instance.getParties(
      widget.ctrl.activeCompanyId,
      widget.partyType,
      query: _searchCtrl.text.trim(),
    );
    final inst = await d.rawQuery('''
      SELECT i.*, p.name AS party_name, p.phone AS party_phone, p.currency AS party_currency
      FROM installments i
      JOIN parties p ON p.id = i.party_id
      WHERE i.company_id = ? AND i.status != 'paid'
      ORDER BY i.due_date ASC
    ''', [widget.ctrl.activeCompanyId]);
    final cash = (await d.query('cash_accounts', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId]))
        .map(CashAccountModel.fromMap)
        .toList();

    if (mounted) {
      setState(() {
        _parties = list;
        _installments = inst;
        _cashAccounts = cash;
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  String _tierLabel(String tier) {
    final s = widget.ctrl.s;
    switch (tier) {
      case 'wholesale':
        return s.t('جملة', 'Wholesale');
      case 'vip':
        return 'VIP';
      default:
        return s.t('تجزئة', 'Retail');
    }
  }

  Future<void> _addOrEditParty([PartyModel? existing]) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final phoneCtrl = TextEditingController(text: existing?.phone ?? '');
    final waCtrl = TextEditingController(text: existing?.whatsapp ?? '');
    final addrCtrl = TextEditingController(text: existing?.address ?? '');
    final limitCtrl = TextEditingController(text: (existing?.creditLimit ?? 0).toString());
    final discCtrl = TextEditingController(text: (existing?.discountPercent ?? 0).toString());
    final catCtrl = TextEditingController(text: existing?.category ?? 'عام');
    final notesCtrl = TextEditingController(text: existing?.notes ?? '');
    String currency = existing?.currency ?? widget.ctrl.activeCurrency;
    String priceTier = existing?.priceTier ?? 'retail';

    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(existing == null
              ? (widget.partyType == 'customer' ? widget.ctrl.s.t('إضافة عميل جديد', 'Add Customer') : widget.ctrl.s.t('إضافة مورد جديد', 'Add Supplier'))
              : widget.ctrl.s.t('تعديل البيانات', 'Edit Record')),
          content: SingleChildScrollView(
            child: SizedBox(
              width: 400,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الاسم *', 'Name *'))),
                  const SizedBox(height: 8),
                  TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: widget.ctrl.s.t('رقم الهاتف', 'Phone'))),
                  const SizedBox(height: 8),
                  TextField(controller: waCtrl, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'WhatsApp')),
                  const SizedBox(height: 8),
                  TextField(controller: addrCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('العنوان', 'Address'))),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: widget.ctrl.currencies.any((c) => c.code == currency) ? currency : null,
                          decoration: InputDecoration(labelText: widget.ctrl.s.t('العملة', 'Currency')),
                          items: widget.ctrl.currencies.map((c) => DropdownMenuItem(value: c.code, child: Text(c.code))).toList(),
                          onChanged: (v) => setD(() => currency = v ?? 'YER'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: limitCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: widget.ctrl.s.t('الحد الائتماني', 'Credit Limit')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<String>(
                          value: ['retail', 'wholesale', 'vip'].contains(priceTier) ? priceTier : 'retail',
                          decoration: InputDecoration(labelText: widget.ctrl.s.t('فئة التسعير', 'Price Tier')),
                          items: [
                            DropdownMenuItem(value: 'retail', child: Text(widget.ctrl.s.t('تجزئة', 'Retail'))),
                            DropdownMenuItem(value: 'wholesale', child: Text(widget.ctrl.s.t('جملة', 'Wholesale'))),
                            const DropdownMenuItem(value: 'vip', child: Text('VIP')),
                          ],
                          onChanged: (v) => setD(() => priceTier = v ?? 'retail'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: discCtrl,
                          keyboardType: TextInputType.number,
                          decoration: InputDecoration(labelText: widget.ctrl.s.t('خصم دائم %', 'Default Disc %')),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextField(controller: catCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('التصنيف', 'Category'))),
                  const SizedBox(height: 8),
                  TextField(controller: notesCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('ملاحظات', 'Notes'))),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                final name = nameCtrl.text.trim();
                if (name.isEmpty) return;
                final d = await AsmDatabase.instance.db;
                final now = AsmFormatters.isoNow();
                final data = {
                  'company_id': widget.ctrl.activeCompanyId,
                  'branch_id': widget.ctrl.activeBranchId,
                  'type': widget.partyType,
                  'code': existing?.code ?? '${widget.partyType == 'customer' ? 'C' : 'S'}-${DateTime.now().millisecondsSinceEpoch % 100000}',
                  'name': name,
                  'phone': phoneCtrl.text.trim(),
                  'whatsapp': waCtrl.text.trim().isEmpty ? phoneCtrl.text.trim() : waCtrl.text.trim(),
                  'address': addrCtrl.text.trim(),
                  'category': catCtrl.text.trim(),
                  'price_tier': priceTier,
                  'discount_percent': (double.tryParse(discCtrl.text.trim()) ?? 0).clamp(0.0, 100.0),
                  'currency': currency,
                  'credit_limit': double.tryParse(limitCtrl.text.trim()) ?? 0,
                  'notes': notesCtrl.text.trim(),
                  'last_activity_at': now,
                };
                if (existing == null) {
                  data['balance'] = 0.0;
                  data['created_at'] = now;
                  final id = await d.insert('parties', data);
                  await AsmDatabase.instance.logAudit(
                    d,
                    companyId: widget.ctrl.activeCompanyId,
                    userName: widget.ctrl.activeUser?.name ?? 'User',
                    action: 'CREATE_${widget.partyType.toUpperCase()}',
                    entityType: 'party',
                    entityId: id,
                    newValue: name,
                  );
                } else {
                  await d.update('parties', data, where: 'id = ?', whereArgs: [existing.id]);
                }
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(widget.ctrl.s.save),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    waCtrl.dispose();
    addrCtrl.dispose();
    limitCtrl.dispose();
    discCtrl.dispose();
    catCtrl.dispose();
    notesCtrl.dispose();
    if (saved == true) {
      widget.ctrl.play(AsmSoundType.success);
      await widget.ctrl.reloadAll();
      _load();
    }
  }

  Future<void> _importPartiesCsvDialog() async {
    final csvCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('استيراد جماعي (CSV / Excel)', 'Bulk CSV Import')),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                widget.ctrl.s.t(
                  'الأعمدة: الاسم, الهاتف, الرصيد_الافتتاحي, الحد_الائتماني',
                  'Columns: Name, Phone, OpeningBalance, CreditLimit',
                ),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  widget.ctrl.tap();
                  final picked = await NativeHardwareService.pickTextFile();
                  if (picked != null && picked.trim().isNotEmpty) {
                    csvCtrl.text = picked;
                  }
                },
                icon: const Icon(Icons.file_open),
                label: Text(widget.ctrl.s.t('اختيار ملف CSV من الهاتف', 'Pick CSV File')),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: csvCtrl,
                maxLines: 6,
                decoration: InputDecoration(
                  hintText: 'شركة النور,777123456,50000,200000',
                  labelText: widget.ctrl.s.t('محتوى CSV', 'CSV Text'),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              if (csvCtrl.text.trim().isEmpty) return;
              final cnt = await AsmDatabase.instance.importPartiesCsv(
                companyId: widget.ctrl.activeCompanyId,
                partyType: widget.partyType,
                csvText: csvCtrl.text.trim(),
                userName: widget.ctrl.activeUser?.name ?? 'User',
              );
              if (mounted) {
                Navigator.pop(context, true);
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(widget.ctrl.s.t('تم استيراد $cnt سجل بنجاح', 'Imported $cnt records'))),
                );
              }
            },
            child: Text(widget.ctrl.s.t('استيراد', 'Import')),
          ),
        ],
      ),
    );
    csvCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      await widget.ctrl.reloadAll();
      _load();
    }
  }

  Future<void> _addPromiseDialog(PartyModel party) async {
    final amtCtrl = TextEditingController(text: party.balance > 0 ? party.balance.toStringAsFixed(0) : '');
    final notesCtrl = TextEditingController();
    DateTime dueDt = DateTime.now().add(const Duration(days: 7));

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('تسجيل وعد دفع', 'Add Payment Promise')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(widget.ctrl.s.t('تاريخ الوعد', 'Promised Date')),
                subtitle: Text(AsmFormatters.date(dueDt)),
                trailing: const Icon(Icons.calendar_today),
                onTap: () async {
                  final picked = await showDatePicker(
                    context: ctx,
                    initialDate: dueDt,
                    firstDate: DateTime.now().subtract(const Duration(days: 1)),
                    lastDate: DateTime.now().add(const Duration(days: 365)),
                  );
                  if (picked != null) setD(() => dueDt = picked);
                },
              ),
              TextField(
                controller: amtCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: widget.ctrl.s.t('المبلغ الموعود', 'Promised Amount')),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: notesCtrl,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('ملاحظات المتابعة', 'Notes')),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                if (amt <= 0) return;
                final d = await AsmDatabase.instance.db;
                await d.insert('debt_promises', {
                  'party_id': party.id,
                  'promised_date': AsmFormatters.date(dueDt),
                  'promised_amount': amt,
                  'notes': notesCtrl.text.trim(),
                  'status': 'open',
                  'created_at': AsmFormatters.isoNow(),
                });
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(widget.ctrl.s.save),
            ),
          ],
        ),
      ),
    );
    amtCtrl.dispose();
    notesCtrl.dispose();
    if (ok == true && mounted) {
      Navigator.pop(context);
      _showPartyDetails(party);
    }
  }

  Future<void> _showPartyDetails(PartyModel party) async {
    final d = await AsmDatabase.instance.db;
    final invs = await d.query(
      'invoices',
      where: 'party_id = ? AND is_deleted = 0',
      whereArgs: [party.id],
      orderBy: 'id DESC',
    );
    final vouchers = await d.query(
      'vouchers',
      where: 'party_id = ? AND is_deleted = 0',
      whereArgs: [party.id],
      orderBy: 'id DESC',
    );
    var promises = await d.query(
      'debt_promises',
      where: 'party_id = ?',
      whereArgs: [party.id],
      orderBy: 'id DESC',
    );
    var docs = await AsmDatabase.instance.getDocuments(
      widget.ctrl.activeCompanyId,
      docType: 'party_doc',
      refId: party.id,
    );

    if (!mounted) return;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (sheetCtx, setSheet) => DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.82,
          builder: (_, scroll) => Padding(
            padding: const EdgeInsets.all(16),
            child: ListView(
              controller: scroll,
              children: [
                Row(
                  children: [
                    CircleAvatar(radius: 26, child: Text(party.name.isNotEmpty ? party.name[0] : '?')),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(party.name, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                          Text('${party.code} • ${party.phone} • ${_tierLabel(party.priceTier)} ${party.discountPercent > 0 ? "(${party.discountPercent}%)" : ""}'),
                        ],
                      ),
                    ),
                    Chip(
                      label: Text(
                        AsmFormatters.money(party.balance, currency: party.currency, hide: widget.ctrl.hideBalances),
                        style: TextStyle(fontWeight: FontWeight.bold, color: party.balance > 0 ? Colors.red : Colors.green),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (_) => AsmQuickVoucherDialog(
                            ctrl: widget.ctrl,
                            initialType: widget.partyType == 'customer' ? 'receipt' : 'payment',
                          ),
                        );
                        if (ok == true) {
                          if (sheetCtx.mounted) Navigator.pop(sheetCtx);
                          _load();
                        }
                      },
                      icon: const Icon(Icons.payments_outlined),
                      label: Text(widget.partyType == 'customer' ? widget.ctrl.s.t('قبض دفعة', 'Collect') : widget.ctrl.s.t('سداد دفعة', 'Pay')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => _addPromiseDialog(party),
                      icon: const Icon(Icons.event_available),
                      label: Text(widget.ctrl.s.t('وعد دفع', 'Promise')),
                    ),
                    if (party.phone.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () => launchUrl(Uri.parse('tel:${party.phone}')),
                        icon: const Icon(Icons.call),
                        label: Text(widget.ctrl.s.t('اتصال', 'Call')),
                      ),
                    if (party.whatsapp.isNotEmpty || party.phone.isNotEmpty)
                      OutlinedButton.icon(
                        onPressed: () {
                          final msg = WhatsappService.renderTemplate(
                            templateBody: widget.ctrl.isAr
                                ? 'مرحباً {name}، رصيدكم الحالي هو {remaining} {currency}.'
                                : 'Hello {name}, your current balance is {remaining} {currency}.',
                            name: party.name,
                            remaining: party.balance,
                            currency: party.currency,
                          );
                          WhatsappService.sendWhatsAppMessage(
                            partyId: party.id,
                            partyName: party.name,
                            phone: party.whatsapp.isNotEmpty ? party.whatsapp : party.phone,
                            templateCode: 'debt_reminder',
                            messageText: msg,
                          );
                        },
                        icon: const Icon(Icons.chat, color: Colors.green),
                        label: const Text('WhatsApp'),
                      ),
                    OutlinedButton.icon(
                      onPressed: () {
                        final comp = widget.ctrl.activeCompany;
                        if (comp == null) return;
                        final rows = [
                          ...invs.map((i) => ['${i['created_at']}'.substring(0, 10), '${i['invoice_no']}', '${i['total']}', '${i['paid_amount']}']),
                          ...vouchers.map((v) => ['${v['created_at']}'.substring(0, 10), '${v['voucher_no']}', '0', '${v['amount']}']),
                        ];
                        PdfService.shareStatementPdf(
                          company: comp,
                          title: '${widget.ctrl.s.t('كشف حساب', 'Account Statement')}: ${party.name}',
                          headers: widget.ctrl.isAr ? ['التاريخ', 'المرجع', 'الإجمالي', 'المدفوع'] : ['Date', 'Ref', 'Total', 'Paid'],
                          rows: rows,
                          footerSummary: '${widget.ctrl.s.t('الرصيد الصافي', 'Net Balance')}: ${AsmFormatters.money(party.balance, currency: party.currency)}',
                          isAr: widget.ctrl.isAr,
                        );
                      },
                      icon: const Icon(Icons.picture_as_pdf),
                      label: Text(widget.ctrl.s.t('كشف حساب PDF', 'Statement PDF')),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        widget.ctrl.tap();
                        final path = await NativeHardwareService.pickDocumentImage(fromCamera: true);
                        if (path != null && path.isNotEmpty) {
                          await AsmDatabase.instance.addDocumentAttachment(
                            companyId: widget.ctrl.activeCompanyId,
                            title: '${widget.ctrl.s.t('مستند', 'Doc')}: ${party.name}',
                            docType: 'party_doc',
                            refId: party.id,
                            filePath: path,
                            userName: widget.ctrl.activeUser?.name ?? 'User',
                          );
                          widget.ctrl.play(AsmSoundType.success);
                          final refreshed = await AsmDatabase.instance.getDocuments(
                            widget.ctrl.activeCompanyId,
                            docType: 'party_doc',
                            refId: party.id,
                          );
                          setSheet(() => docs = refreshed);
                        }
                      },
                      icon: const Icon(Icons.camera_alt_outlined),
                      label: Text(widget.ctrl.s.t('تصوير مستند/هوية', 'Camera Doc')),
                    ),
                  ],
                ),
                if (docs.isNotEmpty) ...[
                  const Divider(height: 24),
                  Text(widget.ctrl.s.t('المرفقات والصور (${docs.length})', 'Attachments (${docs.length})'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  SizedBox(
                    height: 82,
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      itemCount: docs.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 8),
                      itemBuilder: (_, idx) {
                        final fp = '${docs[idx]['file_path'] ?? ''}';
                        final exists = fp.isNotEmpty && File(fp).existsSync();
                        return ClipRRect(
                          borderRadius: BorderRadius.circular(10),
                          child: exists
                              ? Image.file(File(fp), width: 82, height: 82, fit: BoxFit.cover)
                              : Container(
                                  width: 82,
                                  height: 82,
                                  color: Colors.grey.withOpacity(0.2),
                                  child: const Icon(Icons.insert_drive_file),
                                ),
                        );
                      },
                    ),
                  ),
                ],
                if (promises.isNotEmpty) ...[
                  const Divider(height: 24),
                  Text(widget.ctrl.s.t('وعود الدفع (${promises.length})', 'Payment Promises'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  ...promises.map((pr) {
                    final open = pr['status'] == 'open';
                    return ListTile(
                      dense: true,
                      leading: Icon(open ? Icons.schedule : Icons.check_circle, color: open ? Colors.orange : Colors.green),
                      title: Text('${AsmFormatters.money((pr['promised_amount'] as num).toDouble(), currency: party.currency)} — ${pr['promised_date']}'),
                      subtitle: Text('${pr['notes'] ?? ''}'),
                      trailing: open
                          ? TextButton(
                              onPressed: () async {
                                await d.update('debt_promises', {'status': 'fulfilled'}, where: 'id = ?', whereArgs: [pr['id']]);
                                final refreshed = await d.query('debt_promises', where: 'party_id = ?', whereArgs: [party.id], orderBy: 'id DESC');
                                setSheet(() => promises = refreshed);
                              },
                              child: Text(widget.ctrl.s.t('تم الوفاء', 'Fulfilled')),
                            )
                          : Chip(label: Text(widget.ctrl.s.t('مكتمل', 'Done'))),
                    );
                  }),
                ],
                const Divider(height: 24),
                Text(widget.ctrl.s.t('الفواتير (${invs.length})', 'Invoices (${invs.length})'), style: const TextStyle(fontWeight: FontWeight.bold)),
                ...invs.map((i) => ListTile(
                      dense: true,
                      title: Text('${i['invoice_no']} (${i['type']})'),
                      subtitle: Text('${i['created_at']}'.substring(0, 10)),
                      trailing: Text('${i['total']} ${i['currency']}'),
                    )),
                const Divider(),
                Text(widget.ctrl.s.t('السندات (${vouchers.length})', 'Vouchers (${vouchers.length})'), style: const TextStyle(fontWeight: FontWeight.bold)),
                ...vouchers.map((v) => ListTile(
                      dense: true,
                      title: Text('${v['voucher_no']} (${v['type']})'),
                      subtitle: Text('${v['created_at']}'.substring(0, 10)),
                      trailing: Text('${v['amount']} ${v['currency']}'),
                    )),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _collectInstallment(Map<String, Object?> ins, double rem) async {
    if (_cashAccounts.isEmpty || rem <= 0) return;
    int cashId = _cashAccounts.first.id;
    final amtCtrl = TextEditingController(text: rem.toStringAsFixed(2));

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${widget.ctrl.s.t('تحصيل قسط', 'Collect Installment')} #${ins['installment_no']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${ins['party_name']} — ${widget.ctrl.s.t('المتبقي', 'Remaining')}: ${AsmFormatters.number(rem)}'),
              const SizedBox(height: 10),
              DropdownButtonFormField<int>(
                value: _cashAccounts.any((c) => c.id == cashId) ? cashId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('الصندوق / البنك', 'Cashbox / Bank')),
                items: _cashAccounts.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
                onChanged: (v) => setD(() => cashId = v ?? cashId),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: amtCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: widget.ctrl.s.t('المبلغ المحصل', 'Collected Amount')),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                if (amt <= 0) return;
                await AsmDatabase.instance.postVoucher(
                  companyId: widget.ctrl.activeCompanyId,
                  branchId: widget.ctrl.activeBranchId,
                  type: 'receipt',
                  partyId: (ins['party_id'] as num).toInt(),
                  partyName: '${ins['party_name']}',
                  cashAccountId: cashId,
                  currency: (ins['party_currency'] as String?) ?? widget.ctrl.activeCurrency,
                  exchangeRate: 1,
                  amount: amt,
                  userName: widget.ctrl.activeUser?.name ?? 'User',
                  notes: 'تحصيل قسط #${ins['installment_no']}',
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(widget.ctrl.s.confirm),
            ),
          ],
        ),
      ),
    );
    amtCtrl.dispose();
    if (ok == true) {
      await widget.ctrl.reloadAll();
      _load();
    }
  }

  Future<void> _rescheduleInstallment(Map<String, Object?> ins) async {
    final current = AsmFormatters.parseDate(ins['due_date'] as String?);
    final picked = await showDatePicker(
      context: context,
      initialDate: current,
      firstDate: DateTime.now().subtract(const Duration(days: 365)),
      lastDate: DateTime.now().add(const Duration(days: 1095)),
    );
    if (picked == null) return;
    final d = await AsmDatabase.instance.db;
    await d.update(
      'installments',
      {'due_date': AsmFormatters.date(picked)},
      where: 'id = ?',
      whereArgs: [ins['id']],
    );
    _load();
  }

  Future<void> _installmentSimulatorDialog() async {
    final amtCtrl = TextEditingController(text: '100000');
    final downCtrl = TextEditingController(text: '20000');
    final countCtrl = TextEditingController(text: '6');
    String freq = 'monthly';

    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) {
          final total = double.tryParse(amtCtrl.text.trim()) ?? 0;
          final down = double.tryParse(downCtrl.text.trim()) ?? 0;
          final count = (int.tryParse(countCtrl.text.trim()) ?? 1).clamp(1, 60);
          final rem = (total - down).clamp(0.0, double.infinity);
          final perInst = rem / count;
          final stepDays = freq == 'weekly' ? 7 : 30;
          final schedule = List.generate(count, (idx) {
            final dt = AsmFormatters.date(DateTime.now().add(Duration(days: stepDays * (idx + 1))));
            return '#${idx + 1} ($dt): ${AsmFormatters.money(perInst, currency: widget.ctrl.activeCurrency)}';
          });

          return AlertDialog(
            title: Text(widget.ctrl.s.t('حاسبة وجدولة خطة الأقساط', 'Installment Plan Simulator')),
            content: SizedBox(
              width: 400,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: amtCtrl,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setD(() {}),
                      decoration: InputDecoration(labelText: widget.ctrl.s.t('إجمالي المبلغ', 'Total Amount')),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: downCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setD(() {}),
                            decoration: InputDecoration(labelText: widget.ctrl.s.t('الدفعة الأولى', 'Down Payment')),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: countCtrl,
                            keyboardType: TextInputType.number,
                            onChanged: (_) => setD(() {}),
                            decoration: InputDecoration(labelText: widget.ctrl.s.t('عدد الأقساط', 'Installments')),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    SegmentedButton<String>(
                      segments: [
                        ButtonSegment(value: 'monthly', label: Text(widget.ctrl.s.t('شهري', 'Monthly'))),
                        ButtonSegment(value: 'weekly', label: Text(widget.ctrl.s.t('أسبوعي', 'Weekly'))),
                      ],
                      selected: {freq},
                      onSelectionChanged: (v) => setD(() => freq = v.first),
                    ),
                    const Divider(height: 18),
                    Text(
                      '${widget.ctrl.s.t('قيمة القسط الواحد', 'Per Installment')}: ${AsmFormatters.money(perInst, currency: widget.ctrl.activeCurrency)}',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                    const SizedBox(height: 6),
                    ...schedule.take(8).map((line) => Align(alignment: AlignmentDirectional.centerStart, child: Text(line, style: const TextStyle(fontSize: 12)))),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx), child: Text(widget.ctrl.s.close)),
              FilledButton.icon(
                onPressed: () {
                  final summary = '${widget.ctrl.s.t('خطة الأقساط المقترحة', 'Installment Plan')}:\n'
                      '${widget.ctrl.s.t('الإجمالي', 'Total')}: $total | ${widget.ctrl.s.t('المقدم', 'Down')}: $down\n'
                      '${schedule.join('\n')}';
                  launchUrl(Uri.parse('https://wa.me/?text=${Uri.encodeComponent(summary)}'), mode: LaunchMode.externalApplication);
                },
                icon: const Icon(Icons.chat),
                label: Text(widget.ctrl.s.t('مشاركة WhatsApp', 'Share WhatsApp')),
              ),
            ],
          );
        },
      ),
    );
    amtCtrl.dispose();
    downCtrl.dispose();
    countCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    final isCust = widget.partyType == 'customer';

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addOrEditParty(),
        icon: const Icon(Icons.add),
        label: Text(isCust ? s.t('إضافة عميل', 'Add Customer') : s.t('إضافة مورد', 'Add Supplier')),
      ),
      body: Column(
        children: [
          TabBar(
            controller: _tabCtrl,
            tabs: [
              Tab(text: isCust ? s.t('العملاء', 'Customers') : s.t('الموردون', 'Suppliers')),
              Tab(text: s.t('أعمار الديون', 'Debt Aging')),
              Tab(text: s.t('الأقساط (${_installments.length})', 'Installments')),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                _buildListTab(context),
                _buildAgingTab(context),
                _buildInstallmentsTab(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildListTab(BuildContext context) {
    final s = widget.ctrl.s;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => _load(),
                  decoration: InputDecoration(
                    hintText: s.t('ابحث بالاسم أو الهاتف أو الكود...', 'Search name, phone or code...'),
                    prefixIcon: const Icon(Icons.search),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _importPartiesCsvDialog,
                icon: const Icon(Icons.upload_file),
                label: Text(s.t('CSV', 'CSV')),
              ),
            ],
          ),
        ),
        Expanded(
          child: _parties.isEmpty
              ? Center(child: Text(s.noData))
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 80),
                  itemCount: _parties.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 8),
                  itemBuilder: (_, i) {
                    final p = _parties[i];
                    final overLimit = p.creditLimit > 0 && p.balance > p.creditLimit;
                    return Card(
                      child: ListTile(
                        onTap: () => _showPartyDetails(p),
                        leading: CircleAvatar(child: Text(p.name.isNotEmpty ? p.name[0] : '?')),
                        title: Row(
                          children: [
                            Expanded(child: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold))),
                            if (p.priceTier != 'retail')
                              Container(
                                margin: const EdgeInsetsDirectional.only(end: 6),
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: Theme.of(context).colorScheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(_tierLabel(p.priceTier), style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold)),
                              ),
                            if (overLimit) const Icon(Icons.warning, color: Colors.red, size: 18),
                          ],
                        ),
                        subtitle: Text('${p.phone} • ${p.category} ${p.loyaltyPoints > 0 ? "• ★ ${p.loyaltyPoints}" : ""}'),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              AsmFormatters.money(p.balance, currency: p.currency, hide: widget.ctrl.hideBalances),
                              style: TextStyle(fontWeight: FontWeight.bold, color: p.balance > 0 ? Colors.red : Colors.green),
                            ),
                            IconButton(
                              icon: const Icon(Icons.edit_outlined, size: 20),
                              onPressed: () => _addOrEditParty(p),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildAgingTab(BuildContext context) {
    final s = widget.ctrl.s;
    return FutureBuilder<List<Map<String, Object?>>>(
      future: AsmDatabase.instance.db.then((d) => d.query(
            'invoices',
            where: 'company_id = ? AND is_deleted = 0 AND remaining_amount > 0 AND type = ?',
            whereArgs: [widget.ctrl.activeCompanyId, widget.partyType == 'customer' ? 'sale' : 'purchase'],
          )),
      builder: (_, snap) {
        final rows = snap.data ?? [];
        double b0 = 0, b31 = 0, b61 = 0, b90 = 0;
        final now = DateTime.now();
        for (final r in rows) {
          final rem = (r['remaining_amount'] as num).toDouble();
          final dt = AsmFormatters.parseDate(r['created_at'] as String?);
          final age = now.difference(dt).inDays;
          if (age <= 30) {
            b0 += rem;
          } else if (age <= 60) {
            b31 += rem;
          } else if (age <= 90) {
            b61 += rem;
          } else {
            b90 += rem;
          }
        }
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(child: ListTile(title: Text(s.t('0 – 30 يوماً', '0 - 30 Days')), trailing: Text(AsmFormatters.money(b0, currency: widget.ctrl.activeCurrency)))),
            const SizedBox(height: 8),
            Card(child: ListTile(title: Text(s.t('31 – 60 يوماً', '31 - 60 Days')), trailing: Text(AsmFormatters.money(b31, currency: widget.ctrl.activeCurrency)))),
            const SizedBox(height: 8),
            Card(child: ListTile(title: Text(s.t('61 – 90 يوماً', '61 - 90 Days')), trailing: Text(AsmFormatters.money(b61, currency: widget.ctrl.activeCurrency)))),
            const SizedBox(height: 8),
            Card(child: ListTile(title: Text(s.t('أكثر من 90 يوماً (حرج)', 'Over 90 Days (Critical)')), trailing: Text(AsmFormatters.money(b90, currency: widget.ctrl.activeCurrency), style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)))),
          ],
        );
      },
    );
  }

  Widget _buildInstallmentsTab(BuildContext context) {
    final s = widget.ctrl.s;
    final today = AsmFormatters.date(DateTime.now());
    return ListView(
      padding: const EdgeInsets.all(12),
      children: [
        OutlinedButton.icon(
          onPressed: _installmentSimulatorDialog,
          icon: const Icon(Icons.calculate_outlined),
          label: Text(s.t('حاسبة وجدولة خطة أقساط جديدة', 'Installment Plan Simulator')),
        ),
        const SizedBox(height: 10),
        if (_installments.isEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(s.noData))))
        else
          ..._installments.map((ins) {
            final rem = (ins['amount'] as num).toDouble() - (ins['paid_amount'] as num).toDouble();
            final overdue = ('${ins['due_date']}').compareTo(today) < 0;
            return Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text('${ins['party_name']} — ${s.t('قسط', 'Inst')} #${ins['installment_no']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text(
                        '${s.t('الاستحقاق', 'Due')}: ${ins['due_date']}',
                        style: TextStyle(color: overdue ? Colors.red : null, fontWeight: overdue ? FontWeight.bold : null),
                      ),
                      trailing: Text(AsmFormatters.money(rem, currency: '${ins['party_currency'] ?? widget.ctrl.activeCurrency}'),
                          style: const TextStyle(fontWeight: FontWeight.bold)),
                    ),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => _rescheduleInstallment(ins),
                          icon: const Icon(Icons.event, size: 16),
                          label: Text(s.t('تأجيل', 'Reschedule')),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          onPressed: () => _collectInstallment(ins, rem),
                          icon: const Icon(Icons.payments, size: 16),
                          label: Text(s.t('تحصيل', 'Collect')),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          }),
      ],
    );
  }
}
