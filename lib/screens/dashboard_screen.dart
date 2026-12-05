import 'package:flutter/material.dart';
import '../core/theme/asm_theme.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';
import '../services/ai_service.dart';
import '../services/sound_service.dart';
import '../state/asm_controller.dart';
import '../widgets/asm_widgets.dart';

class DashboardScreen extends StatefulWidget {
  final AsmController ctrl;
  final ValueChanged<String> onNavigate;

  const DashboardScreen({
    super.key,
    required this.ctrl,
    required this.onNavigate,
  });

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  String _aiBrief = '';
  List<InvoiceModel> _recentInvoices = [];
  List<SmartAlertModel> _alerts = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    await widget.ctrl.reloadAll();
    final brief = await AsmAiService.getDailyExecutiveBrief(
      widget.ctrl.activeCompanyId,
      widget.ctrl.activeCurrency,
      widget.ctrl.isAr,
    );
    final recent = await AsmDatabase.instance.getInvoices(widget.ctrl.activeCompanyId);
    final alerts = await AsmDatabase.instance.getSmartAlerts(widget.ctrl.activeCompanyId);
    if (mounted) {
      setState(() {
        _aiBrief = brief;
        _recentInvoices = recent.take(8).toList();
        _alerts = alerts;
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ctrl = widget.ctrl;
    final s = ctrl.s;
    final sum = ctrl.summary;
    final cur = ctrl.activeCurrency;
    final hide = ctrl.hideBalances;
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final heroColors = AsmTheme.heroGradient(ctrl.themePreset, isDark);
    final radius = ctrl.cornerRadius;

    return RefreshIndicator(
      onRefresh: () async {
        ctrl.play(AsmSoundType.sync);
        await _load();
      },
      child: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // 2026 Modern Gradient Hero Banner
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: heroColors,
              ),
              borderRadius: BorderRadius.circular(radius),
              boxShadow: [
                BoxShadow(
                  color: heroColors.first.withOpacity(0.28),
                  blurRadius: 18,
                  offset: const Offset(0, 8),
                ),
              ],
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: Colors.white.withOpacity(0.18),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.auto_awesome, color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            ctrl.activeCompany?.name ?? s.appTitle,
                            style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 16),
                          ),
                          Text(
                            s.t('لوحة القيادة التنفيذية 2026', 'Executive Command 2026'),
                            style: TextStyle(color: Colors.white.withOpacity(0.8), fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: Colors.white.withOpacity(0.2),
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () {
                        ctrl.tap();
                        widget.onNavigate('ai');
                      },
                      icon: const Icon(Icons.psychology, size: 18),
                      label: Text(s.t('ASM AI', 'ASM AI')),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.18),
                    borderRadius: BorderRadius.circular(radius * 0.7),
                    border: Border.all(color: Colors.white.withOpacity(0.14)),
                  ),
                  child: _loading
                      ? const LinearProgressIndicator(color: Colors.white)
                      : Text(
                          _aiBrief,
                          style: const TextStyle(color: Colors.white, fontSize: 13, height: 1.4),
                        ),
                ),
              ],
            ),
          ),

          // Smart Proactive Alerts Digest
          if (_alerts.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              decoration: AsmTheme.glassBox(
                context,
                surfaceStyle: ctrl.surfaceStyle,
                radius: radius,
                accent: Colors.amber,
              ),
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.notifications_active, color: Colors.amber),
                      const SizedBox(width: 8),
                      Text(
                        s.t('التنبيهات الاستباقية الذكية (${_alerts.length})', 'Smart Proactive Alerts (${_alerts.length})'),
                        style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  ..._alerts.take(4).map((a) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          a.severity == 'high' ? Icons.error_outline : Icons.warning_amber_rounded,
                          color: a.severity == 'high' ? Colors.red : Colors.orange,
                          size: 20,
                        ),
                        title: Text(a.title, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13)),
                        subtitle: Text(a.detail, style: const TextStyle(fontSize: 12)),
                        trailing: const Icon(Icons.chevron_right, size: 18),
                        onTap: () {
                          ctrl.tap();
                          widget.onNavigate(a.targetRoute);
                        },
                      )),
                ],
              ),
            ),
          ],
          const SizedBox(height: 14),

          // Quick Actions Modern Row/Wrap
          Text(s.quickOps, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _quickTile(context, Icons.point_of_sale_rounded, s.t('بيع POS', 'Sale POS'), Colors.indigo, () => widget.onNavigate('pos')),
                _quickTile(context, Icons.shopping_bag_rounded, s.t('مشتريات', 'Purchase'), Colors.teal, () => widget.onNavigate('purchases')),
                _quickTile(context, Icons.south_west_rounded, s.t('سند قبض', 'Receipt'), Colors.green, () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (_) => AsmQuickVoucherDialog(ctrl: ctrl, initialType: 'receipt'),
                  );
                  if (ok == true) {
                    ctrl.play(AsmSoundType.cash);
                    _load();
                  }
                }),
                _quickTile(context, Icons.north_east_rounded, s.t('مصروف', 'Expense'), Colors.orange, () async {
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (_) => AsmQuickVoucherDialog(ctrl: ctrl, initialType: 'expense'),
                  );
                  if (ok == true) {
                    ctrl.play(AsmSoundType.success);
                    _load();
                  }
                }),
                _quickTile(context, Icons.account_balance_rounded, s.t('ضرائب وبنوك', 'Tax & Bank'), Colors.blueGrey, () => widget.onNavigate('accounting')),
                _quickTile(context, Icons.inventory_2_rounded, s.t('المخزون', 'Inventory'), Colors.deepPurple, () => widget.onNavigate('inventory')),
                _quickTile(context, Icons.people_alt_rounded, s.t('العملاء', 'Clients'), Colors.blue, () => widget.onNavigate('customers')),
                _quickTile(context, Icons.directions_car_rounded, s.t('المناديب', 'Van Sales'), Colors.cyan, () => widget.onNavigate('business_ops')),
                _quickTile(context, Icons.palette_rounded, s.t('الثيم والأصوات', 'Studio'), Colors.pink, () => widget.onNavigate('settings')),
              ],
            ),
          ),
          const SizedBox(height: 14),
          _buildSalesTargetCard(context, ctrl, sum.totalSales, cur, hide),
          const SizedBox(height: 16),

          // Live KPIs respecting ctrl.homeLayout
          Text(s.t('المؤشرات الحية من قاعدة البيانات', 'Live Database KPIs'),
              style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 10),
          _buildKpiSection(context, ctrl, sum, cur, hide),
          const SizedBox(height: 16),

          // Financial Chart
          Container(
            decoration: AsmTheme.glassBox(context, surfaceStyle: ctrl.surfaceStyle, radius: radius),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t('الملخص المالي البصري', 'Financial Overview Chart'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                AsmFinanceChart(
                  bars: [
                    (label: s.t('المبيعات', 'Sales'), value: sum.totalSales, color: Colors.green),
                    (label: s.t('المشتريات', 'Purchases'), value: sum.totalPurchases, color: Colors.teal),
                    (label: s.t('المصروفات', 'Expenses'), value: sum.totalExpenses, color: Colors.orange),
                    (label: s.t('الأرباح', 'Profit'), value: sum.realProfit, color: Colors.indigo),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),

          Container(
            decoration: AsmTheme.glassBox(context, surfaceStyle: ctrl.surfaceStyle, radius: radius),
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(s.t('آخر العمليات المسجلة', 'Recent Operations'),
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                const SizedBox(height: 8),
                if (_recentInvoices.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: Center(child: Text(s.noData)),
                  )
                else
                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: _recentInvoices.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final inv = _recentInvoices[i];
                      return ListTile(
                        dense: true,
                        leading: Icon(
                          inv.type.startsWith('sale') ? Icons.point_of_sale : Icons.shopping_bag,
                          color: inv.type.startsWith('sale') ? Colors.green : Colors.teal,
                        ),
                        title: Text('${inv.invoiceNo} — ${inv.partyName}'),
                        subtitle: Text(inv.createdAt.substring(0, 16).replaceAll('T', ' ')),
                        trailing: Text(
                          AsmFormatters.money(inv.total, currency: inv.currency, hide: hide),
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildKpiSection(
    BuildContext context,
    AsmController ctrl,
    DashboardSummary sum,
    String cur,
    bool hide,
  ) {
    final s = ctrl.s;
    final cards = [
      AsmKpiCard(
        title: s.t('الرصيد (نقد + بنك)', 'Cash & Bank'),
        value: AsmFormatters.money(sum.totalCashAndBank, currency: cur, hide: hide),
        icon: Icons.account_balance_wallet,
        color: Colors.indigo,
        surfaceStyle: ctrl.surfaceStyle,
        radius: ctrl.cornerRadius,
        onTap: () => widget.onNavigate('cash_banks'),
      ),
      AsmKpiCard(
        title: s.t('المبيعات', 'Sales'),
        value: AsmFormatters.money(sum.totalSales, currency: cur, hide: hide),
        icon: Icons.trending_up,
        color: Colors.green,
        surfaceStyle: ctrl.surfaceStyle,
        radius: ctrl.cornerRadius,
        onTap: () => widget.onNavigate('pos'),
      ),
      AsmKpiCard(
        title: s.t('المشتريات', 'Purchases'),
        value: AsmFormatters.money(sum.totalPurchases, currency: cur, hide: hide),
        icon: Icons.shopping_bag,
        color: Colors.teal,
        surfaceStyle: ctrl.surfaceStyle,
        radius: ctrl.cornerRadius,
        onTap: () => widget.onNavigate('purchases'),
      ),
      AsmKpiCard(
        title: s.t('صافي الربح الحقيقي', 'Real Profit'),
        value: AsmFormatters.money(sum.realProfit, currency: cur, hide: hide),
        icon: Icons.monetization_on,
        color: sum.realProfit >= 0 ? Colors.green.shade700 : Colors.red,
        surfaceStyle: ctrl.surfaceStyle,
        radius: ctrl.cornerRadius,
        onTap: () => widget.onNavigate('reports'),
      ),
      AsmKpiCard(
        title: s.t('المصروفات', 'Expenses'),
        value: AsmFormatters.money(sum.totalExpenses, currency: cur, hide: hide),
        icon: Icons.receipt_long,
        color: Colors.orange,
        surfaceStyle: ctrl.surfaceStyle,
        radius: ctrl.cornerRadius,
        onTap: () => widget.onNavigate('currencies'),
      ),
      AsmKpiCard(
        title: s.t('لك (العملاء)', 'Receivables'),
        value: AsmFormatters.money(sum.receivables, currency: cur, hide: hide),
        icon: Icons.call_received,
        color: Colors.blue,
        subtitle: '${sum.customerCount} ${s.t('عميل', 'clients')}',
        surfaceStyle: ctrl.surfaceStyle,
        radius: ctrl.cornerRadius,
        onTap: () => widget.onNavigate('customers'),
      ),
      AsmKpiCard(
        title: s.t('عليك (الموردون)', 'Payables'),
        value: AsmFormatters.money(sum.payables, currency: cur, hide: hide),
        icon: Icons.call_made,
        color: Colors.red,
        subtitle: '${sum.supplierCount} ${s.t('مورد', 'suppliers')}',
        surfaceStyle: ctrl.surfaceStyle,
        radius: ctrl.cornerRadius,
        onTap: () => widget.onNavigate('suppliers'),
      ),
      AsmKpiCard(
        title: s.t('قيمة المخزون', 'Inventory Value'),
        value: AsmFormatters.money(sum.inventoryValue, currency: cur, hide: hide),
        icon: Icons.warehouse,
        color: Colors.purple,
        subtitle: sum.lowStockCount > 0 ? '⚠️ ${sum.lowStockCount} ${s.t('ناقص', 'low')}' : '${sum.productCount} ${s.t('صنف', 'items')}',
        surfaceStyle: ctrl.surfaceStyle,
        radius: ctrl.cornerRadius,
        onTap: () => widget.onNavigate('inventory'),
      ),
    ];

    if (ctrl.homeLayout == AsmHomeLayout.executive) {
      return SizedBox(
        height: 130,
        child: ListView.separated(
          scrollDirection: Axis.horizontal,
          itemCount: cards.length,
          separatorBuilder: (_, __) => const SizedBox(width: 10),
          itemBuilder: (_, i) => SizedBox(width: 178, child: cards[i]),
        ),
      );
    }

    if (ctrl.homeLayout == AsmHomeLayout.classic) {
      return Column(
        children: cards.map((c) => Padding(padding: const EdgeInsets.only(bottom: 8), child: c)).toList(),
      );
    }

    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 10,
      crossAxisSpacing: 10,
      childAspectRatio: 1.42,
      children: cards,
    );
  }

  Widget _buildSalesTargetCard(BuildContext context, AsmController ctrl, double sales, String cur, bool hide) {
    final s = ctrl.s;
    final target = ctrl.monthlySalesTarget;
    final pct = target > 0 ? (sales / target).clamp(0.0, 1.0) : 0.0;
    return Container(
      decoration: AsmTheme.glassBox(context, surfaceStyle: ctrl.surfaceStyle, radius: ctrl.cornerRadius),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(s.t('هدف المبيعات الشهري', 'Monthly Sales Target'), style: const TextStyle(fontWeight: FontWeight.bold)),
              TextButton.icon(
                onPressed: () async {
                  ctrl.tap();
                  final tCtrl = TextEditingController(text: target.toStringAsFixed(0));
                  final val = await showDialog<double>(
                    context: context,
                    builder: (_) => AlertDialog(
                      title: Text(s.t('تعديل هدف المبيعات', 'Edit Sales Target')),
                      content: TextField(controller: tCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: s.t('الهدف', 'Target'))),
                      actions: [
                        TextButton(onPressed: () => Navigator.pop(context), child: Text(s.cancel)),
                        FilledButton(onPressed: () => Navigator.pop(context, double.tryParse(tCtrl.text.trim()) ?? target), child: Text(s.save)),
                      ],
                    ),
                  );
                  tCtrl.dispose();
                  if (val != null && val > 0) {
                    ctrl.play(AsmSoundType.success);
                    await ctrl.setUiPrefs(salesTarget: val);
                  }
                },
                icon: const Icon(Icons.edit, size: 16),
                label: Text('${(pct * 100).toStringAsFixed(1)}%'),
              ),
            ],
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(8),
            child: LinearProgressIndicator(value: pct, minHeight: 9),
          ),
          const SizedBox(height: 6),
          Text(
            '${AsmFormatters.money(sales, currency: cur, hide: hide)} / ${AsmFormatters.money(target, currency: cur, hide: hide)}',
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }

  Widget _quickTile(BuildContext context, IconData icon, String label, Color color, VoidCallback onTap) {
    final radius = widget.ctrl.cornerRadius;
    return Padding(
      padding: const EdgeInsetsDirectional.only(end: 8),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: () {
            widget.ctrl.tap();
            onTap();
          },
          borderRadius: BorderRadius.circular(radius * 0.8),
          child: Container(
            width: 82,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
            decoration: AsmTheme.glassBox(
              context,
              surfaceStyle: widget.ctrl.surfaceStyle,
              radius: radius * 0.8,
              accent: color,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: color.withOpacity(0.14),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 20, color: color),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
