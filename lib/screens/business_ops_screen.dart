import 'package:flutter/material.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';
import '../services/native_hardware_service.dart';
import '../services/sound_service.dart';
import '../state/asm_controller.dart';

class BusinessOpsScreen extends StatefulWidget {
  final AsmController ctrl;
  const BusinessOpsScreen({super.key, required this.ctrl});

  @override
  State<BusinessOpsScreen> createState() => _BusinessOpsScreenState();
}

class _BusinessOpsScreenState extends State<BusinessOpsScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  List<Map<String, Object?>> _employees = [];
  List<Map<String, Object?>> _assets = [];
  List<Map<String, Object?>> _projects = [];
  List<Map<String, Object?>> _tickets = [];
  List<Map<String, Object?>> _vanCustodies = [];
  List<Map<String, Object?>> _repVisits = [];
  List<Map<String, Object?>> _attendanceToday = [];
  List<CashAccountModel> _cashAccounts = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 5, vsync: this);
    _load();
  }

  Future<void> _load() async {
    final d = await AsmDatabase.instance.db;
    final cid = widget.ctrl.activeCompanyId;
    final today = AsmFormatters.date(DateTime.now());
    final emps = await d.query('employees', where: 'company_id = ? AND is_active = 1', whereArgs: [cid], orderBy: 'id DESC');
    final asts = await d.query('fixed_assets', where: 'company_id = ?', whereArgs: [cid], orderBy: 'id DESC');
    final projs = await d.query('projects', where: 'company_id = ?', whereArgs: [cid], orderBy: 'id DESC');
    final tks = await d.query('service_tickets', where: 'company_id = ?', whereArgs: [cid], orderBy: 'id DESC');
    final att = await d.query('attendance_logs', where: 'company_id = ? AND work_date = ?', whereArgs: [cid, today]);
    final vcs = await d.rawQuery('''
      SELECT vc.*, w.name AS warehouse_name, ca.balance AS current_van_cash
      FROM van_custodies vc
      LEFT JOIN warehouses w ON w.id = vc.warehouse_id
      LEFT JOIN cash_accounts ca ON ca.id = vc.cash_account_id
      WHERE vc.company_id = ?
      ORDER BY vc.id DESC
    ''', [cid]);
    final cas = (await d.query('cash_accounts', where: 'company_id = ?', whereArgs: [cid])).map(CashAccountModel.fromMap).toList();
    final visits = await d.query('rep_visits', where: 'company_id = ?', whereArgs: [cid], orderBy: 'id DESC', limit: 40);
    if (mounted) {
      setState(() {
        _employees = emps;
        _assets = asts;
        _projects = projs;
        _tickets = tks;
        _attendanceToday = att;
        _vanCustodies = vcs;
        _repVisits = visits;
        _cashAccounts = cas;
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _addEmployeeDialog() async {
    final nameCtrl = TextEditingController();
    final jobCtrl = TextEditingController();
    final salCtrl = TextEditingController();
    final allowCtrl = TextEditingController(text: '0');
    final commCtrl = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('إضافة موظف', 'Add Employee')),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الاسم *', 'Name *'))),
              const SizedBox(height: 8),
              TextField(controller: jobCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الوظيفة', 'Job Title'))),
              const SizedBox(height: 8),
              TextField(controller: salCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الراتب الأساسي', 'Base Salary'))),
              const SizedBox(height: 8),
              TextField(controller: allowCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('البدلات', 'Allowances'))),
              const SizedBox(height: 8),
              TextField(controller: commCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('نسبة العمولة %', 'Commission %'))),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final d = await AsmDatabase.instance.db;
              await d.insert('employees', {
                'company_id': widget.ctrl.activeCompanyId,
                'branch_id': widget.ctrl.activeBranchId,
                'emp_code': 'EMP-${DateTime.now().millisecondsSinceEpoch % 10000}',
                'name': nameCtrl.text.trim(),
                'job_title': jobCtrl.text.trim().isEmpty ? 'موظف' : jobCtrl.text.trim(),
                'base_salary': double.tryParse(salCtrl.text.trim()) ?? 0,
                'allowances': double.tryParse(allowCtrl.text.trim()) ?? 0,
                'commission_rate': double.tryParse(commCtrl.text.trim()) ?? 0,
                'created_at': AsmFormatters.isoNow(),
              });
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    jobCtrl.dispose();
    salCtrl.dispose();
    allowCtrl.dispose();
    commCtrl.dispose();
    if (ok == true) _load();
  }

  Future<void> _toggleAttendance(Map<String, Object?> emp) async {
    final d = await AsmDatabase.instance.db;
    final empId = (emp['id'] as num).toInt();
    final today = AsmFormatters.date(DateTime.now());
    final timeStr = AsmFormatters.isoNow().substring(11, 16);
    final existing = asmFirstOrNull(_attendanceToday, (a) => (a['employee_id'] as num).toInt() == empId);
    if (existing == null) {
      await d.insert('attendance_logs', {
        'company_id': widget.ctrl.activeCompanyId,
        'employee_id': empId,
        'employee_name': '${emp['name']}',
        'work_date': today,
        'check_in': timeStr,
        'status': 'present',
      });
    } else if ('${existing['check_out']}'.isEmpty) {
      await d.update('attendance_logs', {'check_out': timeStr}, where: 'id = ?', whereArgs: [existing['id']]);
    }
    _load();
  }

  Future<void> _employeeAdvanceDialog(Map<String, Object?> emp) async {
    if (_cashAccounts.isEmpty) return;
    final amtCtrl = TextEditingController();
    int cashId = _cashAccounts.first.id;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${widget.ctrl.s.t('صرف سلفة لـ', 'Cash Advance')}: ${emp['name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                value: _cashAccounts.any((c) => c.id == cashId) ? cashId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('الصندوق', 'Cashbox')),
                items: _cashAccounts.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
                onChanged: (v) => setD(() => cashId = v ?? cashId),
              ),
              const SizedBox(height: 8),
              TextField(controller: amtCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('مبلغ السلفة', 'Advance Amount'))),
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
                  type: 'expense',
                  cashAccountId: cashId,
                  employeeId: (emp['id'] as num).toInt(),
                  category: 'سلفة موظف',
                  currency: widget.ctrl.activeCurrency,
                  exchangeRate: 1,
                  amount: amt,
                  userName: widget.ctrl.activeUser?.name ?? 'HR',
                  notes: 'سلفة لـ ${emp['name']}',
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

  Future<void> _addAssetDialog() async {
    final nameCtrl = TextEditingController();
    final costCtrl = TextEditingController();
    final lifeCtrl = TextEditingController(text: '5');
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('تسجيل أصل ثابت', 'Add Fixed Asset')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم الأصل', 'Asset Name'))),
            const SizedBox(height: 8),
            TextField(controller: costCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('التكلفة', 'Cost'))),
            const SizedBox(height: 8),
            TextField(controller: lifeCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('العمر الإنتاجي (سنوات)', 'Useful Life (Years)'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final d = await AsmDatabase.instance.db;
              await d.insert('fixed_assets', {
                'company_id': widget.ctrl.activeCompanyId,
                'branch_id': widget.ctrl.activeBranchId,
                'asset_code': 'AST-${DateTime.now().millisecondsSinceEpoch % 10000}',
                'name': nameCtrl.text.trim(),
                'purchase_date': AsmFormatters.date(DateTime.now()),
                'cost': double.tryParse(costCtrl.text.trim()) ?? 0,
                'useful_life_years': int.tryParse(lifeCtrl.text.trim()) ?? 5,
              });
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    costCtrl.dispose();
    lifeCtrl.dispose();
    if (ok == true) _load();
  }

  Future<void> _addProjectDialog() async {
    final nameCtrl = TextEditingController();
    final clientCtrl = TextEditingController();
    final budgetCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('إنشاء مشروع', 'New Project')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم المشروع', 'Project Name'))),
            const SizedBox(height: 8),
            TextField(controller: clientCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('العميل', 'Client'))),
            const SizedBox(height: 8),
            TextField(controller: budgetCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الميزانية', 'Budget'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final d = await AsmDatabase.instance.db;
              await d.insert('projects', {
                'company_id': widget.ctrl.activeCompanyId,
                'branch_id': widget.ctrl.activeBranchId,
                'name': nameCtrl.text.trim(),
                'client_name': clientCtrl.text.trim(),
                'budget': double.tryParse(budgetCtrl.text.trim()) ?? 0,
                'created_at': AsmFormatters.isoNow(),
              });
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    clientCtrl.dispose();
    budgetCtrl.dispose();
    if (ok == true) _load();
  }

  Future<void> _addTicketDialog() async {
    final custCtrl = TextEditingController();
    final devCtrl = TextEditingController();
    final faultCtrl = TextEditingController();
    final costCtrl = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('تذكرة خدمة / صيانة', 'Service / Maintenance Ticket')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: custCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('العميل', 'Customer'))),
            const SizedBox(height: 8),
            TextField(controller: devCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الجهاز', 'Device'))),
            const SizedBox(height: 8),
            TextField(controller: faultCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('العطل', 'Fault'))),
            const SizedBox(height: 8),
            TextField(controller: costCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('التكلفة التقديرية', 'Est. Cost'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              if (custCtrl.text.trim().isEmpty) return;
              final d = await AsmDatabase.instance.db;
              await d.insert('service_tickets', {
                'company_id': widget.ctrl.activeCompanyId,
                'branch_id': widget.ctrl.activeBranchId,
                'ticket_no': 'SRV-${DateTime.now().millisecondsSinceEpoch % 10000}',
                'customer_name': custCtrl.text.trim(),
                'device_name': devCtrl.text.trim(),
                'fault_desc': faultCtrl.text.trim(),
                'estimated_cost': double.tryParse(costCtrl.text.trim()) ?? 0,
                'created_at': AsmFormatters.isoNow(),
              });
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    custCtrl.dispose();
    devCtrl.dispose();
    faultCtrl.dispose();
    costCtrl.dispose();
    if (ok == true) _load();
  }

  Future<void> _openVanCustodyDialog() async {
    final repCtrl = TextEditingController();
    final openCashCtrl = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('فتح عهدة مندوب مبيعات (Van Sales)', 'Open Rep Van Custody')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: repCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم المندوب *', 'Rep Name *'))),
            const SizedBox(height: 8),
            TextField(controller: openCashCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('عهدة نقدية افتتاحية', 'Opening Cash'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              final rep = repCtrl.text.trim();
              if (rep.isEmpty) return;
              final d = await AsmDatabase.instance.db;
              final now = AsmFormatters.isoNow();
              final openCash = double.tryParse(openCashCtrl.text.trim()) ?? 0;

              final whId = await d.insert('warehouses', {
                'company_id': widget.ctrl.activeCompanyId,
                'branch_id': widget.ctrl.activeBranchId,
                'name': 'سيارة المندوب: $rep',
                'location': 'توزيع ميداني',
                'is_main': 0,
                'created_at': now,
              });
              final caId = await d.insert('cash_accounts', {
                'company_id': widget.ctrl.activeCompanyId,
                'branch_id': widget.ctrl.activeBranchId,
                'name': 'عهدة المندوب: $rep',
                'account_type': 'cashbox',
                'currency': widget.ctrl.activeCurrency,
                'balance': openCash,
                'min_alert': 0,
                'created_at': now,
              });
              await d.insert('van_custodies', {
                'company_id': widget.ctrl.activeCompanyId,
                'branch_id': widget.ctrl.activeBranchId,
                'rep_name': rep,
                'warehouse_id': whId,
                'cash_account_id': caId,
                'opening_cash': openCash,
                'status': 'open',
                'opened_at': now,
              });
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    repCtrl.dispose();
    openCashCtrl.dispose();
    if (ok == true) {
      await widget.ctrl.reloadAll();
      _load();
    }
  }

  Future<void> _settleVanDialog(Map<String, Object?> vc) async {
    if (_cashAccounts.isEmpty) return;
    final expected = ((vc['current_van_cash'] as num?) ?? 0).toDouble();
    final handedCtrl = TextEditingController(text: expected.toStringAsFixed(2));
    int targetCashId = _cashAccounts.first.id;

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${widget.ctrl.s.t('تسوية عهدة المندوب', 'Settle Van Custody')}: ${vc['rep_name']}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('${widget.ctrl.s.t('النقد المتوقع حسب الصندوق', 'Expected Cash')}: ${AsmFormatters.money(expected, currency: widget.ctrl.activeCurrency)}'),
              const SizedBox(height: 10),
              TextField(controller: handedCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('المبلغ المسلم فعلياً', 'Cash Handed In'))),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: _cashAccounts.any((c) => c.id == targetCashId) ? targetCashId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('ترحيل إلى الصندوق الرئيسي', 'Deposit To')),
                items: _cashAccounts.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
                onChanged: (v) => setD(() => targetCashId = v ?? targetCashId),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                try {
                  await AsmDatabase.instance.settleVanCustody(
                    custodyId: (vc['id'] as num).toInt(),
                    cashHandedIn: double.tryParse(handedCtrl.text.trim()) ?? 0,
                    mainCashAccountId: targetCashId,
                    userName: widget.ctrl.activeUser?.name ?? 'Manager',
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
    handedCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.cash);
      await widget.ctrl.reloadAll();
      _load();
    }
  }

  Future<void> _logRepVisitDialog() async {
    final s = widget.ctrl.s;
    final repCtrl = TextEditingController(text: widget.ctrl.activeUser?.name ?? '');
    final custCtrl = TextEditingController();
    final notesCtrl = TextEditingController();
    String outcome = 'order_placed';
    String gps = await NativeHardwareService.getLastLocation() ?? '';

    if (!mounted) {
      repCtrl.dispose();
      custCtrl.dispose();
      notesCtrl.dispose();
      return;
    }

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(s.t('تسجيل زيارة مندوب + GPS', 'Log Rep Visit + GPS')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: repCtrl, decoration: InputDecoration(labelText: s.t('اسم المندوب', 'Rep Name'))),
                const SizedBox(height: 8),
                TextField(controller: custCtrl, decoration: InputDecoration(labelText: s.t('اسم العميل / المحل *', 'Customer / Shop *'))),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  value: outcome,
                  decoration: InputDecoration(labelText: s.t('نتيجة الزيارة', 'Outcome')),
                  items: [
                    DropdownMenuItem(value: 'order_placed', child: Text(s.t('تم البيع / طلب جديد', 'Order / Sale'))),
                    DropdownMenuItem(value: 'payment_collected', child: Text(s.t('تحصيل مبلغ', 'Payment Collected'))),
                    DropdownMenuItem(value: 'follow_up', child: Text(s.t('زيارة متابعة', 'Follow Up'))),
                    DropdownMenuItem(value: 'closed', child: Text(s.t('المحل مغلق', 'Shop Closed'))),
                  ],
                  onChanged: (v) => setD(() => outcome = v ?? 'order_placed'),
                ),
                const SizedBox(height: 8),
                TextField(controller: notesCtrl, decoration: InputDecoration(labelText: s.t('ملاحظات الزيارة', 'Notes'))),
                const SizedBox(height: 8),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.my_location, color: Colors.blue),
                  title: Text(gps.isEmpty ? s.t('إحداثيات GPS غير متاحة حالياً', 'GPS unavailable') : 'GPS: $gps', style: const TextStyle(fontSize: 12)),
                  trailing: TextButton(
                    onPressed: () async {
                      final loc = await NativeHardwareService.getLastLocation();
                      setD(() => gps = loc ?? gps);
                    },
                    child: Text(s.t('تحديث', 'Refresh')),
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(s.cancel)),
            FilledButton(
              onPressed: () async {
                if (custCtrl.text.trim().isEmpty) return;
                await AsmDatabase.instance.logRepVisit(
                  companyId: widget.ctrl.activeCompanyId,
                  repName: repCtrl.text.trim(),
                  partyName: custCtrl.text.trim(),
                  outcome: outcome,
                  notes: notesCtrl.text.trim(),
                  locationCoords: gps,
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(s.save),
            ),
          ],
        ),
      ),
    );
    repCtrl.dispose();
    custCtrl.dispose();
    notesCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      _load();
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
            Tab(text: s.t('الموظفون والرواتب', 'HR & Payroll')),
            Tab(text: s.t('عهدة المندوبين (Van Sales)', 'Van Sales')),
            Tab(text: s.t('الأصول والإهلاك', 'Fixed Assets')),
            Tab(text: s.t('المشاريع', 'Projects')),
            Tab(text: s.t('الصيانة والخدمات', 'Service Center')),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(onPressed: _addEmployeeDialog, icon: const Icon(Icons.person_add), label: Text(s.t('إضافة موظف', 'Add Employee'))),
                      OutlinedButton.icon(
                        onPressed: () async {
                          if (_cashAccounts.isEmpty) return;
                          try {
                            final monthKey = AsmFormatters.date(DateTime.now()).substring(0, 7);
                            await AsmDatabase.instance.runMonthlyPayroll(
                              companyId: widget.ctrl.activeCompanyId,
                              branchId: widget.ctrl.activeBranchId,
                              monthKey: monthKey,
                              cashAccountId: _cashAccounts.first.id,
                              userName: widget.ctrl.activeUser?.name ?? 'HR',
                            );
                            await widget.ctrl.reloadAll();
                            _load();
                            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('تم صرف مسير الرواتب لشهر $monthKey', 'Payroll posted for $monthKey'))));
                          } catch (e) {
                            if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                          }
                        },
                        icon: const Icon(Icons.payments),
                        label: Text(s.t('صرف مسير رواتب الشهر', 'Run Monthly Payroll')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_employees.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.noData))),
                  ..._employees.map((e) {
                    final empId = (e['id'] as num).toInt();
                    final att = asmFirstOrNull(_attendanceToday, (a) => (a['employee_id'] as num).toInt() == empId);
                    final checkedIn = att != null;
                    final checkedOut = att != null && '${att['check_out']}'.isNotEmpty;
                    final comm = ((e['commission_rate'] as num?) ?? 0).toDouble();
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text('${e['name']} (${e['job_title']})', style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text(
                          '${e['emp_code']} • ${s.t('سلفة', 'Adv')}: ${e['advances_balance']}'
                          '${comm > 0 ? " • ${s.t('عمولة', 'Comm')}: $comm%" : ""}'
                          '${att != null ? "\n🕒 ${att['check_in']} ${checkedOut ? "-> ${att['check_out']}" : ""}" : ""}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(
                                !checkedIn
                                    ? s.t('حضور', 'In')
                                    : (!checkedOut ? s.t('انصراف', 'Out') : s.t('مكتمل ✓', 'Done')),
                                style: const TextStyle(fontSize: 11),
                              ),
                              onPressed: checkedOut ? null : () => _toggleAttendance(e),
                            ),
                            IconButton(
                              tooltip: s.t('صرف سلفة', 'Advance'),
                              icon: const Icon(Icons.request_quote_outlined),
                              onPressed: () => _employeeAdvanceDialog(e),
                            ),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.icon(onPressed: _openVanCustodyDialog, icon: const Icon(Icons.local_shipping), label: Text(s.t('فتح عهدة سيارة لمندوب', 'Open Van Custody'))),
                      FilledButton.tonalIcon(onPressed: _logRepVisitDialog, icon: const Icon(Icons.pin_drop), label: Text(s.t('تسجيل زيارة + GPS', 'Log Visit + GPS'))),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_vanCustodies.isEmpty)
                    Center(child: Padding(padding: const EdgeInsets.all(16), child: Text(s.noData)))
                  else
                    ..._vanCustodies.map((vc) {
                      final open = vc['status'] == 'open';
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: Icon(Icons.directions_car, color: open ? Colors.blue : Colors.green),
                          title: Text('${vc['rep_name']} — ${vc['warehouse_name'] ?? ''}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(open
                              ? '${s.t('النقد في عهدته', 'Van Cash')}: ${AsmFormatters.number(((vc['current_van_cash'] as num?) ?? 0).toDouble())}'
                              : '${s.t('تمت التسوية • المسلم', 'Settled • Handed')}: ${vc['collected_cash']} | ${s.t('الفرق', 'Var')}: ${vc['variance']}'),
                          trailing: open
                              ? FilledButton(onPressed: () => _settleVanDialog(vc), child: Text(s.t('تسوية وجرد', 'Settle')))
                              : Chip(label: Text(s.t('مسواة', 'Settled'))),
                        ),
                      );
                    }),
                  if (_repVisits.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(s.t('سجل زيارات المندوبين وخط السير (${_repVisits.length})', 'Field Rep Visits'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    ..._repVisits.map((v) => Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            leading: const Icon(Icons.location_on_outlined, color: Colors.indigo),
                            title: Text('${v['party_name']} (${v['rep_name']})'),
                            subtitle: Text('${v['outcome']} • ${v['notes']} ${'${v['location_coords'] ?? ''}'.isNotEmpty ? "\n📍 ${v['location_coords']}" : ""}'),
                            trailing: Text('${v['visited_at']}'.substring(11, 16)),
                          ),
                        )),
                  ],
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(onPressed: _addAssetDialog, icon: const Icon(Icons.add), label: Text(s.t('إضافة أصل', 'Add Asset'))),
                  ),
                  const SizedBox(height: 12),
                  if (_assets.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.noData))),
                  ..._assets.map((a) {
                    final cost = (a['cost'] as num).toDouble();
                    final accum = (a['accumulated_depreciation'] as num).toDouble();
                    final curVal = cost - accum;
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text('${a['name']} (${a['asset_code']})', style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('${s.t('القيمة الحالية', 'Book Value')}: ${AsmFormatters.money(curVal, currency: widget.ctrl.activeCurrency)} | ${s.t('الإهلاك', 'Accum Dep')}: ${AsmFormatters.number(accum)}'),
                        trailing: OutlinedButton(
                          onPressed: () async {
                            try {
                              await AsmDatabase.instance.postAssetDepreciation(
                                assetId: (a['id'] as num).toInt(),
                                userName: widget.ctrl.activeUser?.name ?? 'Accountant',
                              );
                              _load();
                              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('تم قيد الإهلاك الشهري', 'Monthly depreciation posted'))));
                            } catch (e) {
                              if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                            }
                          },
                          child: Text(s.t('قيد إهلاك', 'Depreciate')),
                        ),
                      ),
                    );
                  }),
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(onPressed: _addProjectDialog, icon: const Icon(Icons.add), label: Text(s.t('مشروع جديد', 'New Project'))),
                  ),
                  const SizedBox(height: 12),
                  if (_projects.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.noData))),
                  ..._projects.map((p) {
                    final pct = (p['completion_percent'] as num).toDouble();
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text('${p['name']} — ${p['client_name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('${s.t('الميزانية', 'Budget')}: ${p['budget']} | ${s.t('الفعلي', 'Actual')}: ${p['actual_cost']}'),
                        trailing: ActionChip(
                          label: Text('${pct.round()}% (+25%)'),
                          onPressed: () async {
                            final next = (pct + 25).clamp(0, 100).toDouble();
                            final d = await AsmDatabase.instance.db;
                            await d.update(
                              'projects',
                              {'completion_percent': next, 'status': next >= 100 ? 'completed' : 'active'},
                              where: 'id = ?',
                              whereArgs: [p['id']],
                            );
                            _load();
                          },
                        ),
                      ),
                    );
                  }),
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(onPressed: _addTicketDialog, icon: const Icon(Icons.build), label: Text(s.t('تذكرة صيانة', 'New Ticket'))),
                  ),
                  const SizedBox(height: 12),
                  if (_tickets.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.noData))),
                  ..._tickets.map((t) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text('${t['ticket_no']} — ${t['device_name']} (${t['customer_name']})'),
                          subtitle: Text('${t['fault_desc']} • ${s.t('التكلفة', 'Est')}: ${t['estimated_cost']}'),
                          trailing: ActionChip(
                            label: Text('${t['status']}'),
                            onPressed: () async {
                              final cur = '${t['status']}';
                              final next = cur == 'open'
                                  ? 'in_progress'
                                  : cur == 'in_progress'
                                      ? 'completed'
                                      : 'delivered';
                              final d = await AsmDatabase.instance.db;
                              await d.update('service_tickets', {'status': next}, where: 'id = ?', whereArgs: [t['id']]);
                              _load();
                            },
                          ),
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

class ManufacturingCrmScreen extends StatefulWidget {
  final AsmController ctrl;
  const ManufacturingCrmScreen({super.key, required this.ctrl});

  @override
  State<ManufacturingCrmScreen> createState() => _ManufacturingCrmScreenState();
}

class _ManufacturingCrmScreenState extends State<ManufacturingCrmScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  List<ProductModel> _products = [];
  List<Map<String, Object?>> _orders = [];
  List<Map<String, Object?>> _leads = [];
  List<Map<String, Object?>> _coupons = [];

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 3, vsync: this);
    _load();
  }

  Future<void> _load() async {
    final d = await AsmDatabase.instance.db;
    final prods = await AsmDatabase.instance.getProducts(widget.ctrl.activeCompanyId);
    final ords = await d.query('production_orders', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'id DESC');
    final lds = await d.query('crm_leads', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'id DESC');
    final cps = await d.query('coupons', orderBy: 'id DESC');
    if (mounted) {
      setState(() {
        _products = prods;
        _orders = ords;
        _leads = lds;
        _coupons = cps;
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    super.dispose();
  }

  Future<void> _bomDialog() async {
    if (_products.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('يتطلب منتجين على الأقل (تام وخام)', 'Requires at least 2 products'))));
      return;
    }
    int finishedId = _products.first.id;
    int rawId = _products[1].id;
    final qtyCtrl = TextEditingController(text: '1');

    Future<List<Map<String, Object?>>> fetchBom() async {
      final d = await AsmDatabase.instance.db;
      return d.rawQuery('''
        SELECT b.*, p.name AS raw_name
        FROM bom_items b
        JOIN products p ON p.id = b.raw_product_id
        WHERE b.finished_product_id = ?
      ''', [finishedId]);
    }

    var bomList = await fetchBom();
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('مكونات التصنيع BOM', 'Bill of Materials (BOM)')),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<int>(
                    value: _products.any((p) => p.id == finishedId) ? finishedId : null,
                    decoration: InputDecoration(labelText: widget.ctrl.s.t('المنتج النهائي', 'Finished Product')),
                    items: _products.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))).toList(),
                    onChanged: (v) async {
                      if (v == null) return;
                      finishedId = v;
                      bomList = await fetchBom();
                      setD(() {});
                    },
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<int>(
                    value: _products.any((p) => p.id == rawId) ? rawId : null,
                    decoration: InputDecoration(labelText: widget.ctrl.s.t('المادة الخام المستهلكة', 'Raw Material')),
                    items: _products.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))).toList(),
                    onChanged: (v) => setD(() => rawId = v ?? rawId),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: qtyCtrl,
                          keyboardType: const TextInputType.numberWithOptions(decimal: true),
                          decoration: InputDecoration(labelText: widget.ctrl.s.t('الكمية لكل وحدة تامة', 'Qty Per Unit')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () async {
                          final q = double.tryParse(qtyCtrl.text.trim()) ?? 0;
                          if (q <= 0 || rawId == finishedId) return;
                          final d = await AsmDatabase.instance.db;
                          await d.insert('bom_items', {
                            'finished_product_id': finishedId,
                            'raw_product_id': rawId,
                            'qty_required': q,
                          });
                          bomList = await fetchBom();
                          setD(() {});
                        },
                        icon: const Icon(Icons.add),
                        label: Text(widget.ctrl.s.add),
                      ),
                    ],
                  ),
                  const Divider(height: 18),
                  if (bomList.isEmpty)
                    Text(widget.ctrl.s.noData)
                  else
                    ...bomList.map((b) => ListTile(
                          dense: true,
                          title: Text('${b['raw_name']}'),
                          subtitle: Text('${widget.ctrl.s.t('الكمية المطلوبة', 'Required')}: ${b['qty_required']}'),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            onPressed: () async {
                              final d = await AsmDatabase.instance.db;
                              await d.delete('bom_items', where: 'id = ?', whereArgs: [b['id']]);
                              bomList = await fetchBom();
                              setD(() {});
                            },
                          ),
                        )),
                ],
              ),
            ),
          ),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: Text(widget.ctrl.s.close))],
        ),
      ),
    );
    qtyCtrl.dispose();
  }

  Future<void> _newProductionOrderDialog() async {
    if (_products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('أضف منتجات أولاً', 'Add products first'))));
      return;
    }
    int finishedId = _products.first.id;
    final qtyCtrl = TextEditingController(text: '10');
    final laborCtrl = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('أمر إنتاج جديد', 'New Production Order')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                value: _products.any((p) => p.id == finishedId) ? finishedId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('المنتج النهائي', 'Finished Product')),
                items: _products.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))).toList(),
                onChanged: (v) => setD(() => finishedId = v ?? finishedId),
              ),
              const SizedBox(height: 8),
              TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الكمية المخططة', 'Planned Qty'))),
              const SizedBox(height: 8),
              TextField(controller: laborCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('تكلفة العمالة والتشغيل', 'Labor & Overhead'))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                final d = await AsmDatabase.instance.db;
                final prod = _products.firstWhere((e) => e.id == finishedId);
                await d.insert('production_orders', {
                  'company_id': widget.ctrl.activeCompanyId,
                  'branch_id': widget.ctrl.activeBranchId,
                  'order_no': 'PRD-${DateTime.now().millisecondsSinceEpoch % 10000}',
                  'finished_product_id': finishedId,
                  'finished_product_name': prod.name,
                  'qty_planned': double.tryParse(qtyCtrl.text.trim()) ?? 1,
                  'labor_cost': double.tryParse(laborCtrl.text.trim()) ?? 0,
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
    qtyCtrl.dispose();
    laborCtrl.dispose();
    if (ok == true) _load();
  }

  Future<void> _newLeadDialog() async {
    final nameCtrl = TextEditingController();
    final phoneCtrl = TextEditingController();
    final valCtrl = TextEditingController(text: '0');
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('فرصة بيع جديدة (CRM Lead)', 'New Sales Lead')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم العميل المحتمل', 'Lead Name'))),
            const SizedBox(height: 8),
            TextField(controller: phoneCtrl, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: widget.ctrl.s.t('الهاتف', 'Phone'))),
            const SizedBox(height: 8),
            TextField(controller: valCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('قيمة الفرصة المتوقعة', 'Expected Value'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final d = await AsmDatabase.instance.db;
              await d.insert('crm_leads', {
                'company_id': widget.ctrl.activeCompanyId,
                'name': nameCtrl.text.trim(),
                'phone': phoneCtrl.text.trim(),
                'expected_value': double.tryParse(valCtrl.text.trim()) ?? 0,
                'created_at': AsmFormatters.isoNow(),
              });
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    valCtrl.dispose();
    if (ok == true) _load();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    return Column(
      children: [
        TabBar(
          controller: _tabCtrl,
          tabs: [
            Tab(text: s.t('التصنيع والجودة', 'Manufacturing & QA')),
            Tab(text: s.t('فرص البيع CRM', 'CRM Pipeline')),
            Tab(text: s.t('العروض والكوبونات', 'Offers & Coupons')),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(onPressed: _newProductionOrderDialog, icon: const Icon(Icons.factory), label: Text(s.t('أمر إنتاج جديد', 'New Order'))),
                      OutlinedButton.icon(onPressed: _bomDialog, icon: const Icon(Icons.account_tree_outlined), label: Text(s.t('مكونات التصنيع BOM', 'BOM Builder'))),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (_orders.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.noData))),
                  ..._orders.map((o) {
                    final done = o['status'] == 'completed';
                    return Card(
                      margin: const EdgeInsets.only(bottom: 8),
                      child: ListTile(
                        title: Text('${o['order_no']} — ${o['finished_product_name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                        subtitle: Text('${s.t('الكمية', 'Qty')}: ${o['qty_planned']} | ${s.t('الجودة', 'QA')}: ${o['quality_status']} ${done ? "| ${s.t('التكلفة', 'Cost')}: ${o['total_cost']}" : ""}'),
                        trailing: done
                            ? Chip(label: Text(s.t('مكتمل', 'Done')), backgroundColor: Colors.green.withOpacity(0.2))
                            : FilledButton(
                                onPressed: () async {
                                  final wasteCtrl = TextEditingController(text: '0');
                                  final go = await showDialog<bool>(
                                    context: context,
                                    builder: (_) => AlertDialog(
                                      title: Text(s.t('إتمام الإنتاج وفحص الجودة', 'Complete Production & QA')),
                                      content: TextField(controller: wasteCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: s.t('الكمية التالفة / الفاقد', 'Waste Qty'))),
                                      actions: [
                                        TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
                                        FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(s.confirm)),
                                      ],
                                    ),
                                  );
                                  final wq = double.tryParse(wasteCtrl.text.trim()) ?? 0;
                                  wasteCtrl.dispose();
                                  if (go != true) return;
                                  final d = await AsmDatabase.instance.db;
                                  final whs = await d.query('warehouses', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId]);
                                  if (whs.isEmpty) return;
                                  try {
                                    await AsmDatabase.instance.completeProductionOrder(
                                      orderId: (o['id'] as num).toInt(),
                                      warehouseId: (whs.first['id'] as num).toInt(),
                                      wasteQty: wq,
                                      userName: widget.ctrl.activeUser?.name ?? 'Prod',
                                    );
                                    await widget.ctrl.reloadAll();
                                    _load();
                                  } catch (e) {
                                    if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                                  }
                                },
                                child: Text(s.t('إتمام الإنتاج', 'Complete')),
                              ),
                      ),
                    );
                  }),
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(onPressed: _newLeadDialog, icon: const Icon(Icons.person_add_alt_1), label: Text(s.t('فرصة جديدة', 'New Lead'))),
                  ),
                  const SizedBox(height: 12),
                  if (_leads.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.noData))),
                  ..._leads.map((l) => Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          title: Text('${l['name']} (${l['stage']})', style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text('${l['phone']} • ${s.t('القيمة', 'Val')}: ${l['expected_value']}'),
                          trailing: l['stage'] == 'won'
                              ? Chip(label: Text(s.t('تم التحويل لعميل', 'Converted')))
                              : Wrap(
                                  spacing: 6,
                                  children: [
                                    ActionChip(
                                      label: Text(s.t('تقدم', 'Next Stage')),
                                      onPressed: () async {
                                        final cur = '${l['stage']}';
                                        final next = cur == 'new'
                                            ? 'qualified'
                                            : cur == 'qualified'
                                                ? 'proposal'
                                                : 'lost';
                                        final d = await AsmDatabase.instance.db;
                                        await d.update('crm_leads', {'stage': next}, where: 'id = ?', whereArgs: [l['id']]);
                                        _load();
                                      },
                                    ),
                                    OutlinedButton(
                                      onPressed: () async {
                                        final d = await AsmDatabase.instance.db;
                                        await d.insert('parties', {
                                          'company_id': widget.ctrl.activeCompanyId,
                                          'branch_id': widget.ctrl.activeBranchId,
                                          'type': 'customer',
                                          'code': 'C-${DateTime.now().millisecondsSinceEpoch % 10000}',
                                          'name': l['name'],
                                          'phone': l['phone'],
                                          'whatsapp': l['phone'],
                                          'currency': widget.ctrl.activeCurrency,
                                          'created_at': AsmFormatters.isoNow(),
                                        });
                                        await d.update('crm_leads', {'stage': 'won'}, where: 'id = ?', whereArgs: [l['id']]);
                                        await widget.ctrl.reloadAll();
                                        _load();
                                      },
                                      child: Text(s.t('تحويل لعميل', 'Convert')),
                                    ),
                                  ],
                                ),
                        ),
                      )),
                ],
              ),
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: FilledButton.icon(
                      onPressed: () async {
                        final codeCtrl = TextEditingController();
                        final pctCtrl = TextEditingController(text: '10');
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (_) => AlertDialog(
                            title: Text(s.t('إضافة كوبون خصم', 'Add Coupon')),
                            content: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                TextField(controller: codeCtrl, decoration: InputDecoration(labelText: s.t('كود الكوبون', 'Coupon Code'))),
                                const SizedBox(height: 8),
                                TextField(controller: pctCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: s.t('نسبة الخصم %', 'Discount %'))),
                              ],
                            ),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(context, false), child: Text(s.cancel)),
                              FilledButton(
                                onPressed: () async {
                                  if (codeCtrl.text.trim().isEmpty) return;
                                  final d = await AsmDatabase.instance.db;
                                  await d.insert('coupons', {
                                    'code': codeCtrl.text.trim().toUpperCase(),
                                    'discount_percent': double.tryParse(pctCtrl.text.trim()) ?? 10,
                                  });
                                  if (mounted) Navigator.pop(context, true);
                                },
                                child: Text(s.save),
                              ),
                            ],
                          ),
                        );
                        codeCtrl.dispose();
                        pctCtrl.dispose();
                        if (ok == true) _load();
                      },
                      icon: const Icon(Icons.local_offer),
                      label: Text(s.t('كوبون جديد', 'New Coupon')),
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (_coupons.isEmpty) Center(child: Padding(padding: const EdgeInsets.all(24), child: Text(s.noData))),
                  ..._coupons.map((c) => Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: ListTile(
                          leading: const Icon(Icons.confirmation_number),
                          title: Text('${c['code']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          trailing: Text('${c['discount_percent']}%'),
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
