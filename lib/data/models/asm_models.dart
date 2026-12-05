class CompanyModel {
  final int id;
  final String name;
  final String taxNumber;
  final String phone;
  final String email;
  final String address;
  final String country;
  final String city;
  final String baseCurrency;
  final String fiscalYearStart;

  const CompanyModel({
    required this.id,
    required this.name,
    required this.taxNumber,
    required this.phone,
    required this.email,
    required this.address,
    required this.country,
    required this.city,
    required this.baseCurrency,
    required this.fiscalYearStart,
  });

  factory CompanyModel.fromMap(Map<String, Object?> m) => CompanyModel(
        id: (m['id'] as num).toInt(),
        name: (m['name'] as String?) ?? '',
        taxNumber: (m['tax_number'] as String?) ?? '',
        phone: (m['phone'] as String?) ?? '',
        email: (m['email'] as String?) ?? '',
        address: (m['address'] as String?) ?? '',
        country: (m['country'] as String?) ?? '',
        city: (m['city'] as String?) ?? '',
        baseCurrency: (m['base_currency'] as String?) ?? 'YER',
        fiscalYearStart: (m['fiscal_year_start'] as String?) ?? '01-01',
      );
}

class BranchModel {
  final int id;
  final int companyId;
  final String name;
  final String phone;
  final String address;
  final bool isMain;
  final bool isActive;

  const BranchModel({
    required this.id,
    required this.companyId,
    required this.name,
    required this.phone,
    required this.address,
    required this.isMain,
    required this.isActive,
  });

  factory BranchModel.fromMap(Map<String, Object?> m) => BranchModel(
        id: (m['id'] as num).toInt(),
        companyId: (m['company_id'] as num).toInt(),
        name: (m['name'] as String?) ?? '',
        phone: (m['phone'] as String?) ?? '',
        address: (m['address'] as String?) ?? '',
        isMain: ((m['is_main'] as num?) ?? 0) == 1,
        isActive: ((m['is_active'] as num?) ?? 1) == 1,
      );
}

enum UserRole {
  owner,
  manager,
  accountant,
  sales,
  warehouse,
  developer,
}

extension UserRoleExt on UserRole {
  String get code => name;

  String label(bool isAr) {
    switch (this) {
      case UserRole.owner:
        return isAr ? 'المالك' : 'Owner';
      case UserRole.manager:
        return isAr ? 'المدير' : 'Manager';
      case UserRole.accountant:
        return isAr ? 'المحاسب' : 'Accountant';
      case UserRole.sales:
        return isAr ? 'المبيعات' : 'Sales';
      case UserRole.warehouse:
        return isAr ? 'المخزن' : 'Warehouse';
      case UserRole.developer:
        return isAr ? 'المطور' : 'Developer';
    }
  }

  static UserRole fromCode(String? code) {
    return UserRole.values.firstWhere(
      (e) => e.name == code,
      orElse: () => UserRole.owner,
    );
  }
}

class UserModel {
  final int id;
  final int companyId;
  final int branchId;
  final String name;
  final UserRole role;
  final bool isActive;
  final bool canDelete;
  final bool canClosePeriod;

  const UserModel({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.name,
    required this.role,
    required this.isActive,
    required this.canDelete,
    required this.canClosePeriod,
  });

  factory UserModel.fromMap(Map<String, Object?> m) => UserModel(
        id: (m['id'] as num).toInt(),
        companyId: (m['company_id'] as num).toInt(),
        branchId: (m['branch_id'] as num).toInt(),
        name: (m['name'] as String?) ?? '',
        role: UserRoleExt.fromCode(m['role'] as String?),
        isActive: ((m['is_active'] as num?) ?? 1) == 1,
        canDelete: ((m['can_delete'] as num?) ?? 1) == 1,
        canClosePeriod: ((m['can_close_period'] as num?) ?? 1) == 1,
      );
}

class ModuleConfigModel {
  final String moduleKey;
  final String titleAr;
  final String titleEn;
  final String category;
  final bool isEnabled;
  final bool isImplemented;
  final bool isPinned;
  final int sortOrder;

  const ModuleConfigModel({
    required this.moduleKey,
    required this.titleAr,
    required this.titleEn,
    required this.category,
    required this.isEnabled,
    required this.isImplemented,
    required this.isPinned,
    required this.sortOrder,
  });

  factory ModuleConfigModel.fromMap(Map<String, Object?> m) =>
      ModuleConfigModel(
        moduleKey: (m['module_key'] as String?) ?? '',
        titleAr: (m['title_ar'] as String?) ?? '',
        titleEn: (m['title_en'] as String?) ?? '',
        category: (m['category'] as String?) ?? 'general',
        isEnabled: ((m['is_enabled'] as num?) ?? 1) == 1,
        isImplemented: ((m['is_implemented'] as num?) ?? 1) == 1,
        isPinned: ((m['is_pinned'] as num?) ?? 0) == 1,
        sortOrder: ((m['sort_order'] as num?) ?? 0).toInt(),
      );
}

class CurrencyModel {
  final String code;
  final String nameAr;
  final String nameEn;
  final String symbol;
  final double buyRate;
  final double sellRate;
  final double avgRate;
  final bool isBase;
  final bool isActive;

  const CurrencyModel({
    required this.code,
    required this.nameAr,
    required this.nameEn,
    required this.symbol,
    required this.buyRate,
    required this.sellRate,
    required this.avgRate,
    required this.isBase,
    required this.isActive,
  });

  factory CurrencyModel.fromMap(Map<String, Object?> m) => CurrencyModel(
        code: (m['code'] as String?) ?? 'YER',
        nameAr: (m['name_ar'] as String?) ?? '',
        nameEn: (m['name_en'] as String?) ?? '',
        symbol: (m['symbol'] as String?) ?? '',
        buyRate: ((m['buy_rate'] as num?) ?? 1).toDouble(),
        sellRate: ((m['sell_rate'] as num?) ?? 1).toDouble(),
        avgRate: ((m['avg_rate'] as num?) ?? 1).toDouble(),
        isBase: ((m['is_base'] as num?) ?? 0) == 1,
        isActive: ((m['is_active'] as num?) ?? 1) == 1,
      );
}

class PartyModel {
  final int id;
  final int companyId;
  final int branchId;
  final String type; // 'customer' or 'supplier'
  final String code;
  final String name;
  final String phone;
  final String whatsapp;
  final String email;
  final String address;
  final String category;
  final String priceTier; // 'retail', 'wholesale', 'vip'
  final String currency;
  final double balance; // positive = receivable for customer, payable for supplier
  final double creditLimit;
  final int paymentTermDays;
  final int loyaltyPoints;
  final double discountPercent;
  final String notes;
  final String lastActivityAt;

  const PartyModel({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.type,
    required this.code,
    required this.name,
    required this.phone,
    required this.whatsapp,
    required this.email,
    required this.address,
    required this.category,
    this.priceTier = 'retail',
    required this.currency,
    required this.balance,
    required this.creditLimit,
    required this.paymentTermDays,
    required this.loyaltyPoints,
    required this.discountPercent,
    required this.notes,
    required this.lastActivityAt,
  });

  factory PartyModel.fromMap(Map<String, Object?> m) => PartyModel(
        id: (m['id'] as num).toInt(),
        companyId: ((m['company_id'] as num?) ?? 1).toInt(),
        branchId: ((m['branch_id'] as num?) ?? 1).toInt(),
        type: (m['type'] as String?) ?? 'customer',
        code: (m['code'] as String?) ?? '',
        name: (m['name'] as String?) ?? '',
        phone: (m['phone'] as String?) ?? '',
        whatsapp: (m['whatsapp'] as String?) ?? '',
        email: (m['email'] as String?) ?? '',
        address: (m['address'] as String?) ?? '',
        category: (m['category'] as String?) ?? 'عام',
        priceTier: (m['price_tier'] as String?) ?? 'retail',
        currency: (m['currency'] as String?) ?? 'YER',
        balance: ((m['balance'] as num?) ?? 0).toDouble(),
        creditLimit: ((m['credit_limit'] as num?) ?? 0).toDouble(),
        paymentTermDays: ((m['payment_term_days'] as num?) ?? 30).toInt(),
        loyaltyPoints: ((m['loyalty_points'] as num?) ?? 0).toInt(),
        discountPercent: ((m['discount_percent'] as num?) ?? 0).toDouble(),
        notes: (m['notes'] as String?) ?? '',
        lastActivityAt: (m['last_activity_at'] as String?) ?? '',
      );
}

class ProductBarcodeModel {
  final int id;
  final int productId;
  final String barcode;
  final String unitLabel;
  final double multiplier;
  final double customPrice;

  const ProductBarcodeModel({
    required this.id,
    required this.productId,
    required this.barcode,
    required this.unitLabel,
    required this.multiplier,
    required this.customPrice,
  });

  factory ProductBarcodeModel.fromMap(Map<String, Object?> m) => ProductBarcodeModel(
        id: (m['id'] as num).toInt(),
        productId: (m['product_id'] as num).toInt(),
        barcode: (m['barcode'] as String?) ?? '',
        unitLabel: (m['unit_label'] as String?) ?? 'حبة',
        multiplier: ((m['multiplier'] as num?) ?? 1).toDouble(),
        customPrice: ((m['custom_price'] as num?) ?? 0).toDouble(),
      );
}

class SmartAlertModel {
  final String kind; // 'stock', 'debt', 'cash', 'budget', 'recurring'
  final String title;
  final String detail;
  final String severity; // 'high', 'medium', 'info'
  final String targetRoute;

  const SmartAlertModel({
    required this.kind,
    required this.title,
    required this.detail,
    required this.severity,
    required this.targetRoute,
  });
}

class StockVelocityModel {
  final ProductModel product;
  final double sold30Days;
  final double dailyVelocity;
  final double daysRemaining;
  final double suggestedReorderQty;

  const StockVelocityModel({
    required this.product,
    required this.sold30Days,
    required this.dailyVelocity,
    required this.daysRemaining,
    required this.suggestedReorderQty,
  });
}

class ProductModel {
  final int id;
  final int companyId;
  final String sku;
  final String barcode;
  final String name;
  final String category;
  final String unit;
  final String subUnit;
  final double subUnitFactor;
  final double costPrice;
  final double salePrice;
  final double wholesalePrice;
  final double minStock;
  final double maxStock;
  final double taxRate;
  final String batchNumber;
  final String expiryDate;
  final double totalStock;

  const ProductModel({
    required this.id,
    required this.companyId,
    required this.sku,
    required this.barcode,
    required this.name,
    required this.category,
    required this.unit,
    required this.subUnit,
    required this.subUnitFactor,
    required this.costPrice,
    required this.salePrice,
    required this.wholesalePrice,
    required this.minStock,
    required this.maxStock,
    required this.taxRate,
    required this.batchNumber,
    required this.expiryDate,
    this.totalStock = 0,
  });

  factory ProductModel.fromMap(Map<String, Object?> m) => ProductModel(
        id: (m['id'] as num).toInt(),
        companyId: ((m['company_id'] as num?) ?? 1).toInt(),
        sku: (m['sku'] as String?) ?? '',
        barcode: (m['barcode'] as String?) ?? '',
        name: (m['name'] as String?) ?? '',
        category: (m['category'] as String?) ?? 'عام',
        unit: (m['unit'] as String?) ?? 'حبة',
        subUnit: (m['sub_unit'] as String?) ?? '',
        subUnitFactor: ((m['sub_unit_factor'] as num?) ?? 1).toDouble(),
        costPrice: ((m['cost_price'] as num?) ?? 0).toDouble(),
        salePrice: ((m['sale_price'] as num?) ?? 0).toDouble(),
        wholesalePrice: ((m['wholesale_price'] as num?) ?? 0).toDouble(),
        minStock: ((m['min_stock'] as num?) ?? 5).toDouble(),
        maxStock: ((m['max_stock'] as num?) ?? 1000).toDouble(),
        taxRate: ((m['tax_rate'] as num?) ?? 0).toDouble(),
        batchNumber: (m['batch_number'] as String?) ?? '',
        expiryDate: (m['expiry_date'] as String?) ?? '',
        totalStock: ((m['total_stock'] as num?) ?? 0).toDouble(),
      );
}

class WarehouseModel {
  final int id;
  final int companyId;
  final int branchId;
  final String name;
  final String location;
  final bool isMain;

  const WarehouseModel({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.name,
    required this.location,
    required this.isMain,
  });

  factory WarehouseModel.fromMap(Map<String, Object?> m) => WarehouseModel(
        id: (m['id'] as num).toInt(),
        companyId: ((m['company_id'] as num?) ?? 1).toInt(),
        branchId: ((m['branch_id'] as num?) ?? 1).toInt(),
        name: (m['name'] as String?) ?? '',
        location: (m['location'] as String?) ?? '',
        isMain: ((m['is_main'] as num?) ?? 0) == 1,
      );
}

class CashAccountModel {
  final int id;
  final int companyId;
  final int branchId;
  final String name;
  final String accountType; // 'cashbox' or 'bank'
  final String bankName;
  final String accountNumber;
  final String currency;
  final double balance;
  final double minAlert;

  const CashAccountModel({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.name,
    required this.accountType,
    required this.bankName,
    required this.accountNumber,
    required this.currency,
    required this.balance,
    required this.minAlert,
  });

  factory CashAccountModel.fromMap(Map<String, Object?> m) => CashAccountModel(
        id: (m['id'] as num).toInt(),
        companyId: ((m['company_id'] as num?) ?? 1).toInt(),
        branchId: ((m['branch_id'] as num?) ?? 1).toInt(),
        name: (m['name'] as String?) ?? '',
        accountType: (m['account_type'] as String?) ?? 'cashbox',
        bankName: (m['bank_name'] as String?) ?? '',
        accountNumber: (m['account_number'] as String?) ?? '',
        currency: (m['currency'] as String?) ?? 'YER',
        balance: ((m['balance'] as num?) ?? 0).toDouble(),
        minAlert: ((m['min_alert'] as num?) ?? 0).toDouble(),
      );
}

class AccountModel {
  final int id;
  final int companyId;
  final String code;
  final String nameAr;
  final String nameEn;
  final String type; // asset, liability, equity, revenue, expense
  final int? parentId;
  final String currency;
  final double balance;
  final bool isSystem;

  const AccountModel({
    required this.id,
    required this.companyId,
    required this.code,
    required this.nameAr,
    required this.nameEn,
    required this.type,
    required this.parentId,
    required this.currency,
    required this.balance,
    required this.isSystem,
  });

  factory AccountModel.fromMap(Map<String, Object?> m) => AccountModel(
        id: (m['id'] as num).toInt(),
        companyId: ((m['company_id'] as num?) ?? 1).toInt(),
        code: (m['code'] as String?) ?? '',
        nameAr: (m['name_ar'] as String?) ?? '',
        nameEn: (m['name_en'] as String?) ?? '',
        type: (m['type'] as String?) ?? 'asset',
        parentId: (m['parent_id'] as num?)?.toInt(),
        currency: (m['currency'] as String?) ?? 'YER',
        balance: ((m['balance'] as num?) ?? 0).toDouble(),
        isSystem: ((m['is_system'] as num?) ?? 0) == 1,
      );
}

class InvoiceLineDraft {
  final ProductModel product;
  double quantity;
  double unitPrice;
  double discount;
  String unitLabel;
  double unitMultiplier;

  InvoiceLineDraft({
    required this.product,
    this.quantity = 1,
    required this.unitPrice,
    this.discount = 0,
    required this.unitLabel,
    this.unitMultiplier = 1,
  });

  double get lineSubtotal => (quantity * unitPrice) - discount;
  double get taxAmount => lineSubtotal * (product.taxRate / 100.0);
  double get lineTotal => lineSubtotal + taxAmount;
  double get baseQty => quantity * unitMultiplier;
}

class InvoiceModel {
  final int id;
  final int companyId;
  final int branchId;
  final String invoiceNo;
  final String type; // sale, sale_return, purchase, purchase_return
  final int? partyId;
  final String partyName;
  final String currency;
  final double exchangeRate;
  final double subtotal;
  final double discount;
  final double taxAmount;
  final double extraCost;
  final double total;
  final double paidAmount;
  final double remainingAmount;
  final double totalCost;
  final double profit;
  final String paymentMethod;
  final String status; // posted, held, cancelled
  final String dueDate;
  final String notes;
  final String createdAt;

  const InvoiceModel({
    required this.id,
    required this.companyId,
    required this.branchId,
    required this.invoiceNo,
    required this.type,
    required this.partyId,
    required this.partyName,
    required this.currency,
    required this.exchangeRate,
    required this.subtotal,
    required this.discount,
    required this.taxAmount,
    required this.extraCost,
    required this.total,
    required this.paidAmount,
    required this.remainingAmount,
    required this.totalCost,
    required this.profit,
    required this.paymentMethod,
    required this.status,
    required this.dueDate,
    required this.notes,
    required this.createdAt,
  });

  factory InvoiceModel.fromMap(Map<String, Object?> m) => InvoiceModel(
        id: (m['id'] as num).toInt(),
        companyId: ((m['company_id'] as num?) ?? 1).toInt(),
        branchId: ((m['branch_id'] as num?) ?? 1).toInt(),
        invoiceNo: (m['invoice_no'] as String?) ?? '',
        type: (m['type'] as String?) ?? 'sale',
        partyId: (m['party_id'] as num?)?.toInt(),
        partyName: (m['party_name'] as String?) ?? '',
        currency: (m['currency'] as String?) ?? 'YER',
        exchangeRate: ((m['exchange_rate'] as num?) ?? 1).toDouble(),
        subtotal: ((m['subtotal'] as num?) ?? 0).toDouble(),
        discount: ((m['discount'] as num?) ?? 0).toDouble(),
        taxAmount: ((m['tax_amount'] as num?) ?? 0).toDouble(),
        extraCost: ((m['extra_cost'] as num?) ?? 0).toDouble(),
        total: ((m['total'] as num?) ?? 0).toDouble(),
        paidAmount: ((m['paid_amount'] as num?) ?? 0).toDouble(),
        remainingAmount: ((m['remaining_amount'] as num?) ?? 0).toDouble(),
        totalCost: ((m['total_cost'] as num?) ?? 0).toDouble(),
        profit: ((m['profit'] as num?) ?? 0).toDouble(),
        paymentMethod: (m['payment_method'] as String?) ?? 'cash',
        status: (m['status'] as String?) ?? 'posted',
        dueDate: (m['due_date'] as String?) ?? '',
        notes: (m['notes'] as String?) ?? '',
        createdAt: (m['created_at'] as String?) ?? '',
      );
}

class DashboardSummary {
  final double totalCashAndBank;
  final double totalSales;
  final double totalPurchases;
  final double totalExpenses;
  final double realProfit;
  final double receivables;
  final double payables;
  final double inventoryValue;
  final int customerCount;
  final int supplierCount;
  final int productCount;
  final int lowStockCount;
  final int overdueDebtsCount;

  const DashboardSummary({
    required this.totalCashAndBank,
    required this.totalSales,
    required this.totalPurchases,
    required this.totalExpenses,
    required this.realProfit,
    required this.receivables,
    required this.payables,
    required this.inventoryValue,
    required this.customerCount,
    required this.supplierCount,
    required this.productCount,
    required this.lowStockCount,
    required this.overdueDebtsCount,
  });

  static const empty = DashboardSummary(
    totalCashAndBank: 0,
    totalSales: 0,
    totalPurchases: 0,
    totalExpenses: 0,
    realProfit: 0,
    receivables: 0,
    payables: 0,
    inventoryValue: 0,
    customerCount: 0,
    supplierCount: 0,
    productCount: 0,
    lowStockCount: 0,
    overdueDebtsCount: 0,
  );
}
