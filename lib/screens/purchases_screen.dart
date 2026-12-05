import 'package:flutter/material.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';
import '../services/native_hardware_service.dart';
import '../services/pdf_service.dart';
import '../services/sound_service.dart';
import '../state/asm_controller.dart';

class PurchasesScreen extends StatefulWidget {
  final AsmController ctrl;
  const PurchasesScreen({super.key, required this.ctrl});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final _extraCostCtrl = TextEditingController(text: '0');
  final _paidCtrl = TextEditingController(text: '0');
  final _notesCtrl = TextEditingController();
  List<ProductModel> _products = [];
  List<StockVelocityModel> _reorderSuggestions = [];
  List<PartyModel> _suppliers = [];
  List<WarehouseModel> _warehouses = [];
  List<CashAccountModel> _cashAccounts = [];
  List<InvoiceModel> _purchases = [];
  List<Map<String, Object?>> _purchaseOrders = [];

  final List<InvoiceLineDraft> _lines = [];
  int? _supplierId;
  int? _warehouseId;
  int? _cashId;
  bool _isReturn = false;
  bool _saving = false;
  String _attachedDocPath = '';

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 2, vsync: this);
    _load();
  }

  Future<void> _load() async {
    final d = await AsmDatabase.instance.db;
    final prods = await AsmDatabase.instance.getProducts(widget.ctrl.activeCompanyId);
    final vel = await AsmDatabase.instance.getStockVelocity(widget.ctrl.activeCompanyId);
    final sups = await AsmDatabase.instance.getParties(widget.ctrl.activeCompanyId, 'supplier');
    final wh = (await d.query('warehouses', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId])).map(WarehouseModel.fromMap).toList();
    final ca = (await d.query('cash_accounts', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId])).map(CashAccountModel.fromMap).toList();
    final invs = await AsmDatabase.instance.getInvoices(widget.ctrl.activeCompanyId);
    final pos = await d.query('purchase_orders', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'id DESC');

    if (mounted) {
      setState(() {
        _products = prods;
        _reorderSuggestions = vel.where((v) => v.suggestedReorderQty > 0).toList();
        _suppliers = sups;
        _warehouses = wh;
        _cashAccounts = ca;
        _purchases = invs.where((i) => i.type == 'purchase' || i.type == 'purchase_return').toList();
        _purchaseOrders = pos;
        _supplierId ??= sups.isNotEmpty ? sups.first.id : null;
        _warehouseId ??= wh.isNotEmpty ? wh.first.id : null;
        _cashId ??= ca.isNotEmpty ? ca.first.id : null;
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _extraCostCtrl.dispose();
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  double get _total {
    final sub = _lines.fold(0.0, (a, b) => a + b.lineTotal);
    return sub + (double.tryParse(_extraCostCtrl.text.trim()) ?? 0);
  }

  Future<void> _attachDoc(bool fromCamera) async {
    widget.ctrl.tap();
    final path = await NativeHardwareService.pickDocumentImage(fromCamera: fromCamera);
    if (path != null && path.isNotEmpty) {
      widget.ctrl.play(AsmSoundType.success);
      setState(() => _attachedDocPath = path);
    }
  }

  Future<void> _pasteInvoiceTextDialog() async {
    widget.ctrl.tap();
    final textCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('استخراج ذكي (ZATCA QR أو نص فاتورة)', 'Smart Import (ZATCA QR / Text)')),
        content: TextField(
          controller: textCtrl,
          maxLines: 5,
          decoration: InputDecoration(
            hintText: widget.ctrl.s.t(
              'الصق كود QR الفاتورة الإلكترونية Base64 أو نص رسالة المورد لاستخراج الإجمالي والمورد...',
              'Paste Base64 ZATCA QR or supplier invoice text...',
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(widget.ctrl.s.t('استخراج', 'Extract'))),
        ],
      ),
    );
    if (ok == true && textCtrl.text.trim().isNotEmpty) {
      final raw = textCtrl.text.trim();
      final tlv = PdfService.decodeZatcaTlvQr(raw);
      if (tlv.isNotEmpty) {
        final seller = tlv[1] ?? '';
        final vatNo = tlv[2] ?? '';
        final dt = tlv[3] ?? '';
        final totalStr = tlv[4] ?? '';
        final vatStr = tlv[5] ?? '';
        _notesCtrl.text = 'ZATCA QR | المورد: $seller | VAT: $vatNo | التاريخ: $dt | الضريبة: $vatStr';
        if (totalStr.isNotEmpty) _paidCtrl.text = totalStr;
        widget.ctrl.play(AsmSoundType.scan);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(widget.ctrl.s.t('تم فك تشفير QR ZATCA بنجاح: $seller ($totalStr)', 'Decoded ZATCA QR: $seller'))),
          );
        }
      } else {
        final m = RegExp(r'(\d+(?:\.\d+)?)').allMatches(raw).map((e) => e.group(1)!).toList();
        _notesCtrl.text = raw.replaceAll('\n', ' ');
        if (m.isNotEmpty) {
          _paidCtrl.text = m.last;
        }
        widget.ctrl.play(AsmSoundType.success);
      }
      setState(() {});
    }
    textCtrl.dispose();
  }

  Future<void> _addItemDialog() async {
    widget.ctrl.tap();
    if (_products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('أضف منتجات أولاً من المخزون', 'Add products first in Inventory'))));
      return;
    }
    ProductModel selected = _products.first;
    final qtyCtrl = TextEditingController(text: '1');
    final costCtrl = TextEditingController(text: selected.costPrice.toString());

    final added = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('إضافة صنف لفاتورة الشراء', 'Add Purchase Item')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                value: _products.any((p) => p.id == selected.id) ? selected.id : null,
                items: _products.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))).toList(),
                onChanged: (v) {
                  final f = _products.firstWhere((p) => p.id == v);
                  setD(() {
                    selected = f;
                    costCtrl.text = f.costPrice.toString();
                  });
                },
              ),
              const SizedBox(height: 10),
              TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الكمية', 'Quantity'))),
              const SizedBox(height: 10),
              TextField(controller: costCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('سعر التكلفة للوحدة', 'Unit Cost'))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () {
                final q = double.tryParse(qtyCtrl.text.trim()) ?? 0;
                final c = double.tryParse(costCtrl.text.trim()) ?? 0;
                if (q > 0) {
                  widget.ctrl.play(AsmSoundType.scan);
                  setState(() {
                    _lines.add(InvoiceLineDraft(
                      product: selected,
                      quantity: q,
                      unitPrice: c,
                      unitLabel: selected.unit,
                    ));
                  });
                }
                Navigator.pop(ctx, true);
              },
              child: Text(widget.ctrl.s.add),
            ),
          ],
        ),
      ),
    );
    qtyCtrl.dispose();
    costCtrl.dispose();
    if (added == true) setState(() {});
  }

  Future<void> _saveAsPurchaseOrder() async {
    if (_lines.isEmpty) return;
    final sup = asmFirstOrNull(_suppliers, (e) => e.id == _supplierId);
    await AsmDatabase.instance.createPurchaseOrder(
      companyId: widget.ctrl.activeCompanyId,
      branchId: widget.ctrl.activeBranchId,
      partyId: sup?.id,
      partyName: sup?.name ?? widget.ctrl.s.t('مورد نقدي', 'Cash Supplier'),
      currency: widget.ctrl.activeCurrency,
      items: _lines
          .map((l) => (productId: l.product.id, productName: l.product.name, qty: l.quantity, unitCost: l.unitPrice))
          .toList(),
      expectedDate: AsmFormatters.date(DateTime.now().add(const Duration(days: 5))),
      userName: widget.ctrl.activeUser?.name ?? 'User',
      notes: _notesCtrl.text.trim(),
    );
    widget.ctrl.play(AsmSoundType.success);
    setState(() {
      _lines.clear();
      _notesCtrl.clear();
    });
    _load();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('تم إصدار أمر الشراء بنجاح (PO)', 'Purchase Order created'))));
    }
  }

  Future<void> _submit() async {
    if (_lines.isEmpty || _warehouseId == null || _cashId == null) return;
    final sup = asmFirstOrNull(_suppliers, (e) => e.id == _supplierId);
    setState(() => _saving = true);
    try {
      final invId = await AsmDatabase.instance.postPurchase(
        companyId: widget.ctrl.activeCompanyId,
        branchId: widget.ctrl.activeBranchId,
        warehouseId: _warehouseId!,
        partyId: sup?.id,
        partyName: sup?.name ?? widget.ctrl.s.t('مورد نقدي', 'Cash Supplier'),
        currency: widget.ctrl.activeCurrency,
        exchangeRate: 1,
        items: _lines,
        extraCost: double.tryParse(_extraCostCtrl.text.trim()) ?? 0,
        paidAmount: double.tryParse(_paidCtrl.text.trim()) ?? 0,
        cashAccountId: _cashId!,
        userName: widget.ctrl.activeUser?.name ?? 'User',
        isReturn: _isReturn,
        notes: _notesCtrl.text.trim(),
      );

      if (_attachedDocPath.isNotEmpty) {
        await AsmDatabase.instance.addDocumentAttachment(
          companyId: widget.ctrl.activeCompanyId,
          title: 'فاتورة شراء #$invId',
          docType: 'purchase_receipt',
          refId: invId,
          filePath: _attachedDocPath,
          userName: widget.ctrl.activeUser?.name ?? 'User',
        );
      }

      widget.ctrl.play(AsmSoundType.success);
      setState(() {
        _lines.clear();
        _extraCostCtrl.text = '0';
        _paidCtrl.text = '0';
        _notesCtrl.clear();
        _attachedDocPath = '';
      });
      await widget.ctrl.reloadAll();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('تم ترحيل فاتورة الشراء وتحديث متوسط التكلفة والمخزون', 'Purchase posted & cost updated'))));
      }
    } catch (e) {
      widget.ctrl.play(AsmSoundType.error);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    return Column(
      children: [
        TabBar(
          controller: _tabCtrl,
          onTap: (_) => widget.ctrl.tap(),
          tabs: [
            Tab(icon: const Icon(Icons.shopping_bag), text: s.t('فواتير الشراء', 'Purchases')),
            Tab(icon: const Icon(Icons.assignment), text: s.t('أوامر الشراء (${_purchaseOrders.length})', 'Purchase Orders')),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  if (_reorderSuggestions.isNotEmpty) ...[
                    Card(
                      color: Colors.teal.withOpacity(0.08),
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(s.t('اقتراحات الشراء الذكية (بناءً على معدل السحب)', 'Smart Reorder Suggestions'),
                                style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                            const SizedBox(height: 8),
                            ..._reorderSuggestions.take(4).map((v) => ListTile(
                                  dense: true,
                                  contentPadding: EdgeInsets.zero,
                                  title: Text('${v.product.name} (${s.t('المتاح', 'Stock')}: ${AsmFormatters.number(v.product.totalStock)})'),
                                  subtitle: Text('${s.t('التغطية', 'Days left')}: ${v.daysRemaining > 365 ? '∞' : v.daysRemaining}d • ${s.t('المقترح', 'Reorder')}: ${v.suggestedReorderQty}'),
                                  trailing: OutlinedButton(
                                    onPressed: () {
                                      widget.ctrl.tap();
                                      setState(() {
                                        _lines.add(InvoiceLineDraft(
                                          product: v.product,
                                          quantity: v.suggestedReorderQty,
                                          unitPrice: v.product.costPrice,
                                          unitLabel: v.product.unit,
                                        ));
                                      });
                                    },
                                    child: Text(s.t('أضف للفاتورة', 'Add')),
                                  ),
                                )),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: Text(s.t('فاتورة مشتريات وتوزيع التكاليف', 'Purchase Invoice & Landing Cost'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold))),
                              FilterChip(label: Text(s.t('مرتجع شراء', 'Return')), selected: _isReturn, onSelected: (v) => setState(() => _isReturn = v)),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            children: [
                              SizedBox(
                                width: 220,
                                child: DropdownButtonFormField<int?>(
                                  value: _suppliers.any((e) => e.id == _supplierId) ? _supplierId : null,
                                  decoration: InputDecoration(labelText: s.t('المورد', 'Supplier')),
                                  items: [
                                    DropdownMenuItem(value: null, child: Text(s.t('مورد نقدي', 'Cash Supplier'))),
                                    ..._suppliers.map((e) => DropdownMenuItem(value: e.id, child: Text(e.name))),
                                  ],
                                  onChanged: (v) => setState(() => _supplierId = v),
                                ),
                              ),
                              SizedBox(
                                width: 180,
                                child: DropdownButtonFormField<int>(
                                  value: _warehouses.any((w) => w.id == _warehouseId) ? _warehouseId : null,
                                  decoration: InputDecoration(labelText: s.t('المستودع', 'Warehouse')),
                                  items: _warehouses.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                                  onChanged: (v) => setState(() => _warehouseId = v),
                                ),
                              ),
                              SizedBox(
                                width: 180,
                                child: DropdownButtonFormField<int>(
                                  value: _cashAccounts.any((c) => c.id == _cashId) ? _cashId : null,
                                  decoration: InputDecoration(labelText: s.t('الصندوق / البنك', 'Cash / Bank')),
                                  items: _cashAccounts.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
                                  onChanged: (v) => setState(() => _cashId = v),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 12),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(onPressed: _addItemDialog, icon: const Icon(Icons.add), label: Text(s.t('إضافة صنف', 'Add Item'))),
                              OutlinedButton.icon(onPressed: _pasteInvoiceTextDialog, icon: const Icon(Icons.qr_code_2), label: Text(s.t('فك QR / نص', 'ZATCA QR'))),
                              OutlinedButton.icon(
                                onPressed: () => _attachDoc(true),
                                icon: Icon(_attachedDocPath.isNotEmpty ? Icons.check_circle : Icons.camera_alt_outlined),
                                label: Text(_attachedDocPath.isNotEmpty ? s.t('تم إرفاق صورة', 'Photo Attached') : s.t('تصوير الفاتورة', 'Snap Receipt')),
                              ),
                              OutlinedButton.icon(
                                onPressed: () => _attachDoc(false),
                                icon: const Icon(Icons.photo_library_outlined),
                                label: Text(s.t('من المعرض', 'Gallery')),
                              ),
                            ],
                          ),
                          if (_lines.isNotEmpty) ...[
                            const SizedBox(height: 10),
                            ..._lines.asMap().entries.map((entry) {
                              final i = entry.key;
                              final l = entry.value;
                              return ListTile(
                                dense: true,
                                title: Text(l.product.name),
                                subtitle: Text('${l.quantity} × ${AsmFormatters.number(l.unitPrice)}'),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(AsmFormatters.number(l.lineTotal)),
                                    IconButton(
                                      icon: const Icon(Icons.delete_outline, color: Colors.red),
                                      onPressed: () {
                                        widget.ctrl.play(AsmSoundType.delete);
                                        setState(() => _lines.removeAt(i));
                                      },
                                    ),
                                  ],
                                ),
                              );
                            }),
                          ],
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _extraCostCtrl,
                                  keyboardType: TextInputType.number,
                                  onChanged: (_) => setState(() {}),
                                  decoration: InputDecoration(labelText: s.t('مصاريف شحن/تخليص', 'Shipping Cost')),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: TextField(
                                  controller: _paidCtrl,
                                  keyboardType: TextInputType.number,
                                  decoration: InputDecoration(labelText: s.t('المدفوع للمورد', 'Paid Amount')),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          TextField(controller: _notesCtrl, decoration: InputDecoration(labelText: s.t('ملاحظات', 'Notes'))),
                          const SizedBox(height: 14),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            alignment: WrapAlignment.spaceBetween,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              Text('${s.t('الإجمالي', 'Total')}: ${AsmFormatters.money(_total, currency: widget.ctrl.activeCurrency)}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  OutlinedButton(
                                    onPressed: _saving ? null : _saveAsPurchaseOrder,
                                    child: Text(s.t('أمر شراء PO', 'Save PO')),
                                  ),
                                  const SizedBox(width: 8),
                                  FilledButton.icon(
                                    onPressed: _saving ? null : _submit,
                                    icon: const Icon(Icons.save),
                                    label: Text(s.t('اعتماد الشراء', 'Post Purchase')),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(s.t('سجل فواتير المشتريات', 'Purchase History'), style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
                  const SizedBox(height: 8),
                  if (_purchases.isEmpty)
                    Card(child: Padding(padding: const EdgeInsets.all(24), child: Center(child: Text(s.noData))))
                  else
                    ..._purchases.map((p) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            title: Text('${p.invoiceNo} — ${p.partyName}'),
                            subtitle: Text('${p.createdAt.substring(0, 10)} | ${s.t('متبقي', 'Due')}: ${AsmFormatters.number(p.remainingAmount)}'),
                            trailing: Text(AsmFormatters.money(p.total, currency: p.currency), style: const TextStyle(fontWeight: FontWeight.bold)),
                          ),
                        )),
                ],
              ),
              // Purchase Orders Tab
              _purchaseOrders.isEmpty
                  ? Center(child: Text(s.t('لا توجد أوامر شراء — أضف أصنافاً واضغط "أمر شراء PO"', 'No Purchase Orders yet')))
                  : ListView.builder(
                      padding: const EdgeInsets.all(14),
                      itemCount: _purchaseOrders.length,
                      itemBuilder: (_, i) {
                        final po = _purchaseOrders[i];
                        final pending = po['status'] == 'pending';
                        return Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: Icon(pending ? Icons.pending_actions : Icons.check_circle, color: pending ? Colors.orange : Colors.green),
                            title: Text('${po['po_no']} — ${po['party_name']}', style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text('${po['expected_date']} • ${AsmFormatters.money(((po['total'] as num?) ?? 0).toDouble(), currency: '${po['currency']}')}'),
                            trailing: pending && _warehouseId != null && _cashId != null
                                ? FilledButton(
                                    onPressed: () async {
                                      await AsmDatabase.instance.convertPurchaseOrderToPurchase(
                                        poId: (po['id'] as num).toInt(),
                                        warehouseId: _warehouseId!,
                                        cashAccountId: _cashId!,
                                        userName: widget.ctrl.activeUser?.name ?? 'User',
                                      );
                                      widget.ctrl.play(AsmSoundType.success);
                                      await widget.ctrl.reloadAll();
                                      _load();
                                    },
                                    child: Text(s.t('استلام وفوترة', 'Receive')),
                                  )
                                : Chip(label: Text('${po['status']}')),
                          ),
                        );
                      },
                    ),
            ],
          ),
        ),
      ],
    );
  }
}
