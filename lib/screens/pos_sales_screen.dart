import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';
import '../services/native_hardware_service.dart';
import '../services/pdf_service.dart';
import '../services/sound_service.dart';
import '../state/asm_controller.dart';
import '../widgets/asm_widgets.dart';

class PosSalesScreen extends StatefulWidget {
  final AsmController ctrl;
  const PosSalesScreen({super.key, required this.ctrl});

  @override
  State<PosSalesScreen> createState() => _PosSalesScreenState();
}

class _PosSalesScreenState extends State<PosSalesScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final _searchCtrl = TextEditingController();
  final _discountCtrl = TextEditingController(text: '0');
  final _couponCtrl = TextEditingController();
  final _paidCtrl = TextEditingController();
  final _notesCtrl = TextEditingController();

  List<ProductModel> _products = [];
  List<PartyModel> _customers = [];
  List<WarehouseModel> _warehouses = [];
  List<CashAccountModel> _cashAccounts = [];
  List<InvoiceModel> _invoices = [];
  List<InvoiceModel> _heldInvoices = [];
  List<InvoiceModel> _quotations = [];
  List<Map<String, Object?>> _promoRules = [];

  final List<InvoiceLineDraft> _cart = [];
  int? _selectedCustomerId;
  int? _selectedWarehouseId;
  int? _selectedCashId;
  String _paymentMode = 'cash'; // cash, credit, mixed
  bool _isReturn = false;
  bool _redeemPoints = false;
  String _signatureData = '';
  int _installments = 0;
  double _couponPct = 0;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 4, vsync: this);
    _loadAll();
  }

  Future<void> _loadAll() async {
    final d = await AsmDatabase.instance.db;
    final prods = await AsmDatabase.instance.getProducts(widget.ctrl.activeCompanyId, query: _searchCtrl.text.trim());
    final custs = await AsmDatabase.instance.getParties(widget.ctrl.activeCompanyId, 'customer');
    final whRows = await d.query('warehouses', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId]);
    final cashRows = await d.query('cash_accounts', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId]);
    final invs = await AsmDatabase.instance.getInvoices(widget.ctrl.activeCompanyId, status: 'posted');
    final held = await AsmDatabase.instance.getInvoices(widget.ctrl.activeCompanyId, status: 'held');
    final quotes = await AsmDatabase.instance.getInvoices(widget.ctrl.activeCompanyId, status: 'quotation');
    final promos = await d.query('promo_rules', where: 'company_id = ? AND is_active = 1', whereArgs: [widget.ctrl.activeCompanyId]);

    if (mounted) {
      setState(() {
        _products = prods;
        _customers = custs;
        _warehouses = whRows.map(WarehouseModel.fromMap).toList();
        _cashAccounts = cashRows.map(CashAccountModel.fromMap).toList();
        _invoices = invs.where((i) => i.type == 'sale' || i.type == 'sale_return').toList();
        _heldInvoices = held;
        _quotations = quotes;
        _promoRules = promos;
        _selectedWarehouseId ??= _warehouses.isNotEmpty ? _warehouses.first.id : null;
        _selectedCashId ??= _cashAccounts.isNotEmpty ? _cashAccounts.first.id : null;
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    _discountCtrl.dispose();
    _couponCtrl.dispose();
    _paidCtrl.dispose();
    _notesCtrl.dispose();
    super.dispose();
  }

  double _resolvePriceForCustomer(ProductModel p) {
    final cust = asmFirstOrNull(_customers, (c) => c.id == _selectedCustomerId);
    if (cust != null && cust.priceTier == 'wholesale' && p.wholesalePrice > 0) {
      return p.wholesalePrice;
    }
    return p.salePrice;
  }

  PartyModel? get _selectedCustomer => asmFirstOrNull(_customers, (c) => c.id == _selectedCustomerId);

  int get _redeemablePoints {
    final c = _selectedCustomer;
    if (!_redeemPoints || c == null || c.loyaltyPoints < 10) return 0;
    return (c.loyaltyPoints ~/ 10) * 10;
  }

  double get _loyaltyDiscount => _redeemablePoints * 10.0;

  double get _promoDiscount {
    if (_cart.isEmpty || _promoRules.isEmpty) return 0;
    double savings = 0;
    final nowHour = DateTime.now().hour;
    for (final rule in _promoRules) {
      final type = '${rule['rule_type']}';
      final pid = (rule['product_id'] as num?)?.toInt();
      final minQty = ((rule['min_qty'] as num?) ?? 2).toDouble();
      final freeQty = ((rule['free_qty'] as num?) ?? 1).toDouble();
      final discPct = ((rule['discount_pct'] as num?) ?? 0).toDouble();
      final sH = ((rule['start_hour'] as num?) ?? 0).toInt();
      final eH = ((rule['end_hour'] as num?) ?? 23).toInt();

      if (type == 'happy_hour' && nowHour >= sH && nowHour <= eH && discPct > 0) {
        savings += _cartSubtotal * (discPct / 100.0);
      } else if (type == 'buy_x_get_y') {
        for (final line in _cart) {
          if (pid == null || line.product.id == pid) {
            final bundleSize = minQty + freeQty;
            if (bundleSize > 0 && line.quantity >= bundleSize) {
              final bundles = (line.quantity ~/ bundleSize);
              savings += bundles * freeQty * line.unitPrice;
            }
          }
        }
      } else if (type == 'tier_qty' && discPct > 0) {
        for (final line in _cart) {
          if ((pid == null || line.product.id == pid) && line.quantity >= minQty) {
            savings += line.lineSubtotal * (discPct / 100.0);
          }
        }
      }
    }
    return savings;
  }

  double get _cartSubtotal => _cart.fold(0.0, (a, b) => a + b.lineSubtotal);
  double get _cartCost => _cart.fold(0.0, (a, b) => a + (b.baseQty * b.product.costPrice));
  double get _cartTax {
    final fallbackRate = widget.ctrl.defaultTaxRate;
    return _cart.fold(0.0, (a, b) {
      final effRate = b.product.taxRate > 0 ? b.product.taxRate : fallbackRate;
      return a + ((b.lineSubtotal - b.discount).clamp(0, double.infinity) * (effRate / 100));
    });
  }

  double get _couponDiscount => _cartSubtotal * (_couponPct / 100.0);
  double get _invoiceDiscount =>
      (double.tryParse(_discountCtrl.text.trim()) ?? 0) + _couponDiscount + _loyaltyDiscount + _promoDiscount;
  double get _cartTotal => (_cartSubtotal - _invoiceDiscount + _cartTax).clamp(0, double.infinity);
  double get _estimatedMarginPct {
    final netRev = _cartTotal - _cartTax;
    if (netRev <= 0) return 0;
    return ((netRev - _cartCost) / netRev) * 100;
  }

  bool get _hasLossItem => _cart.any((l) => l.unitPrice < (l.product.costPrice * l.unitMultiplier));

  void _addProductToCart(
    ProductModel p, {
    String? unitLabel,
    double multiplier = 1,
    double? customUnitPrice,
  }) {
    widget.ctrl.play(AsmSoundType.scan);
    final uLabel = unitLabel ?? p.unit;
    final price = customUnitPrice ?? _resolvePriceForCustomer(p);
    final idx = _cart.indexWhere((e) => e.product.id == p.id && e.unitLabel == uLabel);
    setState(() {
      if (idx >= 0) {
        _cart[idx].quantity += 1;
      } else {
        _cart.add(InvoiceLineDraft(
          product: p,
          quantity: 1,
          unitPrice: price,
          unitLabel: uLabel,
          unitMultiplier: multiplier,
        ));
      }
      if (_paymentMode == 'cash') {
        _paidCtrl.text = _cartTotal.toStringAsFixed(2);
      }
    });
  }

  Future<void> _onBarcodeSubmit(String code) async {
    final q = code.trim();
    if (q.isEmpty) return;
    final match = await AsmDatabase.instance.lookupBarcode(widget.ctrl.activeCompanyId, q);
    if (match != null) {
      _addProductToCart(
        match.product,
        unitLabel: match.unitLabel,
        multiplier: match.multiplier,
        customUnitPrice: match.unitPrice,
      );
      _searchCtrl.clear();
      _loadAll();
    } else {
      widget.ctrl.play(AsmSoundType.warning);
    }
  }

  Future<void> _applyCoupon() async {
    final code = _couponCtrl.text.trim().toUpperCase();
    if (code.isEmpty) return;
    final d = await AsmDatabase.instance.db;
    final rows = await d.query('coupons', where: 'code = ? AND is_active = 1', whereArgs: [code]);
    if (rows.isEmpty) {
      widget.ctrl.play(AsmSoundType.error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('كود الكوبون غير صالح', 'Invalid coupon code'))));
      }
      return;
    }
    final pct = (rows.first['discount_percent'] as num).toDouble();
    widget.ctrl.play(AsmSoundType.success);
    setState(() => _couponPct = pct);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('تم تطبيق خصم $pct%', 'Applied $pct% coupon'))));
    }
  }

  Future<void> _submitInvoice({bool hold = false, bool isQuotation = false}) async {
    if (_cart.isEmpty) {
      widget.ctrl.play(AsmSoundType.warning);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('السلة فارغة', 'Cart is empty'))));
      return;
    }
    if (_selectedWarehouseId == null || _selectedCashId == null) return;

    final cust = _selectedCustomer;
    final paid = _paymentMode == 'cash'
        ? _cartTotal
        : _paymentMode == 'credit'
            ? 0.0
            : (double.tryParse(_paidCtrl.text.trim()) ?? 0.0);

    setState(() => _saving = true);
    try {
      final invId = await AsmDatabase.instance.postSale(
        companyId: widget.ctrl.activeCompanyId,
        branchId: widget.ctrl.activeBranchId,
        warehouseId: _selectedWarehouseId!,
        partyId: cust?.id,
        partyName: cust?.name ?? widget.ctrl.s.t('عميل نقدي', 'Cash Customer'),
        currency: widget.ctrl.activeCurrency,
        exchangeRate: 1,
        items: _cart,
        invoiceDiscount: _invoiceDiscount,
        paidAmount: paid,
        cashAccountId: _selectedCashId!,
        paymentMethod: _paymentMode,
        userName: widget.ctrl.activeUser?.name ?? 'Cashier',
        preventNegativeStock: widget.ctrl.preventNegativeStock,
        isReturn: !isQuotation && _isReturn,
        isHeld: hold,
        isQuotation: isQuotation,
        loyaltyPointsToRedeem: (hold || isQuotation) ? 0 : _redeemablePoints,
        installmentMonths: _installments,
        signatureData: _signatureData,
        customPrefix: widget.ctrl.invoicePrefix,
        notes: _notesCtrl.text.trim(),
      );

      widget.ctrl.play(hold || isQuotation ? AsmSoundType.success : AsmSoundType.cash);

      setState(() {
        _cart.clear();
        _discountCtrl.text = '0';
        _couponCtrl.clear();
        _couponPct = 0;
        _redeemPoints = false;
        _signatureData = '';
        _paidCtrl.clear();
        _notesCtrl.clear();
        _installments = 0;
      });
      await widget.ctrl.reloadAll();
      await _loadAll();

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(isQuotation
                ? widget.ctrl.s.t('تم حفظ عرض السعر #$invId دون خصم المخزون', 'Quotation saved #$invId')
                : hold
                    ? widget.ctrl.s.t('تم تعليق الفاتورة بنجاح', 'Invoice held')
                    : widget.ctrl.s.t('تم حفظ الفاتورة وترحيل القيد والمخزون #$invId', 'Invoice posted #$invId')),
            action: hold
                ? null
                : SnackBarAction(
                    label: isQuotation ? 'PDF' : widget.ctrl.s.t('إيصال حراري', '80mm PDF'),
                    onPressed: () {
                      final comp = widget.ctrl.activeCompany;
                      if (comp != null) {
                        PdfService.printInvoiceById(
                          invId,
                          comp,
                          widget.ctrl.isAr,
                          thermal80mm: !isQuotation,
                          footerNote: widget.ctrl.receiptFooter,
                        );
                      }
                    },
                  ),
          ),
        );
      }
    } catch (e) {
      widget.ctrl.play(AsmSoundType.error);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _printBluetoothInvoice(InvoiceModel inv) async {
    widget.ctrl.tap();
    final addr = widget.ctrl.printerAddress;
    final comp = widget.ctrl.activeCompany;
    if (comp == null) return;
    if (addr.isEmpty) {
      widget.ctrl.play(AsmSoundType.warning);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(widget.ctrl.s.t('يرجى اختيار طابعة بلوتوث أولاً من الإعدادات', 'Select a Bluetooth printer in Settings first'))),
      );
      return;
    }
    final d = await AsmDatabase.instance.db;
    final items = await d.query('invoice_items', where: 'invoice_id = ?', whereArgs: [inv.id]);
    final text = PdfService.buildEscPosPlainReceipt(
      company: comp,
      invoice: inv,
      items: items,
      isAr: widget.ctrl.isAr,
      widthChars: widget.ctrl.printerWidthMm == 58 ? 24 : 32,
      footerNote: widget.ctrl.receiptFooter,
    );
    final res = await NativeHardwareService.printEscPos(
      address: addr,
      text: text,
      openDrawer: widget.ctrl.autoOpenDrawer,
    );
    widget.ctrl.play(res.ok ? AsmSoundType.success : AsmSoundType.error);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(res.message)));
    }
  }

  Future<void> _showZatcaXmlDialog(InvoiceModel inv) async {
    widget.ctrl.tap();
    final comp = widget.ctrl.activeCompany;
    if (comp == null) return;
    final d = await AsmDatabase.instance.db;
    final items = await d.query('invoice_items', where: 'invoice_id = ?', whereArgs: [inv.id]);
    final xml = PdfService.generateZatcaPhase2UblXml(company: comp, invoice: inv, items: items);
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${widget.ctrl.s.t('فاتورة إلكترونية UBL 2.1 XML', 'E-Invoice UBL 2.1 XML')} • ${inv.invoiceNo}'),
        content: SizedBox(
          width: 420,
          height: 320,
          child: SingleChildScrollView(
            child: SelectableText(xml, style: const TextStyle(fontFamily: 'monospace', fontSize: 11)),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(widget.ctrl.s.close)),
          FilledButton.icon(
            onPressed: () {
              Clipboard.setData(ClipboardData(text: xml));
              widget.ctrl.play(AsmSoundType.success);
              Navigator.pop(ctx);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(content: Text(widget.ctrl.s.t('تم نسخ XML الفاتورة الإلكترونية', 'Copied UBL 2.1 XML'))),
              );
            },
            icon: const Icon(Icons.copy),
            label: Text(widget.ctrl.s.t('نسخ XML', 'Copy XML')),
          ),
        ],
      ),
    );
  }

  Future<void> _deliveryNoteDialog(InvoiceModel inv) async {
    widget.ctrl.tap();
    final driverCtrl = TextEditingController();
    final addrCtrl = TextEditingController();
    String sig = '';
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${widget.ctrl.s.t('إشعار تسليم', 'Delivery Note')} • ${inv.invoiceNo}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: driverCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم السائق / المندوب', 'Driver Name'))),
              const SizedBox(height: 8),
              TextField(controller: addrCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('عنوان التسليم', 'Delivery Address'))),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final sData = await showDialog<String>(context: ctx, builder: (_) => AsmSignaturePadDialog(isAr: widget.ctrl.isAr));
                  if (sData != null && sData.isNotEmpty) setD(() => sig = sData);
                },
                icon: Icon(sig.isNotEmpty ? Icons.verified : Icons.draw),
                label: Text(sig.isNotEmpty ? widget.ctrl.s.t('تم توقيع المستلم ✓', 'Signed ✓') : widget.ctrl.s.t('توقيع المستلم', 'Receiver Signature')),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(widget.ctrl.s.save)),
          ],
        ),
      ),
    );
    if (ok == true) {
      await AsmDatabase.instance.createDeliveryNote(
        companyId: widget.ctrl.activeCompanyId,
        invoiceId: inv.id,
        customerName: inv.partyName,
        driverName: driverCtrl.text.trim(),
        address: addrCtrl.text.trim(),
        signatureData: sig,
      );
      widget.ctrl.play(AsmSoundType.success);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.ctrl.s.t('تم إصدار وحفظ إشعار التسليم', 'Delivery Note saved'))),
        );
      }
    }
    driverCtrl.dispose();
    addrCtrl.dispose();
  }

  Future<void> _resumeHeld(InvoiceModel held) async {
    widget.ctrl.tap();
    final d = await AsmDatabase.instance.db;
    final itemRows = await d.query('invoice_items', where: 'invoice_id = ?', whereArgs: [held.id]);
    final restored = <InvoiceLineDraft>[];
    for (final r in itemRows) {
      final pid = (r['product_id'] as num).toInt();
      final pMatch = _products.where((e) => e.id == pid);
      if (pMatch.isNotEmpty) {
        restored.add(InvoiceLineDraft(
          product: pMatch.first,
          quantity: (r['quantity'] as num).toDouble(),
          unitPrice: (r['unit_price'] as num).toDouble(),
          discount: (r['discount'] as num).toDouble(),
          unitLabel: r['unit_label'] as String,
          unitMultiplier: (r['unit_multiplier'] as num).toDouble(),
        ));
      }
    }
    await d.delete('invoice_items', where: 'invoice_id = ?', whereArgs: [held.id]);
    await d.delete('invoices', where: 'id = ?', whereArgs: [held.id]);
    setState(() {
      _cart
        ..clear()
        ..addAll(restored);
      _selectedCustomerId = held.partyId;
      _tabCtrl.animateTo(0);
    });
    _loadAll();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    return Column(
      children: [
        TabBar(
          controller: _tabCtrl,
          isScrollable: true,
          onTap: (_) => widget.ctrl.tap(),
          tabs: [
            Tab(icon: const Icon(Icons.point_of_sale), text: s.t('نقطة البيع POS', 'POS Cashier')),
            Tab(icon: const Icon(Icons.receipt_long), text: s.t('الفواتير (${_invoices.length})', 'Invoices (${_invoices.length})')),
            Tab(icon: const Icon(Icons.request_quote), text: s.t('عروض الأسعار (${_quotations.length})', 'Quotes (${_quotations.length})')),
            Tab(icon: const Icon(Icons.pause_circle), text: s.t('المعلقة (${_heldInvoices.length})', 'Held (${_heldInvoices.length})')),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabCtrl,
            children: [
              _buildPosTab(context),
              _buildInvoicesTab(context),
              _buildQuotationsTab(context),
              _buildHeldTab(context),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildPosTab(BuildContext context) {
    final s = widget.ctrl.s;
    final isWide = MediaQuery.of(context).size.width >= 850;

    final productPanel = Column(
      children: [
        Padding(
          padding: const EdgeInsets.all(10),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => _loadAll(),
                  onSubmitted: _onBarcodeSubmit,
                  decoration: InputDecoration(
                    hintText: s.t('ابحث بالاسم أو امسح الباركود المتعدد / SKU...', 'Search name, Multi-Barcode or SKU...'),
                    prefixIcon: const Icon(Icons.qr_code_scanner),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: Text(s.t('مرتجع', 'Return')),
                selected: _isReturn,
                onSelected: (v) {
                  widget.ctrl.tap();
                  setState(() => _isReturn = v);
                },
              ),
            ],
          ),
        ),
        Expanded(
          child: _products.isEmpty
              ? Center(child: Text(s.t('لا توجد منتجات — أضف منتجات من قسم المخزون', 'No products yet — add products in Inventory')))
              : GridView.builder(
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: isWide ? 3 : 2,
                    childAspectRatio: 1.4,
                    crossAxisSpacing: 8,
                    mainAxisSpacing: 8,
                  ),
                  itemCount: _products.length,
                  itemBuilder: (_, i) {
                    final p = _products[i];
                    final activePrice = _resolvePriceForCustomer(p);
                    return Card(
                      child: InkWell(
                        onTap: () => _addProductToCart(p),
                        borderRadius: BorderRadius.circular(widget.ctrl.cornerRadius),
                        child: Padding(
                          padding: const EdgeInsets.all(10),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(p.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold)),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(AsmFormatters.money(activePrice, currency: widget.ctrl.activeCurrency),
                                      style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold, fontSize: 12)),
                                  Chip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text('${AsmFormatters.number(p.totalStock)} ${p.unit}', style: const TextStyle(fontSize: 10)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );

    final cartPanel = Card(
      margin: const EdgeInsets.all(10),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<int?>(
                    value: _customers.any((c) => c.id == _selectedCustomerId) ? _selectedCustomerId : null,
                    decoration: InputDecoration(labelText: s.t('العميل (تسعير تلقائي)', 'Customer (Auto Tier)'), isDense: true),
                    items: [
                      DropdownMenuItem(value: null, child: Text(s.t('عميل نقدي (تجزئة)', 'Cash Walk-in'))),
                      ..._customers.map((c) => DropdownMenuItem(value: c.id, child: Text('${c.name} [${c.priceTier}]'))),
                    ],
                    onChanged: (v) {
                      widget.ctrl.tap();
                      setState(() {
                        _selectedCustomerId = v;
                        final cust = asmFirstOrNull(_customers, (c) => c.id == v);
                        for (final line in _cart) {
                          line.unitPrice = _resolvePriceForCustomer(line.product);
                        }
                        if (cust != null && cust.discountPercent > 0) {
                          _couponPct = cust.discountPercent;
                        }
                      });
                    },
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<int>(
                    value: _cashAccounts.any((c) => c.id == _selectedCashId) ? _selectedCashId : null,
                    decoration: InputDecoration(labelText: s.t('الصندوق', 'Cashbox'), isDense: true),
                    items: _cashAccounts.map((c) => DropdownMenuItem(value: c.id, child: Text(c.name))).toList(),
                    onChanged: (v) => setState(() => _selectedCashId = v),
                  ),
                ),
              ],
            ),
            if (_hasLossItem)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(color: Colors.red.withOpacity(0.15), borderRadius: BorderRadius.circular(8)),
                  child: Text(s.t('⚠️ تحذير: يوجد صنف بسعر بيع أقل من التكلفة!', '⚠️ Warning: Item sold below cost!'),
                      style: const TextStyle(color: Colors.red, fontSize: 12, fontWeight: FontWeight.bold)),
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: _cart.isEmpty
                  ? Center(child: Text(s.t('اضغط على صنف لإضافته للسلة', 'Tap a product to add to cart')))
                  : ListView.separated(
                      itemCount: _cart.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final line = _cart[i];
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          title: Text(line.product.name),
                          subtitle: Text('${AsmFormatters.number(line.unitPrice)} × ${AsmFormatters.number(line.quantity)} ${line.unitLabel}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                icon: const Icon(Icons.remove_circle_outline, size: 20),
                                onPressed: () {
                                  widget.ctrl.tap();
                                  setState(() {
                                    if (line.quantity > 1) {
                                      line.quantity -= 1;
                                    } else {
                                      _cart.removeAt(i);
                                    }
                                  });
                                },
                              ),
                              Text(AsmFormatters.number(line.lineTotal), style: const TextStyle(fontWeight: FontWeight.bold)),
                              IconButton(
                                icon: const Icon(Icons.add_circle_outline, size: 20),
                                onPressed: () {
                                  widget.ctrl.tap();
                                  setState(() => line.quantity += 1);
                                },
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _discountCtrl,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: InputDecoration(labelText: s.t('خصم نقدي', 'Discount'), isDense: true),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: TextField(
                    controller: _couponCtrl,
                    decoration: InputDecoration(
                      labelText: s.t('كوبون', 'Coupon'),
                      isDense: true,
                      suffixIcon: IconButton(icon: const Icon(Icons.check, size: 18), onPressed: _applyCoupon),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: [
                ButtonSegment(value: 'cash', label: Text(s.t('نقد', 'Cash'))),
                ButtonSegment(value: 'credit', label: Text(s.t('آجل', 'Credit'))),
                ButtonSegment(value: 'mixed', label: Text(s.t('مختلط', 'Split'))),
              ],
              selected: {_paymentMode},
              onSelectionChanged: (v) {
                widget.ctrl.tap();
                setState(() {
                  _paymentMode = v.first;
                  if (_paymentMode == 'cash') _paidCtrl.text = _cartTotal.toStringAsFixed(2);
                  if (_paymentMode == 'credit') _paidCtrl.text = '0';
                });
              },
            ),
            if (_paymentMode != 'cash') ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  if (_paymentMode == 'mixed')
                    Expanded(
                      child: TextField(
                        controller: _paidCtrl,
                        keyboardType: TextInputType.number,
                        decoration: InputDecoration(labelText: s.t('المدفوع الآن', 'Paid Now'), isDense: true),
                      ),
                    ),
                  if (_paymentMode == 'mixed') const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<int>(
                      value: [0, 3, 6, 12].contains(_installments) ? _installments : 0,
                      decoration: InputDecoration(labelText: s.t('جدولة أقساط', 'Installments'), isDense: true),
                      items: [0, 3, 6, 12]
                          .map((m) => DropdownMenuItem(value: m, child: Text(m == 0 ? s.t('دفعة واحدة', 'Single Due') : '$m ${s.t('أشهر', 'months')}')))
                          .toList(),
                      onChanged: (v) => setState(() => _installments = v ?? 0),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                if (_promoDiscount > 0)
                  Chip(
                    avatar: const Icon(Icons.local_offer, size: 16, color: Colors.green),
                    label: Text('${s.t('خصم عرض', 'Promo')}: -${AsmFormatters.number(_promoDiscount)}', style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.green)),
                  ),
                if ((_selectedCustomer?.loyaltyPoints ?? 0) >= 10)
                  FilterChip(
                    avatar: const Icon(Icons.stars, size: 16, color: Colors.amber),
                    label: Text(s.t('استبدال ${_selectedCustomer!.loyaltyPoints} نقطة', 'Redeem ${_selectedCustomer!.loyaltyPoints} pts')),
                    selected: _redeemPoints,
                    onSelected: (v) {
                      widget.ctrl.tap();
                      setState(() => _redeemPoints = v);
                    },
                  ),
                ActionChip(
                  avatar: Icon(_signatureData.isNotEmpty ? Icons.verified : Icons.draw, size: 16),
                  label: Text(_signatureData.isNotEmpty ? s.t('تم التوقيع ✓', 'Signed ✓') : s.t('توقيع العميل', 'Signature')),
                  onPressed: () async {
                    widget.ctrl.tap();
                    final sig = await showDialog<String>(
                      context: context,
                      builder: (_) => AsmSignaturePadDialog(isAr: widget.ctrl.isAr),
                    );
                    if (sig != null && sig.isNotEmpty) {
                      widget.ctrl.play(AsmSoundType.success);
                      setState(() => _signatureData = sig);
                    }
                  },
                ),
                if (_cart.isNotEmpty)
                  Chip(
                    visualDensity: VisualDensity.compact,
                    label: Text(
                      '${s.t('هامش الربح', 'Margin')}: ${_estimatedMarginPct.toStringAsFixed(1)}%',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: _estimatedMarginPct >= 10 ? Colors.green.shade700 : Colors.orange.shade800,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(s.t('الإجمالي النهائي:', 'Grand Total:'), style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                Text(
                  AsmFormatters.money(_cartTotal, currency: widget.ctrl.activeCurrency),
                  style: TextStyle(fontWeight: FontWeight.w900, fontSize: 18, color: Theme.of(context).colorScheme.primary),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                OutlinedButton(
                  onPressed: _saving ? null : () => _submitInvoice(hold: true),
                  child: Text(s.t('تعليق', 'Hold')),
                ),
                const SizedBox(width: 6),
                OutlinedButton(
                  onPressed: _saving ? null : () => _submitInvoice(isQuotation: true),
                  child: Text(s.t('عرض سعر', 'Quote')),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _saving ? null : () => _submitInvoice(hold: false),
                    icon: const Icon(Icons.check_circle),
                    label: Text(_isReturn ? s.t('حفظ المرتجع', 'Post Return') : s.t('اعتماد البيع', 'Post Sale')),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );

    if (isWide) {
      return Row(
        children: [
          Expanded(flex: 3, child: productPanel),
          Expanded(flex: 2, child: cartPanel),
        ],
      );
    }

    return Column(
      children: [
        Expanded(flex: 5, child: productPanel),
        Expanded(flex: 6, child: cartPanel),
      ],
    );
  }

  Widget _buildInvoicesTab(BuildContext context) {
    final s = widget.ctrl.s;
    if (_invoices.isEmpty) return Center(child: Text(s.noData));
    return ListView.separated(
      padding: const EdgeInsets.all(12),
      itemCount: _invoices.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, i) {
        final inv = _invoices[i];
        return Card(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: inv.type == 'sale_return' ? Colors.orange.withOpacity(0.15) : Colors.green.withOpacity(0.15),
                      child: Icon(inv.type == 'sale_return' ? Icons.undo : Icons.receipt,
                          color: inv.type == 'sale_return' ? Colors.orange : Colors.green),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${inv.invoiceNo} — ${inv.partyName}', style: const TextStyle(fontWeight: FontWeight.bold)),
                          Text(
                            '${inv.createdAt.substring(0, 16)} | ${s.t('الربح', 'Profit')}: ${AsmFormatters.money(inv.profit, currency: inv.currency, hide: widget.ctrl.hideBalances)}',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(AsmFormatters.money(inv.total, currency: inv.currency), style: const TextStyle(fontWeight: FontWeight.bold)),
                        if (inv.remainingAmount > 0)
                          Text('${s.t('متبقي', 'Due')}: ${AsmFormatters.number(inv.remainingAmount)}', style: const TextStyle(color: Colors.red, fontSize: 11)),
                      ],
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  children: [
                    IconButton(
                      tooltip: s.t('طباعة A4 PDF', 'A4 PDF'),
                      icon: const Icon(Icons.picture_as_pdf, size: 20),
                      onPressed: () {
                        widget.ctrl.tap();
                        final comp = widget.ctrl.activeCompany;
                        if (comp != null) PdfService.printInvoiceById(inv.id, comp, widget.ctrl.isAr, footerNote: widget.ctrl.receiptFooter);
                      },
                    ),
                    IconButton(
                      tooltip: s.t('إيصال حراري 80mm', 'Thermal 80mm'),
                      icon: const Icon(Icons.receipt_outlined, size: 20),
                      onPressed: () {
                        widget.ctrl.tap();
                        final comp = widget.ctrl.activeCompany;
                        if (comp != null) PdfService.printInvoiceById(inv.id, comp, widget.ctrl.isAr, thermal80mm: true, footerNote: widget.ctrl.receiptFooter);
                      },
                    ),
                    IconButton(
                      tooltip: s.t('طابعة بلوتوث ESC/POS', 'Bluetooth ESC/POS'),
                      icon: const Icon(Icons.print, size: 20, color: Colors.indigo),
                      onPressed: () => _printBluetoothInvoice(inv),
                    ),
                    IconButton(
                      tooltip: 'ZATCA UBL XML',
                      icon: const Icon(Icons.code, size: 20, color: Colors.teal),
                      onPressed: () => _showZatcaXmlDialog(inv),
                    ),
                    IconButton(
                      tooltip: s.t('إشعار تسليم', 'Delivery Note'),
                      icon: const Icon(Icons.local_shipping_outlined, size: 20),
                      onPressed: () => _deliveryNoteDialog(inv),
                    ),
                    IconButton(
                      tooltip: s.t('إرفاق صورة', 'Attach Photo'),
                      icon: const Icon(Icons.attach_file, size: 20),
                      onPressed: () async {
                        final path = await NativeHardwareService.pickDocumentImage(fromCamera: false);
                        if (path != null && path.isNotEmpty) {
                          await AsmDatabase.instance.addDocumentAttachment(
                            companyId: widget.ctrl.activeCompanyId,
                            title: 'مرفق ${inv.invoiceNo}',
                            docType: 'invoice_attachment',
                            refId: inv.id,
                            filePath: path,
                            userName: widget.ctrl.activeUser?.name ?? 'User',
                          );
                          widget.ctrl.play(AsmSoundType.success);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(s.t('تم إرفاق المستند بالفاتورة', 'Attachment saved'))));
                          }
                        }
                      },
                    ),
                    if (widget.ctrl.activeUser?.canDelete ?? true)
                      IconButton(
                        tooltip: s.delete,
                        icon: const Icon(Icons.delete_outline, color: Colors.red, size: 20),
                        onPressed: () async {
                          await AsmDatabase.instance.softDeleteInvoice(
                            invoiceId: inv.id,
                            userName: widget.ctrl.activeUser?.name ?? 'User',
                          );
                          widget.ctrl.play(AsmSoundType.delete);
                          await widget.ctrl.reloadAll();
                          _loadAll();
                        },
                      ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildQuotationsTab(BuildContext context) {
    final s = widget.ctrl.s;
    if (_quotations.isEmpty) return Center(child: Text(s.noData));
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _quotations.length,
      itemBuilder: (_, i) {
        final q = _quotations[i];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            leading: const CircleAvatar(child: Icon(Icons.request_quote)),
            title: Text('${q.invoiceNo} — ${q.partyName}', style: const TextStyle(fontWeight: FontWeight.bold)),
            subtitle: Text('${q.createdAt.substring(0, 10)} • ${AsmFormatters.money(q.total, currency: q.currency)}'),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'PDF',
                  icon: const Icon(Icons.picture_as_pdf),
                  onPressed: () {
                    widget.ctrl.tap();
                    final comp = widget.ctrl.activeCompany;
                    if (comp != null) PdfService.printInvoiceById(q.id, comp, widget.ctrl.isAr, footerNote: widget.ctrl.receiptFooter);
                  },
                ),
                FilledButton(
                  onPressed: (_selectedWarehouseId == null || _selectedCashId == null)
                      ? null
                      : () async {
                          try {
                            final newId = await AsmDatabase.instance.convertQuotationToSale(
                              quoteId: q.id,
                              warehouseId: _selectedWarehouseId!,
                              cashAccountId: _selectedCashId!,
                              userName: widget.ctrl.activeUser?.name ?? 'Cashier',
                              preventNegativeStock: widget.ctrl.preventNegativeStock,
                            );
                            widget.ctrl.play(AsmSoundType.cash);
                            await widget.ctrl.reloadAll();
                            await _loadAll();
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                SnackBar(content: Text(s.t('تم تحويل عرض السعر إلى فاتورة مبيعات #$newId', 'Converted to Sale Invoice #$newId'))),
                              );
                            }
                          } catch (e) {
                            widget.ctrl.play(AsmSoundType.error);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                            }
                          }
                        },
                  child: Text(s.t('تحويل لفاتورة', 'Convert')),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildHeldTab(BuildContext context) {
    final s = widget.ctrl.s;
    if (_heldInvoices.isEmpty) return Center(child: Text(s.noData));
    return ListView.builder(
      padding: const EdgeInsets.all(12),
      itemCount: _heldInvoices.length,
      itemBuilder: (_, i) {
        final h = _heldInvoices[i];
        return Card(
          margin: const EdgeInsets.only(bottom: 8),
          child: ListTile(
            title: Text('${h.invoiceNo} — ${h.partyName}'),
            subtitle: Text('${s.t('الإجمالي', 'Total')}: ${AsmFormatters.money(h.total, currency: h.currency)}'),
            trailing: FilledButton.icon(
              onPressed: () => _resumeHeld(h),
              icon: const Icon(Icons.play_arrow),
              label: Text(s.t('استرجاع', 'Resume')),
            ),
          ),
        );
      },
    );
  }
}
