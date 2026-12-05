import '../core/utils/formatters.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';

class AiActionProposal {
  final String actionType; // 'customer_debt', 'receipt', 'expense'
  final int? partyId;
  final String partyOrCategory;
  final double amount;
  final String currency;
  final double previousBalance;
  final double newBalance;
  final String contraAccount;
  final String description;

  const AiActionProposal({
    required this.actionType,
    this.partyId,
    required this.partyOrCategory,
    required this.amount,
    required this.currency,
    required this.previousBalance,
    required this.newBalance,
    required this.contraAccount,
    required this.description,
  });
}

class AiResponse {
  final String text;
  final AiActionProposal? proposal;
  const AiResponse({required this.text, this.proposal});
}

class AsmAiService {
  static final AsmDatabase _db = AsmDatabase.instance;

  static Future<String> getDailyExecutiveBrief(int companyId, String currency, bool isAr) async {
    final sum = await _db.getDashboardSummary(companyId);
    final d = await _db.db;
    final today = AsmFormatters.date(DateTime.now());
    final todaySales = await d.rawQuery(
      "SELECT COALESCE(SUM(total), 0) AS s, COALESCE(SUM(profit), 0) AS p, COUNT(*) AS cnt FROM invoices WHERE company_id = ? AND is_deleted = 0 AND type = 'sale' AND created_at LIKE ?",
      [companyId, '$today%'],
    );
    final tSales = ((todaySales.first['s'] as num?) ?? 0).toDouble();
    final tProfit = ((todaySales.first['p'] as num?) ?? 0).toDouble();
    final tCnt = ((todaySales.first['cnt'] as num?) ?? 0).toInt();

    if (tCnt == 0 && sum.totalSales == 0 && sum.customerCount == 0) {
      return isAr
          ? 'النظام جاهز للعمل. أضف منتجاتك وعملاءك أو سجّل أول عملية بيع ليبدأ ASM AI بتحليل تجارتك وتقديم التوقعات الفورية.'
          : 'System is ready. Add your products, customers, or first sale so ASM AI can analyze real-time performance.';
    }

    return isAr
        ? 'مبيعات اليوم: ${AsmFormatters.money(tSales, currency: currency)} ($tCnt فاتورة) | ربح اليوم: ${AsmFormatters.money(tProfit, currency: currency)}.\n'
            'السيولة المتاحة: ${AsmFormatters.money(sum.totalCashAndBank, currency: currency)} | مستحقات لك: ${AsmFormatters.money(sum.receivables, currency: currency)}.\n'
            '${sum.lowStockCount > 0 ? "⚠️ تنبيه: ${sum.lowStockCount} منتج وصل للحد الأدنى." : "✅ حالة المخزون مستقرة."}'
        : 'Today Sales: ${AsmFormatters.money(tSales, currency: currency)} ($tCnt invoices) | Profit: ${AsmFormatters.money(tProfit, currency: currency)}.\n'
            'Cash/Bank: ${AsmFormatters.money(sum.totalCashAndBank, currency: currency)} | Receivables: ${AsmFormatters.money(sum.receivables, currency: currency)}.';
  }

  static Future<AiResponse> answerQuery({
    required int companyId,
    required String currency,
    required String query,
    required bool isAr,
  }) async {
    final q = query.trim();
    if (q.isEmpty) {
      return AiResponse(text: isAr ? 'اكتب سؤالك المالي أو التجاري...' : 'Type your business question...');
    }

    // Check Golden-Rule Action Commands first (e.g., "أضف على محمد 5000" or "صرف 2000 ايجار" or "قبض 3000 من محمد")
    final proposal = await _tryParseActionCommand(companyId, currency, q);
    if (proposal != null) {
      return AiResponse(
        text: isAr
            ? 'تم تحليل الأمر بنجاح. وفق القاعدة الذهبية لـ ASM AI، يرجى مراجعة البيانات وتأكيد العملية قبل الحفظ:'
            : 'Command parsed. Please review and confirm before posting:',
        proposal: proposal,
      );
    }

    final lower = q.toLowerCase();
    final d = await _db.db;
    final sum = await _db.getDashboardSummary(companyId);

    // 1. Debts / Customers owing money
    if (lower.contains('دين') || lower.contains('ديون') || lower.contains('عميل') || lower.contains('debt') || lower.contains('owe')) {
      final topDebtors = await d.query(
        'parties',
        where: "company_id = ? AND type = 'customer' AND is_deleted = 0 AND balance > 0",
        whereArgs: [companyId],
        orderBy: 'balance DESC',
        limit: 5,
      );
      if (topDebtors.isEmpty) {
        return AiResponse(text: isAr ? 'لا توجد ديون مسجلة على العملاء حالياً.' : 'No customer debts recorded.');
      }
      final lines = topDebtors.map((r) => '• ${r['name']}: ${AsmFormatters.money((r['balance'] as num).toDouble(), currency: '${r['currency']}')}').join('\n');
      return AiResponse(
        text: isAr
            ? 'أعلى العملاء مديونية (إجمالي المستحق لك ${AsmFormatters.money(sum.receivables, currency: currency)}):\n$lines'
            : 'Top Debtors (Total Receivable ${AsmFormatters.money(sum.receivables, currency: currency)}):\n$lines',
      );
    }

    // 2. Low stock / products running out
    if (lower.contains('نفد') || lower.contains('سينفد') || lower.contains('مخزون') || lower.contains('شراء') || lower.contains('stock')) {
      final low = await d.rawQuery('''
        SELECT p.name, p.min_stock, COALESCE(SUM(ws.quantity), 0) AS qty
        FROM products p
        LEFT JOIN warehouse_stock ws ON ws.product_id = p.id
        WHERE p.company_id = ? AND p.is_deleted = 0
        GROUP BY p.id
        HAVING qty <= p.min_stock
        ORDER BY qty ASC
        LIMIT 8
      ''', [companyId]);
      if (low.isEmpty) {
        return AiResponse(text: isAr ? 'جميع المنتجات فوق الحد الأدنى للمخزون.' : 'All products are above minimum stock levels.');
      }
      final lines = low.map((r) => '• ${r['name']}: المتاح ${r['qty']} (الحد الأدنى ${r['min_stock']})').join('\n');
      return AiResponse(text: isAr ? 'المنتجات التي قاربت على النفاد ويُوصى بشرائها:\n$lines' : 'Low Stock Items:\n$lines');
    }

    // 3. Profit / Losses / Most profitable products
    if (lower.contains('ربح') || lower.contains('أرباح') || lower.contains('خسر') || lower.contains('خسارة') || lower.contains('profit')) {
      final topItems = await d.rawQuery('''
        SELECT ii.product_name, SUM(ii.line_total - (ii.quantity * ii.unit_multiplier * ii.unit_cost)) AS net_profit, SUM(ii.quantity) AS qty
        FROM invoice_items ii
        JOIN invoices i ON i.id = ii.invoice_id
        WHERE i.company_id = ? AND i.is_deleted = 0 AND i.type = 'sale'
        GROUP BY ii.product_id
        ORDER BY net_profit DESC
        LIMIT 5
      ''', [companyId]);
      final itemsStr = topItems.isEmpty
          ? (isAr ? 'لا توجد مبيعات كافية لتحليل الأصناف.' : 'Not enough sales data.')
          : topItems.map((r) => '• ${r['product_name']}: ربح ${AsmFormatters.money(((r['net_profit'] as num?) ?? 0).toDouble(), currency: currency)}').join('\n');
      return AiResponse(
        text: isAr
            ? 'صافي الربح الحقيقي (بعد خصم التكلفة والمصاريف): ${AsmFormatters.money(sum.realProfit, currency: currency)}\n'
                'المبيعات: ${AsmFormatters.money(sum.totalSales, currency: currency)} | المصروفات: ${AsmFormatters.money(sum.totalExpenses, currency: currency)}\n\nأكثر الأصناف ربحية:\n$itemsStr'
            : 'Real Net Profit: ${AsmFormatters.money(sum.realProfit, currency: currency)}\n\nTop Profitable Items:\n$itemsStr',
      );
    }

    // 4. Expenses
    if (lower.contains('مصروف') || lower.contains('مصاريف') || lower.contains('expense')) {
      final topExp = await d.rawQuery('''
        SELECT category, SUM(amount) AS total
        FROM vouchers WHERE company_id = ? AND is_deleted = 0 AND type = 'expense'
        GROUP BY category ORDER BY total DESC LIMIT 5
      ''', [companyId]);
      if (topExp.isEmpty) {
        return AiResponse(text: isAr ? 'لا توجد مصروفات مسجلة حتى الآن.' : 'No expenses recorded yet.');
      }
      final lines = topExp.map((r) => '• ${(r['category'] as String).isEmpty ? 'مصروف عام' : r['category']}: ${AsmFormatters.money((r['total'] as num).toDouble(), currency: currency)}').join('\n');
      return AiResponse(text: isAr ? 'أعلى بنود المصروفات (الإجمالي ${AsmFormatters.money(sum.totalExpenses, currency: currency)}):\n$lines' : 'Top Expenses:\n$lines');
    }

    // 5. Errors / System audit & Anomaly Detection
    if (lower.contains('خطأ') ||
        lower.contains('أخطاء') ||
        lower.contains('راجع') ||
        lower.contains('شاذ') ||
        lower.contains('مكرر') ||
        lower.contains('audit') ||
        lower.contains('error')) {
      final checks = await _db.runSystemDoctor(companyId);
      final anomalies = await d.rawQuery('''
        SELECT invoice_no, party_name, total, profit
        FROM invoices
        WHERE company_id = ? AND is_deleted = 0 AND type = 'sale' AND profit < 0
        ORDER BY id DESC LIMIT 5
      ''', [companyId]);
      final anomLines = anomalies.isEmpty
          ? (isAr ? '✅ لا توجد فواتير بيع بخسارة.' : '✅ No below-cost sales detected.')
          : anomalies.map((a) => '⚠️ فاتورة بخسارة: ${a['invoice_no']} (${a['party_name']}) ربح: ${a['profit']}').join('\n');
      final report = checks.map((c) => '${c.ok ? "✅" : "⚠️"} ${c.title}: ${c.detail}').join('\n');
      return AiResponse(
        text: isAr
            ? 'نتيجة فحص الحسابات وكشف الشذوذ:\n$report\n\nفحص هامش الربح:\n$anomLines'
            : 'System Audit & Anomaly Check:\n$report\n\n$anomLines',
      );
    }

    // 6. Break-Even & Dead Stock & Liquidity
    if (lower.contains('تعادل') || lower.contains('راكد') || lower.contains('سيولة') || lower.contains('break')) {
      final vel = await _db.getStockVelocity(companyId);
      final dead = vel.where((v) => v.sold30Days == 0 && v.product.totalStock > 0).take(5).toList();
      final marginRatio = sum.totalSales > 0 ? ((sum.realProfit + sum.totalExpenses) / sum.totalSales).clamp(0.05, 0.95) : 0.25;
      final breakEvenSales = sum.totalExpenses / marginRatio;
      final deadStr = dead.isEmpty
          ? (isAr ? 'لا توجد أصناف راكدة.' : 'No dead stock.')
          : dead.map((e) => '• ${e.product.name} (${e.product.totalStock} ${e.product.unit})').join('\n');
      return AiResponse(
        text: isAr
            ? 'تحليل نقطة التعادل والمخزون الراكد:\n'
                '• نقطة التعادل المطلوبة لتغطية المصروفات: ${AsmFormatters.money(breakEvenSales, currency: currency)}\n'
                '• نسبة السيولة الجارية: ${(sum.payables > 0 ? (sum.totalCashAndBank + sum.receivables) / sum.payables : 99).toStringAsFixed(2)}\n\n'
                'الأصناف الراكدة (لم تُبع خلال 30 يوماً):\n$deadStr'
            : 'Break-Even Sales: ${AsmFormatters.money(breakEvenSales, currency: currency)}\nDead Stock:\n$deadStr',
      );
    }

    // Default full business health summary
    final healthScore = _computeHealthScore(sum);
    return AiResponse(
      text: isAr
          ? 'ملخص صحة النشاط التجاري ($healthScore/100):\n'
              '• النقدية والبنوك: ${AsmFormatters.money(sum.totalCashAndBank, currency: currency)}\n'
              '• إجمالي المبيعات: ${AsmFormatters.money(sum.totalSales, currency: currency)}\n'
              '• إجمالي المشتريات: ${AsmFormatters.money(sum.totalPurchases, currency: currency)}\n'
              '• صافي الربح الحقيقي: ${AsmFormatters.money(sum.realProfit, currency: currency)}\n'
              '• لك عند العملاء: ${AsmFormatters.money(sum.receivables, currency: currency)} | عليك للموردين: ${AsmFormatters.money(sum.payables, currency: currency)}\n'
              '• قيمة المخزون: ${AsmFormatters.money(sum.inventoryValue, currency: currency)}'
          : 'Business Health ($healthScore/100):\n'
              'Cash/Bank: ${AsmFormatters.money(sum.totalCashAndBank, currency: currency)}\n'
              'Sales: ${AsmFormatters.money(sum.totalSales, currency: currency)}\n'
              'Real Profit: ${AsmFormatters.money(sum.realProfit, currency: currency)}',
    );
  }

  static int _computeHealthScore(DashboardSummary s) {
    var score = 70;
    if (s.totalCashAndBank > 0) score += 10;
    if (s.realProfit > 0) score += 10;
    if (s.realProfit < 0) score -= 20;
    if (s.lowStockCount > 5) score -= 5;
    if (s.overdueDebtsCount > 0) score -= 5;
    return score.clamp(10, 100);
  }

  static Future<AiActionProposal?> _tryParseActionCommand(int companyId, String currency, String raw) async {
    final normalized = raw.replaceAll('ألف', '000').replaceAll('الف', '000').replaceAll(',', '');
    final numMatch = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(normalized);
    if (numMatch == null) return null;
    final amount = double.tryParse(numMatch.group(1)!) ?? 0;
    if (amount <= 0) return null;

    final d = await _db.db;

    // Expense command: "صرف 5000 إيجار" / "سجل مصروف 5000 كهرباء" / "دفعنا 2000"
    if (normalized.contains('صرف') || normalized.contains('مصروف') || normalized.contains('دفعنا') || normalized.contains('سجل')) {
      final cleaned = normalized
          .replaceAll(RegExp(r'\d+(?:\.\d+)?'), '')
          .replaceAll('صرف', '')
          .replaceAll('مصروف', '')
          .replaceAll('سجل', '')
          .replaceAll('دفعنا', '')
          .trim();
      final cat = cleaned.isEmpty ? 'مصروف تشغيلي' : cleaned;
      return AiActionProposal(
        actionType: 'expense',
        partyOrCategory: cat,
        amount: amount,
        currency: currency,
        previousBalance: 0,
        newBalance: amount,
        contraAccount: 'الصندوق الرئيسي (1100)',
        description: 'تسجيل مصروف: $cat',
      );
    }

    // Receipt command: "قبض 5000 محمد" / "استلمت 5000 من محمد" / "سدد محمد 5000"
    if (normalized.contains('قبض') || normalized.contains('استلم') || normalized.contains('سدد')) {
      final customers = await d.query(
        'parties',
        where: "company_id = ? AND type = 'customer' AND is_deleted = 0",
        whereArgs: [companyId],
      );
      for (final c in customers) {
        final name = c['name'] as String;
        if (normalized.contains(name)) {
          final prev = (c['balance'] as num).toDouble();
          return AiActionProposal(
            actionType: 'receipt',
            partyId: (c['id'] as num).toInt(),
            partyOrCategory: name,
            amount: amount,
            currency: c['currency'] as String,
            previousBalance: prev,
            newBalance: prev - amount,
            contraAccount: 'الصندوق الرئيسي (1100)',
            description: 'سند قبض من العميل $name',
          );
        }
      }
    }

    // Debt command: "أضف على محمد 5000"
    if (normalized.contains('على') || normalized.contains('دين')) {
      final customers = await d.query(
        'parties',
        where: "company_id = ? AND type = 'customer' AND is_deleted = 0",
        whereArgs: [companyId],
      );
      for (final c in customers) {
        final name = c['name'] as String;
        if (normalized.contains(name)) {
          final prev = (c['balance'] as num).toDouble();
          return AiActionProposal(
            actionType: 'customer_debt',
            partyId: (c['id'] as num).toInt(),
            partyOrCategory: name,
            amount: amount,
            currency: c['currency'] as String,
            previousBalance: prev,
            newBalance: prev + amount,
            contraAccount: 'إيرادات أخرى / مبيعات (4000)',
            description: 'إضافة قيد دين على العميل $name',
          );
        }
      }
    }

    return null;
  }
}
