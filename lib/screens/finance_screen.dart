import 'package:flutter/material.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';
import '../services/native_hardware_service.dart';
import '../services/pdf_service.dart';
import '../services/sound_service.dart';
import '../state/asm_controller.dart';
import '../widgets/asm_widgets.dart';

class AccountingScreen extends StatefulWidget {
  final AsmController ctrl;
  const AccountingScreen({super.key, required this.ctrl});

  @override
  State<AccountingScreen> createState() => _AccountingScreenState();
}

class _AccountingScreenState extends State<AccountingScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  List<AccountModel> _accounts = [];
  List<Map<String, Object?>> _journals = [];
  List<Map<String, Object?>> _periods = [];
  List<Map<String, Object?>> _costCenters = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 5, vsync: this);
    _load();
  }

  Future<void> _load() async {
    final d = await AsmDatabase.instance.db;
    final accs = (await d.query('accounts', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'code ASC'))
        .map(AccountModel.fromMap)
        .toList();
    final jes = await d.query('journal_entries', where: 'company_id = ? AND is_deleted = 0', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'id DESC', limit: 100);
    final pds = await d.query('accounting_periods', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId]);
    final ccs = await d.rawQuery('''
      SELECT cc.*, COALESCE((SELECT SUM(je.total_debit) FROM journal_entries je WHERE je.company_id = cc.company_id AND je.cost_center = cc.name AND je.is_deleted = 0), 0) AS actual_total
      FROM cost_centers cc
      WHERE cc.company_id = ?
      ORDER BY cc.id DESC
    ''', [widget.ctrl.activeCompanyId]);

    if (mounted) {
      setState(() {
        _accounts = accs;
        _journals = jes;
        _periods = pds;
        _costCenters = ccs;
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _showAccountLedger(AccountModel acc) async {
    final d = await AsmDatabase.instance.db;
    final rows = await d.rawQuery('''
      SELECT jl.*, je.entry_no, je.entry_date, je.description AS je_desc
      FROM journal_lines jl
      JOIN journal_entries je ON je.id = jl.journal_id
      WHERE jl.account_id = ? AND je.is_deleted = 0
      ORDER BY je.id ASC, jl.id ASC
    ''', [acc.id]);

    if (!mounted) return;
    double running = 0;
    await showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      builder: (_) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.78,
        builder: (_, scroll) => Padding(
          padding: const EdgeInsets.all(16),
          child: ListView(
            controller: scroll,
            children: [
              Text(
                '${acc.code} — ${widget.ctrl.isAr ? acc.nameAr : acc.nameEn}',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
              ),
              Text('${widget.ctrl.s.t('كشف حساب الأستاذ', 'General Ledger')} • ${widget.ctrl.s.t('الرصيد الحالي', 'Current Balance')}: ${AsmFormatters.money(acc.balance, currency: acc.currency)}'),
              const Divider(height: 20),
              if (rows.isEmpty)
                Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(widget.ctrl.s.noData)))
              else
                ...rows.map((r) {
                  final dr = (r['debit'] as num).toDouble();
                  final cr = (r['credit'] as num).toDouble();
                  running += dr - cr;
                  return ListTile(
                    dense: true,
                    title: Text('${r['entry_no']} — ${r['je_desc']}'),
                    subtitle: Text('${r['entry_date']} • ${widget.ctrl.s.t('مدين', 'Dr')}: ${AsmFormatters.number(dr)} | ${widget.ctrl.s.t('دائن', 'Cr')}: ${AsmFormatters.number(cr)}'),
                    trailing: Text(AsmFormatters.number(running), style: const TextStyle(fontWeight: FontWeight.bold)),
                  );
                }),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _addAccountDialog() async {
    final codeCtrl = TextEditingController();
    final nameArCtrl = TextEditingController();
    final nameEnCtrl = TextEditingController();
    String type = 'asset';

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('إضافة حساب في الشجرة', 'Add Account')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: codeCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('رقم الحساب', 'Account Code'))),
              const SizedBox(height: 8),
              TextField(controller: nameArCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الاسم بالعربية', 'Arabic Name'))),
              const SizedBox(height: 8),
              TextField(controller: nameEnCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الاسم بالإنجليزية', 'English Name'))),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: type,
                items: const [
                  DropdownMenuItem(value: 'asset', child: Text('أصل / Asset')),
                  DropdownMenuItem(value: 'liability', child: Text('خصم / Liability')),
                  DropdownMenuItem(value: 'equity', child: Text('ملكية / Equity')),
                  DropdownMenuItem(value: 'revenue', child: Text('إيراد / Revenue')),
                  DropdownMenuItem(value: 'expense', child: Text('مصروف / Expense')),
                ],
                onChanged: (v) => setD(() => type = v ?? 'asset'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                if (codeCtrl.text.trim().isEmpty || nameArCtrl.text.trim().isEmpty) return;
                final d = await AsmDatabase.instance.db;
                await d.insert('accounts', {
                  'company_id': widget.ctrl.activeCompanyId,
                  'code': codeCtrl.text.trim(),
                  'name_ar': nameArCtrl.text.trim(),
                  'name_en': nameEnCtrl.text.trim().isEmpty ? nameArCtrl.text.trim() : nameEnCtrl.text.trim(),
                  'type': type,
                  'currency': widget.ctrl.activeCurrency,
                  'balance': 0,
                  'is_system': 0,
                });
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(widget.ctrl.s.save),
            ),
          ],
        ),
      ),
    );
    codeCtrl.dispose();
    nameArCtrl.dispose();
    nameEnCtrl.dispose();
    if (ok == true) _load();
  }

  Future<void> _manualJournalDialog() async {
    if (_accounts.length < 2) return;
    AccountModel debitAcc = _accounts.first;
    AccountModel creditAcc = _accounts[1];
    String selectedCc = '';
    final amtCtrl = TextEditingController();
    final descCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('قيد يومي يدوي مزدوج', 'Manual Double-Entry Journal')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<int>(
                  value: _accounts.any((a) => a.id == debitAcc.id) ? debitAcc.id : null,
                  decoration: InputDecoration(labelText: widget.ctrl.s.t('الحساب المدين (من حـ/)', 'Debit Account')),
                  items: _accounts.map((a) => DropdownMenuItem(value: a.id, child: Text('${a.code} - ${a.nameAr}'))).toList(),
                  onChanged: (v) => setD(() => debitAcc = _accounts.firstWhere((e) => e.id == v)),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<int>(
                  value: _accounts.any((a) => a.id == creditAcc.id) ? creditAcc.id : null,
                  decoration: InputDecoration(labelText: widget.ctrl.s.t('الحساب الدائن (إلى حـ/)', 'Credit Account')),
                  items: _accounts.map((a) => DropdownMenuItem(value: a.id, child: Text('${a.code} - ${a.nameAr}'))).toList(),
                  onChanged: (v) => setD(() => creditAcc = _accounts.firstWhere((e) => e.id == v)),
                ),
                if (_costCenters.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    value: selectedCc.isEmpty ? null : selectedCc,
                    decoration: InputDecoration(labelText: widget.ctrl.s.t('مركز التكلفة (اختياري)', 'Cost Center (Optional)')),
                    items: [
                      DropdownMenuItem(value: '', child: Text(widget.ctrl.s.t('بدون مركز تكلفة', 'None'))),
                      ..._costCenters.map((c) => DropdownMenuItem(value: '${c['name']}', child: Text('${c['code']} - ${c['name']}'))),
                    ],
                    onChanged: (v) => setD(() => selectedCc = v ?? ''),
                  ),
                ],
                const SizedBox(height: 8),
                TextField(controller: amtCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('المبلغ', 'Amount'))),
                const SizedBox(height: 8),
                TextField(controller: descCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('البيان / الوصف', 'Description'))),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                if (amt <= 0) return;
                try {
                  await AsmDatabase.instance.postManualJournal(
                    companyId: widget.ctrl.activeCompanyId,
                    branchId: widget.ctrl.activeBranchId,
                    description: descCtrl.text.trim().isEmpty ? 'قيد يدوي' : descCtrl.text.trim(),
                    currency: widget.ctrl.activeCurrency,
                    userName: widget.ctrl.activeUser?.name ?? 'Accountant',
                    costCenter: selectedCc,
                    lines: [
                      (accountId: debitAcc.id, code: debitAcc.code, name: debitAcc.nameAr, debit: amt, credit: 0),
                      (accountId: creditAcc.id, code: creditAcc.code, name: creditAcc.nameAr, debit: 0, credit: amt),
                    ],
                  );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                }
              },
              child: Text(widget.ctrl.s.confirm),
            ),
          ],
        ),
      ),
    );
    amtCtrl.dispose();
    descCtrl.dispose();
    if (ok == true) _load();
  }

  Future<void> _addCostCenterDialog() async {
    final codeCtrl = TextEditingController(text: 'CC-${_costCenters.length + 1}');
    final nameCtrl = TextEditingController();
    final budgetCtrl = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('إضافة مركز تكلفة', 'Add Cost Center')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: codeCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الرمز', 'Code'))),
            const SizedBox(height: 8),
            TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الاسم *', 'Name *'))),
            const SizedBox(height: 8),
            TextField(controller: budgetCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الموازنة التقديرية', 'Budget'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final d = await AsmDatabase.instance.db;
              await d.insert('cost_centers', {
                'company_id': widget.ctrl.activeCompanyId,
                'code': codeCtrl.text.trim(),
                'name': nameCtrl.text.trim(),
                'budget': double.tryParse(budgetCtrl.text.trim()) ?? 0,
              });
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    codeCtrl.dispose();
    nameCtrl.dispose();
    budgetCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      _load();
    }
  }

  Future<void> _taxDeclarationDialog() async {
    widget.ctrl.tap();
    final now = DateTime.now();
    final fromStr = '${now.year}-01-01';
    final toStr = AsmFormatters.date(now);
    final rep = await AsmDatabase.instance.getTaxDeclarationReport(widget.ctrl.activeCompanyId, fromStr, toStr);
    if (!mounted) return;
    final s = widget.ctrl.s;
    final cur = widget.ctrl.activeCurrency;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('الإقرار الضريبي الرسمي (VAT)', 'Official VAT Tax Return')),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('$fromStr -> $toStr', style: Theme.of(context).textTheme.bodySmall),
                const Divider(),
                ListTile(dense: true, title: Text(s.t('صافي المبيعات الخاضعة', 'Taxable Sales')), trailing: Text(AsmFormatters.money(rep.salesBase, currency: cur))),
                ListTile(dense: true, title: Text(s.t('ضريبة المخرجات (المبيعات)', 'Output VAT')), trailing: Text(AsmFormatters.money(rep.outputVat, currency: cur))),
                ListTile(dense: true, title: Text(s.t('ضريبة المرتجعات المخصومة', 'Sales Returns VAT')), trailing: Text(AsmFormatters.money(rep.salesReturnsVat, currency: cur))),
                ListTile(dense: true, title: Text(s.t('المشتريات الخاضعة للضريبة', 'Taxable Purchases')), trailing: Text(AsmFormatters.money(rep.purchasesBase, currency: cur))),
                ListTile(dense: true, title: Text(s.t('ضريبة المدخلات (المشتريات)', 'Input VAT')), trailing: Text(AsmFormatters.money(rep.inputVat, currency: cur))),
                const Divider(),
                ListTile(
                  dense: true,
                  title: Text(s.t('صافي الضريبة المستحقة للدفع / الاسترداد', 'Net VAT Payable'), style: const TextStyle(fontWeight: FontWeight.bold)),
                  trailing: Text(
                    AsmFormatters.money(rep.netVatPayable, currency: cur),
                    style: TextStyle(fontWeight: FontWeight.bold, color: rep.netVatPayable >= 0 ? Colors.red : Colors.green),
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.close)),
          FilledButton.icon(
            onPressed: () async {
              final comp = widget.ctrl.activeCompany;
              if (comp == null) return;
              await PdfService.shareStatementPdf(
                company: comp,
                title: s.t('الإقرار الضريبي الرسمي VAT ($fromStr -> $toStr)', 'VAT Tax Return ($fromStr -> $toStr)'),
                headers: widget.ctrl.isAr ? ['التاريخ', 'الرقم', 'النوع', 'الصافي', 'الضريبة'] : ['Date', 'No', 'Type', 'Base', 'VAT'],
                rows: rep.taxInvoices
                    .map((r) => [
                          '${r['created_at']}'.substring(0, 10),
                          '${r['invoice_no']}',
                          '${r['type']}',
                          '${r['subtotal']}',
                          '${r['tax_amount']}',
                        ])
                    .toList(),
                footerSummary: '${s.t('صافي الضريبة المستحقة', 'Net VAT Payable')}: ${AsmFormatters.money(rep.netVatPayable, currency: cur)}',
                isAr: widget.ctrl.isAr,
              );
            },
            icon: const Icon(Icons.picture_as_pdf),
            label: Text(s.t('تصدير PDF', 'Export PDF')),
          ),
        ],
      ),
    );
  }

  Future<void> _closeYearDialog() async {
    final s = widget.ctrl.s;
    final labelCtrl = TextEditingController(text: '${DateTime.now().year}');
    final go = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.t('إقفال السنة المالية وترحيل الأرباح', 'Close Fiscal Year')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(s.t('سيتم ترحيل صافي الإيرادات والمصروفات إلى حساب الأرباح المبقاة (3200) وإقفال الفترات المفتوحة.', 'Closes revenue/expense balances into Retained Earnings (3200) and locks open periods.')),
            const SizedBox(height: 10),
            TextField(controller: labelCtrl, decoration: InputDecoration(labelText: s.t('اسم السنة المالية', 'Fiscal Year Label'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(s.t('إقفال نهائي', 'Close Year'))),
        ],
      ),
    );
    final label = labelCtrl.text.trim();
    labelCtrl.dispose();
    if (go != true) return;
    final res = await AsmDatabase.instance.closeFiscalYear(
      companyId: widget.ctrl.activeCompanyId,
      branchId: widget.ctrl.activeBranchId,
      fiscalLabel: label.isEmpty ? '${DateTime.now().year}' : label,
      userName: widget.ctrl.activeUser?.name ?? 'Accountant',
    );
    widget.ctrl.play(AsmSoundType.success);
    await widget.ctrl.reloadAll();
    _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('${s.t('تم إقفال السنة • صافي الربح المرحل', 'Year closed • Retained Profit')}: ${AsmFormatters.money(res.netProfit, currency: widget.ctrl.activeCurrency)}')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    return Column(
      children: [
        TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          tabs: [
            Tab(text: s.t('شجرة الحسابات', 'Chart of Accounts')),
            Tab(text: s.t('دفتر اليومية (${_journals.length})', 'Journal Entries')),
            Tab(text: s.t('ميزان المراجعة والدخل', 'Trial Balance & P&L')),
            Tab(text: s.t('الفترات المالية', 'Fiscal Periods')),
            Tab(text: s.t('مراكز التكلفة', 'Cost Centers')),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      FilledButton.icon(onPressed: _addAccountDialog, icon: const Icon(Icons.add), label: Text(s.t('حساب جديد', 'New Account'))),
                      Text(s.t('اضغط على أي حساب لعرض دفتر الأستاذ', 'Tap account for ledger'), style: Theme.of(context).textTheme.bodySmall),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ..._accounts.map((a) => Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          onTap: () => _showAccountLedger(a),
                          leading: Chip(label: Text(a.code)),
                          title: Text(widget.ctrl.isAr ? a.nameAr : a.nameEn, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(a.type),
                          trailing: Text(AsmFormatters.money(a.balance, currency: a.currency, hide: widget.ctrl.hideBalances),
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                        ),
                      )),
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(onPressed: _manualJournalDialog, icon: const Icon(Icons.edit_note), label: Text(s.t('قيد يومي يدوي', 'New Journal Entry'))),
                  ),
                  const SizedBox(height: 10),
                  if (_journals.isEmpty)
                    Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.noData)))
                  else
                    ..._journals.map((j) => Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            title: Text('${j['entry_no']} — ${j['description']}'),
                            subtitle: Text('${j['entry_date']} • ${j['created_by']} ${'${j['cost_center'] ?? ''}'.isNotEmpty ? "• CC: ${j['cost_center']}" : ""}'),
                            trailing: Text(AsmFormatters.money((j['total_debit'] as num).toDouble(), currency: '${j['currency']}')),
                          ),
                        )),
                ],
              ),
              _buildTrialBalanceTab(context),
              ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: _closeYearDialog,
                        icon: const Icon(Icons.lock_clock),
                        label: Text(s.t('إقفال السنة المالية وترحيل الأرباح', 'Close Fiscal Year')),
                      ),
                      OutlinedButton.icon(
                        onPressed: _taxDeclarationDialog,
                        icon: const Icon(Icons.receipt_long),
                        label: Text(s.t('الإقرار الضريبي VAT', 'VAT Return')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  ..._periods.map((p) {
                    final closed = ((p['is_closed'] as num?) ?? 0) == 1;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text('${p['period_name']}'),
                        subtitle: Text('${p['start_date']} -> ${p['end_date']}'),
                        trailing: FilledButton(
                          onPressed: () async {
                            if (!(widget.ctrl.activeUser?.canClosePeriod ?? true)) return;
                            final d = await AsmDatabase.instance.db;
                            await d.update(
                              'accounting_periods',
                              {'is_closed': closed ? 0 : 1, 'closed_at': closed ? '' : AsmFormatters.isoNow()},
                              where: 'id = ?',
                              whereArgs: [p['id']],
                            );
                            widget.ctrl.play(AsmSoundType.tap);
                            _load();
                          },
                          child: Text(closed ? s.t('إعادة فتح', 'Reopen') : s.t('إقفال الفترة', 'Close Period')),
                        ),
                      ),
                    );
                  }),
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(12),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(onPressed: _addCostCenterDialog, icon: const Icon(Icons.add), label: Text(s.t('مركز تكلفة جديد', 'New Cost Center'))),
                  ),
                  const SizedBox(height: 10),
                  if (_costCenters.isEmpty)
                    Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.noData)))
                  else
                    ..._costCenters.map((cc) {
                      final budget = (cc['budget'] as num).toDouble();
                      final actual = (cc['actual_total'] as num).toDouble();
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Chip(label: Text('${cc['code']}')),
                          title: Text('${cc['name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text('${s.t('الموازنة', 'Budget')}: ${AsmFormatters.number(budget)} | ${s.t('المنفذ', 'Actual')}: ${AsmFormatters.number(actual)}'),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            onPressed: () async {
                              final d = await AsmDatabase.instance.db;
                              await d.delete('cost_centers', where: 'id = ?', whereArgs: [cc['id']]);
                              _load();
                            },
                          ),
                        ),
                      );
                    }),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildTrialBalanceTab(BuildContext context) {
    final s = widget.ctrl.s;
    double totalRev = 0, totalExp = 0, totalAssets = 0, totalLiab = 0;
    for (final a in _accounts) {
      if (a.type == 'revenue') totalRev += -a.balance;
      if (a.type == 'expense') totalExp += a.balance;
      if (a.type == 'asset') totalAssets += a.balance;
      if (a.type == 'liability') totalLiab += -a.balance;
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t('قائمة الدخل المختصرة', 'Income Statement'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                const Divider(),
                ListTile(dense: true, title: Text(s.t('إجمالي الإيرادات', 'Total Revenue')), trailing: Text(AsmFormatters.money(totalRev, currency: widget.ctrl.activeCurrency))),
                ListTile(dense: true, title: Text(s.t('إجمالي التكلفة والمصروفات', 'COGS & Expenses')), trailing: Text(AsmFormatters.money(totalExp, currency: widget.ctrl.activeCurrency))),
                ListTile(dense: true, title: Text(s.t('صافي الربح / الخسارة', 'Net Income'), style: const TextStyle(fontWeight: FontWeight.bold)), trailing: Text(AsmFormatters.money(totalRev - totalExp, currency: widget.ctrl.activeCurrency), style: const TextStyle(fontWeight: FontWeight.bold))),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t('ملخص الميزانية العمومية', 'Balance Sheet Summary'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                const Divider(),
                ListTile(dense: true, title: Text(s.t('إجمالي الأصول', 'Total Assets')), trailing: Text(AsmFormatters.money(totalAssets, currency: widget.ctrl.activeCurrency))),
                ListTile(dense: true, title: Text(s.t('إجمالي الخصوم', 'Total Liabilities')), trailing: Text(AsmFormatters.money(totalLiab, currency: widget.ctrl.activeCurrency))),
              ],
            ),
          ),
        ),
        const SizedBox(height: 12),
        FutureBuilder<({double cashIn, double cashOut, double netCashFlow})>(
          future: AsmDatabase.instance.getCashFlowSummary(widget.ctrl.activeCompanyId),
          builder: (_, snap) {
            final cf = snap.data;
            return Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.t('قائمة التدفقات النقدية', 'Cash Flow Statement'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                    const Divider(),
                    ListTile(dense: true, title: Text(s.t('التدفقات النقدية الداخلة', 'Cash Inflows')), trailing: Text(AsmFormatters.money(cf?.cashIn ?? 0, currency: widget.ctrl.activeCurrency), style: const TextStyle(color: Colors.green))),
                    ListTile(dense: true, title: Text(s.t('التدفقات النقدية الخارجة', 'Cash Outflows')), trailing: Text(AsmFormatters.money(cf?.cashOut ?? 0, currency: widget.ctrl.activeCurrency), style: const TextStyle(color: Colors.red))),
                    ListTile(dense: true, title: Text(s.t('صافي التدفق النقدي', 'Net Cash Flow'), style: const TextStyle(fontWeight: FontWeight.bold)), trailing: Text(AsmFormatters.money(cf?.netCashFlow ?? 0, currency: widget.ctrl.activeCurrency), style: const TextStyle(fontWeight: FontWeight.bold))),
                  ],
                ),
              ),
            );
          },
        ),
        const SizedBox(height: 12),
        FilledButton.tonalIcon(
          onPressed: _taxDeclarationDialog,
          icon: const Icon(Icons.account_balance_wallet_outlined),
          label: Text(s.t('استخراج الإقرار الضريبي الرسمي (VAT)', 'Official VAT Tax Declaration')),
        ),
      ],
    );
  }
}

class CashBanksScreen extends StatefulWidget {
  final AsmController ctrl;
  const CashBanksScreen({super.key, required this.ctrl});

  @override
  State<CashBanksScreen> createState() => _CashBanksScreenState();
}

class _CashBanksScreenState extends State<CashBanksScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  List<CashAccountModel> _accounts = [];
  List<Map<String, Object?>> _vouchers = [];
  List<Map<String, Object?>> _shifts = [];
  List<Map<String, Object?>> _cheques = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _load();
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final d = await AsmDatabase.instance.db;
    final accs = (await d.query('cash_accounts', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId])).map(CashAccountModel.fromMap).toList();
    final vchs = await d.query('vouchers', where: 'company_id = ? AND is_deleted = 0', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'id DESC', limit: 60);
    final shs = await d.query('cash_shifts', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'id DESC', limit: 20);
    final chqs = await d.query('cheques', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'id DESC', limit: 60);
    if (mounted) {
      setState(() {
        _accounts = accs;
        _vouchers = vchs;
        _shifts = shs;
        _cheques = chqs;
      });
    }
  }

  Future<void> _addCashAccountDialog() async {
    final nameCtrl = TextEditingController();
    final bankCtrl = TextEditingController();
    final minCtrl = TextEditingController(text: '0');
    String type = 'cashbox';
    String currency = widget.ctrl.activeCurrency;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('إضافة صندوق أو حساب بنكي', 'New Cashbox / Bank')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: type,
                items: [
                  DropdownMenuItem(value: 'cashbox', child: Text(widget.ctrl.s.t('صندوق نقدي', 'Cashbox'))),
                  DropdownMenuItem(value: 'bank', child: Text(widget.ctrl.s.t('حساب بنكي', 'Bank Account'))),
                ],
                onChanged: (v) => setD(() => type = v ?? 'cashbox'),
              ),
              const SizedBox(height: 8),
              TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الاسم *', 'Name *'))),
              if (type == 'bank') ...[
                const SizedBox(height: 8),
                TextField(controller: bankCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم البنك', 'Bank Name'))),
              ],
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: widget.ctrl.currencies.any((c) => c.code == currency) ? currency : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('العملة', 'Currency')),
                items: widget.ctrl.currencies.map((c) => DropdownMenuItem(value: c.code, child: Text(c.code))).toList(),
                onChanged: (v) => setD(() => currency = v ?? 'YER'),
              ),
              const SizedBox(height: 8),
              TextField(controller: minCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('تنبيه انخفاض السيولة', 'Min Alert Balance'))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final d = await AsmDatabase.instance.db;
                await d.insert('cash_accounts', {
                  'company_id': widget.ctrl.activeCompanyId,
                  'branch_id': widget.ctrl.activeBranchId,
                  'name': nameCtrl.text.trim(),
                  'account_type': type,
                  'bank_name': bankCtrl.text.trim(),
                  'currency': currency,
                  'balance': 0,
                  'min_alert': double.tryParse(minCtrl.text.trim()) ?? 0,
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
    nameCtrl.dispose();
    bankCtrl.dispose();
    minCtrl.dispose();
    if (ok == true) _load();
  }

  Future<void> _addChequeDialog() async {
    final noCtrl = TextEditingController();
    final bankCtrl = TextEditingController();
    final partyCtrl = TextEditingController();
    final amtCtrl = TextEditingController();
    String dir = 'incoming';
    DateTime dueDt = DateTime.now().add(const Duration(days: 14));

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('تسجيل شيك جديد', 'New Cheque')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<String>(
                  value: dir,
                  items: [
                    DropdownMenuItem(value: 'incoming', child: Text(widget.ctrl.s.t('شيك وارد (من عميل)', 'Incoming (Receivable)'))),
                    DropdownMenuItem(value: 'outgoing', child: Text(widget.ctrl.s.t('شيك صادر (لمورد)', 'Outgoing (Payable)'))),
                  ],
                  onChanged: (v) => setD(() => dir = v ?? 'incoming'),
                ),
                const SizedBox(height: 8),
                TextField(controller: noCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('رقم الشيك *', 'Cheque No *'))),
                const SizedBox(height: 8),
                TextField(controller: bankCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('البنك', 'Bank Name'))),
                const SizedBox(height: 8),
                TextField(controller: partyCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم العميل / المورد', 'Party Name'))),
                const SizedBox(height: 8),
                TextField(controller: amtCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('المبلغ', 'Amount'))),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(widget.ctrl.s.t('تاريخ الاستحقاق', 'Due Date')),
                  subtitle: Text(AsmFormatters.date(dueDt)),
                  trailing: const Icon(Icons.calendar_today),
                  onTap: () async {
                    final picked = await showDatePicker(
                      context: ctx,
                      initialDate: dueDt,
                      firstDate: DateTime.now().subtract(const Duration(days: 30)),
                      lastDate: DateTime.now().add(const Duration(days: 730)),
                    );
                    if (picked != null) setD(() => dueDt = picked);
                  },
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                if (noCtrl.text.trim().isEmpty || amt <= 0) return;
                final d = await AsmDatabase.instance.db;
                await d.insert('cheques', {
                  'company_id': widget.ctrl.activeCompanyId,
                  'direction': dir,
                  'cheque_no': noCtrl.text.trim(),
                  'bank_name': bankCtrl.text.trim(),
                  'party_name': partyCtrl.text.trim(),
                  'amount': amt,
                  'currency': widget.ctrl.activeCurrency,
                  'due_date': AsmFormatters.date(dueDt),
                  'status': 'pending',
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
    noCtrl.dispose();
    bankCtrl.dispose();
    partyCtrl.dispose();
    amtCtrl.dispose();
    if (ok == true) _load();
  }

  Future<void> _transferDialog() async {
    if (_accounts.length < 2) return;
    int fromId = _accounts.first.id;
    int toId = _accounts[1].id;
    final amtCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('تحويل بين الصناديق والبنوك', 'Internal Cash/Bank Transfer')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                value: _accounts.any((a) => a.id == fromId) ? fromId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('من', 'From')),
                items: _accounts.map((a) => DropdownMenuItem(value: a.id, child: Text('${a.name} (${AsmFormatters.number(a.balance)})'))).toList(),
                onChanged: (v) => setD(() => fromId = v ?? fromId),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: _accounts.any((a) => a.id == toId) ? toId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('إلى', 'To')),
                items: _accounts.map((a) => DropdownMenuItem(value: a.id, child: Text('${a.name} (${AsmFormatters.number(a.balance)})'))).toList(),
                onChanged: (v) => setD(() => toId = v ?? toId),
              ),
              const SizedBox(height: 8),
              TextField(controller: amtCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('المبلغ', 'Amount'))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                try {
                  await AsmDatabase.instance.postVoucher(
                    companyId: widget.ctrl.activeCompanyId,
                    branchId: widget.ctrl.activeBranchId,
                    type: 'transfer',
                    cashAccountId: fromId,
                    targetCashAccountId: toId,
                    currency: widget.ctrl.activeCurrency,
                    exchangeRate: 1,
                    amount: double.tryParse(amtCtrl.text.trim()) ?? 0,
                    userName: widget.ctrl.activeUser?.name ?? 'User',
                  );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                }
              },
              child: Text(widget.ctrl.s.confirm),
            ),
          ],
        ),
      ),
    );
    amtCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.cash);
      await widget.ctrl.reloadAll();
      _load();
    }
  }

  Future<void> _bankReconcileDialog() async {
    if (_accounts.isEmpty) return;
    int bankId = (asmFirstOrNull(_accounts, (a) => a.accountType == 'bank') ?? _accounts.first).id;
    final csvCtrl = TextEditingController();
    final feeCtrl = TextEditingController(text: '0');
    final s = widget.ctrl.s;

    final result = await showDialog<({int matchedCount, int unmatchedCount, List<({String rawLine, double amount, bool matched, String matchInfo})> results})>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(s.t('التسوية البنكية الآلية (كشف البنك)', 'Auto Bank Reconciliation')),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    value: _accounts.any((a) => a.id == bankId) ? bankId : null,
                    decoration: InputDecoration(labelText: s.t('الحساب البنكي', 'Bank Account')),
                    items: _accounts.map((a) => DropdownMenuItem(value: a.id, child: Text(a.name))).toList(),
                    onChanged: (v) => setD(() => bankId = v ?? bankId),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () async {
                      widget.ctrl.tap();
                      final txt = await NativeHardwareService.pickTextFile();
                      if (txt != null && txt.trim().isNotEmpty) {
                        csvCtrl.text = txt;
                      }
                    },
                    icon: const Icon(Icons.file_open),
                    label: Text(s.t('استيراد ملف كشف البنك (CSV/TXT)', 'Pick Bank Statement File')),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: csvCtrl,
                    maxLines: 5,
                    decoration: InputDecoration(
                      labelText: s.t('أسطر كشف البنك', 'Bank Statement Lines'),
                      hintText: '2026-03-01, ايداع نقدي, 15000\n2026-03-02, حوالة مورد, 8200',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: feeCtrl,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    decoration: InputDecoration(labelText: s.t('عمولات / رسوم بنكية تخصم الآن', 'Bank Fees to Post')),
                  ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.cancel)),
            FilledButton(
              onPressed: () async {
                final res = await AsmDatabase.instance.reconcileBankStatement(
                  companyId: widget.ctrl.activeCompanyId,
                  branchId: widget.ctrl.activeBranchId,
                  cashAccountId: bankId,
                  rawCsvOrLines: csvCtrl.text.trim(),
                  bankFee: double.tryParse(feeCtrl.text.trim()) ?? 0,
                  userName: widget.ctrl.activeUser?.name ?? 'Accountant',
                );
                if (ctx.mounted) Navigator.pop(ctx, res);
              },
              child: Text(s.t('مطابقة وتسوية', 'Reconcile')),
            ),
          ],
        ),
      ),
    );
    csvCtrl.dispose();
    feeCtrl.dispose();
    if (result == null || !mounted) return;
    widget.ctrl.play(AsmSoundType.success);
    await widget.ctrl.reloadAll();
    _load();
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${s.t('نتيجة المطابقة', 'Reconciliation Result')}: ${result.matchedCount} ✓ / ${result.unmatchedCount} ⚠'),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: result.results
                  .map((r) => ListTile(
                        dense: true,
                        leading: Icon(r.matched ? Icons.check_circle : Icons.help_outline, color: r.matched ? Colors.green : Colors.orange),
                        title: Text(r.rawLine, maxLines: 1, overflow: TextOverflow.ellipsis),
                        subtitle: Text(r.matched ? r.matchInfo : s.t('غير مطابق بالدفتر', 'Unmatched')),
                        trailing: Text(AsmFormatters.number(r.amount)),
                      ))
                  .toList(),
            ),
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(s.close))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    return Column(
      children: [
        TabBar(
          controller: _tabCtrl,
          tabs: [
            Tab(text: s.t('الصناديق والسندات', 'Cashboxes & Vouchers')),
            Tab(text: s.t('الشيكات (${_cheques.length}) والورديات', 'Cheques & Shifts')),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(
                        onPressed: () async {
                          final ok = await showDialog<bool>(context: context, builder: (_) => AsmQuickVoucherDialog(ctrl: widget.ctrl, initialType: 'receipt'));
                          if (ok == true) _load();
                        },
                        icon: const Icon(Icons.south_west),
                        label: Text(s.t('سند قبض', 'Receipt')),
                      ),
                      FilledButton.icon(
                        onPressed: () async {
                          final ok = await showDialog<bool>(context: context, builder: (_) => AsmQuickVoucherDialog(ctrl: widget.ctrl, initialType: 'payment'));
                          if (ok == true) _load();
                        },
                        icon: const Icon(Icons.north_east),
                        label: Text(s.t('سند صرف', 'Payment')),
                      ),
                      OutlinedButton.icon(onPressed: _transferDialog, icon: const Icon(Icons.swap_horiz), label: Text(s.t('تحويل داخلي', 'Transfer'))),
                      OutlinedButton.icon(onPressed: _addCashAccountDialog, icon: const Icon(Icons.add_card), label: Text(s.t('صندوق/بنك جديد', 'New Account'))),
                      OutlinedButton.icon(onPressed: _bankReconcileDialog, icon: const Icon(Icons.fact_check_outlined), label: Text(s.t('التسوية البنكية', 'Reconcile Bank'))),
                      OutlinedButton.icon(
                        onPressed: () async {
                          if (_accounts.isEmpty) return;
                          final d = await AsmDatabase.instance.db;
                          final openShift = asmFirstOrNull(_shifts, (sh) => sh['status'] == 'open');
                          if (openShift == null) {
                            await d.insert('cash_shifts', {
                              'company_id': widget.ctrl.activeCompanyId,
                              'branch_id': widget.ctrl.activeBranchId,
                              'cash_account_id': _accounts.first.id,
                              'cashier_name': widget.ctrl.activeUser?.name ?? 'Cashier',
                              'opening_amount': _accounts.first.balance,
                              'expected_amount': _accounts.first.balance,
                              'status': 'open',
                              'opened_at': AsmFormatters.isoNow(),
                            });
                          } else {
                            await d.update(
                              'cash_shifts',
                              {
                                'counted_amount': _accounts.first.balance,
                                'expected_amount': _accounts.first.balance,
                                'variance': 0,
                                'status': 'closed',
                                'closed_at': AsmFormatters.isoNow(),
                              },
                              where: 'id = ?',
                              whereArgs: [openShift['id']],
                            );
                          }
                          _load();
                        },
                        icon: const Icon(Icons.point_of_sale),
                        label: Text(_shifts.any((sh) => sh['status'] == 'open') ? s.t('إغلاق وردية الكاشير', 'Close Shift') : s.t('فتح وردية الكاشير', 'Open Shift')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  ..._accounts.map((a) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Icon(a.accountType == 'bank' ? Icons.account_balance : Icons.savings),
                          title: Text(a.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(a.accountType == 'bank' ? a.bankName : s.t('صندوق نقدي', 'Cashbox')),
                          trailing: Text(AsmFormatters.money(a.balance, currency: a.currency, hide: widget.ctrl.hideBalances),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                        ),
                      )),
                  const SizedBox(height: 16),
                  Text(s.t('حركة السندات الأخيرة', 'Recent Vouchers'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  if (_vouchers.isEmpty)
                    Card(child: Padding(padding: const EdgeInsets.all(20), child: Center(child: Text(s.noData))))
                  else
                    ..._vouchers.map((v) => Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            title: Text('${v['voucher_no']} (${v['type']}) ${v['party_name'] ?? ''}'),
                            subtitle: Text('${v['category'] ?? ''} • ${'${v['created_at']}'.substring(0, 16)}'),
                            trailing: Text(AsmFormatters.money((v['amount'] as num).toDouble(), currency: '${v['currency']}', hide: widget.ctrl.hideBalances)),
                          ),
                        )),
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(s.t('حافظة الشيكات', 'Cheques Portfolio'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                      FilledButton.icon(onPressed: _addChequeDialog, icon: const Icon(Icons.add), label: Text(s.t('إضافة شيك', 'Add Cheque'))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  if (_cheques.isEmpty)
                    Card(child: Padding(padding: const EdgeInsets.all(20), child: Center(child: Text(s.noData))))
                  else
                    ..._cheques.map((ch) {
                      final pending = ch['status'] == 'pending';
                      final incoming = ch['direction'] == 'incoming';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            children: [
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: Icon(incoming ? Icons.south_west : Icons.north_east, color: incoming ? Colors.green : Colors.orange),
                                title: Text('${ch['cheque_no']} — ${ch['party_name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text('${ch['bank_name']} • ${s.t('الاستحقاق', 'Due')}: ${ch['due_date']} • ${ch['status']}'),
                                trailing: Text(AsmFormatters.money((ch['amount'] as num).toDouble(), currency: '${ch['currency']}'), style: const TextStyle(fontWeight: FontWeight.bold)),
                              ),
                              if (pending && _accounts.isNotEmpty)
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.end,
                                  children: [
                                    OutlinedButton(
                                      onPressed: () async {
                                        await AsmDatabase.instance.clearCheque(
                                          chequeId: (ch['id'] as num).toInt(),
                                          cashAccountId: _accounts.first.id,
                                          newStatus: 'bounced',
                                          userName: widget.ctrl.activeUser?.name ?? 'User',
                                        );
                                        _load();
                                      },
                                      child: Text(s.t('مرتجع', 'Bounced')),
                                    ),
                                    const SizedBox(width: 8),
                                    FilledButton(
                                      onPressed: () async {
                                        final bankAcc = asmFirstOrNull(_accounts, (a) => a.accountType == 'bank') ?? _accounts.first;
                                        await AsmDatabase.instance.clearCheque(
                                          chequeId: (ch['id'] as num).toInt(),
                                          cashAccountId: bankAcc.id,
                                          newStatus: 'cleared',
                                          userName: widget.ctrl.activeUser?.name ?? 'User',
                                        );
                                        await widget.ctrl.reloadAll();
                                        _load();
                                      },
                                      child: Text(incoming ? s.t('تحصيل الشيك', 'Clear') : s.t('صرف الشيك', 'Clear')),
                                    ),
                                  ],
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
                  const SizedBox(height: 18),
                  Text(s.t('سجل ورديات الكاشير (${_shifts.length})', 'Cashier Shifts'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  ..._shifts.map((sh) => Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          dense: true,
                          title: Text('${sh['cashier_name']} — ${sh['status']}'),
                          subtitle: Text('${'${sh['opened_at']}'.substring(0, 16)}'),
                          trailing: Text('${s.t('الافتتاحي', 'Open')}: ${AsmFormatters.number((sh['opening_amount'] as num).toDouble())}'),
                        ),
                      )),
                ],
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class CurrenciesExpensesScreen extends StatefulWidget {
  final AsmController ctrl;
  const CurrenciesExpensesScreen({super.key, required this.ctrl});

  @override
  State<CurrenciesExpensesScreen> createState() => _CurrenciesExpensesScreenState();
}

class _CurrenciesExpensesScreenState extends State<CurrenciesExpensesScreen> {
  List<Map<String, Object?>> _expenses = [];
  List<Map<String, Object?>> _budgets = [];
  List<Map<String, Object?>> _recurring = [];
  List<CashAccountModel> _cashAccounts = [];
  final _convCtrl = TextEditingController(text: '100');
  String _fromCur = 'USD';
  String _toCur = 'YER';

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _convCtrl.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final d = await AsmDatabase.instance.db;
    final cid = widget.ctrl.activeCompanyId;
    final exp = await d.query(
      'vouchers',
      where: "company_id = ? AND is_deleted = 0 AND type = 'expense'",
      whereArgs: [cid],
      orderBy: 'id DESC',
    );
    final bdg = await d.query('expense_budgets', where: 'company_id = ?', whereArgs: [cid]);
    final rec = await d.query('recurring_entries', where: 'company_id = ?', whereArgs: [cid], orderBy: 'next_due_date ASC');
    final cas = (await d.query('cash_accounts', where: 'company_id = ?', whereArgs: [cid])).map(CashAccountModel.fromMap).toList();
    if (mounted) {
      setState(() {
        _expenses = exp;
        _budgets = bdg;
        _recurring = rec;
        _cashAccounts = cas;
      });
    }
  }

  Future<void> _editRateDialog(CurrencyModel c) async {
    final buyCtrl = TextEditingController(text: c.buyRate.toString());
    final sellCtrl = TextEditingController(text: c.sellRate.toString());
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text('${widget.ctrl.s.t('تحديث سعر صرف', 'Update Rate')}: ${c.code}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: buyCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('سعر الشراء', 'Buy Rate'))),
            const SizedBox(height: 8),
            TextField(controller: sellCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('سعر البيع', 'Sell Rate'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              final b = double.tryParse(buyCtrl.text.trim()) ?? c.buyRate;
              final s = double.tryParse(sellCtrl.text.trim()) ?? c.sellRate;
              final avg = (b + s) / 2;
              final d = await AsmDatabase.instance.db;
              await d.update('currencies', {'buy_rate': b, 'sell_rate': s, 'avg_rate': avg}, where: 'code = ?', whereArgs: [c.code]);
              await d.insert('currency_rates_history', {
                'currency_code': c.code,
                'buy_rate': b,
                'sell_rate': s,
                'avg_rate': avg,
                'changed_by': widget.ctrl.activeUser?.name ?? 'User',
                'created_at': AsmFormatters.isoNow(),
              });
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    buyCtrl.dispose();
    sellCtrl.dispose();
    if (ok == true) widget.ctrl.reloadAll();
  }

  Future<void> _addBudgetDialog() async {
    final catCtrl = TextEditingController(text: 'إيجار');
    final limCtrl = TextEditingController(text: '100000');
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('تحديد سقف ميزانية مصروف', 'Set Expense Budget')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: catCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('البند / التصنيف', 'Category'))),
            const SizedBox(height: 8),
            TextField(controller: limCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('السقف الشهري', 'Monthly Limit'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              if (catCtrl.text.trim().isEmpty) return;
              final d = await AsmDatabase.instance.db;
              await d.rawInsert('''
                INSERT INTO expense_budgets (company_id, category, monthly_limit)
                VALUES (?, ?, ?)
                ON CONFLICT(company_id, category) DO UPDATE SET monthly_limit = ?
              ''', [
                widget.ctrl.activeCompanyId,
                catCtrl.text.trim(),
                double.tryParse(limCtrl.text.trim()) ?? 0,
                double.tryParse(limCtrl.text.trim()) ?? 0,
              ]);
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    catCtrl.dispose();
    limCtrl.dispose();
    if (ok == true) _load();
  }

  Future<void> _addRecurringDialog() async {
    if (_cashAccounts.isEmpty) return;
    final titleCtrl = TextEditingController();
    final catCtrl = TextEditingController(text: 'إيجار');
    final amtCtrl = TextEditingController();
    String freq = 'monthly';
    int cashId = _cashAccounts.first.id;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('مصروف دوري متكرر', 'New Recurring Expense')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('العنوان (مثال: إيجار المحل)', 'Title'))),
              const SizedBox(height: 8),
              TextField(controller: catCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('التصنيف', 'Category'))),
              const SizedBox(height: 8),
              TextField(controller: amtCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('المبلغ', 'Amount'))),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: freq,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('التكرار', 'Frequency')),
                items: [
                  DropdownMenuItem(value: 'daily', child: Text(widget.ctrl.s.t('يومي', 'Daily'))),
                  DropdownMenuItem(value: 'weekly', child: Text(widget.ctrl.s.t('أسبوعي', 'Weekly'))),
                  DropdownMenuItem(value: 'monthly', child: Text(widget.ctrl.s.t('شهري', 'Monthly'))),
                ],
                onChanged: (v) => setD(() => freq = v ?? 'monthly'),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: _cashAccounts.any((c) => c.id == cashId) ? cashId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('الصندوق الدافع', 'Cash Account')),
                items: _cashAccounts.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
                onChanged: (v) => setD(() => cashId = v ?? cashId),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                if (titleCtrl.text.trim().isEmpty || amt <= 0) return;
                final d = await AsmDatabase.instance.db;
                await d.insert('recurring_entries', {
                  'company_id': widget.ctrl.activeCompanyId,
                  'branch_id': widget.ctrl.activeBranchId,
                  'title': titleCtrl.text.trim(),
                  'voucher_type': 'expense',
                  'category': catCtrl.text.trim(),
                  'amount': amt,
                  'frequency': freq,
                  'next_due_date': AsmFormatters.date(DateTime.now()),
                  'cash_account_id': cashId,
                  'is_active': 1,
                });
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(widget.ctrl.s.save),
            ),
          ],
        ),
      ),
    );
    titleCtrl.dispose();
    catCtrl.dispose();
    amtCtrl.dispose();
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    final curList = widget.ctrl.currencies;
    final fromObj = asmFirstOrNull(curList, (c) => c.code == _fromCur) ?? (curList.isNotEmpty ? curList.first : null);
    final toObj = asmFirstOrNull(curList, (c) => c.code == _toCur) ?? (curList.isNotEmpty ? curList.first : null);
    final inputAmt = double.tryParse(_convCtrl.text.trim()) ?? 0;
    final converted = (fromObj != null && toObj != null && toObj.avgRate > 0)
        ? (inputAmt * fromObj.avgRate / toObj.avgRate)
        : 0.0;

    final monthPrefix = AsmFormatters.date(DateTime.now()).substring(0, 7);

    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        // Instant Currency Converter
        Card(
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t('محول العملات الفوري', 'Currency Converter'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: TextField(
                        controller: _convCtrl,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(labelText: s.t('المبلغ', 'Amount')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: curList.any((c) => c.code == _fromCur) ? _fromCur : null,
                        items: curList.map((c) => DropdownMenuItem(value: c.code, child: Text(c.code))).toList(),
                        onChanged: (v) => setState(() => _fromCur = v ?? _fromCur),
                      ),
                    ),
                    const Padding(padding: EdgeInsets.symmetric(horizontal: 6), child: Icon(Icons.arrow_forward)),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: curList.any((c) => c.code == _toCur) ? _toCur : null,
                        items: curList.map((c) => DropdownMenuItem(value: c.code, child: Text(c.code))).toList(),
                        onChanged: (v) => setState(() => _toCur = v ?? _toCur),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Text(
                  '= ${AsmFormatters.money(converted, currency: toObj?.code ?? '')}',
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold, color: Theme.of(context).colorScheme.primary),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 16),

        Text(s.t('العملات وأسعار الصرف', 'Currencies & Exchange Rates'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 8),
        ...curList.map((c) => Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                leading: CircleAvatar(child: Text(c.symbol)),
                title: Text('${c.code} — ${widget.ctrl.isAr ? c.nameAr : c.nameEn}'),
                subtitle: Text('${s.t('شراء', 'Buy')}: ${c.buyRate} | ${s.t('بيع', 'Sell')}: ${c.sellRate} | ${s.t('متوسط', 'Avg')}: ${c.avgRate}'),
                trailing: c.isBase
                    ? Chip(label: Text(s.t('أساسية', 'Base')))
                    : IconButton(icon: const Icon(Icons.edit), onPressed: () => _editRateDialog(c)),
              ),
            )),
        const SizedBox(height: 18),

        // Expense Budgets
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(s.t('ميزانيات المصروفات الشهرية', 'Expense Budgets'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            OutlinedButton.icon(onPressed: _addBudgetDialog, icon: const Icon(Icons.pie_chart_outline), label: Text(s.t('تحديد سقف', 'Set Limit'))),
          ],
        ),
        const SizedBox(height: 8),
        ..._budgets.map((b) {
          final cat = '${b['category']}';
          final limit = (b['monthly_limit'] as num).toDouble();
          final spent = _expenses
              .where((e) => '${e['category']}' == cat && '${e['created_at']}'.startsWith(monthPrefix))
              .fold(0.0, (a, e) => a + (e['amount'] as num).toDouble());
          final ratio = limit > 0 ? (spent / limit).clamp(0.0, 1.0) : 0.0;
          return Card(
            margin: const EdgeInsets.only(bottom: 8),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(cat, style: const TextStyle(fontWeight: FontWeight.bold)),
                      Text('${AsmFormatters.number(spent)} / ${AsmFormatters.number(limit)}',
                          style: TextStyle(color: spent > limit ? Colors.red : null, fontWeight: FontWeight.bold)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  LinearProgressIndicator(value: ratio, color: spent > limit ? Colors.red : null),
                ],
              ),
            ),
          );
        }),
        const SizedBox(height: 18),

        // Recurring Expenses
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(s.t('المصروفات الدورية الآلية (${_recurring.length})', 'Recurring Expenses'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            Wrap(
              spacing: 6,
              children: [
                OutlinedButton.icon(onPressed: _addRecurringDialog, icon: const Icon(Icons.repeat), label: Text(s.add)),
                FilledButton.tonalIcon(
                  onPressed: () async {
                    final cnt = await AsmDatabase.instance.executeDueRecurringEntries(
                      widget.ctrl.activeCompanyId,
                      widget.ctrl.activeBranchId,
                      widget.ctrl.activeUser?.name ?? 'System',
                    );
                    await widget.ctrl.reloadAll();
                    _load();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('تم تنفيذ $cnt قيد دوري مستحق', 'Executed $cnt due entries'))));
                    }
                  },
                  icon: const Icon(Icons.play_arrow),
                  label: Text(s.t('تشغيل المستحق', 'Run Due')),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        ..._recurring.map((r) => Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                leading: const Icon(Icons.autorenew),
                title: Text('${r['title']} (${r['frequency']})'),
                subtitle: Text('${r['category']} • ${s.t('الاستحقاق القادم', 'Next')}: ${r['next_due_date']}'),
                trailing: Text(AsmFormatters.money((r['amount'] as num).toDouble(), currency: widget.ctrl.activeCurrency)),
              ),
            )),
        const SizedBox(height: 18),

        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(s.t('المصروفات والإيرادات (${_expenses.length})', 'Expenses & Revenues'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
            Wrap(
              spacing: 6,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    if (_cashAccounts.isEmpty) return;
                    final titleCtrl = TextEditingController(text: 'إيراد متنوع');
                    final amtCtrl = TextEditingController();
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (_) => AlertDialog(
                        title: Text(s.t('تسجيل إيراد آخر (4100)', 'Record Other Revenue')),
                        content: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            TextField(controller: titleCtrl, decoration: InputDecoration(labelText: s.t('البيان', 'Description'))),
                            const SizedBox(height: 8),
                            TextField(controller: amtCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: s.t('المبلغ', 'Amount'))),
                          ],
                        ),
                        actions: [
                          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
                          FilledButton(
                            onPressed: () async {
                              final amt = double.tryParse(amtCtrl.text.trim()) ?? 0;
                              if (amt <= 0) return;
                              await AsmDatabase.instance.postVoucher(
                                companyId: widget.ctrl.activeCompanyId,
                                branchId: widget.ctrl.activeBranchId,
                                type: 'receipt',
                                partyId: null,
                                partyName: titleCtrl.text.trim(),
                                cashAccountId: _cashAccounts.first.id,
                                category: 'إيرادات أخرى',
                                currency: widget.ctrl.activeCurrency,
                                exchangeRate: 1,
                                amount: amt,
                                userName: widget.ctrl.activeUser?.name ?? 'User',
                                notes: titleCtrl.text.trim(),
                              );
                              if (mounted) Navigator.pop(context, true);
                            },
                            child: Text(s.confirm),
                          ),
                        ],
                      ),
                    );
                    titleCtrl.dispose();
                    amtCtrl.dispose();
                    if (ok == true) {
                      await widget.ctrl.reloadAll();
                      _load();
                    }
                  },
                  icon: const Icon(Icons.add_circle_outline),
                  label: Text(s.t('إيراد آخر', 'Revenue')),
                ),
                FilledButton.icon(
                  onPressed: () async {
                    final ok = await showDialog<bool>(context: context, builder: (_) => AsmQuickVoucherDialog(ctrl: widget.ctrl, initialType: 'expense'));
                    if (ok == true) _load();
                  },
                  icon: const Icon(Icons.add),
                  label: Text(s.t('تسجيل مصروف', 'Add Expense')),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_expenses.isEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(20), child: Center(child: Text(s.noData))))
        else
          ..._expenses.map((e) => Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  title: Text('${e['category']} (${e['voucher_no']})'),
                  subtitle: Text('${e['notes'] ?? ''} • ${'${e['created_at']}'.substring(0, 10)}'),
                  trailing: Text(AsmFormatters.money((e['amount'] as num).toDouble(), currency: '${e['currency']}', hide: widget.ctrl.hideBalances),
                      style: const TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
                ),
              )),
      ],
    );
  }
}
