import 'dart:convert';
import 'dart:math';
import 'package:flutter/material.dart';
import '../core/theme/asm_theme.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';
import '../services/native_hardware_service.dart';
import '../services/sound_service.dart';
import '../state/asm_controller.dart';

class AsmKpiCard extends StatelessWidget {
  final String title;
  final String value;
  final IconData icon;
  final Color color;
  final VoidCallback? onTap;
  final String? subtitle;
  final AsmSurfaceStyle surfaceStyle;
  final double radius;

  const AsmKpiCard({
    super.key,
    required this.title,
    required this.value,
    required this.icon,
    required this.color,
    this.onTap,
    this.subtitle,
    this.surfaceStyle = AsmSurfaceStyle.glass,
    this.radius = 18.0,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      decoration: AsmTheme.glassBox(
        context,
        surfaceStyle: surfaceStyle,
        radius: radius,
        accent: color,
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onTap == null
              ? null
              : () {
                  AsmSoundEngine.play(AsmSoundType.tap);
                  onTap!();
                },
          borderRadius: BorderRadius.circular(radius),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          colors: [color.withOpacity(0.22), color.withOpacity(0.08)],
                        ),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(icon, color: color, size: 20),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerStart,
                  child: Text(
                    value,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.onSurface,
                    ),
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(color: color, fontWeight: FontWeight.w600),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class AsmFinanceChart extends StatelessWidget {
  final List<({String label, double value, Color color})> bars;

  const AsmFinanceChart({super.key, required this.bars});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 170,
      child: CustomPaint(
        painter: _BarChartPainter(bars, Theme.of(context).colorScheme.onSurfaceVariant),
        child: Container(),
      ),
    );
  }
}

class _BarChartPainter extends CustomPainter {
  final List<({String label, double value, Color color})> bars;
  final Color labelColor;

  _BarChartPainter(this.bars, this.labelColor);

  @override
  void paint(Canvas canvas, Size size) {
    if (bars.isEmpty) return;
    final maxVal = max(1.0, bars.map((e) => e.value.abs()).reduce(max));
    final slotW = size.width / bars.length;
    final barW = min(44.0, slotW * 0.45);
    final chartH = size.height - 32;

    for (var i = 0; i < bars.length; i++) {
      final b = bars[i];
      final ratio = (b.value.abs() / maxVal).clamp(0.0, 1.0);
      final h = max(4.0, ratio * (chartH - 22));
      final left = i * slotW + (slotW - barW) / 2;
      final top = chartH - h;

      final paint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [b.color, b.color.withOpacity(0.55)],
        ).createShader(Rect.fromLTWH(left, top, barW, h))
        ..style = PaintingStyle.fill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(Rect.fromLTWH(left, top, barW, h), const Radius.circular(10)),
        paint,
      );

      final tp = TextPainter(
        text: TextSpan(
          text: b.label,
          style: TextStyle(color: labelColor, fontSize: 11, fontWeight: FontWeight.w600),
        ),
        textDirection: TextDirection.rtl,
      )..layout(maxWidth: slotW);
      tp.paint(canvas, Offset(i * slotW + (slotW - tp.width) / 2, chartH + 8));

      final vp = TextPainter(
        text: TextSpan(
          text: AsmFormatters.number(b.value, decimals: 0),
          style: TextStyle(color: b.color, fontSize: 10, fontWeight: FontWeight.bold),
        ),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: slotW);
      vp.paint(canvas, Offset(i * slotW + (slotW - vp.width) / 2, max(0, top - 16)));
    }
  }

  @override
  bool shouldRepaint(covariant _BarChartPainter oldDelegate) => true;
}

class AsmPinLockScreen extends StatefulWidget {
  final AsmController ctrl;
  const AsmPinLockScreen({super.key, required this.ctrl});

  @override
  State<AsmPinLockScreen> createState() => _AsmPinLockScreenState();
}

class _AsmPinLockScreenState extends State<AsmPinLockScreen> {
  final _pinCtrl = TextEditingController();
  String _error = '';
  bool _bioBusy = false;

  @override
  void initState() {
    super.initState();
    if (widget.ctrl.biometricEnabled) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _biometricUnlock());
    }
  }

  @override
  void dispose() {
    _pinCtrl.dispose();
    super.dispose();
  }

  Future<void> _biometricUnlock() async {
    if (_bioBusy) return;
    setState(() => _bioBusy = true);
    final ok = await NativeHardwareService.authenticateBiometric(
      title: widget.ctrl.s.appTitle,
      subtitle: widget.ctrl.s.t('تحقق بالبصمة لفتح التطبيق', 'Authenticate with biometrics to unlock'),
      cancelLabel: widget.ctrl.s.cancel,
    );
    if (mounted) {
      setState(() => _bioBusy = false);
      if (ok) {
        widget.ctrl.unlockViaBiometric();
      }
    }
  }

  void _unlock() {
    final lockedUntil = widget.ctrl.lockoutUntil;
    if (lockedUntil != null && DateTime.now().isBefore(lockedUntil)) {
      final secs = lockedUntil.difference(DateTime.now()).inSeconds + 1;
      setState(() => _error = widget.ctrl.s.t('تم القفل مؤقتاً لمدة $secs ثانية', 'Temporarily locked for $secs s'));
      return;
    }
    if (widget.ctrl.verifyPin(_pinCtrl.text.trim())) {
      _pinCtrl.clear();
    } else {
      setState(() => _error = widget.ctrl.s.t('رمز PIN غير صحيح', 'Invalid PIN'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    final grad = AsmTheme.heroGradient(widget.ctrl.themePreset, Theme.of(context).brightness == Brightness.dark);
    return Scaffold(
      body: Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(begin: Alignment.topLeft, end: Alignment.bottomRight, colors: grad),
        ),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Card(
              margin: const EdgeInsets.all(20),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(colors: grad),
                        shape: BoxShape.circle,
                      ),
                      child: const Icon(Icons.shield_rounded, size: 36, color: Colors.white),
                    ),
                    const SizedBox(height: 14),
                    Text(s.appTitle, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    Text(
                      widget.ctrl.pinHash.isNotEmpty
                          ? s.t('أدخل رمز PIN أو استخدم البصمة للمتابعة', 'Enter PIN or use Biometrics')
                          : s.t('تحقق بالبصمة للمتابعة', 'Authenticate with Biometrics'),
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 18),
                    if (widget.ctrl.pinHash.isNotEmpty) ...[
                      TextField(
                        controller: _pinCtrl,
                        obscureText: true,
                        keyboardType: TextInputType.number,
                        onSubmitted: (_) => _unlock(),
                        decoration: InputDecoration(
                          labelText: 'PIN',
                          errorText: _error.isEmpty ? null : _error,
                          prefixIcon: const Icon(Icons.password),
                        ),
                      ),
                      const SizedBox(height: 14),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton.icon(
                          onPressed: _unlock,
                          icon: const Icon(Icons.lock_open),
                          label: Text(s.t('فتح التطبيق', 'Unlock')),
                        ),
                      ),
                    ],
                    if (widget.ctrl.biometricEnabled) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: OutlinedButton.icon(
                          onPressed: _bioBusy ? null : _biometricUnlock,
                          icon: const Icon(Icons.fingerprint, size: 22),
                          label: Text(s.t('فتح بالبصمة / قفل الجهاز', 'Biometric / Device Unlock')),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class AsmGlobalSearchDialog extends StatefulWidget {
  final AsmController ctrl;
  final void Function(String route) onNavigate;
  const AsmGlobalSearchDialog({super.key, required this.ctrl, required this.onNavigate});

  @override
  State<AsmGlobalSearchDialog> createState() => _AsmGlobalSearchDialogState();
}

class _AsmGlobalSearchDialogState extends State<AsmGlobalSearchDialog> {
  final _searchCtrl = TextEditingController();
  List<Map<String, Object?>> _results = [];
  bool _loading = false;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _runSearch(String q) async {
    setState(() => _loading = true);
    final res = await AsmDatabase.instance.globalSearch(widget.ctrl.activeCompanyId, q);
    if (mounted) {
      setState(() {
        _results = res;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    return AlertDialog(
      title: Text(s.t('البحث الشامل ASM Global Search', 'ASM Global Search')),
      content: SizedBox(
        width: 520,
        height: 400,
        child: Column(
          children: [
            TextField(
              controller: _searchCtrl,
              autofocus: true,
              onChanged: _runSearch,
              decoration: InputDecoration(
                hintText: s.t('مثال: محمد 2500 أو > 100000 أو رقم فاتورة...', 'e.g. Ali 2500, > 100000, SKU...'),
                prefixIcon: const Icon(Icons.search),
              ),
            ),
            const SizedBox(height: 12),
            if (_loading) const LinearProgressIndicator(),
            Expanded(
              child: _results.isEmpty
                  ? Center(child: Text(s.t('ابحث في العملاء، الموردين، الفواتير، المنتجات', 'Search customers, suppliers, invoices, products')))
                  : ListView.separated(
                      itemCount: _results.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final r = _results[i];
                        return ListTile(
                          leading: Chip(label: Text('${r['kind']}')),
                          title: Text('${r['title']}'),
                          subtitle: Text('${r['subtitle']}'),
                          onTap: () {
                            Navigator.pop(context);
                            widget.onNavigate('${r['route']}');
                          },
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.close)),
      ],
    );
  }
}

class AsmQuickVoucherDialog extends StatefulWidget {
  final AsmController ctrl;
  final String initialType; // 'receipt', 'payment', 'expense'
  const AsmQuickVoucherDialog({super.key, required this.ctrl, required this.initialType});

  @override
  State<AsmQuickVoucherDialog> createState() => _AsmQuickVoucherDialogState();
}

class _AsmQuickVoucherDialogState extends State<AsmQuickVoucherDialog> {
  late String _type;
  final _amountCtrl = TextEditingController();
  final _categoryCtrl = TextEditingController(text: 'تشغيلي');
  final _notesCtrl = TextEditingController();
  List<PartyModel> _parties = [];
  List<CashAccountModel> _cashAccounts = [];
  int? _selectedPartyId;
  int? _selectedCashId;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    _loadData();
  }

  Future<void> _loadData() async {
    final d = await AsmDatabase.instance.db;
    final partyType = _type == 'payment' ? 'supplier' : 'customer';
    final parties = await AsmDatabase.instance.getParties(widget.ctrl.activeCompanyId, partyType);
    final cashRows = await d.query('cash_accounts', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId]);
    final cash = cashRows.map(CashAccountModel.fromMap).toList();
    if (mounted) {
      setState(() {
        _parties = parties;
        _cashAccounts = cash;
        _selectedPartyId = parties.isNotEmpty ? parties.first.id : null;
        _selectedCashId = cash.isNotEmpty ? cash.first.id : null;
      });
    }
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _categoryCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final amt = double.tryParse(_amountCtrl.text.trim()) ?? 0;
    if (amt <= 0 || _selectedCashId == null) return;
    setState(() => _saving = true);
    try {
      final party = asmFirstOrNull(_parties, (p) => p.id == _selectedPartyId);
      await AsmDatabase.instance.postVoucher(
        companyId: widget.ctrl.activeCompanyId,
        branchId: widget.ctrl.activeBranchId,
        type: _type,
        partyId: _type == 'expense' ? null : _selectedPartyId,
        partyName: _type == 'expense' ? '' : (party?.name ?? ''),
        cashAccountId: _selectedCashId!,
        category: _type == 'expense' ? _categoryCtrl.text.trim() : '',
        currency: widget.ctrl.activeCurrency,
        exchangeRate: 1,
        amount: amt,
        userName: widget.ctrl.activeUser?.name ?? 'User',
        notes: _notesCtrl.text.trim(),
      );
      await widget.ctrl.reloadAll();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    return AlertDialog(
      title: Text(
        _type == 'receipt'
            ? s.t('سند قبض سريع', 'Quick Receipt')
            : _type == 'payment'
                ? s.t('سند صرف لمورد', 'Supplier Payment')
                : s.t('تسجيل مصروف', 'Record Expense'),
      ),
      content: SingleChildScrollView(
        child: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'receipt', label: Text(s.t('قبض', 'Receipt'))),
                  ButtonSegment(value: 'payment', label: Text(s.t('صرف مورد', 'Pay'))),
                  ButtonSegment(value: 'expense', label: Text(s.t('مصروف', 'Expense'))),
                ],
                selected: {_type},
                onSelectionChanged: (v) {
                  setState(() => _type = v.first);
                  _loadData();
                },
              ),
              const SizedBox(height: 12),
              if (_type != 'expense')
                DropdownButtonFormField<int>(
                  value: _selectedPartyId,
                  decoration: InputDecoration(labelText: _type == 'receipt' ? s.t('العميل', 'Customer') : s.t('المورد', 'Supplier')),
                  items: _parties
                      .map((p) => DropdownMenuItem(value: p.id, child: Text('${p.name} (${AsmFormatters.number(p.balance)})')))
                      .toList(),
                  onChanged: (v) => setState(() => _selectedPartyId = v),
                ),
              if (_type == 'expense')
                TextField(
                  controller: _categoryCtrl,
                  decoration: InputDecoration(labelText: s.t('تصنيف المصروف (إيجار، كهرباء، رواتب...)', 'Expense Category')),
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<int>(
                value: _selectedCashId,
                decoration: InputDecoration(labelText: s.t('الصندوق / البنك', 'Cashbox / Bank')),
                items: _cashAccounts
                    .map((c) => DropdownMenuItem(value: c.id, child: Text('${c.name} (${AsmFormatters.number(c.balance)})')))
                    .toList(),
                onChanged: (v) => setState(() => _selectedCashId = v),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _amountCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: '${s.t('المبلغ', 'Amount')} (${widget.ctrl.activeCurrency})'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _notesCtrl,
                decoration: InputDecoration(labelText: s.t('ملاحظات', 'Notes')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
        FilledButton(
          onPressed: _saving ? null : _submit,
          child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2)) : Text(s.confirm),
        ),
      ],
    );
  }
}

class NavDestinationItem {
  final String keyName;
  final String moduleKey;
  final String groupAr;
  final String groupEn;
  final String titleAr;
  final String titleEn;
  final IconData icon;

  const NavDestinationItem({
    required this.keyName,
    required this.moduleKey,
    required this.groupAr,
    required this.groupEn,
    required this.titleAr,
    required this.titleEn,
    required this.icon,
  });
}

class AsmNavigationCatalog {
  static const List<NavDestinationItem> items = [
    NavDestinationItem(keyName: 'dashboard', moduleKey: 'dashboard', groupAr: 'الرئيسية والإدارة', groupEn: 'Home & Management', titleAr: 'الرئيسية Dashboard', titleEn: 'Dashboard', icon: Icons.dashboard_rounded),
    NavDestinationItem(keyName: 'reports', moduleKey: 'reports', groupAr: 'الرئيسية والإدارة', groupEn: 'Home & Management', titleAr: 'التقارير والتحليلات', titleEn: 'Reports & BI', icon: Icons.analytics_rounded),
    NavDestinationItem(keyName: 'ai', moduleKey: 'asm_ai', groupAr: 'الرئيسية والإدارة', groupEn: 'Home & Management', titleAr: 'ASM AI الذكي', titleEn: 'ASM AI Copilot', icon: Icons.auto_awesome),
    NavDestinationItem(keyName: 'pos', moduleKey: 'pos', groupAr: 'التجارة والمبيعات', groupEn: 'Commerce & Sales', titleAr: 'نقطة البيع والمبيعات', titleEn: 'POS & Sales', icon: Icons.point_of_sale_rounded),
    NavDestinationItem(keyName: 'purchases', moduleKey: 'purchases', groupAr: 'التجارة والمبيعات', groupEn: 'Commerce & Sales', titleAr: 'المشتريات والمطابقة', titleEn: 'Purchases', icon: Icons.shopping_bag_rounded),
    NavDestinationItem(keyName: 'customers', moduleKey: 'customers', groupAr: 'التجارة والمبيعات', groupEn: 'Commerce & Sales', titleAr: 'العملاء والديون', titleEn: 'Customers & Debts', icon: Icons.people_alt_rounded),
    NavDestinationItem(keyName: 'suppliers', moduleKey: 'suppliers', groupAr: 'التجارة والمبيعات', groupEn: 'Commerce & Sales', titleAr: 'الموردون', titleEn: 'Suppliers', icon: Icons.local_shipping_rounded),
    NavDestinationItem(keyName: 'inventory', moduleKey: 'inventory', groupAr: 'المخزون والمستودعات', groupEn: 'Inventory & WMS', titleAr: 'المنتجات والمستودعات', titleEn: 'Inventory & WMS', icon: Icons.inventory_2_rounded),
    NavDestinationItem(keyName: 'accounting', moduleKey: 'accounting', groupAr: 'المالية والمحاسبة', groupEn: 'Finance & Ledger', titleAr: 'المحاسبة العامة', titleEn: 'Accounting', icon: Icons.account_balance_wallet_rounded),
    NavDestinationItem(keyName: 'cash_banks', moduleKey: 'cash_banks', groupAr: 'المالية والمحاسبة', groupEn: 'Finance & Ledger', titleAr: 'الصناديق والبنوك', titleEn: 'Cash & Banks', icon: Icons.account_balance_rounded),
    NavDestinationItem(keyName: 'currencies', moduleKey: 'currencies', groupAr: 'المالية والمحاسبة', groupEn: 'Finance & Ledger', titleAr: 'العملات والمصروفات', titleEn: 'Currencies & Expenses', icon: Icons.currency_exchange_rounded),
    NavDestinationItem(keyName: 'business_ops', moduleKey: 'hr_payroll', groupAr: 'الأعمال والمتقدمة', groupEn: 'Business & Operations', titleAr: 'الموظفون والأصول والمشاريع', titleEn: 'HR, Assets & Projects', icon: Icons.business_center_rounded),
    NavDestinationItem(keyName: 'manufacturing', moduleKey: 'manufacturing', groupAr: 'الأعمال والمتقدمة', groupEn: 'Business & Operations', titleAr: 'التصنيع والجودة وCRM', titleEn: 'Manufacturing & CRM', icon: Icons.precision_manufacturing_rounded),
    NavDestinationItem(keyName: 'whatsapp', moduleKey: 'whatsapp', groupAr: 'التواصل', groupEn: 'Communication', titleAr: 'مركز WhatsApp', titleEn: 'WhatsApp Center', icon: Icons.chat_rounded),
    NavDestinationItem(keyName: 'settings', moduleKey: 'dashboard', groupAr: 'النظام والمطور', groupEn: 'System & Developer', titleAr: 'الإعدادات ومدير الوحدات', titleEn: 'Settings & Modules', icon: Icons.settings_rounded),
    NavDestinationItem(keyName: 'doctor', moduleKey: 'system_doctor', groupAr: 'النظام والمطور', groupEn: 'System & Developer', titleAr: 'طبيب النظام والتدقيق', titleEn: 'System Doctor & Audit', icon: Icons.health_and_safety_rounded),
  ];
}

class AsmAppShell extends StatelessWidget {
  final AsmController ctrl;
  final String currentRoute;
  final ValueChanged<String> onSelectRoute;
  final Widget child;

  const AsmAppShell({
    super.key,
    required this.ctrl,
    required this.currentRoute,
    required this.onSelectRoute,
    required this.child,
  });

  @override
  Widget build(BuildContext context) {
    final s = ctrl.s;

    final visibleNav = AsmNavigationCatalog.items
        .where((item) => ctrl.isModuleEnabled(item.moduleKey) && ctrl.hasRoleAccess(item.moduleKey))
        .toList();
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final heroColors = AsmTheme.heroGradient(ctrl.themePreset, isDark);

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 12,
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: heroColors),
                borderRadius: BorderRadius.circular(11),
                boxShadow: [
                  BoxShadow(color: heroColors.first.withOpacity(0.3), blurRadius: 8, offset: const Offset(0, 3)),
                ],
              ),
              child: const Text(
                'ASM',
                style: TextStyle(fontWeight: FontWeight.w900, color: Colors.white, letterSpacing: 0.5),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    ctrl.activeCompany?.name ?? s.appTitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold),
                  ),
                  Text(
                    '${ctrl.activeBranch?.name ?? ''} • ${ctrl.activeCurrency} • ${ctrl.activeUser?.role.label(ctrl.isAr) ?? ''}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                ],
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: s.t('بحث شامل', 'Global Search'),
            icon: const Icon(Icons.search_rounded),
            onPressed: () {
              ctrl.tap();
              showDialog(
                context: context,
                builder: (_) => AsmGlobalSearchDialog(ctrl: ctrl, onNavigate: onSelectRoute),
              );
            },
          ),
          IconButton(
            tooltip: s.t('إخفاء/إظهار الأرصدة', 'Toggle Hide Balances'),
            icon: Icon(ctrl.hideBalances ? Icons.visibility_off : Icons.visibility),
            onPressed: () {
              ctrl.tap();
              ctrl.setUiPrefs(hideBal: !ctrl.hideBalances);
            },
          ),
          if (ctrl.pendingSyncCount > 0)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Chip(
                label: Text('${ctrl.pendingSyncCount}'),
                avatar: const Icon(Icons.sync, size: 16),
              ),
            ),
          if (ctrl.pinHash.isNotEmpty || ctrl.biometricEnabled)
            IconButton(
              tooltip: s.t('قفل التطبيق', 'Lock App'),
              icon: const Icon(Icons.lock_outline),
              onPressed: ctrl.lockApp,
            ),
        ],
      ),
      drawer: Drawer(child: Builder(builder: (drawerCtx) => _buildSidebar(drawerCtx, visibleNav))),
      body: Column(
        children: [
          if (ctrl.showOfflineBanner)
            Container(
              width: double.infinity,
              color: Colors.amber.shade800,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: Row(
                children: [
                  const Icon(Icons.cloud_off, color: Colors.white, size: 18),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      s.offlineBanner,
                      style: const TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          Expanded(child: child),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _mobileNavIndex(currentRoute),
        onDestinationSelected: (idx) {
          const routes = ['dashboard', 'pos', 'customers', 'reports', 'settings'];
          onSelectRoute(routes[idx]);
        },
        destinations: [
          NavigationDestination(icon: const Icon(Icons.dashboard_outlined), selectedIcon: const Icon(Icons.dashboard), label: s.home),
          NavigationDestination(icon: const Icon(Icons.point_of_sale_outlined), selectedIcon: const Icon(Icons.point_of_sale), label: s.t('البيع', 'POS')),
          NavigationDestination(icon: const Icon(Icons.people_outline), selectedIcon: const Icon(Icons.people), label: s.t('العملاء', 'Clients')),
          NavigationDestination(icon: const Icon(Icons.analytics_outlined), selectedIcon: const Icon(Icons.analytics), label: s.t('التقارير', 'Reports')),
          NavigationDestination(icon: const Icon(Icons.tune_outlined), selectedIcon: const Icon(Icons.tune), label: s.t('الإعدادات', 'Settings')),
        ],
      ),
    );
  }

  int _mobileNavIndex(String route) {
    switch (route) {
      case 'dashboard':
        return 0;
      case 'pos':
        return 1;
      case 'customers':
        return 2;
      case 'reports':
        return 3;
      case 'settings':
        return 4;
      default:
        return 0;
    }
  }

  Widget _buildSidebar(BuildContext context, List<NavDestinationItem> visibleNav) {
    final groups = <String, List<NavDestinationItem>>{};
    for (final it in visibleNav) {
      final g = ctrl.isAr ? it.groupAr : it.groupEn;
      groups.putIfAbsent(g, () => []).add(it);
    }
    final grad = AsmTheme.heroGradient(ctrl.themePreset, Theme.of(context).brightness == Brightness.dark);

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
        children: [
          Container(
            margin: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              gradient: LinearGradient(colors: grad),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Row(
              children: [
                const Icon(Icons.auto_awesome, color: Colors.white),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('ASM OS 2026', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16)),
                      Text(
                        ctrl.activeCompany?.name ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: Colors.white.withOpacity(0.85), fontSize: 11),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final entry in groups.entries) ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
              child: Text(
                entry.key,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.bold,
                    ),
              ),
            ),
            for (final item in entry.value)
              ListTile(
                dense: true,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                selected: currentRoute == item.keyName,
                selectedTileColor: Theme.of(context).colorScheme.primaryContainer.withOpacity(0.5),
                leading: Icon(item.icon, size: 20),
                title: Text(ctrl.isAr ? item.titleAr : item.titleEn),
                onTap: () {
                  if (Scaffold.maybeOf(context)?.isDrawerOpen ?? false) {
                    Navigator.pop(context);
                  }
                  onSelectRoute(item.keyName);
                },
              ),
          ],
        ],
      ),
    );
  }
}

class AsmSignaturePadDialog extends StatefulWidget {
  final bool isAr;
  const AsmSignaturePadDialog({super.key, required this.isAr});

  @override
  State<AsmSignaturePadDialog> createState() => _AsmSignaturePadDialogState();
}

class _AsmSignaturePadDialogState extends State<AsmSignaturePadDialog> {
  final List<List<Offset>> _strokes = [];
  List<Offset> _current = [];

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.isAr ? 'التوقيع الإلكتروني للعميل' : 'Digital Signature'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 300,
            height: 170,
            decoration: BoxDecoration(
              color: Theme.of(context).colorScheme.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: Theme.of(context).colorScheme.outline),
            ),
            child: GestureDetector(
              onPanStart: (d) {
                setState(() {
                  _current = [d.localPosition];
                  _strokes.add(_current);
                });
              },
              onPanUpdate: (d) {
                setState(() => _current.add(d.localPosition));
              },
              child: ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: CustomPaint(
                  painter: _SignaturePainter(_strokes, Theme.of(context).colorScheme.primary),
                  size: const Size(300, 170),
                ),
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            widget.isAr ? 'وقّع بإصبعك داخل الإطار' : 'Sign inside the box',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => setState(() => _strokes.clear()),
          child: Text(widget.isAr ? 'مسح' : 'Clear'),
        ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(widget.isAr ? 'إلغاء' : 'Cancel'),
        ),
        FilledButton(
          onPressed: _strokes.isEmpty
              ? null
              : () {
                  final encoded = jsonEncode(
                    _strokes.map((s) => s.map((pt) => [pt.dx.round(), pt.dy.round()]).toList()).toList(),
                  );
                  Navigator.pop(context, encoded);
                },
          child: Text(widget.isAr ? 'اعتماد التوقيع' : 'Save Signature'),
        ),
      ],
    );
  }
}

class _SignaturePainter extends CustomPainter {
  final List<List<Offset>> strokes;
  final Color color;
  _SignaturePainter(this.strokes, this.color);

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()
      ..color = color
      ..strokeWidth = 2.6
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    for (final s in strokes) {
      if (s.length < 2) continue;
      final path = Path()..moveTo(s.first.dx, s.first.dy);
      for (var i = 1; i < s.length; i++) {
        path.lineTo(s[i].dx, s[i].dy);
      }
      canvas.drawPath(path, p);
    }
  }

  @override
  bool shouldRepaint(covariant _SignaturePainter oldDelegate) => true;
}
