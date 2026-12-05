import 'package:flutter/material.dart';
import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';
import '../services/native_hardware_service.dart';
import '../services/sound_service.dart';
import '../state/asm_controller.dart';

class InventoryScreen extends StatefulWidget {
  final AsmController ctrl;
  const InventoryScreen({super.key, required this.ctrl});

  @override
  State<InventoryScreen> createState() => _InventoryScreenState();
}

class _InventoryScreenState extends State<InventoryScreen> with SingleTickerProviderStateMixin {
  late TabController _tabCtrl;
  final _searchCtrl = TextEditingController();
  final _serialSearchCtrl = TextEditingController();
  List<ProductModel> _products = [];
  List<WarehouseModel> _warehouses = [];
  List<Map<String, Object?>> _movements = [];
  List<StockVelocityModel> _velocity = [];
  List<Map<String, Object?>> _batches = [];
  List<Map<String, Object?>> _serials = [];
  List<Map<String, Object?>> _promos = [];
  bool _deadOnly = false;

  @override
  void initState() {
    super.initState();
    _tabCtrl = TabController(length: 5, vsync: this);
    _load();
  }

  Future<void> _load() async {
    final d = await AsmDatabase.instance.db;
    final prods = await AsmDatabase.instance.getProducts(widget.ctrl.activeCompanyId, query: _searchCtrl.text.trim());
    final wh = (await d.query('warehouses', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId])).map(WarehouseModel.fromMap).toList();
    final movs = await d.rawQuery('''
      SELECT sm.*, p.name AS product_name, w.name AS warehouse_name
      FROM stock_movements sm
      JOIN products p ON p.id = sm.product_id
      JOIN warehouses w ON w.id = sm.warehouse_id
      WHERE sm.company_id = ?
      ORDER BY sm.id DESC LIMIT 80
    ''', [widget.ctrl.activeCompanyId]);
    final vel = await AsmDatabase.instance.getStockVelocity(widget.ctrl.activeCompanyId);
    final batches = await d.rawQuery('''
      SELECT b.*, p.name AS product_name, w.name AS warehouse_name
      FROM product_batches b
      JOIN products p ON p.id = b.product_id
      JOIN warehouses w ON w.id = b.warehouse_id
      WHERE b.company_id = ? AND b.qty > 0
      ORDER BY CASE WHEN b.expiry_date = '' THEN '9999-12-31' ELSE b.expiry_date END ASC
    ''', [widget.ctrl.activeCompanyId]);
    final serials = await AsmDatabase.instance.searchSerials(widget.ctrl.activeCompanyId, query: _serialSearchCtrl.text.trim());
    final promos = await d.query('promo_rules', where: 'company_id = ?', whereArgs: [widget.ctrl.activeCompanyId], orderBy: 'id DESC');

    if (mounted) {
      setState(() {
        _products = prods;
        _warehouses = wh;
        _movements = movs;
        _velocity = vel;
        _batches = batches;
        _serials = serials;
        _promos = promos;
      });
    }
  }

  @override
  void dispose() {
    _tabCtrl.dispose();
    _searchCtrl.dispose();
    _serialSearchCtrl.dispose();
    super.dispose();
  }

  Future<void> _importProductsCsvDialog() async {
    widget.ctrl.tap();
    if (_warehouses.isEmpty) return;
    final csvCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('استيراد جماعي للأصناف (Excel / CSV)', 'Bulk Import Products (CSV)')),
        content: SizedBox(
          width: 400,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                widget.ctrl.s.t('الصيغة: الاسم, SKU, التكلفة, سعر_البيع, الكمية, الوحدة', 'Format: Name, SKU, Cost, SalePrice, Qty, Unit'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: () async {
                  final fileText = await NativeHardwareService.pickTextFile();
                  if (fileText != null && fileText.isNotEmpty) {
                    csvCtrl.text = fileText;
                  }
                },
                icon: const Icon(Icons.folder_open),
                label: Text(widget.ctrl.s.t('اختيار ملف CSV من الهاتف', 'Pick CSV File from Phone')),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: csvCtrl,
                maxLines: 6,
                decoration: InputDecoration(
                  hintText: 'شاي ليبتون,1001,800,1000,50,علبة\nسكر ناعم 5كجم,1002,2500,3000,30,كيس',
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(widget.ctrl.s.t('استيراد الآن', 'Import'))),
        ],
      ),
    );
    if (ok == true && csvCtrl.text.trim().isNotEmpty) {
      final cnt = await AsmDatabase.instance.importProductsCsv(
        companyId: widget.ctrl.activeCompanyId,
        warehouseId: _warehouses.first.id,
        csvText: csvCtrl.text,
        userName: widget.ctrl.activeUser?.name ?? 'User',
      );
      widget.ctrl.play(AsmSoundType.success);
      await widget.ctrl.reloadAll();
      await _load();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(widget.ctrl.s.t('تم استيراد $cnt صنف بنجاح', 'Imported $cnt products'))),
        );
      }
    }
    csvCtrl.dispose();
  }

  Future<void> _addOrEditProduct([ProductModel? existing]) async {
    widget.ctrl.tap();
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final skuCtrl = TextEditingController(text: existing?.sku ?? 'SKU-${DateTime.now().millisecondsSinceEpoch % 100000}');
    final barcodeCtrl = TextEditingController(text: existing?.barcode ?? '');
    final catCtrl = TextEditingController(text: existing?.category ?? 'عام');
    final unitCtrl = TextEditingController(text: existing?.unit ?? 'حبة');
    final costCtrl = TextEditingController(text: (existing?.costPrice ?? 0).toString());
    final priceCtrl = TextEditingController(text: (existing?.salePrice ?? 0).toString());
    final wholesaleCtrl = TextEditingController(text: (existing?.wholesalePrice ?? 0).toString());
    final minCtrl = TextEditingController(text: (existing?.minStock ?? 5).toString());
    final batchCtrl = TextEditingController(text: existing?.batchNumber ?? '');
    final expCtrl = TextEditingController(text: existing?.expiryDate ?? '');
    final initQtyCtrl = TextEditingController(text: '0');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(existing == null ? widget.ctrl.s.t('إضافة منتج جديد', 'Add Product') : widget.ctrl.s.t('تعديل المنتج', 'Edit Product')),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 390,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم المنتج *', 'Product Name *'))),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: skuCtrl, decoration: const InputDecoration(labelText: 'SKU'))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: barcodeCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الباركود', 'Barcode')))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: catCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('التصنيف', 'Category')))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: unitCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الوحدة', 'Unit')))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: costCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('سعر الشراء', 'Cost')))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: priceCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('سعر البيع', 'Sale Price')))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: wholesaleCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('سعر الجملة', 'Wholesale')))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: minCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الحد الأدنى', 'Min Stock')))),
                  ],
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(child: TextField(controller: batchCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('رقم التشغيلة', 'Batch No')))),
                    const SizedBox(width: 8),
                    Expanded(child: TextField(controller: expCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('انتهاء الصلاحية (YYYY-MM-DD)', 'Expiry')))),
                  ],
                ),
                if (existing == null) ...[
                  const SizedBox(height: 8),
                  TextField(controller: initQtyCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الرصيد الافتتاحي في المستودع الرئيسي', 'Opening Stock'))),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              final name = nameCtrl.text.trim();
              if (name.isEmpty) return;
              final d = await AsmDatabase.instance.db;
              final data = {
                'company_id': widget.ctrl.activeCompanyId,
                'sku': skuCtrl.text.trim(),
                'barcode': barcodeCtrl.text.trim(),
                'name': name,
                'category': catCtrl.text.trim(),
                'unit': unitCtrl.text.trim(),
                'cost_price': double.tryParse(costCtrl.text.trim()) ?? 0,
                'sale_price': double.tryParse(priceCtrl.text.trim()) ?? 0,
                'wholesale_price': double.tryParse(wholesaleCtrl.text.trim()) ?? 0,
                'min_stock': double.tryParse(minCtrl.text.trim()) ?? 5,
                'batch_number': batchCtrl.text.trim(),
                'expiry_date': expCtrl.text.trim(),
                'tax_rate': widget.ctrl.defaultTaxRate,
              };
              if (existing == null) {
                data['created_at'] = AsmFormatters.isoNow();
                final pid = await d.insert('products', data);
                final initQty = double.tryParse(initQtyCtrl.text.trim()) ?? 0;
                if (initQty > 0 && _warehouses.isNotEmpty) {
                  await AsmDatabase.instance.adjustStock(
                    companyId: widget.ctrl.activeCompanyId,
                    branchId: widget.ctrl.activeBranchId,
                    warehouseId: _warehouses.first.id,
                    productId: pid,
                    countedQty: initQty,
                    userName: widget.ctrl.activeUser?.name ?? 'User',
                    notes: 'رصيد افتتاحي',
                  );
                }
              } else {
                await d.update('products', data, where: 'id = ?', whereArgs: [existing.id]);
              }
              widget.ctrl.play(AsmSoundType.success);
              if (mounted) Navigator.pop(context, true);
            },
            child: Text(widget.ctrl.s.save),
          ),
        ],
      ),
    );
    nameCtrl.dispose();
    skuCtrl.dispose();
    barcodeCtrl.dispose();
    catCtrl.dispose();
    unitCtrl.dispose();
    costCtrl.dispose();
    priceCtrl.dispose();
    wholesaleCtrl.dispose();
    minCtrl.dispose();
    batchCtrl.dispose();
    expCtrl.dispose();
    initQtyCtrl.dispose();

    if (ok == true) {
      await widget.ctrl.reloadAll();
      _load();
    }
  }

  Future<void> _addBatchDialog() async {
    if (_products.isEmpty || _warehouses.isEmpty) return;
    int prodId = _products.first.id;
    int whId = _warehouses.first.id;
    final batchCtrl = TextEditingController(text: 'B-${DateTime.now().millisecondsSinceEpoch % 10000}');
    final expCtrl = TextEditingController(text: AsmFormatters.date(DateTime.now().add(const Duration(days: 180))));
    final qtyCtrl = TextEditingController(text: '10');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('تسجيل دفعة وصلاحية (FEFO Batch)', 'Register Batch / Lot')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                value: _products.any((p) => p.id == prodId) ? prodId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('المنتج', 'Product')),
                items: _products.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))).toList(),
                onChanged: (v) => setD(() => prodId = v ?? prodId),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: _warehouses.any((w) => w.id == whId) ? whId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('المستودع', 'Warehouse')),
                items: _warehouses.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                onChanged: (v) => setD(() => whId = v ?? whId),
              ),
              const SizedBox(height: 8),
              TextField(controller: batchCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('رقم الدفعة', 'Batch No'))),
              const SizedBox(height: 8),
              TextField(controller: expCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('تاريخ الانتهاء YYYY-MM-DD', 'Expiry Date'))),
              const SizedBox(height: 8),
              TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الكمية', 'Quantity'))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                final p = _products.firstWhere((e) => e.id == prodId);
                await AsmDatabase.instance.saveBatch(
                  companyId: widget.ctrl.activeCompanyId,
                  productId: prodId,
                  warehouseId: whId,
                  batchNo: batchCtrl.text.trim(),
                  expiryDate: expCtrl.text.trim(),
                  qty: double.tryParse(qtyCtrl.text.trim()) ?? 0,
                  costPrice: p.costPrice,
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(widget.ctrl.s.save),
            ),
          ],
        ),
      ),
    );
    batchCtrl.dispose();
    expCtrl.dispose();
    qtyCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      _load();
    }
  }

  Future<void> _addSerialDialog() async {
    if (_products.isEmpty || _warehouses.isEmpty) return;
    int prodId = _products.first.id;
    int whId = _warehouses.first.id;
    final serCtrl = TextEditingController();
    final warCtrl = TextEditingController(text: AsmFormatters.date(DateTime.now().add(const Duration(days: 365))));

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('تسجيل رقم تسلسلي / IMEI والضمان', 'Add Serial / IMEI & Warranty')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                value: _products.any((p) => p.id == prodId) ? prodId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('المنتج', 'Product')),
                items: _products.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))).toList(),
                onChanged: (v) => setD(() => prodId = v ?? prodId),
              ),
              const SizedBox(height: 8),
              TextField(controller: serCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الرقم التسلسلي / IMEI *', 'Serial / IMEI *'))),
              const SizedBox(height: 8),
              TextField(controller: warCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('نهاية الضمان YYYY-MM-DD', 'Warranty Until'))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                if (serCtrl.text.trim().isEmpty) return;
                try {
                  await AsmDatabase.instance.saveSerial(
                    companyId: widget.ctrl.activeCompanyId,
                    productId: prodId,
                    warehouseId: whId,
                    serialNo: serCtrl.text.trim(),
                    warrantyUntil: warCtrl.text.trim(),
                  );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  widget.ctrl.play(AsmSoundType.error);
                  if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                }
              },
              child: Text(widget.ctrl.s.save),
            ),
          ],
        ),
      ),
    );
    serCtrl.dispose();
    warCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      _load();
    }
  }

  Future<void> _addPromoDialog() async {
    final titleCtrl = TextEditingController();
    String ruleType = 'buy_x_get_y';
    final minCtrl = TextEditingController(text: '2');
    final freeCtrl = TextEditingController(text: '1');
    final discCtrl = TextEditingController(text: '10');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('إنشاء عرض ترويجي POS', 'New POS Promo Rule')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم العرض (مثلاً: اشترِ 2 واحصل على 1)', 'Promo Title'))),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                value: ruleType,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('نوع العرض', 'Rule Type')),
                items: [
                  DropdownMenuItem(value: 'buy_x_get_y', child: Text(widget.ctrl.s.t('اشترِ X واحصل على Y مجاناً', 'Buy X Get Y Free'))),
                  DropdownMenuItem(value: 'tier_qty', child: Text(widget.ctrl.s.t('خصم كمية الجملة المتدرج %', 'Tier Quantity Discount %'))),
                  DropdownMenuItem(value: 'happy_hour', child: Text(widget.ctrl.s.t('خصم الساعات السعيدة %', 'Happy Hour Discount %'))),
                ],
                onChanged: (v) => setD(() => ruleType = v ?? 'buy_x_get_y'),
              ),
              const SizedBox(height: 8),
              if (ruleType != 'happy_hour')
                TextField(controller: minCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الحد الأدنى للكمية (X)', 'Min Qty'))),
              if (ruleType == 'buy_x_get_y')
                TextField(controller: freeCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الكمية المجانية (Y)', 'Free Qty'))),
              if (ruleType != 'buy_x_get_y')
                TextField(controller: discCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('نسبة الخصم %', 'Discount %'))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                if (titleCtrl.text.trim().isEmpty) return;
                final d = await AsmDatabase.instance.db;
                await d.insert('promo_rules', {
                  'company_id': widget.ctrl.activeCompanyId,
                  'title': titleCtrl.text.trim(),
                  'rule_type': ruleType,
                  'min_qty': double.tryParse(minCtrl.text.trim()) ?? 2,
                  'free_qty': double.tryParse(freeCtrl.text.trim()) ?? 1,
                  'discount_pct': double.tryParse(discCtrl.text.trim()) ?? 0,
                  'start_hour': 0,
                  'end_hour': 23,
                  'is_active': 1,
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
    titleCtrl.dispose();
    minCtrl.dispose();
    freeCtrl.dispose();
    discCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      _load();
    }
  }

  Future<void> _multiBarcodeDialog(ProductModel prod) async {
    widget.ctrl.tap();
    final bcCtrl = TextEditingController();
    final unitCtrl = TextEditingController(text: 'كرتون');
    final multCtrl = TextEditingController(text: '12');
    final priceCtrl = TextEditingController(text: (prod.salePrice * 12).toStringAsFixed(0));

    Future<List<ProductBarcodeModel>> fetchBarcodes() async {
      final d = await AsmDatabase.instance.db;
      final rows = await d.query('product_barcodes', where: 'product_id = ?', whereArgs: [prod.id], orderBy: 'id DESC');
      return rows.map(ProductBarcodeModel.fromMap).toList();
    }

    var list = await fetchBarcodes();
    if (!mounted) return;

    await showDialog<void>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${widget.ctrl.s.t('باركودات وحدات', 'Multi-Barcode')}: ${prod.name}'),
          content: SizedBox(
            width: 420,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TextField(controller: bcCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الباركود الإضافي *', 'Additional Barcode *'))),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: unitCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم الوحدة (كرتون/باكت)', 'Unit Label')))),
                      const SizedBox(width: 8),
                      Expanded(child: TextField(controller: multCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('المعامل (عدد الحبات)', 'Multiplier')))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(child: TextField(controller: priceCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('سعر الوحدة المخصص', 'Custom Unit Price')))),
                      const SizedBox(width: 8),
                      FilledButton.icon(
                        onPressed: () async {
                          final bc = bcCtrl.text.trim();
                          if (bc.isEmpty) return;
                          final d = await AsmDatabase.instance.db;
                          try {
                            await d.insert('product_barcodes', {
                              'product_id': prod.id,
                              'barcode': bc,
                              'unit_label': unitCtrl.text.trim().isEmpty ? 'وحدة' : unitCtrl.text.trim(),
                              'multiplier': double.tryParse(multCtrl.text.trim()) ?? 1,
                              'custom_price': double.tryParse(priceCtrl.text.trim()) ?? 0,
                            });
                            widget.ctrl.play(AsmSoundType.scan);
                            bcCtrl.clear();
                            list = await fetchBarcodes();
                            setD(() {});
                          } catch (e) {
                            widget.ctrl.play(AsmSoundType.error);
                            if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                          }
                        },
                        icon: const Icon(Icons.add),
                        label: Text(widget.ctrl.s.add),
                      ),
                    ],
                  ),
                  const Divider(height: 20),
                  if (list.isEmpty)
                    Text(widget.ctrl.s.t('لا توجد باركودات فرعية مضافة بعد', 'No extra barcodes yet'))
                  else
                    ...list.map((b) => ListTile(
                          dense: true,
                          leading: const Icon(Icons.qr_code_2),
                          title: Text('${b.barcode} — ${b.unitLabel} (x${AsmFormatters.number(b.multiplier)})'),
                          subtitle: Text('${widget.ctrl.s.t('السعر', 'Price')}: ${AsmFormatters.number(b.customPrice)}'),
                          trailing: IconButton(
                            icon: const Icon(Icons.delete_outline, color: Colors.red),
                            onPressed: () async {
                              final d = await AsmDatabase.instance.db;
                              await d.delete('product_barcodes', where: 'id = ?', whereArgs: [b.id]);
                              widget.ctrl.play(AsmSoundType.delete);
                              list = await fetchBarcodes();
                              setD(() {});
                            },
                          ),
                        )),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(widget.ctrl.s.close)),
          ],
        ),
      ),
    );
    bcCtrl.dispose();
    unitCtrl.dispose();
    multCtrl.dispose();
    priceCtrl.dispose();
  }

  Future<void> _stockCountDialog(ProductModel p) async {
    if (_warehouses.isEmpty) return;
    int whId = _warehouses.first.id;
    final qtyCtrl = TextEditingController(text: p.totalStock.toString());
    final notesCtrl = TextEditingController(text: 'جرد وتسوية');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${widget.ctrl.s.t('جرد الصنف', 'Stock Count')}: ${p.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                value: _warehouses.any((w) => w.id == whId) ? whId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('المستودع', 'Warehouse')),
                items: _warehouses.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                onChanged: (v) => setD(() => whId = v ?? whId),
              ),
              const SizedBox(height: 10),
              TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الكمية الفعلية المعدودة', 'Counted Qty'))),
              const SizedBox(height: 10),
              TextField(controller: notesCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('سبب التسوية', 'Reason'))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                final counted = double.tryParse(qtyCtrl.text.trim()) ?? 0;
                await AsmDatabase.instance.adjustStock(
                  companyId: widget.ctrl.activeCompanyId,
                  branchId: widget.ctrl.activeBranchId,
                  warehouseId: whId,
                  productId: p.id,
                  countedQty: counted,
                  userName: widget.ctrl.activeUser?.name ?? 'User',
                  notes: notesCtrl.text.trim(),
                );
                if (ctx.mounted) Navigator.pop(ctx, true);
              },
              child: Text(widget.ctrl.s.confirm),
            ),
          ],
        ),
      ),
    );
    qtyCtrl.dispose();
    notesCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      await widget.ctrl.reloadAll();
      _load();
    }
  }

  Future<void> _damagedWriteOffDialog(ProductModel p) async {
    if (_warehouses.isEmpty) return;
    int whId = _warehouses.first.id;
    final qtyCtrl = TextEditingController(text: '1');
    final reasonCtrl = TextEditingController(text: 'تالف / منتهي الصلاحية');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text('${widget.ctrl.s.t('تسجيل تالف / منتهي', 'Write-Off Damaged')}: ${p.name}'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                value: _warehouses.any((w) => w.id == whId) ? whId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('المستودع', 'Warehouse')),
                items: _warehouses.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                onChanged: (v) => setD(() => whId = v ?? whId),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: qtyCtrl,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(labelText: widget.ctrl.s.t('الكمية التالفة', 'Damaged Qty')),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: reasonCtrl,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('السبب', 'Reason')),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                try {
                  await AsmDatabase.instance.recordDamagedStock(
                    companyId: widget.ctrl.activeCompanyId,
                    branchId: widget.ctrl.activeBranchId,
                    warehouseId: whId,
                    productId: p.id,
                    qty: double.tryParse(qtyCtrl.text.trim()) ?? 0,
                    reason: reasonCtrl.text.trim(),
                    userName: widget.ctrl.activeUser?.name ?? 'User',
                  );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  widget.ctrl.play(AsmSoundType.error);
                  if (ctx.mounted) {
                    ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                  }
                }
              },
              child: Text(widget.ctrl.s.confirm),
            ),
          ],
        ),
      ),
    );
    qtyCtrl.dispose();
    reasonCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.warning);
      await widget.ctrl.reloadAll();
      _load();
    }
  }

  Future<void> _continuousScanCountDialog() async {
    if (_warehouses.isEmpty) return;
    int whId = _warehouses.first.id;
    final scanCtrl = TextEditingController();
    final scanFocus = FocusNode();
    final Map<int, double> countedByProd = {};
    final Map<int, ProductModel> prodMap = {};
    String statusMsg = widget.ctrl.s.t('امسح الباركود أو اكتب SKU واضغط Enter لعدّ الصنف تلقائياً', 'Scan barcode or type SKU + Enter');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) {
          Future<void> handleScan(String code) async {
            final hit = await AsmDatabase.instance.lookupBarcode(widget.ctrl.activeCompanyId, code);
            scanCtrl.clear();
            scanFocus.requestFocus();
            if (hit == null) {
              widget.ctrl.play(AsmSoundType.error);
              setD(() => statusMsg = widget.ctrl.s.t('❌ لم يتم العثور على باركود: $code', '❌ Unknown barcode: $code'));
              return;
            }
            widget.ctrl.play(AsmSoundType.scan);
            prodMap[hit.product.id] = hit.product;
            countedByProd[hit.product.id] = (countedByProd[hit.product.id] ?? 0) + hit.multiplier;
            setD(() {
              statusMsg = '✅ ${hit.product.name} (+${AsmFormatters.number(hit.multiplier)} ${hit.unitLabel}) -> ${AsmFormatters.number(countedByProd[hit.product.id]!)}';
            });
          }

          return AlertDialog(
            title: Text(widget.ctrl.s.t('الجرد المستمر بالباركود', 'Continuous Barcode Stock Count')),
            content: SizedBox(
              width: 440,
              height: 420,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  DropdownButtonFormField<int>(
                    value: _warehouses.any((w) => w.id == whId) ? whId : null,
                    decoration: InputDecoration(labelText: widget.ctrl.s.t('المستودع المستهدف', 'Warehouse')),
                    items: _warehouses.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                    onChanged: (v) => setD(() => whId = v ?? whId),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: scanCtrl,
                          focusNode: scanFocus,
                          autofocus: true,
                          onSubmitted: handleScan,
                          decoration: InputDecoration(
                            labelText: widget.ctrl.s.t('مسح باركود / SKU', 'Scan Barcode / SKU'),
                            prefixIcon: const Icon(Icons.qr_code_scanner),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(onPressed: () => handleScan(scanCtrl.text), child: Text(widget.ctrl.s.add)),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(statusMsg, style: Theme.of(context).textTheme.bodySmall?.copyWith(fontWeight: FontWeight.w600)),
                  const Divider(height: 16),
                  Expanded(
                    child: countedByProd.isEmpty
                        ? Center(child: Text(widget.ctrl.s.t('ابدأ بمسح الأصناف لإضافتها لقائمة الجرد', 'Scan items to build count sheet')))
                        : ListView(
                            children: countedByProd.entries.map((e) {
                              final pr = prodMap[e.key]!;
                              final diff = e.value - pr.totalStock;
                              return ListTile(
                                dense: true,
                                title: Text(pr.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                                subtitle: Text('${widget.ctrl.s.t('النظامي', 'Sys')}: ${AsmFormatters.number(pr.totalStock)} | ${widget.ctrl.s.t('الفرق', 'Var')}: ${diff >= 0 ? '+' : ''}${AsmFormatters.number(diff)}'),
                                trailing: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    IconButton(
                                      icon: const Icon(Icons.remove_circle_outline, size: 18),
                                      onPressed: () => setD(() => countedByProd[e.key] = (e.value - 1).clamp(0, 999999)),
                                    ),
                                    Text(AsmFormatters.number(e.value), style: const TextStyle(fontWeight: FontWeight.bold)),
                                    IconButton(
                                      icon: const Icon(Icons.add_circle_outline, size: 18),
                                      onPressed: () => setD(() => countedByProd[e.key] = e.value + 1),
                                    ),
                                  ],
                                ),
                              );
                            }).toList(),
                          ),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
              FilledButton.icon(
                onPressed: countedByProd.isEmpty
                    ? null
                    : () async {
                        for (final entry in countedByProd.entries) {
                          await AsmDatabase.instance.adjustStock(
                            companyId: widget.ctrl.activeCompanyId,
                            branchId: widget.ctrl.activeBranchId,
                            warehouseId: whId,
                            productId: entry.key,
                            countedQty: entry.value,
                            userName: widget.ctrl.activeUser?.name ?? 'User',
                            notes: 'جرد مستمر بالباركود',
                          );
                        }
                        if (ctx.mounted) Navigator.pop(ctx, true);
                      },
                icon: const Icon(Icons.check),
                label: Text(widget.ctrl.s.t('اعتماد وترحيل الجرد', 'Post Stock Count')),
              ),
            ],
          );
        },
      ),
    );
    scanCtrl.dispose();
    scanFocus.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      await widget.ctrl.reloadAll();
      _load();
    }
  }

  Future<void> _addWarehouseDialog() async {
    final nameCtrl = TextEditingController();
    final locCtrl = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        title: Text(widget.ctrl.s.t('إضافة مستودع', 'Add Warehouse')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(controller: nameCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('اسم المستودع', 'Warehouse Name'))),
            const SizedBox(height: 8),
            TextField(controller: locCtrl, decoration: InputDecoration(labelText: widget.ctrl.s.t('الموقع', 'Location'))),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: Text(widget.ctrl.s.cancel)),
          FilledButton(
            onPressed: () async {
              if (nameCtrl.text.trim().isEmpty) return;
              final d = await AsmDatabase.instance.db;
              await d.insert('warehouses', {
                'company_id': widget.ctrl.activeCompanyId,
                'branch_id': widget.ctrl.activeBranchId,
                'name': nameCtrl.text.trim(),
                'location': locCtrl.text.trim(),
                'is_main': 0,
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
    locCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      _load();
    }
  }

  Future<void> _transferDialog() async {
    if (_warehouses.length < 2 || _products.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(widget.ctrl.s.t('يتطلب مستودعين ومنتجاً واحداً على الأقل', 'Requires at least 2 warehouses and 1 product'))));
      return;
    }
    int fromId = _warehouses.first.id;
    int toId = _warehouses[1].id;
    int prodId = _products.first.id;
    final qtyCtrl = TextEditingController(text: '1');

    final ok = await showDialog<bool>(
      context: context,
      builder: (_) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(widget.ctrl.s.t('تحويل مخزون بين المستودعات', 'Warehouse Transfer')),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<int>(
                value: _products.any((p) => p.id == prodId) ? prodId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('المنتج', 'Product')),
                items: _products.map((p) => DropdownMenuItem(value: p.id, child: Text(p.name))).toList(),
                onChanged: (v) => setD(() => prodId = v ?? prodId),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: _warehouses.any((w) => w.id == fromId) ? fromId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('من مستودع', 'From')),
                items: _warehouses.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                onChanged: (v) => setD(() => fromId = v ?? fromId),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<int>(
                value: _warehouses.any((w) => w.id == toId) ? toId : null,
                decoration: InputDecoration(labelText: widget.ctrl.s.t('إلى مستودع', 'To')),
                items: _warehouses.map((w) => DropdownMenuItem(value: w.id, child: Text(w.name))).toList(),
                onChanged: (v) => setD(() => toId = v ?? toId),
              ),
              const SizedBox(height: 8),
              TextField(controller: qtyCtrl, keyboardType: TextInputType.number, decoration: InputDecoration(labelText: widget.ctrl.s.t('الكمية', 'Quantity'))),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(widget.ctrl.s.cancel)),
            FilledButton(
              onPressed: () async {
                try {
                  await AsmDatabase.instance.transferWarehouseStock(
                    companyId: widget.ctrl.activeCompanyId,
                    branchId: widget.ctrl.activeBranchId,
                    fromWarehouseId: fromId,
                    toWarehouseId: toId,
                    productId: prodId,
                    quantity: double.tryParse(qtyCtrl.text.trim()) ?? 0,
                    userName: widget.ctrl.activeUser?.name ?? 'User',
                  );
                  if (ctx.mounted) Navigator.pop(ctx, true);
                } catch (e) {
                  widget.ctrl.play(AsmSoundType.error);
                  if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('$e'), backgroundColor: Colors.red));
                }
              },
              child: Text(widget.ctrl.s.confirm),
            ),
          ],
        ),
      ),
    );
    qtyCtrl.dispose();
    if (ok == true) {
      widget.ctrl.play(AsmSoundType.success);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.ctrl.s;
    final shownVel = _deadOnly ? _velocity.where((v) => v.sold30Days == 0 && v.product.totalStock > 0).toList() : _velocity;

    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _addOrEditProduct(),
        icon: const Icon(Icons.add),
        label: Text(s.t('منتج جديد', 'Add Product')),
      ),
      body: Column(
        children: [
          TabBar(
            controller: _tabCtrl,
            isScrollable: true,
            onTap: (_) => widget.ctrl.tap(),
            tabs: [
              Tab(text: s.t('الكتالوج (${_products.length})', 'Products')),
              Tab(text: s.t('المستودعات والجرد', 'Warehouses & Count')),
              Tab(text: s.t('الدفعات والسيريال FEFO', 'Batches & Serials')),
              Tab(text: s.t('حركة المخزون', 'Movements')),
              Tab(text: s.t('الدوران والعروض', 'Velocity & Promos')),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabCtrl,
              children: [
                Column(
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
                                hintText: s.t('بحث بالاسم أو الباركود أو SKU...', 'Search name, barcode, SKU...'),
                                prefixIcon: const Icon(Icons.search),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          OutlinedButton.icon(
                            onPressed: _importProductsCsvDialog,
                            icon: const Icon(Icons.upload_file),
                            label: Text(s.t('استيراد CSV', 'Import')),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: _products.isEmpty
                          ? Center(child: Text(s.noData))
                          : ListView.separated(
                              padding: const EdgeInsets.fromLTRB(12, 0, 12, 80),
                              itemCount: _products.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (_, i) {
                                final p = _products[i];
                                final isLow = p.totalStock <= p.minStock;
                                final soonLimit = AsmFormatters.date(DateTime.now().add(const Duration(days: 30)));
                                final isExpiring = p.expiryDate.isNotEmpty && p.expiryDate.compareTo(soonLimit) <= 0;
                                return Card(
                                  child: ListTile(
                                    title: Row(
                                      children: [
                                        Expanded(child: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold))),
                                        if (isExpiring)
                                          Padding(
                                            padding: const EdgeInsetsDirectional.only(end: 4),
                                            child: Chip(
                                              label: Text(s.t('صلاحية', 'Expiry'), style: const TextStyle(fontSize: 10, color: Colors.white)),
                                              backgroundColor: Colors.deepOrange,
                                            ),
                                          ),
                                        if (isLow)
                                          Chip(
                                            label: Text(s.t('قرب النفاد', 'Low'), style: const TextStyle(fontSize: 10, color: Colors.white)),
                                            backgroundColor: Colors.red,
                                          ),
                                      ],
                                    ),
                                    subtitle: Text('${p.sku} • ${s.t('شراء', 'Cost')}: ${AsmFormatters.number(p.costPrice)} | ${s.t('بيع', 'Sale')}: ${AsmFormatters.number(p.salePrice)} ${p.expiryDate.isNotEmpty ? "• Exp: ${p.expiryDate}" : ""}'),
                                    trailing: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text('${AsmFormatters.number(p.totalStock)} ${p.unit}', style: const TextStyle(fontWeight: FontWeight.bold)),
                                        IconButton(tooltip: s.t('تعدد الباركود', 'Multi-Barcode'), icon: const Icon(Icons.qr_code_2), onPressed: () => _multiBarcodeDialog(p)),
                                        IconButton(tooltip: s.t('جرد', 'Count'), icon: const Icon(Icons.fact_check_outlined), onPressed: () => _stockCountDialog(p)),
                                        IconButton(tooltip: s.t('تسجيل تالف', 'Damaged'), icon: const Icon(Icons.broken_image_outlined, color: Colors.deepOrange), onPressed: () => _damagedWriteOffDialog(p)),
                                        IconButton(tooltip: s.edit, icon: const Icon(Icons.edit_outlined), onPressed: () => _addOrEditProduct(p)),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
                ListView(
                  padding: const EdgeInsets.all(12),
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(onPressed: _continuousScanCountDialog, icon: const Icon(Icons.qr_code_scanner), label: Text(s.t('جرد مستمر بالباركود', 'Continuous Scan Count'))),
                        FilledButton.tonalIcon(onPressed: _addWarehouseDialog, icon: const Icon(Icons.add_business), label: Text(s.t('مستودع جديد', 'New Warehouse'))),
                        OutlinedButton.icon(onPressed: _transferDialog, icon: const Icon(Icons.swap_horiz), label: Text(s.t('تحويل مخزون', 'Transfer Stock'))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ..._warehouses.map((w) => Card(
                          margin: const EdgeInsets.only(bottom: 8),
                          child: ListTile(
                            leading: const Icon(Icons.warehouse),
                            title: Text(w.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                            subtitle: Text(w.location),
                            trailing: w.isMain ? Chip(label: Text(s.t('رئيسي', 'Main'))) : null,
                          ),
                        )),
                  ],
                ),
                // Batches & Serials Tab
                ListView(
                  padding: const EdgeInsets.fromLTRB(12, 12, 12, 80),
                  children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        FilledButton.icon(onPressed: _addBatchDialog, icon: const Icon(Icons.layers), label: Text(s.t('تسجيل دفعة FEFO', 'Add Batch'))),
                        OutlinedButton.icon(onPressed: _addSerialDialog, icon: const Icon(Icons.confirmation_number), label: Text(s.t('إضافة سيريال / IMEI', 'Add Serial'))),
                      ],
                    ),
                    const SizedBox(height: 12),
                    Text(s.t('الدفعات النشطة (مرتبة بالأقرب انتهاءً FEFO)', 'Active Batches (FEFO)'), style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    if (_batches.isEmpty)
                      Card(child: Padding(padding: const EdgeInsets.all(16), child: Text(s.noData)))
                    else
                      ..._batches.map((b) => Card(
                            margin: const EdgeInsets.only(bottom: 6),
                            child: ListTile(
                              dense: true,
                              leading: const Icon(Icons.inventory, color: Colors.teal),
                              title: Text('${b['product_name']} • ${b['batch_no']}'),
                              subtitle: Text('${b['warehouse_name']} • ${s.t('انتهاء', 'Exp')}: ${b['expiry_date']}'),
                              trailing: Chip(label: Text(AsmFormatters.number(((b['qty'] as num?) ?? 0).toDouble()))),
                            ),
                          )),
                    const SizedBox(height: 14),
                    TextField(
                      controller: _serialSearchCtrl,
                      onChanged: (_) => _load(),
                      decoration: InputDecoration(
                        labelText: s.t('البحث عن رقم تسلسلي / IMEI أو ضمان', 'Search Serial / IMEI'),
                        prefixIcon: const Icon(Icons.search),
                      ),
                    ),
                    const SizedBox(height: 8),
                    ..._serials.map((sr) => Card(
                          margin: const EdgeInsets.only(bottom: 6),
                          child: ListTile(
                            dense: true,
                            leading: Icon(Icons.qr_code, color: sr['status'] == 'in_stock' ? Colors.green : Colors.grey),
                            title: Text('${sr['serial_no']} — ${sr['product_name'] ?? ''}'),
                            subtitle: Text('${s.t('الضمان حتى', 'Warranty')}: ${sr['warranty_until']}'),
                            trailing: Chip(label: Text('${sr['status']}')),
                          ),
                        )),
                  ],
                ),
                _movements.isEmpty
                    ? Center(child: Text(s.noData))
                    : ListView.separated(
                        padding: const EdgeInsets.all(12),
                        itemCount: _movements.length,
                        separatorBuilder: (_, __) => const Divider(height: 1),
                        itemBuilder: (_, i) {
                          final m = _movements[i];
                          final qty = (m['quantity'] as num).toDouble();
                          return ListTile(
                            dense: true,
                            leading: Icon(qty >= 0 ? Icons.arrow_downward : Icons.arrow_upward, color: qty >= 0 ? Colors.green : Colors.red),
                            title: Text('${m['product_name']} (${m['warehouse_name']})'),
                            subtitle: Text('${m['movement_type']} • ${m['reference_no']} • ${'${m['created_at']}'.substring(0, 16)}'),
                            trailing: Text('${qty > 0 ? '+' : ''}${AsmFormatters.number(qty)}', style: TextStyle(fontWeight: FontWeight.bold, color: qty >= 0 ? Colors.green : Colors.red)),
                          );
                        },
                      ),
                ListView(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 80),
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(s.t('قواعد العروض الترويجية POS (${_promos.length})', 'POS Promo Rules'), style: Theme.of(context).textTheme.titleSmall?.copyWith(fontWeight: FontWeight.bold)),
                        FilledButton.tonalIcon(onPressed: _addPromoDialog, icon: const Icon(Icons.local_offer), label: Text(s.t('عرض جديد', 'New Promo'))),
                      ],
                    ),
                    const SizedBox(height: 6),
                    ..._promos.map((pr) {
                      final active = ((pr['is_active'] as num?) ?? 1) == 1;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 6),
                        child: SwitchListTile(
                          dense: true,
                          title: Text('${pr['title']}'),
                          subtitle: Text('${pr['rule_type']} • min:${pr['min_qty']} free:${pr['free_qty']} disc:${pr['discount_pct']}%'),
                          value: active,
                          onChanged: (v) async {
                            final d = await AsmDatabase.instance.db;
                            await d.update('promo_rules', {'is_active': v ? 1 : 0}, where: 'id = ?', whereArgs: [pr['id']]);
                            widget.ctrl.tap();
                            _load();
                          },
                        ),
                      );
                    }),
                    const Divider(),
                    SwitchListTile(
                      title: Text(s.t('عرض الأصناف الراكدة فقط (صفر مبيعات 30 يوم)', 'Dead Stock Only (0 sold in 30d)')),
                      value: _deadOnly,
                      onChanged: (v) => setState(() => _deadOnly = v),
                    ),
                    ...shownVel.map((v) {
                      final urgent = v.dailyVelocity > 0 && v.daysRemaining <= 7;
                      return Card(
                        margin: const EdgeInsets.only(bottom: 8),
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: urgent ? Colors.red.withOpacity(0.15) : Colors.blue.withOpacity(0.15),
                            child: Icon(urgent ? Icons.hourglass_bottom : Icons.speed, color: urgent ? Colors.red : Colors.blue),
                          ),
                          title: Text(v.product.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                          subtitle: Text(
                            '${s.t('مباع 30 يوم', '30d Sold')}: ${AsmFormatters.number(v.sold30Days)} | '
                            '${s.t('معدل يومي', 'Daily')}: ${v.dailyVelocity} | '
                            '${s.t('يكفي', 'Days Left')}: ${v.daysRemaining >= 900 ? '∞' : '${v.daysRemaining}d'}',
                          ),
                          trailing: v.suggestedReorderQty > 0
                              ? Chip(
                                  label: Text('${s.t('اطلب', 'Order')} ${AsmFormatters.number(v.suggestedReorderQty)}',
                                      style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold)),
                                )
                              : null,
                        ),
                      );
                    }),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
