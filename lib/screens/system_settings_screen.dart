import 'dart:io';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import '../core/theme/asm_theme.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';
import '../services/cloud_ecommerce_service.dart';
import '../services/lan_sync_service.dart';
import '../services/native_hardware_service.dart';
import '../services/pdf_service.dart';
import '../services/sound_service.dart';
import '../state/asm_controller.dart';

class SettingsModulesScreen extends StatefulWidget {
  final AsmController ctrl;
  const SettingsModulesScreen({super.key, required this.ctrl});

  @override
  State<SettingsModulesScreen> createState() => _SettingsModulesScreenState();
}

class _SettingsModulesScreenState extends State<SettingsModulesScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final _hostIpCtrl = TextEditingController();
  final _pairCodeCtrl = TextEditingController();
  late TextEditingController _cloudUrlCtrl;
  late TextEditingController _cloudTokenCtrl;
  late TextEditingController _storeUrlCtrl;
  late TextEditingController _storeKeyCtrl;
  late TextEditingController _prefixCtrl;
  List<Map<String, Object?>> _linkedDevices = [];
  List<({String name, String address})> _printers = [];
  bool _lanBusy = false;
  bool _cloudBusy = false;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 6, vsync: this);
    _cloudUrlCtrl = TextEditingController(text: widget.ctrl.cloudSyncUrl);
    _cloudTokenCtrl = TextEditingController(text: widget.ctrl.cloudApiToken);
    _storeUrlCtrl = TextEditingController(text: widget.ctrl.storeUrl);
    _storeKeyCtrl = TextEditingController(text: widget.ctrl.storeApiKey);
    _prefixCtrl = TextEditingController(text: widget.ctrl.invoicePrefix);
    _loadDevices();
  }

  Future<void> _loadDevices() async {
    final d = await AsmDatabase.instance.db;
    final rows = await d.query('linked_devices', orderBy: 'id DESC', limit: 30);
    if (mounted) setState(() => _linkedDevices = rows);
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _hostIpCtrl.dispose();
    _pairCodeCtrl.dispose();
    _cloudUrlCtrl.dispose();
    _cloudTokenCtrl.dispose();
    _storeUrlCtrl.dispose();
    _storeKeyCtrl.dispose();
    _prefixCtrl.dispose();
    super.dispose();
  }

  Future<void> _editCompanyDialog() async {
    final comp = widget.ctrl.activeCompany;
    if (comp == null) return;
    final nameCtrl = TextEditingController(text: comp.name);
    final phoneCtrl = TextEditingController(text: comp.phone);
    final taxCtrl = TextEditingController(text: comp.taxNumber);
    final addrCtrl = TextEditingController(text: comp.address);

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('إعدادات الشركة الحالية', 'Edit Company')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم الشركة', 'Company Name'))),
            const SizedBox(height: 8),
            TextField(controller: phoneCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الهاتف', 'Phone'))),
            const SizedBox(height: 8),
            TextField(controller: taxCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الرقم الضريبي', 'Tax Number'))),
            const SizedBox(height: 8),
            TextField(controller: addrCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('العنوان', 'Address'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              final d = await AsmDatabase.instance.db;
              await d.update(
                'companies',
                {
                  'name': nameCtrl.text.trim(),
                  'phone': phoneCtrl.text.trim(),
                  'tax_number': taxCtrl.text.trim(),
                  'address': addrCtrl.text.trim(),
                },
                where: 'id = ?',
                whereArgs: [comp.id],
              );
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    phoneCtrl.dispose();
    taxCtrl.dispose();
    addrCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      widget.ctrl.reloadAll();
    }
  }

  Future<void> _addCompanyDialog() async {
    final nameCtrl = TextEditingController();
    final taxCtrl = TextEditingController();
    String cur = widget.ctrl.activeCurrency;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('إنشاء شركة جديدة مستقلة', 'Create New Company')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم الشركة *', 'Company Name *'))),
              const SizedBox(height: 8),
              TextField(controller: taxCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الرقم الضريبي', 'Tax Number'))),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: widget.ctrl.currencies.any((c) => c.code == cur) ? cur : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('العملة الأساسية', 'Base Currency')),
                items: widget.ctrl.currencies.map((c) => DropdownMenuItem(value: c.code, child: Text(c.code))).toList(),
                onChanged: (v) => setD(() => cur = v ?? 'YER'),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final newCompId = await AsmDatabase.instance.createCompanyWithDefaults(
                  name: nameCtrl.text.trim(),
                  baseCurrency: cur,
                  taxNumber: taxCtrl.text.trim(),
                );
                await widget.ctrl.switchContext(companyId: newCompId);
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(widget.ctrl.s.save),
            ),
          ],
        ),
      ),
    );
    nameCtrl.dispose();
    taxCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      widget.ctrl.reloadAll();
    }
  }

  Future<void> _addBranchDialog() async {
    final nameCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('إضافة فرع جديد', 'Add Branch')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم الفرع *', 'Branch Name *'))),
            const SizedBox(height: 8),
            TextField(controller: addrCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('العنوان', 'Address'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final d = await AsmDatabase.instance.db;
              await d.insert('branches', {
                'company_id': widget.ctrl.activeCompanyId,
                'name': nameCtrl.text.trim(),
                'address': addrCtrl.text.trim(),
                'is_main': 0,
                'is_active': 1,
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
    addrCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      widget.ctrl.reloadAll();
    }
  }

  Future<void> _addUserDialog() async {
    final nameCtrl = TextEditingController();
    UserRole role = UserRole.sales;
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('إضافة مستخدم وصلاحية', 'Add User & Role')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم المستخدم', 'Username'))),
              const SizedBox(height: 10),
              DropdownButtonFormField<UserRole>(
                value: role,
                items: UserRole.values.map((r) => DropdownMenuItem(value: r, child: Text(r.label(widget.ctrl.isAr)))).toList(),
                onChanged: (v) => setD(() => role = v ?? UserRole.sales),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                if (nameCtrl.text.trim().isEmpty) return;
                final d = await AsmDatabase.instance.db;
                await d.insert('users', {
                  'company_id': widget.ctrl.activeCompanyId,
                  'branch_id': widget.ctrl.activeBranchId,
                  'name': nameCtrl.text.trim(),
                  'role': role.code,
                  'can_delete': role == UserRole.owner || role == UserRole.manager ? 1 : 0,
                  'can_close_period': role == UserRole.owner || role == UserRole.accountant ? 1 : 0,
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
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      widget.ctrl.reloadAll();
    }
  }

  Future<void> _exportBackup() async {
    final keyCtrl = TextEditingController();
    final key = await showDialog<String>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('تشفير النسخة الاحتياطية', 'Encrypt Backup')),
        content: TextField(
          controller: keyCtrl,
          obscureText: true,
          decoration: InputDecoration(labelText: widget.ctrl.s.t('كلمة التشفير (اتركها فارغة لنسخة عادية)', 'Encryption Key (optional)')),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: Text(widget.ctrl.s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, keyCtrl.text.trim()), child: Text(widget.ctrl.s.confirm)),
        ],
      ),
    );
    keyCtrl.dispose();
    if (key == null) return;

    final jsonStr = await AsmDatabase.instance.exportBackupJson(encryptionKey: key);
    final dir = await getApplicationDocumentsDirectory();
    final filePath = p.join(dir.path, 'asm_backup_${DateTime.now().millisecondsSinceEpoch}.json');
    await File(filePath).writeAsString(jsonStr);
    widget.ctrl.play(AsmSoundType.success);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${widget.ctrl.s.t('تم حفظ النسخة الاحتياطية في', 'Backup saved to')}: $filePath')));
    }
  }

  Future<void> _restoreBackupDialog() async {
    final dir = await getApplicationDocumentsDirectory();
    final files = dir
        .listSync()
        .whereType<File>()
        .where((f) => p.basename(f.path).startsWith('asm_backup_') && f.path.endsWith('.json'))
        .toList()
      ..sort((a, b) => b.path.compareTo(a.path));

    if (!mounted) return;
    if (files.isEmpty) {
      widget.ctrl.play(AsmSoundType.warning);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('لا توجد نسخ احتياطية محفوظة بعد', 'No saved backups found'))));
      return;
    }

    File? picked = files.first;
    final keyCtrl = TextEditingController();
    final go = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('استعادة نسخة احتياطية', 'Restore Backup')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<String>(
                value: picked?.path,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('اختر ملف النسخة', 'Select Backup File')),
                items: files.map((f) => DropdownMenuItem(value: f.path, child: Text(p.basename(f.path), overflow: TextOverflow.ellipsis))).toList(),
                onChanged: (v) => setD(() => picked = files.firstWhere((e) => e.path == v)),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: keyCtrl,
                obscureText: true,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('كلمة فك التشفير (إن كانت مشفرة)', 'Decryption Key (if encrypted)')),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(widget.ctrl.s.confirm)),
          ],
        ),
      ),
    );
    final key = keyCtrl.text.trim();
    keyCtrl.dispose();
    if (go != true || picked == null) return;

    try {
      final raw = await picked!.readAsString();
      final cnt = await AsmDatabase.instance.restoreBackupJson(raw, encryptionKey: key);
      await widget.ctrl.reloadAll();
      widget.ctrl.play(AsmSoundType.success);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('تمت استعادة $cnt سجل بنجاح', 'Restored $cnt records'))));
      }
    } catch (e) {
      widget.ctrl.play(AsmSoundType.error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
      }
    }
  }

  Future<void> _pushCloudBackup() async {
    final s = widget.ctrl.s;
    final url = _cloudUrlCtrl.text.trim();
    final token = _cloudTokenCtrl.text.trim();
    await widget.ctrl.setHardwareAndCloudPrefs(cloudUrl: url, cloudToken: token);
    if (url.isEmpty) {
      widget.ctrl.play(AsmSoundType.warning);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('أدخل رابط السحابة HTTPS أولاً', 'Enter HTTPS cloud sync URL first'))));
      return;
    }
    setState(() => _cloudBusy = true);
    try {
      final backup = await AsmDatabase.instance.exportBackupJson();
      final res = await CloudEcommerceService.postJson(
        url: url,
        token: token,
        payload: {
          'app': 'ASM_2026',
          'company_id': widget.ctrl.activeCompanyId,
          'company_name': widget.ctrl.activeCompany?.name ?? '',
          'timestamp': AsmFormatters.isoNow(),
          'snapshot_json': backup,
        },
      );
      widget.ctrl.play(res.ok ? AsmSoundType.sync : AsmSoundType.error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(res.ok ? s.t('✅ تم رفع النسخة للسحابة (${res.message})', 'Cloud backup uploaded') : res.message)),
        );
      }
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
  }

  Future<void> _pullStoreOrders() async {
    final s = widget.ctrl.s;
    final url = _storeUrlCtrl.text.trim();
    final key = _storeKeyCtrl.text.trim();
    await widget.ctrl.setHardwareAndCloudPrefs(sUrl: url, sKey: key);
    if (url.isEmpty) {
      widget.ctrl.play(AsmSoundType.warning);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('أدخل رابط API المتجر الإلكتروني أولاً', 'Enter store orders endpoint URL'))));
      return;
    }
    setState(() => _cloudBusy = true);
    try {
      final res = await CloudEcommerceService.pullStoreOrders(
        url: url,
        apiKey: key,
        platform: widget.ctrl.storePlatform,
      );
      if (!res.ok) {
        widget.ctrl.play(AsmSoundType.error);
        if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message), backgroundColor: Colors.red));
        return;
      }

      final d = await AsmDatabase.instance.db;
      final whs = await d.query('warehouses', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId], limit: 1);
      final cas = await d.query('cash_accounts', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId], limit: 1);
      if (whs.isEmpty || cas.isEmpty) return;

      var created = 0;
      for (final ord in res.orders) {
        final cust = '${ord['customer_name'] ?? (ord['billing'] is Map ? (ord['billing'] as Map)['first_name'] : null) ?? 'عميل متجر'}';
        final rawTot = ord['total'] ?? ord['total_amount'] ?? ord['amount'] ?? 0;
        final tot = double.tryParse('$rawTot') ?? 0.0;
        if (tot <= 0) continue;
        await AsmDatabase.instance.createInvoiceFromStoreOrder(
          companyId: widget.ctrl.activeCompanyId,
          branchId: widget.ctrl.activeBranchId,
          warehouseId: (whs.first['id'] as num).toInt(),
          cashAccountId: (cas.first['id'] as num).toInt(),
          customerName: cust,
          totalAmount: tot,
          currency: '${ord['currency'] ?? widget.ctrl.activeCurrency}',
          userName: widget.ctrl.activeUser?.name ?? 'StoreSync',
          notes: '${widget.ctrl.storePlatform} #${ord['id'] ?? ord['number'] ?? ''}',
        );
        created++;
      }
      await widget.ctrl.reloadAll();
      widget.ctrl.play(AsmSoundType.cash);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(s.t('تم سحب وتحويل $created طلب إلى فواتير رسمية', 'Imported $created store orders into invoices'))),
        );
      }
    } finally {
      if (mounted) setState(() => _cloudBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final s = ctrl.s;
    final lan = LanSyncService.instance;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return Column(
      children: [
        TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          onTap: (_) => ctrl.tap(),
          tabs: [
            Tab(text: s.t('الشركة وRBAC', 'Company & RBAC')),
            Tab(text: s.t('استوديو الثيمات 2026', '2026 Theme Studio')),
            Tab(text: s.t('استوديو الأصوات', 'Sound Studio')),
            Tab(text: s.t('الطابعة والأمان', 'Printer & Security')),
            Tab(text: s.t('السحابة والمتجر وLAN', 'Cloud, Store & LAN')),
            Tab(text: s.t('مدير الوحدات', 'Modules')),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              // 1. Company & RBAC
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: ctrl.companies.any((c) => c.id == ctrl.activeCompanyId) ? ctrl.activeCompanyId : null,
                          decoration: InputDecoration(labelText: s.t('الشركة النشطة (تعدد الشركات)', 'Active Company')),
                          items: ctrl.companies.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
                          onChanged: (v) {
                            if (v != null) ctrl.switchContext(companyId: v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(onPressed: _addCompanyDialog, icon: const Icon(Icons.domain_add), label: Text(s.t('شركة', 'New'))),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: ListTile(
                      title: Text(ctrl.activeCompany?.name ?? '', style: const TextStyle(fontWeight: FontWeight.bold)),
                      subtitle: Text('${s.t('العملة الأساسية', 'Base')}: ${ctrl.activeCompany?.baseCurrency}'),
                      trailing: OutlinedButton(onPressed: _editCompanyDialog, child: Text(s.edit)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<int>(
                          value: ctrl.branches.any((b) => b.id == ctrl.activeBranchId) ? ctrl.activeBranchId : null,
                          decoration: InputDecoration(labelText: s.t('الفرع النشط', 'Active Branch')),
                          items: ctrl.branches.map((b) => DropdownMenuItem(value: b.id, child: Text(b.name))).toList(),
                          onChanged: (v) {
                            if (v != null) ctrl.switchContext(branchId: v);
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonalIcon(onPressed: _addBranchDialog, icon: const Icon(Icons.add_business), label: Text(s.t('فرع', 'Branch'))),
                    ],
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String>(
                    value: ctrl.currencies.any((c) => c.code == ctrl.activeCurrency) ? ctrl.activeCurrency : null,
                    decoration: InputDecoration(labelText: s.t('العملة النشطة', 'Active Currency')),
                    items: ctrl.currencies.map((c) => DropdownMenuItem(value: c.code, child: Text('${c.code} (${c.nameAr})'))).toList(),
                    onChanged: (v) {
                      if (v != null) ctrl.switchContext(currency: v);
                    },
                  ),
                  const SizedBox(height: 16),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(s.t('المستخدمون وتبديل الدور (RBAC)', 'Users & Role Switcher'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                      FilledButton.icon(onPressed: _addUserDialog, icon: const Icon(Icons.person_add), label: Text(s.add)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...ctrl.users.map((u) => Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: RadioListTile<int>(
                          value: u.id,
                          groupValue: ctrl.activeUserId,
                          title: Text(u.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(u.role.label(ctrl.isAr)),
                          onChanged: (v) {
                            if (v != null) ctrl.switchContext(userId: v);
                          },
                        ),
                      )),
                ],
              ),

              // 2. 2026 Theme, Surface & Layout Studio
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  // Live Gradient Preview Card
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(ctrl.cornerRadius),
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: AsmTheme.heroGradient(ctrl.themePreset, isDark),
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: AsmTheme.seedColor(ctrl.themePreset).withOpacity(0.28),
                          blurRadius: 16,
                          offset: const Offset(0, 6),
                        ),
                      ],
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 44,
                          height: 44,
                          decoration: BoxDecoration(
                            color: Colors.white.withOpacity(0.2),
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: const Icon(Icons.auto_awesome, color: Colors.white),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                s.t('معاينة الهوية البصرية 2026', '2026 Live Design Preview'),
                                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                              ),
                              Text(
                                '${AsmTheme.presetLabel(ctrl.themePreset, ctrl.isAr)} • ${AsmTheme.surfaceLabel(ctrl.surfaceStyle, ctrl.isAr)}',
                                style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  SwitchListTile(
                    title: Text(s.t('اللغة العربية (RTL)', 'Arabic RTL')),
                    value: ctrl.isAr,
                    onChanged: (v) => ctrl.setLanguage(v),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(s.t('وضع الإضاءة', 'Theme Mode')),
                    trailing: SegmentedButton<ThemeMode>(
                      segments: [
                        ButtonSegment(value: ThemeMode.light, label: Text(s.t('نهاري', 'Light'))),
                        ButtonSegment(value: ThemeMode.dark, label: Text(s.t('ليلي', 'Dark'))),
                        ButtonSegment(value: ThemeMode.system, label: Text(s.t('تلقائي', 'Auto'))),
                      ],
                      selected: {ctrl.themeMode},
                      onSelectionChanged: (v) => ctrl.setTheme(mode: v.first),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Text(s.t('تشكيلة الألوان (10 ثيمات عصرية):', 'Color Palettes (10 Modern Presets):'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AsmThemePreset.values
                        .map((pr) => ChoiceChip(
                              label: Text(AsmTheme.presetLabel(pr, ctrl.isAr)),
                              selected: ctrl.themePreset == pr,
                              avatar: CircleAvatar(backgroundColor: AsmTheme.seedColor(pr), radius: 8),
                              onSelected: (_) => ctrl.setTheme(preset: pr),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 14),
                  Text(s.t('نمط البطاقات والأسطح (Surface Style):', 'Card & Surface Style:'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AsmSurfaceStyle.values
                        .map((st) => ChoiceChip(
                              label: Text(AsmTheme.surfaceLabel(st, ctrl.isAr)),
                              selected: ctrl.surfaceStyle == st,
                              onSelected: (_) => ctrl.setTheme(surface: st),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 14),
                  Text(s.t('تشكيلة الشاشة الرئيسية (Home Layout):', 'Dashboard Layout Style:'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AsmHomeLayout.values
                        .map((ly) => ChoiceChip(
                              label: Text(AsmTheme.layoutLabel(ly, ctrl.isAr)),
                              selected: ctrl.homeLayout == ly,
                              onSelected: (_) => ctrl.setTheme(layout: ly),
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 14),
                  Text('${s.t('استدارة الزوايا', 'Corner Radius')}: ${ctrl.cornerRadius.round()}px'),
                  Slider(
                    value: ctrl.cornerRadius,
                    min: 8,
                    max: 24,
                    divisions: 8,
                    onChanged: (v) => ctrl.setUiPrefs(radius: v),
                  ),
                  Text('${s.t('حجم الخط', 'Font Scale')}: ${(ctrl.fontScale * 100).round()}%'),
                  Slider(
                    value: ctrl.fontScale,
                    min: 0.85,
                    max: 1.25,
                    divisions: 8,
                    onChanged: (v) => ctrl.setUiPrefs(font: v),
                  ),
                  SwitchListTile(
                    title: Text(s.t('كثافة مضغوطة (Mobile Compact)', 'Compact Density')),
                    value: ctrl.compactDensity,
                    onChanged: (v) => ctrl.setUiPrefs(compact: v),
                  ),
                  SwitchListTile(
                    title: Text(s.t('حركات وانتقالات ناعمة', 'Smooth Transitions & Motion')),
                    value: ctrl.animationsEnabled,
                    onChanged: (v) => ctrl.setUiPrefs(anim: v),
                  ),
                  SwitchListTile(
                    title: Text(s.t('منع بيع كمية غير متاحة بالمخزون', 'Prevent Negative Stock Sale')),
                    value: ctrl.preventNegativeStock,
                    onChanged: (v) => ctrl.setUiPrefs(negStock: v),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _prefixCtrl,
                          decoration: InputDecoration(labelText: s.t('بادئة أرقام الفواتير (مثال ASM)', 'Invoice Number Prefix')),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton.tonal(
                        onPressed: () async {
                          await ctrl.setUiPrefs(prefix: _prefixCtrl.text.trim().isEmpty ? 'ASM' : _prefixCtrl.text.trim());
                          ctrl.play(AsmSoundType.success);
                          if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('تم حفظ البادئة', 'Prefix saved'))));
                        },
                        child: Text(s.save),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text('${s.t('نسبة ضريبة القيمة المضافة الافتراضية VAT', 'Default VAT %')}: ${ctrl.defaultTaxRate.toStringAsFixed(0)}%'),
                  Slider(
                    value: ctrl.defaultTaxRate.clamp(0.0, 25.0),
                    min: 0,
                    max: 25,
                    divisions: 25,
                    onChanged: (v) => ctrl.setUiPrefs(tax: v),
                  ),
                  ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.receipt_long),
                    title: Text(s.t('تذييل الفواتير والإيصالات', 'Receipt Footer Note')),
                    subtitle: Text(ctrl.receiptFooter),
                    trailing: OutlinedButton(
                      onPressed: () async {
                        final fCtrl = TextEditingController(text: ctrl.receiptFooter);
                        final val = await showDialog<String>(
                          context: context,
                          builder: (_) => AlertDialog(
                            title: Text(s.t('نص تذييل الفاتورة', 'Invoice Footer')),
                            content: TextField(controller: fCtrl, maxLines: 2),
                            actions: [
                              TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
                              FilledButton(onPressed: () => Navigator.pop(context, fCtrl.text.trim()), child: Text(s.save)),
                            ],
                          ),
                        );
                        fCtrl.dispose();
                        if (val != null) {
                          ctrl.play(AsmSoundType.success);
                          await ctrl.setUiPrefs(footer: val);
                        }
                      },
                      child: Text(s.edit),
                    ),
                  ),
                ],
              ),

              // 3. 2026 Sound & Haptics Studio
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: AsmTheme.glassBox(
                      context,
                      surfaceStyle: ctrl.surfaceStyle,
                      radius: ctrl.cornerRadius,
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.graphic_eq, size: 28),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                s.t('استوديو المؤثرات الصوتية والاهتزاز', '2026 Sound & Haptics Studio'),
                                style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        Text(
                          s.t('تعمل الأصوات فوراً بدون ملفات خارجية عبر مولد الصوت الأصلي في أندرويد لكل نقرة، مسح باركود، كاشير، خطأ، ومزامنة.',
                              'Native Android PCM synthesizer plays crisp tactile audio for taps, cash register, scanner beeps, alerts, and sync.'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  SwitchListTile(
                    title: Text(s.t('تفعيل المؤثرات الصوتية الشاملة', 'Enable App Sounds')),
                    subtitle: Text(s.t('أصوات التفاعل، البيع، المسح، التنبيهات والأخطاء', 'Interactive tones across all actions')),
                    value: ctrl.soundEnabled,
                    onChanged: (v) async {
                      await ctrl.setSoundPrefs(sound: v);
                      if (v) ctrl.play(AsmSoundType.success);
                    },
                  ),
                  SwitchListTile(
                    title: Text(s.t('تفعيل الاهتزاز التفاعلي (Haptics)', 'Tactile Haptic Feedback')),
                    value: ctrl.hapticsEnabled,
                    onChanged: (v) async {
                      await ctrl.setSoundPrefs(haptics: v);
                      if (v) ctrl.play(AsmSoundType.tap);
                    },
                  ),
                  const SizedBox(height: 10),
                  Text(s.t('حزمة الأصوات (Sound Pack):', 'Choose Sound Pack:'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: AsmSoundPack.values
                        .map((sp) => ChoiceChip(
                              label: Text(AsmSoundEngine.packLabel(sp, ctrl.isAr)),
                              selected: ctrl.soundPack == sp,
                              onSelected: (_) async {
                                await ctrl.setSoundPrefs(pack: sp);
                                ctrl.play(AsmSoundType.cash);
                              },
                            ))
                        .toList(),
                  ),
                  const SizedBox(height: 14),
                  Text('${s.t('مستوى الصوت', 'Sound Volume')}: ${(ctrl.soundVolume * 100).round()}%'),
                  Slider(
                    value: ctrl.soundVolume,
                    min: 0.0,
                    max: 1.0,
                    divisions: 10,
                    onChanged: (v) => ctrl.setSoundPrefs(volume: v),
                    onChangeEnd: (_) => ctrl.play(AsmSoundType.tap),
                  ),
                  const Divider(height: 24),
                  Text(s.t('لوحة تجربة الأصوات المباشرة:', 'Live Sound Test Pad:'),
                      style: const TextStyle(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilledButton.tonalIcon(
                        onPressed: () => ctrl.play(AsmSoundType.tap),
                        icon: const Icon(Icons.touch_app, size: 18),
                        label: Text(s.t('نقرة زر', 'Tap')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => ctrl.play(AsmSoundType.cash),
                        icon: const Icon(Icons.point_of_sale, size: 18),
                        label: Text(s.t('رنة الكاشير', 'Cash POS')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => ctrl.play(AsmSoundType.scan),
                        icon: const Icon(Icons.qr_code_scanner, size: 18),
                        label: Text(s.t('بيب الباركود', 'Scan')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => ctrl.play(AsmSoundType.success),
                        icon: const Icon(Icons.check_circle_outline, size: 18),
                        label: Text(s.t('نجاح حفظ', 'Success')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => ctrl.play(AsmSoundType.warning),
                        icon: const Icon(Icons.warning_amber, size: 18),
                        label: Text(s.t('تنبيه', 'Warning')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => ctrl.play(AsmSoundType.error),
                        icon: const Icon(Icons.error_outline, size: 18),
                        label: Text(s.t('خطأ', 'Error')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => ctrl.play(AsmSoundType.delete),
                        icon: const Icon(Icons.delete_outline, size: 18),
                        label: Text(s.t('حذف', 'Delete')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => ctrl.play(AsmSoundType.unlock),
                        icon: const Icon(Icons.lock_open, size: 18),
                        label: Text(s.t('فتح القفل', 'Unlock')),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => ctrl.play(AsmSoundType.sync),
                        icon: const Icon(Icons.sync, size: 18),
                        label: Text(s.t('مزامنة', 'Sync')),
                      ),
                    ],
                  ),
                ],
              ),

              // 4. Hardware Printer, Biometric & Encrypted Backup
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: SwitchListTile(
                      secondary: const Icon(Icons.fingerprint),
                      title: Text(s.t('قفل البصمة والأمان البيومتري', 'Biometric Fingerprint Lock')),
                      subtitle: Text(s.t('فتح التطبيق بالبصمة أو بصمة الوجه على أجهزة أندرويد', 'Unlock app via Android BiometricPrompt')),
                      value: ctrl.biometricEnabled,
                      onChanged: (v) async {
                        if (v) {
                          final ok = await NativeHardwareService.authenticateBiometric(
                            title: s.t('تفعيل البصمة لـ ASM', 'Enable ASM Biometric Lock'),
                            subtitle: s.t('تحقق من بصمتك للتفعيل', 'Verify biometric to enable'),
                            cancelLabel: s.cancel,
                          );
                          if (!ok) {
                            ctrl.play(AsmSoundType.error);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(s.t('تعذر التحقق من البصمة على هذا الجهاز', 'Biometric authentication unavailable or cancelled'))),
                              );
                            }
                            return;
                          }
                        }
                        await ctrl.setHardwareAndCloudPrefs(biometric: v);
                        ctrl.play(AsmSoundType.unlock);
                      },
                    ),
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.pin),
                      title: Text(s.t('رمز القفل PIN', 'Security PIN Lock')),
                      subtitle: Text(ctrl.pinHash.isEmpty ? s.t('غير مفعل', 'Disabled') : s.t('مفعل', 'Enabled')),
                      trailing: FilledButton(
                        onPressed: () async {
                          final pCtrl = TextEditingController();
                          final val = await showDialog<String>(
                            context: context,
                            builder: (_) => AlertDialog(
                              title: Text(s.t('تعيين / إزالة PIN', 'Set / Clear PIN')),
                              content: TextField(controller: pCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: s.t('أدخل PIN جديد (أو اتركه فارغاً للإزالة)', 'New PIN (blank to remove)'))),
                              actions: [
                                TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
                                FilledButton(onPressed: () => Navigator.pop(context, pCtrl.text.trim()), child: Text(s.save)),
                              ],
                            ),
                          );
                          pCtrl.dispose();
                          if (val != null) {
                            await ctrl.setPin(val);
                            ctrl.play(AsmSoundType.success);
                          }
                        },
                        child: Text(s.edit),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.timer_outlined),
                      title: Text(s.t('القفل التلقائي عند الخلفية (دقائق)', 'Auto-Lock Timeout')),
                      trailing: DropdownButton<int>(
                        value: [0, 1, 5, 15].contains(ctrl.autoLockMinutes) ? ctrl.autoLockMinutes : 0,
                        items: [
                          DropdownMenuItem(value: 0, child: Text(s.t('معطل', 'Off'))),
                          DropdownMenuItem(value: 1, child: Text(s.t('1 دقيقة', '1 min'))),
                          DropdownMenuItem(value: 5, child: Text(s.t('5 دقائق', '5 min'))),
                          DropdownMenuItem(value: 15, child: Text(s.t('15 دقيقة', '15 min'))),
                        ],
                        onChanged: (v) {
                          if (v != null) ctrl.setUiPrefs(autoLock: v);
                        },
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(s.t('الطابعة الحرارية بلوتوث ESC/POS', 'Bluetooth Thermal Printer'),
                                  style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                              OutlinedButton.icon(
                                onPressed: () async {
                                  ctrl.tap();
                                  final list = await NativeHardwareService.getPairedPrinters();
                                  if (mounted) setState(() => _printers = list);
                                  if (list.isEmpty && mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(content: Text(s.t('لم يتم العثور على طابعات مقترنة بالبلوتوث', 'No paired Bluetooth printers found'))),
                                    );
                                  }
                                },
                                icon: const Icon(Icons.bluetooth_searching, size: 18),
                                label: Text(s.t('بحث', 'Scan')),
                              ),
                            ],
                          ),
                          const SizedBox(height: 6),
                          Text(
                            ctrl.printerAddress.isEmpty
                                ? s.t('لا توجد طابعة محددة (يعمل التصدير عبر PDF تلقائياً)', 'No printer selected (PDF sharing active)')
                                : '${s.t('المحددة', 'Selected')}: ${ctrl.printerName} (${ctrl.printerAddress})',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                          if (_printers.isNotEmpty) ...[
                            const SizedBox(height: 8),
                            ..._printers.map((pr) => RadioListTile<String>(
                                  dense: true,
                                  value: pr.address,
                                  groupValue: ctrl.printerAddress,
                                  title: Text(pr.name),
                                  subtitle: Text(pr.address),
                                  onChanged: (v) {
                                    if (v != null) {
                                      ctrl.setHardwareAndCloudPrefs(printerAddr: pr.address, pName: pr.name);
                                      ctrl.play(AsmSoundType.success);
                                    }
                                  },
                                )),
                          ],
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Text(s.t('مقاس الورق:', 'Paper Width:')),
                              const SizedBox(width: 8),
                              ChoiceChip(
                                label: const Text('58mm'),
                                selected: ctrl.printerWidthMm == 58,
                                onSelected: (_) => ctrl.setHardwareAndCloudPrefs(printerMm: 58),
                              ),
                              const SizedBox(width: 6),
                              ChoiceChip(
                                label: const Text('80mm'),
                                selected: ctrl.printerWidthMm == 80,
                                onSelected: (_) => ctrl.setHardwareAndCloudPrefs(printerMm: 80),
                              ),
                            ],
                          ),
                          SwitchListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(s.t('فتح درج النقود آلياً عند الطباعة (Cash Drawer)', 'Auto-open Cash Drawer')),
                            value: ctrl.autoOpenDrawer,
                            onChanged: (v) => ctrl.setHardwareAndCloudPrefs(drawer: v),
                          ),
                          if (ctrl.printerAddress.isNotEmpty)
                            FilledButton.tonalIcon(
                              onPressed: () async {
                                final comp = ctrl.activeCompany;
                                if (comp == null) return;
                                final text = PdfService.buildEscPosPlainReceipt(
                                  company: comp,
                                  invoice: InvoiceModel(
                                    id: 0,
                                    companyId: comp.id,
                                    branchId: ctrl.activeBranchId,
                                    invoiceNo: '${ctrl.invoicePrefix}-TEST',
                                    type: 'sale',
                                    partyName: s.t('عميل تجربة', 'Test Customer'),
                                    currency: ctrl.activeCurrency,
                                    exchangeRate: 1,
                                    subtotal: 100,
                                    discount: 0,
                                    taxAmount: 15,
                                    extraCost: 0,
                                    total: 115,
                                    paidAmount: 115,
                                    remainingAmount: 0,
                                    profit: 20,
                                    paymentMethod: 'cash',
                                    status: 'posted',
                                    dueDate: AsmFormatters.date(DateTime.now()),
                                    notes: 'Test ESC/POS',
                                    createdAt: AsmFormatters.isoNow(),
                                  ),
                                  items: const [],
                                  widthMm: ctrl.printerWidthMm,
                                  isAr: ctrl.isAr,
                                );
                                final res = await NativeHardwareService.printEscPos(
                                  address: ctrl.printerAddress,
                                  text: text,
                                  openDrawer: ctrl.autoOpenDrawer,
                                );
                                ctrl.play(res.ok ? AsmSoundType.success : AsmSoundType.error);
                                if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message)));
                              },
                              icon: const Icon(Icons.print),
                              label: Text(s.t('طباعة إيصال تجريبي', 'Test Print')),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.backup),
                      title: Text(s.t('نسخ احتياطي محلي مشفر (JSON + SHA-256)', 'Encrypted Local Backup')),
                      trailing: FilledButton.icon(onPressed: _exportBackup, icon: const Icon(Icons.download), label: Text(s.t('تصدير', 'Export'))),
                    ),
                  ),
                  const SizedBox(height: 10),
                  Card(
                    child: ListTile(
                      leading: const Icon(Icons.restore),
                      title: Text(s.t('استعادة نسخة احتياطية محفوظة', 'Restore Saved Backup')),
                      trailing: OutlinedButton.icon(onPressed: _restoreBackupDialog, icon: const Icon(Icons.upload), label: Text(s.t('استعادة', 'Restore'))),
                    ),
                  ),
                ],
              ),

              // 5. Cloud Sync, Online Store Orders & LAN Local Sync
              ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.t('النسخ السحابي ومزامنة الفروع عبر API', 'Cloud Backup & API Sync'),
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _cloudUrlCtrl,
                            decoration: InputDecoration(labelText: s.t('رابط خادم النسخ السحابي (HTTPS)', 'Cloud Endpoint URL')),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _cloudTokenCtrl,
                            obscureText: true,
                            decoration: InputDecoration(labelText: s.t('رمز التفويض (Bearer Token)', 'API Bearer Token')),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.icon(
                            onPressed: _cloudBusy ? null : _pushCloudBackup,
                            icon: const Icon(Icons.cloud_upload_outlined),
                            label: Text(s.t('رفع نسخة احتياطية للسحابة الآن', 'Push Cloud Backup Now')),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.t('الربط مع المتاجر الإلكترونية (سلة / زد / WooCommerce)', 'E-Commerce Store Orders Sync'),
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 8),
                          DropdownButtonFormField<String>(
                            value: ['WooCommerce', 'Salla', 'Zid', 'Shopify'].contains(ctrl.storePlatform) ? ctrl.storePlatform : 'WooCommerce',
                            decoration: InputDecoration(labelText: s.t('منصة المتجر', 'Platform')),
                            items: const [
                              DropdownMenuItem(value: 'WooCommerce', child: Text('WooCommerce REST')),
                              DropdownMenuItem(value: 'Salla', child: Text('سلة (Salla)')),
                              DropdownMenuItem(value: 'Zid', child: Text('زد (Zid)')),
                              DropdownMenuItem(value: 'Shopify', child: Text('Shopify')),
                            ],
                            onChanged: (v) => ctrl.setHardwareAndCloudPrefs(sPlatform: v ?? 'WooCommerce'),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _storeUrlCtrl,
                            decoration: InputDecoration(labelText: s.t('رابط API الطلبات (Orders JSON)', 'Store Orders API URL')),
                          ),
                          const SizedBox(height: 8),
                          TextField(
                            controller: _storeKeyCtrl,
                            obscureText: true,
                            decoration: InputDecoration(labelText: s.t('مفتاح API للمتجر', 'Store API Key / Token')),
                          ),
                          const SizedBox(height: 10),
                          FilledButton.tonalIcon(
                            onPressed: _cloudBusy ? null : _pullStoreOrders,
                            icon: const Icon(Icons.shopping_bag_outlined),
                            label: Text(s.t('جلب الطلبات وتحويلها لفواتير', 'Pull Orders to Invoices')),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.t('وضع الخادم الرئيسي (LAN Host Server)', 'Host Server Mode (Wi-Fi / Hotspot)'),
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 6),
                          Text(s.t('شارك بيانات الشركة مع أجهزة الكاشير والمحاسبين عبر نفس شبكة الواي فاي بدون إنترنت.',
                              'Share live database snapshot with POS/client devices over local Wi-Fi without internet.')),
                          const SizedBox(height: 12),
                          if (lan.isRunning) ...[
                            Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(12),
                              decoration: BoxDecoration(
                                color: Colors.green.withOpacity(0.12),
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text('${s.t('عنوان الخادم', 'Host IP')}: ${lan.localIp}:${lan.port}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                  Text('${s.t('رمز الربط المؤقت (10 دقائق)', 'Pairing Code')}: ${lan.pairingCode}',
                                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
                                ],
                              ),
                            ),
                            const SizedBox(height: 10),
                            OutlinedButton.icon(
                              onPressed: () async {
                                await lan.stopHostServer();
                                ctrl.play(AsmSoundType.tap);
                                setState(() {});
                              },
                              icon: const Icon(Icons.stop),
                              label: Text(s.t('إيقاف الخادم', 'Stop Server')),
                            ),
                          ] else
                            FilledButton.icon(
                              onPressed: () async {
                                await lan.startHostServer(deviceName: ctrl.activeCompany?.name ?? 'ASM Host');
                                ctrl.play(AsmSoundType.sync);
                                setState(() {});
                              },
                              icon: const Icon(Icons.wifi_tethering),
                              label: Text(s.t('تشغيل خادم المزامنة المحلي', 'Start Local Sync Server')),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(s.t('وضع الجهاز الفرعي (سحب البيانات من الخادم)', 'Client Mode (Pull from Host)'),
                              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                          const SizedBox(height: 10),
                          TextField(controller: _hostIpCtrl, decoration: InputDecoration(labelText: s.t('IP الخادم (مثال 192.168.1.10)', 'Host IP Address'))),
                          const SizedBox(height: 8),
                          TextField(controller: _pairCodeCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: s.t('رمز الربط (6 أرقام)', '6-Digit Pairing Code'))),
                          const SizedBox(height: 12),
                          FilledButton.icon(
                            onPressed: _lanBusy
                                ? null
                                : () async {
                                    setState(() => _lanBusy = true);
                                    try {
                                      final cnt = await lan.syncFromHost(
                                        hostIp: _hostIpCtrl.text.trim(),
                                        code: _pairCodeCtrl.text.trim(),
                                        clientName: ctrl.activeUser?.name ?? 'Mobile POS',
                                      );
                                      await ctrl.reloadAll();
                                      await _loadDevices();
                                      ctrl.play(AsmSoundType.sync);
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('تمت المزامنة بنجاح ($cnt سجل)', 'Synced $cnt records'))));
                                      }
                                    } catch (e) {
                                      ctrl.play(AsmSoundType.error);
                                      if (mounted) {
                                        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                                      }
                                    } finally {
                                      if (mounted) setState(() => _lanBusy = false);
                                    }
                                  },
                            icon: const Icon(Icons.sync),
                            label: Text(s.t('مزامنة وسحب البيانات الآن', 'Sync Now')),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (_linkedDevices.isNotEmpty) ...[
                    const SizedBox(height: 14),
                    Text(s.t('الأجهزة المتصلة مؤخراً', 'Recently Linked Devices'), style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    ..._linkedDevices.map((d) => Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            leading: const Icon(Icons.devices),
                            title: Text('${d['device_name']} (${d['ip_address']})'),
                            subtitle: Text('${'${d['last_seen']}'.substring(0, 16)} • ${d['status']}'),
                          ),
                        )),
                  ],
                ],
              ),

              // 6. Smart Module Manager
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Text(s.t('فعّل أو عطّل أي وحدة عمل حسب حاجة نشاطك:', 'Enable/Disable ERP modules dynamically:')),
                  const SizedBox(height: 10),
                  ...ctrl.modules.map((m) => Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: SwitchListTile(
                          title: Text(ctrl.isAr ? m.titleAr : m.titleEn, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(m.isImplemented ? s.t('جاهزة ومتصلة بقاعدة البيانات', 'Active & DB-Connected') : s.t('غير مفعلة', 'Disabled')),
                          value: m.isEnabled,
                          onChanged: m.moduleKey == 'dashboard' ? null : (v) => ctrl.toggleModule(m.moduleKey, enabled: v),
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

class SystemDoctorScreen extends StatefulWidget {
  final AsmController ctrl;
  const SystemDoctorScreen({super.key, required this.ctrl});

  @override
  State<SystemDoctorScreen> createState() => _SystemDoctorScreenState();
}

class _SystemDoctorScreenState extends State<SystemDoctorScreen> {
  List<({String title, bool ok, String detail})> _checks = [];
  List<Map<String, Object?>> _auditLogs = [];
  List<Map<String, Object?>> _deletedInvoices = [];

  @override
  void initState() {
    super.initState();
    _runDoctor();
  }

  Future<void> _runDoctor() async {
    final checks = await AsmDatabase.instance.runSystemDoctor(widget.ctrl.activeCompanyId);
    final d = await AsmDatabase.instance.db;
    final logs = await d.query('audit_log', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'id DESC', limit: 60);
    final trash = await d.query('invoices', where: 'company_id = ? AND is_deleted = 1', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'id DESC');
    if (mounted) {
      setState(() {
        _checks = checks;
        _auditLogs = logs;
        _deletedInvoices = trash;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 8,
          runSpacing: 8,
          children: [
            Text(s.t('ASM System Doctor — فحص صحة النظام', 'ASM System Doctor'), style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                OutlinedButton.icon(
                  onPressed: () async {
                    final fixed = await AsmDatabase.instance.repairSystemIssues(widget.ctrl.activeCompanyId);
                    await _runDoctor();
                    widget.ctrl.play(AsmSoundType.success);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('تم إصلاح وتنظيف $fixed سجل بنجاح', 'Repaired/cleaned $fixed records'))));
                    }
                  },
                  icon: const Icon(Icons.healing),
                  label: Text(s.t('إصلاح آمن', 'Auto-Repair')),
                ),
                const SizedBox(width: 8),
                FilledButton.icon(
                  onPressed: () {
                    widget.ctrl.tap();
                    _runDoctor();
                  },
                  icon: const Icon(Icons.refresh),
                  label: Text(s.t('إعادة الفحص', 'Re-scan')),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 12),
        ..._checks.map((c) => Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(c.ok ? Icons.check_circle : Icons.warning, color: c.ok ? Colors.green : Colors.orange),
                title: Text(c.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                subtitle: Text(c.detail),
              ),
            )),
        const SizedBox(height: 18),
        Text(s.t('سلة المحذوفات (${_deletedInvoices.length})', 'Trash Recovery'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        if (_deletedInvoices.isEmpty)
          Card(child: Padding(padding: const EdgeInsets.all(16), child: Center(child: Text(s.noData))))
        else
          ..._deletedInvoices.map((inv) => Card(
                margin: const EdgeInsets.only(bottom: 6),
                child: ListTile(
                  title: Text('${inv['invoice_no']} — ${inv['party_name']}'),
                  subtitle: Text('${inv['total']} ${inv['currency']}'),
                  trailing: FilledButton.tonalIcon(
                    onPressed: () async {
                      await AsmDatabase.instance.restoreDeletedInvoice(
                        invoiceId: (inv['id'] as num).toInt(),
                        userName: widget.ctrl.activeUser?.name ?? 'Admin',
                      );
                      await widget.ctrl.reloadAll();
                      await _runDoctor();
                      widget.ctrl.play(AsmSoundType.success);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(s.t('تمت استعادة الفاتورة ${inv['invoice_no']} بنجاح', 'Restored ${inv['invoice_no']}'))),
                        );
                      }
                    },
                    icon: const Icon(Icons.restore, size: 18),
                    label: Text(s.t('استعادة', 'Restore')),
                  ),
                ),
              )),
        const SizedBox(height: 18),
        Text(s.t('سجل التدقيق Audit Log (${_auditLogs.length})', 'Immutable Audit Log'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
        const SizedBox(height: 6),
        ..._auditLogs.map((l) => Card(
              margin: const EdgeInsets.only(bottom: 6),
              child: ListTile(
                dense: true,
                title: Text('${l['action']} • ${l['entity_type']} #${l['entity_id'] ?? ''}'),
                subtitle: Text('${l['user_name']} • ${l['new_value']} ${l['old_value']}'),
                trailing: Text('${l['created_at']}'.substring(0, 16)),
              ),
            )),
      ],
    );
  }
}
