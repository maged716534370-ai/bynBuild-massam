import 'dart:convert';
import 'dart:math';
import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';
import '../core/utils/formatters.dart';
import 'models/asm_models.dart';

class AsmDatabase {
  AsmDatabase._();
  static final AsmDatabase instance = AsmDatabase._();

  Database? _db;

  Future<Database> get db async {
    if (_db != null) return _db!;
    _db = await _initDb();
    return _db!;
  }

  Future<Database> _initDb() async {
    final dbPath = await getDatabasesPath();
    final fullPath = p.join(dbPath, 'asm_arabic_accountant_2026.db');
    return openDatabase(
      fullPath,
      version: 4,
      onConfigure: (database) async {
        await database.execute('PRAGMA foreign_keys = ON');
      },
      onCreate: (database, version) async {
        await _createSchema(database);
        await _createV2Tables(database);
        await _createV3Tables(database);
        await _createV4Tables(database);
        await _seedSystemDefaults(database);
      },
      onUpgrade: (database, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await database.execute("ALTER TABLE parties ADD COLUMN price_tier TEXT NOT NULL DEFAULT 'retail'");
          await _createV2Tables(database);
        }
        if (oldVersion < 3) {
          await _createV3Tables(database);
        }
        if (oldVersion < 4) {
          await _createV4Tables(database);
        }
      },
    );
  }

  Future<void> _createV2Tables(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS product_barcodes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        product_id INTEGER NOT NULL,
        barcode TEXT NOT NULL UNIQUE,
        unit_label TEXT NOT NULL DEFAULT 'حبة',
        multiplier REAL NOT NULL DEFAULT 1,
        custom_price REAL NOT NULL DEFAULT 0
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS van_custodies (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        rep_name TEXT NOT NULL,
        warehouse_id INTEGER NOT NULL,
        cash_account_id INTEGER NOT NULL,
        opening_cash REAL NOT NULL DEFAULT 0,
        collected_cash REAL NOT NULL DEFAULT 0,
        variance REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'open',
        opened_at TEXT NOT NULL,
        settled_at TEXT DEFAULT ''
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS recurring_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        title TEXT NOT NULL,
        voucher_type TEXT NOT NULL DEFAULT 'expense',
        category TEXT NOT NULL DEFAULT 'تشغيلي',
        amount REAL NOT NULL,
        frequency TEXT NOT NULL DEFAULT 'monthly',
        next_due_date TEXT NOT NULL,
        cash_account_id INTEGER NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS cost_centers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        budget REAL NOT NULL DEFAULT 0
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS linked_devices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        device_name TEXT NOT NULL,
        role TEXT NOT NULL DEFAULT 'pos',
        pairing_code TEXT NOT NULL,
        ip_address TEXT DEFAULT '',
        expires_at TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'active',
        last_seen TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createV3Tables(Database d) async {
    await d.execute('''
      CREATE TABLE IF NOT EXISTS attendance_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        employee_id INTEGER NOT NULL,
        employee_name TEXT NOT NULL,
        work_date TEXT NOT NULL,
        check_in TEXT DEFAULT '',
        check_out TEXT DEFAULT '',
        status TEXT NOT NULL DEFAULT 'present',
        notes TEXT DEFAULT ''
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS documents (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        title TEXT NOT NULL,
        doc_type TEXT NOT NULL DEFAULT 'signature',
        ref_id INTEGER,
        signature_data TEXT DEFAULT '',
        file_path TEXT DEFAULT '',
        created_by TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS scheduled_reminders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        party_id INTEGER,
        party_name TEXT NOT NULL,
        phone TEXT NOT NULL,
        message_text TEXT NOT NULL,
        scheduled_date TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createV4Tables(Database d) async {
    try {
      await d.execute("ALTER TABLE documents ADD COLUMN file_path TEXT DEFAULT ''");
    } catch (_) {}

    await d.execute('''
      CREATE TABLE IF NOT EXISTS product_batches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        warehouse_id INTEGER NOT NULL,
        batch_no TEXT NOT NULL,
        expiry_date TEXT DEFAULT '',
        qty REAL NOT NULL DEFAULT 0,
        cost_price REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS product_serials (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        warehouse_id INTEGER NOT NULL,
        serial_no TEXT NOT NULL UNIQUE,
        status TEXT NOT NULL DEFAULT 'in_stock',
        purchase_invoice_id INTEGER,
        sale_invoice_id INTEGER,
        warranty_until TEXT DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS purchase_orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        po_no TEXT NOT NULL,
        party_id INTEGER,
        party_name TEXT NOT NULL,
        currency TEXT NOT NULL DEFAULT 'YER',
        total REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'pending',
        expected_date TEXT DEFAULT '',
        notes TEXT DEFAULT '',
        created_by TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS purchase_order_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        po_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        product_name TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit_cost REAL NOT NULL,
        line_total REAL NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS delivery_notes (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        invoice_id INTEGER NOT NULL,
        note_no TEXT NOT NULL,
        customer_name TEXT NOT NULL,
        driver_name TEXT DEFAULT '',
        address TEXT DEFAULT '',
        status TEXT NOT NULL DEFAULT 'pending',
        signature_data TEXT DEFAULT '',
        delivered_at TEXT DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS promo_rules (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        title TEXT NOT NULL,
        rule_type TEXT NOT NULL DEFAULT 'buy_x_get_y',
        product_id INTEGER,
        min_qty REAL NOT NULL DEFAULT 2,
        free_qty REAL NOT NULL DEFAULT 1,
        discount_pct REAL NOT NULL DEFAULT 0,
        start_hour INTEGER NOT NULL DEFAULT 0,
        end_hour INTEGER NOT NULL DEFAULT 23,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS rep_visits (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        rep_name TEXT NOT NULL,
        party_id INTEGER,
        party_name TEXT NOT NULL,
        outcome TEXT NOT NULL DEFAULT 'visit',
        notes TEXT DEFAULT '',
        location_coords TEXT DEFAULT '',
        visited_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE IF NOT EXISTS bank_reconciliations (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        cash_account_id INTEGER NOT NULL,
        statement_date TEXT NOT NULL,
        matched_count INTEGER NOT NULL DEFAULT 0,
        unmatched_count INTEGER NOT NULL DEFAULT 0,
        bank_fee REAL NOT NULL DEFAULT 0,
        notes TEXT DEFAULT '',
        created_by TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _createSchema(Database d) async {
    await d.execute('''
      CREATE TABLE companies (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        tax_number TEXT DEFAULT '',
        phone TEXT DEFAULT '',
        email TEXT DEFAULT '',
        address TEXT DEFAULT '',
        country TEXT DEFAULT 'اليمن',
        city TEXT DEFAULT 'صنعاء',
        base_currency TEXT NOT NULL DEFAULT 'YER',
        fiscal_year_start TEXT DEFAULT '01-01',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE branches (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        phone TEXT DEFAULT '',
        address TEXT DEFAULT '',
        is_main INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL,
        FOREIGN KEY (company_id) REFERENCES companies(id)
      )
    ''');

    await d.execute('''
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        role TEXT NOT NULL DEFAULT 'owner',
        pin_hash TEXT DEFAULT '',
        is_active INTEGER NOT NULL DEFAULT 1,
        can_delete INTEGER NOT NULL DEFAULT 1,
        can_close_period INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE modules_registry (
        module_key TEXT PRIMARY KEY,
        title_ar TEXT NOT NULL,
        title_en TEXT NOT NULL,
        category TEXT NOT NULL,
        is_enabled INTEGER NOT NULL DEFAULT 1,
        is_implemented INTEGER NOT NULL DEFAULT 1,
        is_pinned INTEGER NOT NULL DEFAULT 0,
        sort_order INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await d.execute('''
      CREATE TABLE currencies (
        code TEXT PRIMARY KEY,
        name_ar TEXT NOT NULL,
        name_en TEXT NOT NULL,
        symbol TEXT NOT NULL,
        buy_rate REAL NOT NULL DEFAULT 1,
        sell_rate REAL NOT NULL DEFAULT 1,
        avg_rate REAL NOT NULL DEFAULT 1,
        is_base INTEGER NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await d.execute('''
      CREATE TABLE currency_rates_history (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        currency_code TEXT NOT NULL,
        buy_rate REAL NOT NULL,
        sell_rate REAL NOT NULL,
        avg_rate REAL NOT NULL,
        changed_by TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        code TEXT NOT NULL,
        name_ar TEXT NOT NULL,
        name_en TEXT NOT NULL,
        type TEXT NOT NULL,
        parent_id INTEGER,
        currency TEXT NOT NULL DEFAULT 'YER',
        balance REAL NOT NULL DEFAULT 0,
        is_system INTEGER NOT NULL DEFAULT 0
      )
    ''');

    await d.execute('''
      CREATE TABLE accounting_periods (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        period_name TEXT NOT NULL,
        start_date TEXT NOT NULL,
        end_date TEXT NOT NULL,
        is_closed INTEGER NOT NULL DEFAULT 0,
        closed_at TEXT DEFAULT ''
      )
    ''');

    await d.execute('''
      CREATE TABLE journal_entries (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        entry_no TEXT NOT NULL,
        entry_date TEXT NOT NULL,
        description TEXT NOT NULL,
        reference_type TEXT DEFAULT '',
        reference_id INTEGER,
        currency TEXT NOT NULL DEFAULT 'YER',
        exchange_rate REAL NOT NULL DEFAULT 1,
        total_debit REAL NOT NULL DEFAULT 0,
        total_credit REAL NOT NULL DEFAULT 0,
        cost_center TEXT DEFAULT '',
        is_reversing INTEGER NOT NULL DEFAULT 0,
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_by TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE journal_lines (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        journal_id INTEGER NOT NULL,
        account_id INTEGER NOT NULL,
        account_code TEXT NOT NULL,
        account_name TEXT NOT NULL,
        debit REAL NOT NULL DEFAULT 0,
        credit REAL NOT NULL DEFAULT 0,
        memo TEXT DEFAULT '',
        FOREIGN KEY (journal_id) REFERENCES journal_entries(id)
      )
    ''');

    await d.execute('''
      CREATE TABLE parties (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        type TEXT NOT NULL,
        code TEXT NOT NULL,
        name TEXT NOT NULL,
        phone TEXT DEFAULT '',
        whatsapp TEXT DEFAULT '',
        email TEXT DEFAULT '',
        address TEXT DEFAULT '',
        category TEXT DEFAULT 'عام',
        price_tier TEXT NOT NULL DEFAULT 'retail',
        currency TEXT NOT NULL DEFAULT 'YER',
        balance REAL NOT NULL DEFAULT 0,
        credit_limit REAL NOT NULL DEFAULT 0,
        payment_term_days INTEGER NOT NULL DEFAULT 30,
        loyalty_points INTEGER NOT NULL DEFAULT 0,
        discount_percent REAL NOT NULL DEFAULT 0,
        notes TEXT DEFAULT '',
        is_deleted INTEGER NOT NULL DEFAULT 0,
        last_activity_at TEXT DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE warehouses (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        location TEXT DEFAULT '',
        is_main INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE products (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        sku TEXT NOT NULL,
        barcode TEXT DEFAULT '',
        name TEXT NOT NULL,
        category TEXT DEFAULT 'عام',
        unit TEXT DEFAULT 'حبة',
        sub_unit TEXT DEFAULT '',
        sub_unit_factor REAL NOT NULL DEFAULT 1,
        cost_price REAL NOT NULL DEFAULT 0,
        sale_price REAL NOT NULL DEFAULT 0,
        wholesale_price REAL NOT NULL DEFAULT 0,
        min_stock REAL NOT NULL DEFAULT 5,
        max_stock REAL NOT NULL DEFAULT 1000,
        tax_rate REAL NOT NULL DEFAULT 0,
        batch_number TEXT DEFAULT '',
        expiry_date TEXT DEFAULT '',
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE warehouse_stock (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        warehouse_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        quantity REAL NOT NULL DEFAULT 0,
        reserved_qty REAL NOT NULL DEFAULT 0,
        damaged_qty REAL NOT NULL DEFAULT 0,
        UNIQUE(warehouse_id, product_id)
      )
    ''');

    await d.execute('''
      CREATE TABLE stock_movements (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        warehouse_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        movement_type TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        reference_no TEXT DEFAULT '',
        notes TEXT DEFAULT '',
        created_by TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE cash_accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        account_type TEXT NOT NULL DEFAULT 'cashbox',
        bank_name TEXT DEFAULT '',
        account_number TEXT DEFAULT '',
        currency TEXT NOT NULL DEFAULT 'YER',
        balance REAL NOT NULL DEFAULT 0,
        min_alert REAL NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE cash_shifts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        cash_account_id INTEGER NOT NULL,
        cashier_name TEXT NOT NULL,
        opening_amount REAL NOT NULL DEFAULT 0,
        expected_amount REAL NOT NULL DEFAULT 0,
        counted_amount REAL NOT NULL DEFAULT 0,
        variance REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'open',
        opened_at TEXT NOT NULL,
        closed_at TEXT DEFAULT ''
      )
    ''');

    await d.execute('''
      CREATE TABLE cheques (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        direction TEXT NOT NULL,
        cheque_no TEXT NOT NULL,
        bank_name TEXT NOT NULL,
        party_name TEXT NOT NULL,
        amount REAL NOT NULL,
        currency TEXT NOT NULL DEFAULT 'YER',
        due_date TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE invoices (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        warehouse_id INTEGER NOT NULL DEFAULT 1,
        invoice_no TEXT NOT NULL,
        type TEXT NOT NULL,
        party_id INTEGER,
        party_name TEXT NOT NULL,
        currency TEXT NOT NULL DEFAULT 'YER',
        exchange_rate REAL NOT NULL DEFAULT 1,
        subtotal REAL NOT NULL DEFAULT 0,
        discount REAL NOT NULL DEFAULT 0,
        tax_amount REAL NOT NULL DEFAULT 0,
        extra_cost REAL NOT NULL DEFAULT 0,
        total REAL NOT NULL DEFAULT 0,
        paid_amount REAL NOT NULL DEFAULT 0,
        remaining_amount REAL NOT NULL DEFAULT 0,
        total_cost REAL NOT NULL DEFAULT 0,
        profit REAL NOT NULL DEFAULT 0,
        payment_method TEXT NOT NULL DEFAULT 'cash',
        cash_account_id INTEGER,
        status TEXT NOT NULL DEFAULT 'posted',
        due_date TEXT DEFAULT '',
        notes TEXT DEFAULT '',
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_by TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE invoice_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        invoice_id INTEGER NOT NULL,
        product_id INTEGER NOT NULL,
        product_name TEXT NOT NULL,
        unit_label TEXT NOT NULL,
        quantity REAL NOT NULL,
        unit_multiplier REAL NOT NULL DEFAULT 1,
        unit_price REAL NOT NULL,
        unit_cost REAL NOT NULL DEFAULT 0,
        discount REAL NOT NULL DEFAULT 0,
        tax_amount REAL NOT NULL DEFAULT 0,
        line_total REAL NOT NULL,
        FOREIGN KEY (invoice_id) REFERENCES invoices(id)
      )
    ''');

    await d.execute('''
      CREATE TABLE vouchers (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        voucher_no TEXT NOT NULL,
        type TEXT NOT NULL,
        party_id INTEGER,
        party_name TEXT DEFAULT '',
        cash_account_id INTEGER NOT NULL,
        target_cash_account_id INTEGER,
        category TEXT DEFAULT '',
        cost_center TEXT DEFAULT '',
        project_id INTEGER,
        employee_id INTEGER,
        currency TEXT NOT NULL DEFAULT 'YER',
        exchange_rate REAL NOT NULL DEFAULT 1,
        amount REAL NOT NULL,
        notes TEXT DEFAULT '',
        is_deleted INTEGER NOT NULL DEFAULT 0,
        created_by TEXT NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE installments (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        party_id INTEGER NOT NULL,
        invoice_id INTEGER,
        installment_no INTEGER NOT NULL,
        due_date TEXT NOT NULL,
        amount REAL NOT NULL,
        paid_amount REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'pending',
        notes TEXT DEFAULT ''
      )
    ''');

    await d.execute('''
      CREATE TABLE debt_promises (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        party_id INTEGER NOT NULL,
        promised_date TEXT NOT NULL,
        promised_amount REAL NOT NULL,
        notes TEXT DEFAULT '',
        status TEXT NOT NULL DEFAULT 'open',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE expense_budgets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        category TEXT NOT NULL,
        monthly_limit REAL NOT NULL,
        UNIQUE(company_id, category)
      )
    ''');

    await d.execute('''
      CREATE TABLE employees (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        emp_code TEXT NOT NULL,
        name TEXT NOT NULL,
        job_title TEXT NOT NULL,
        department TEXT DEFAULT 'عام',
        phone TEXT DEFAULT '',
        base_salary REAL NOT NULL DEFAULT 0,
        allowances REAL NOT NULL DEFAULT 0,
        advances_balance REAL NOT NULL DEFAULT 0,
        commission_rate REAL NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE payroll_runs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        month_key TEXT NOT NULL,
        employee_id INTEGER NOT NULL,
        employee_name TEXT NOT NULL,
        base_salary REAL NOT NULL,
        allowances REAL NOT NULL,
        deductions REAL NOT NULL,
        advances_deducted REAL NOT NULL,
        net_salary REAL NOT NULL,
        cash_account_id INTEGER NOT NULL,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE fixed_assets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        asset_code TEXT NOT NULL,
        name TEXT NOT NULL,
        category TEXT DEFAULT 'معدات',
        purchase_date TEXT NOT NULL,
        cost REAL NOT NULL,
        salvage_value REAL NOT NULL DEFAULT 0,
        useful_life_years INTEGER NOT NULL DEFAULT 5,
        accumulated_depreciation REAL NOT NULL DEFAULT 0,
        custodian TEXT DEFAULT '',
        location TEXT DEFAULT '',
        warranty_until TEXT DEFAULT '',
        status TEXT NOT NULL DEFAULT 'active'
      )
    ''');

    await d.execute('''
      CREATE TABLE projects (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        client_name TEXT DEFAULT '',
        budget REAL NOT NULL DEFAULT 0,
        actual_cost REAL NOT NULL DEFAULT 0,
        revenue REAL NOT NULL DEFAULT 0,
        completion_percent REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'active',
        due_date TEXT DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE service_tickets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        ticket_no TEXT NOT NULL,
        customer_name TEXT NOT NULL,
        device_name TEXT NOT NULL,
        serial_no TEXT DEFAULT '',
        fault_desc TEXT NOT NULL,
        technician TEXT DEFAULT '',
        estimated_cost REAL NOT NULL DEFAULT 0,
        status TEXT NOT NULL DEFAULT 'open',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE bom_items (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        finished_product_id INTEGER NOT NULL,
        raw_product_id INTEGER NOT NULL,
        qty_required REAL NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE production_orders (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        branch_id INTEGER NOT NULL,
        order_no TEXT NOT NULL,
        finished_product_id INTEGER NOT NULL,
        finished_product_name TEXT NOT NULL,
        qty_planned REAL NOT NULL,
        qty_produced REAL NOT NULL DEFAULT 0,
        waste_qty REAL NOT NULL DEFAULT 0,
        labor_cost REAL NOT NULL DEFAULT 0,
        overhead_cost REAL NOT NULL DEFAULT 0,
        total_cost REAL NOT NULL DEFAULT 0,
        quality_status TEXT NOT NULL DEFAULT 'pending',
        status TEXT NOT NULL DEFAULT 'draft',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE crm_leads (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        name TEXT NOT NULL,
        phone TEXT DEFAULT '',
        source TEXT DEFAULT 'مباشر',
        stage TEXT NOT NULL DEFAULT 'new',
        expected_value REAL NOT NULL DEFAULT 0,
        probability INTEGER NOT NULL DEFAULT 30,
        notes TEXT DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE coupons (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        discount_percent REAL NOT NULL,
        min_invoice REAL NOT NULL DEFAULT 0,
        is_active INTEGER NOT NULL DEFAULT 1
      )
    ''');

    await d.execute('''
      CREATE TABLE whatsapp_templates (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL UNIQUE,
        title_ar TEXT NOT NULL,
        title_en TEXT NOT NULL,
        body_ar TEXT NOT NULL,
        body_en TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE whatsapp_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        party_id INTEGER,
        party_name TEXT NOT NULL,
        phone TEXT NOT NULL,
        template_code TEXT NOT NULL,
        message_text TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'sent',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE audit_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        company_id INTEGER NOT NULL,
        user_name TEXT NOT NULL,
        action TEXT NOT NULL,
        entity_type TEXT NOT NULL,
        entity_id INTEGER,
        old_value TEXT DEFAULT '',
        new_value TEXT DEFAULT '',
        reason TEXT DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE sync_queue (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        entity_type TEXT NOT NULL,
        entity_id INTEGER NOT NULL,
        operation TEXT NOT NULL,
        payload TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        retry_count INTEGER NOT NULL DEFAULT 0,
        created_at TEXT NOT NULL
      )
    ''');

    await d.execute('''
      CREATE TABLE error_logs (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        code TEXT NOT NULL,
        message TEXT NOT NULL,
        stack TEXT DEFAULT '',
        created_at TEXT NOT NULL
      )
    ''');
  }

  Future<void> _seedSystemDefaults(Database d) async {
    final now = AsmFormatters.isoNow();

    await d.insert('companies', {
      'name': 'شركتي التجارية',
      'tax_number': '',
      'phone': '',
      'email': '',
      'address': '',
      'country': 'اليمن',
      'city': 'صنعاء',
      'base_currency': 'YER',
      'fiscal_year_start': '01-01',
      'created_at': now,
    });

    await d.insert('branches', {
      'company_id': 1,
      'name': 'الفرع الرئيسي',
      'phone': '',
      'address': '',
      'is_main': 1,
      'is_active': 1,
      'created_at': now,
    });

    await d.insert('users', {
      'company_id': 1,
      'branch_id': 1,
      'name': 'المدير العام',
      'role': 'owner',
      'pin_hash': '',
      'is_active': 1,
      'can_delete': 1,
      'can_close_period': 1,
      'created_at': now,
    });

    await d.insert('warehouses', {
      'company_id': 1,
      'branch_id': 1,
      'name': 'المستودع الرئيسي',
      'location': 'المقر الرئيسي',
      'is_main': 1,
      'created_at': now,
    });

    await d.insert('cash_accounts', {
      'company_id': 1,
      'branch_id': 1,
      'name': 'الصندوق الرئيسي',
      'account_type': 'cashbox',
      'bank_name': '',
      'account_number': '',
      'currency': 'YER',
      'balance': 0,
      'min_alert': 0,
      'created_at': now,
    });

    await d.insert('cash_accounts', {
      'company_id': 1,
      'branch_id': 1,
      'name': 'الحساب البنكي الرئيسي',
      'account_type': 'bank',
      'bank_name': 'البنك التجاري',
      'account_number': '',
      'currency': 'YER',
      'balance': 0,
      'min_alert': 0,
      'created_at': now,
    });

    final year = DateTime.now().year;
    await d.insert('accounting_periods', {
      'company_id': 1,
      'period_name': 'السنة المالية $year',
      'start_date': '$year-01-01',
      'end_date': '$year-12-31',
      'is_closed': 0,
      'closed_at': '',
    });

    // Standard Chart of Accounts
    final accounts = [
      ('1000', 'الأصول', 'Assets', 'asset', 1),
      ('1100', 'النقدية والصناديق', 'Cash on Hand', 'asset', 1),
      ('1110', 'البنوك', 'Bank Accounts', 'asset', 1),
      ('1200', 'العملاء (الذمم المدينة)', 'Accounts Receivable', 'asset', 1),
      ('1300', 'المخزون', 'Inventory', 'asset', 1),
      ('1500', 'الأصول الثابتة', 'Fixed Assets', 'asset', 1),
      ('2000', 'الخصوم', 'Liabilities', 'liability', 1),
      ('2100', 'الموردون (الذمم الدائنة)', 'Accounts Payable', 'liability', 1),
      ('2200', 'ضريبة القيمة المضافة المستحقة', 'Tax Payable', 'liability', 1),
      ('3000', 'حقوق الملكية ورأس المال', 'Owner Equity & Capital', 'equity', 1),
      ('4000', 'إيرادات المبيعات', 'Sales Revenue', 'revenue', 1),
      ('4100', 'إيرادات أخرى', 'Other Revenue', 'revenue', 1),
      ('5000', 'تكلفة البضاعة المباعة', 'Cost of Goods Sold', 'expense', 1),
      ('5100', 'المصروفات التشغيلية', 'Operating Expenses', 'expense', 1),
      ('5200', 'الرواتب والأجور', 'Salaries & Wages', 'expense', 1),
      ('5300', 'مصروف الإهلاك', 'Depreciation Expense', 'expense', 1),
      ('5400', 'تسوية فروقات المخزون', 'Inventory Variance', 'expense', 1),
    ];
    for (final a in accounts) {
      await d.insert('accounts', {
        'company_id': 1,
        'code': a.$1,
        'name_ar': a.$2,
        'name_en': a.$3,
        'type': a.$4,
        'currency': 'YER',
        'balance': 0,
        'is_system': a.$5,
      });
    }

    // Default Currencies
    final currencies = [
      ('YER', 'ريال يمني', 'Yemeni Rial', '﷼', 1.0, 1.0, 1.0, 1),
      ('USD', 'دولار أمريكي', 'US Dollar', '\$', 530.0, 535.0, 532.5, 0),
      ('SAR', 'ريال سعودي', 'Saudi Riyal', 'ر.س', 140.0, 142.0, 141.0, 0),
      ('AED', 'درهم إماراتي', 'UAE Dirham', 'د.إ', 144.0, 146.0, 145.0, 0),
      ('EUR', 'يورو', 'Euro', '€', 570.0, 580.0, 575.0, 0),
      ('GBP', 'جنيه إسترليني', 'British Pound', '£', 660.0, 670.0, 665.0, 0),
      ('EGP', 'جنيه مصري', 'Egyptian Pound', 'ج.م', 11.0, 11.5, 11.25, 0),
      ('KWD', 'دينار كويتي', 'Kuwaiti Dinar', 'د.ك', 1720.0, 1740.0, 1730.0, 0),
      ('JOD', 'دينار أردني', 'Jordanian Dinar', 'د.أ', 745.0, 755.0, 750.0, 0),
      ('SYP', 'ليرة سورية', 'Syrian Pound', 'ل.س', 0.04, 0.045, 0.042, 0),
    ];
    for (final c in currencies) {
      await d.insert('currencies', {
        'code': c.$1,
        'name_ar': c.$2,
        'name_en': c.$3,
        'symbol': c.$4,
        'buy_rate': c.$5,
        'sell_rate': c.$6,
        'avg_rate': c.$7,
        'is_base': c.$8,
        'is_active': 1,
      });
    }

    // Smart Module Manager Registry
    final modules = [
      ('dashboard', 'لوحة التحكم', 'Dashboard', 'management', 1, 1, 1, 1),
      ('pos', 'نقطة البيع والمبيعات', 'POS & Sales', 'commerce', 1, 1, 1, 2),
      ('purchases', 'المشتريات', 'Purchases', 'commerce', 1, 1, 1, 3),
      ('customers', 'العملاء', 'Customers', 'commerce', 1, 1, 1, 4),
      ('suppliers', 'الموردون', 'Suppliers', 'commerce', 1, 1, 0, 5),
      ('inventory', 'المنتجات والمخزون', 'Products & Inventory', 'inventory', 1, 1, 1, 6),
      ('accounting', 'المحاسبة العامة', 'General Accounting', 'finance', 1, 1, 0, 7),
      ('cash_banks', 'الصناديق والبنوك', 'Cash & Banks', 'finance', 1, 1, 0, 8),
      ('debts', 'الديون والأقساط', 'Debts & Installments', 'finance', 1, 1, 1, 9),
      ('currencies', 'العملات', 'Currencies', 'finance', 1, 1, 0, 10),
      ('expenses', 'المصروفات والميزانيات', 'Expenses & Budgets', 'finance', 1, 1, 0, 11),
      ('branches', 'الشركات والفروع', 'Companies & Branches', 'business', 1, 1, 0, 12),
      ('hr_payroll', 'الموظفون والرواتب', 'Employees & Payroll', 'business', 1, 1, 0, 13),
      ('assets', 'الأصول الثابتة', 'Fixed Assets', 'business', 1, 1, 0, 14),
      ('projects', 'المشاريع والخدمات', 'Projects & Services', 'business', 1, 1, 0, 15),
      ('manufacturing', 'التصنيع والجودة', 'Manufacturing & QA', 'advanced', 1, 1, 0, 16),
      ('crm', 'CRM والعروض', 'CRM & Offers', 'advanced', 1, 1, 0, 17),
      ('reports', 'التقارير والتحليلات', 'Reports & BI', 'management', 1, 1, 1, 18),
      ('asm_ai', 'المساعد الذكي ASM AI', 'ASM AI Copilot', 'management', 1, 1, 1, 19),
      ('whatsapp', 'مركز WhatsApp', 'WhatsApp Center', 'communication', 1, 1, 0, 20),
      ('system_doctor', 'طبيب النظام والتدقيق', 'System Doctor & Audit', 'developer', 1, 1, 0, 21),
    ];
    for (final m in modules) {
      await d.insert('modules_registry', {
        'module_key': m.$1,
        'title_ar': m.$2,
        'title_en': m.$3,
        'category': m.$4,
        'is_enabled': m.$5,
        'is_implemented': m.$6,
        'is_pinned': m.$7,
        'sort_order': m.$8,
      });
    }

    // Default WhatsApp Templates
    final templates = [
      (
        'debt_reminder',
        'تذكير بالدين',
        'Debt Reminder',
        'مرحباً {name}، نود تذكيركم بأن الرصيد المتبقي عليكم هو {remaining} {currency}. تاريخ الاستحقاق: {due_date}. نشكركم لتعاونكم.',
        'Hello {name}, friendly reminder that your remaining balance is {remaining} {currency}. Due date: {due_date}. Thank you.'
      ),
      (
        'invoice_notice',
        'إشعار فاتورة',
        'Invoice Notice',
        'مرحباً {name}، تم إصدار الفاتورة رقم {invoice_no} بمبلغ {amount} {currency}. المتبقي: {remaining} {currency}.',
        'Hello {name}, invoice #{invoice_no} has been issued for {amount} {currency}. Remaining: {remaining} {currency}.'
      ),
      (
        'payment_thanks',
        'شكر على السداد',
        'Payment Receipt',
        'شكراً لك {name}، تم استلام دفعة بمبلغ {amount} {currency}. المتبقي الحالي: {remaining} {currency}.',
        'Thank you {name}, we received your payment of {amount} {currency}. Current remaining: {remaining} {currency}.'
      ),
    ];
    for (final t in templates) {
      await d.insert('whatsapp_templates', {
        'code': t.$1,
        'title_ar': t.$2,
        'title_en': t.$3,
        'body_ar': t.$4,
        'body_en': t.$5,
      });
    }
  }

  static String hashPin(String pin) {
    return sha256.convert(utf8.encode('ASM_2026_SALT_$pin')).toString();
  }

  Future<void> logAudit(
    DatabaseExecutor txn, {
    required int companyId,
    required String userName,
    required String action,
    required String entityType,
    int? entityId,
    String oldValue = '',
    String newValue = '',
    String reason = '',
  }) async {
    await txn.insert('audit_log', {
      'company_id': companyId,
      'user_name': userName,
      'action': action,
      'entity_type': entityType,
      'entity_id': entityId,
      'old_value': oldValue,
      'new_value': newValue,
      'reason': reason,
      'created_at': AsmFormatters.isoNow(),
    });
  }

  Future<void> enqueueSync(
    DatabaseExecutor txn, {
    required String entityType,
    required int entityId,
    required String operation,
    required Map<String, dynamic> payload,
  }) async {
    await txn.insert('sync_queue', {
      'entity_type': entityType,
      'entity_id': entityId,
      'operation': operation,
      'payload': jsonEncode(payload),
      'status': 'pending',
      'retry_count': 0,
      'created_at': AsmFormatters.isoNow(),
    });
  }

  Future<void> _assertPeriodOpen(DatabaseExecutor txn, int companyId, String dateStr) async {
    final day = dateStr.length >= 10 ? dateStr.substring(0, 10) : dateStr;
    final closed = await txn.query(
      'accounting_periods',
      where: 'company_id = ? AND is_closed = 1 AND start_date <= ? AND end_date >= ?',
      whereArgs: [companyId, day, day],
    );
    if (closed.isNotEmpty) {
      throw Exception('الفترة المحاسبية مغلقة لهذا التاريخ ($day). لا يمكن القيد.');
    }
  }

  Future<int> _getAccountIdByCode(DatabaseExecutor txn, int companyId, String code) async {
    final rows = await txn.query(
      'accounts',
      where: 'company_id = ? AND code = ?',
      whereArgs: [companyId, code],
      limit: 1,
    );
    if (rows.isNotEmpty) {
      return (rows.first['id'] as num).toInt();
    }
    final fallback = await txn.query('accounts', where: 'company_id = ?', whereArgs: [companyId], limit: 1);
    return (fallback.first['id'] as num).toInt();
  }

  Future<int> _insertAutoJournal(
    DatabaseExecutor txn, {
    required int companyId,
    required int branchId,
    required String description,
    required String referenceType,
    required int referenceId,
    required String currency,
    required double exchangeRate,
    required String createdBy,
    required List<({String code, String name, double debit, double credit})> lines,
  }) async {
    double totalDebit = 0;
    double totalCredit = 0;
    for (final l in lines) {
      totalDebit += l.debit;
      totalCredit += l.credit;
    }
    if ((totalDebit - totalCredit).abs() > 0.01) {
      throw Exception('القيد المحاسبي غير متوازن: مدين $totalDebit != دائن $totalCredit');
    }

    final now = AsmFormatters.isoNow();
    final entryNo = 'JE-${DateTime.now().millisecondsSinceEpoch % 1000000}';
    final jId = await txn.insert('journal_entries', {
      'company_id': companyId,
      'branch_id': branchId,
      'entry_no': entryNo,
      'entry_date': now.substring(0, 10),
      'description': description,
      'reference_type': referenceType,
      'reference_id': referenceId,
      'currency': currency,
      'exchange_rate': exchangeRate,
      'total_debit': totalDebit,
      'total_credit': totalCredit,
      'created_by': createdBy,
      'created_at': now,
    });

    for (final l in lines) {
      if (l.debit == 0 && l.credit == 0) continue;
      final accId = await _getAccountIdByCode(txn, companyId, l.code);
      await txn.insert('journal_lines', {
        'journal_id': jId,
        'account_id': accId,
        'account_code': l.code,
        'account_name': l.name,
        'debit': l.debit,
        'credit': l.credit,
        'memo': description,
      });
      await txn.rawUpdate(
        'UPDATE accounts SET balance = balance + ? - ? WHERE id = ?',
        [l.debit, l.credit, accId],
      );
    }
    return jId;
  }

  // ==================== ATOMIC ERP TRANSACTIONS ====================

  Future<int> postSale({
    required int companyId,
    required int branchId,
    required int warehouseId,
    required int? partyId,
    required String partyName,
    required String currency,
    required double exchangeRate,
    required List<InvoiceLineDraft> items,
    required double invoiceDiscount,
    required double paidAmount,
    required int cashAccountId,
    required String paymentMethod,
    required String userName,
    required bool preventNegativeStock,
    bool isReturn = false,
    bool isHeld = false,
    bool isQuotation = false,
    int loyaltyPointsToRedeem = 0,
    int installmentMonths = 0,
    String signatureData = '',
    String customPrefix = 'INV',
    String notes = '',
  }) async {
    if (items.isEmpty) throw Exception('الفاتورة فارغة');
    final database = await db;

    return database.transaction<int>((txn) async {
      final now = AsmFormatters.isoNow();
      if (!isQuotation) {
        await _assertPeriodOpen(txn, companyId, now);
      }

      double subtotal = 0;
      double totalTax = 0;
      double totalCost = 0;

      for (final item in items) {
        subtotal += item.lineSubtotal;
        totalTax += item.taxAmount;
        totalCost += item.baseQty * item.product.costPrice;

        if (!isQuotation && !isHeld && !isReturn && preventNegativeStock) {
          final stRows = await txn.query(
            'warehouse_stock',
            where: 'warehouse_id = ? AND product_id = ?',
            whereArgs: [warehouseId, item.product.id],
          );
          final avail = stRows.isEmpty ? 0.0 : ((stRows.first['quantity'] as num).toDouble());
          if (avail < item.baseQty) {
            throw Exception('الكمية غير متوفرة للمنتج "${item.product.name}" (المتاح: $avail)');
          }
        }
      }

      final total = max(0.0, subtotal - invoiceDiscount + totalTax);
      final clampedPaid = isQuotation ? 0.0 : min(paidAmount, total);
      final remaining = isQuotation ? 0.0 : max(0.0, total - clampedPaid);
      if (!isQuotation && remaining > 0 && partyId == null) {
        throw Exception('البيع الآجل يتطلب تحديد عميل');
      }

      // Check Credit Limit if credit sale
      if (!isQuotation && !isHeld && !isReturn && partyId != null && remaining > 0) {
        final pRows = await txn.query('parties', where: 'id = ?', whereArgs: [partyId]);
        if (pRows.isNotEmpty) {
          final limit = ((pRows.first['credit_limit'] as num?) ?? 0).toDouble();
          final currentBal = ((pRows.first['balance'] as num?) ?? 0).toDouble();
          if (limit > 0 && (currentBal + remaining) > limit) {
            throw Exception('تجاوز الحد الائتماني للعميل ($limit)');
          }
        }
      }

      final invType = isQuotation ? 'quotation' : (isReturn ? 'sale_return' : 'sale');
      final safePref = customPrefix.trim().isEmpty ? 'INV' : customPrefix.trim();
      final prefix = isQuotation ? 'QT' : (isReturn ? 'SR' : safePref);
      final invNo = '$prefix-${DateTime.now().millisecondsSinceEpoch % 1000000}';
      final dueDate = AsmFormatters.date(DateTime.now().add(const Duration(days: 30)));
      final profit = (isQuotation || isHeld)
          ? 0.0
          : (isReturn ? -(total - totalTax - totalCost) : (total - totalTax - totalCost));

      final invId = await txn.insert('invoices', {
        'company_id': companyId,
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'invoice_no': invNo,
        'type': invType,
        'party_id': partyId,
        'party_name': partyName,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'subtotal': subtotal,
        'discount': invoiceDiscount,
        'tax_amount': totalTax,
        'extra_cost': 0,
        'total': total,
        'paid_amount': isQuotation || isHeld ? 0 : clampedPaid,
        'remaining_amount': isQuotation ? 0 : (isHeld ? total : remaining),
        'total_cost': totalCost,
        'profit': profit,
        'payment_method': paymentMethod,
        'cash_account_id': cashAccountId,
        'status': isQuotation ? 'quotation' : (isHeld ? 'held' : 'posted'),
        'due_date': dueDate,
        'notes': notes,
        'created_by': userName,
        'created_at': now,
      });

      for (final item in items) {
        await txn.insert('invoice_items', {
          'invoice_id': invId,
          'product_id': item.product.id,
          'product_name': item.product.name,
          'unit_label': item.unitLabel,
          'quantity': item.quantity,
          'unit_multiplier': item.unitMultiplier,
          'unit_price': item.unitPrice,
          'unit_cost': item.product.costPrice,
          'discount': item.discount,
          'tax_amount': item.taxAmount,
          'line_total': item.lineTotal,
        });

        if (!isQuotation && !isHeld) {
          final delta = isReturn ? item.baseQty : -item.baseQty;
          await txn.rawInsert('''
            INSERT INTO warehouse_stock (warehouse_id, product_id, quantity)
            VALUES (?, ?, ?)
            ON CONFLICT(warehouse_id, product_id) DO UPDATE SET quantity = quantity + ?
          ''', [warehouseId, item.product.id, delta, delta]);

          await txn.insert('stock_movements', {
            'company_id': companyId,
            'branch_id': branchId,
            'warehouse_id': warehouseId,
            'product_id': item.product.id,
            'movement_type': invType,
            'quantity': delta,
            'unit_cost': item.product.costPrice,
            'reference_no': invNo,
            'notes': partyName,
            'created_by': userName,
            'created_at': now,
          });

          // FEFO Batch stock deduction (First Expired, First Out)
          if (!isReturn) {
            var toDeduct = item.baseQty;
            final batches = await txn.query(
              'product_batches',
              where: 'product_id = ? AND warehouse_id = ? AND qty > 0',
              whereArgs: [item.product.id, warehouseId],
              orderBy: "CASE WHEN expiry_date = '' THEN '9999-12-31' ELSE expiry_date END ASC",
            );
            for (final b in batches) {
              if (toDeduct <= 0) break;
              final bQty = (b['qty'] as num).toDouble();
              final used = min(bQty, toDeduct);
              await txn.update('product_batches', {'qty': bQty - used}, where: 'id = ?', whereArgs: [b['id']]);
              toDeduct -= used;
            }
          }
        }
      }

      if (signatureData.isNotEmpty) {
        await txn.insert('documents', {
          'company_id': companyId,
          'title': 'توقيع فاتورة $invNo',
          'doc_type': 'invoice_signature',
          'ref_id': invId,
          'signature_data': signatureData,
          'created_by': userName,
          'created_at': now,
        });
      }

      if (!isQuotation && !isHeld) {
        final cashSign = isReturn ? -1.0 : 1.0;
        if (clampedPaid > 0) {
          await txn.rawUpdate(
            'UPDATE cash_accounts SET balance = balance + ? WHERE id = ?',
            [clampedPaid * cashSign, cashAccountId],
          );
        }
        if (partyId != null) {
          final ptsEarned = isReturn ? 0 : (total / 1000).floor();
          final netPts = ptsEarned - (isReturn ? 0 : loyaltyPointsToRedeem);
          await txn.rawUpdate(
            'UPDATE parties SET balance = balance + ?, loyalty_points = MAX(0, loyalty_points + ?), last_activity_at = ? WHERE id = ?',
            [remaining * cashSign, netPts, now, partyId],
          );

          if (!isReturn && remaining > 0 && installmentMonths > 1) {
            final part = double.parse((remaining / installmentMonths).toStringAsFixed(2));
            for (var i = 1; i <= installmentMonths; i++) {
              final amt = i == installmentMonths
                  ? double.parse((remaining - part * (installmentMonths - 1)).toStringAsFixed(2))
                  : part;
              await txn.insert('installments', {
                'company_id': companyId,
                'party_id': partyId,
                'invoice_id': invId,
                'installment_no': i,
                'due_date': AsmFormatters.date(DateTime.now().add(Duration(days: 30 * i))),
                'amount': amt,
                'paid_amount': 0,
                'status': 'pending',
                'notes': 'قسط فاتورة $invNo',
              });
            }
          }
        }

        // Auto Double-Entry Journal
        final netSales = max(0.0, total - totalTax);
        if (!isReturn) {
          await _insertAutoJournal(
            txn,
            companyId: companyId,
            branchId: branchId,
            description: 'فاتورة مبيعات $invNo - $partyName',
            referenceType: 'invoice',
            referenceId: invId,
            currency: currency,
            exchangeRate: exchangeRate,
            createdBy: userName,
            lines: [
              if (clampedPaid > 0)
                (code: '1100', name: 'النقدية والصناديق', debit: clampedPaid, credit: 0),
              if (remaining > 0)
                (code: '1200', name: 'العملاء (الذمم المدينة)', debit: remaining, credit: 0),
              (code: '4000', name: 'إيرادات المبيعات', debit: 0, credit: netSales),
              if (totalTax > 0)
                (code: '2200', name: 'ضريبة القيمة المضافة', debit: 0, credit: totalTax),
              if (totalCost > 0)
                (code: '5000', name: 'تكلفة البضاعة المباعة', debit: totalCost, credit: 0),
              if (totalCost > 0)
                (code: '1300', name: 'المخزون', debit: 0, credit: totalCost),
            ],
          );
        } else {
          await _insertAutoJournal(
            txn,
            companyId: companyId,
            branchId: branchId,
            description: 'مرتجع مبيعات $invNo - $partyName',
            referenceType: 'invoice',
            referenceId: invId,
            currency: currency,
            exchangeRate: exchangeRate,
            createdBy: userName,
            lines: [
              (code: '4000', name: 'إيرادات المبيعات', debit: netSales, credit: 0),
              if (totalTax > 0)
                (code: '2200', name: 'ضريبة القيمة المضافة', debit: totalTax, credit: 0),
              if (clampedPaid > 0)
                (code: '1100', name: 'النقدية والصناديق', debit: 0, credit: clampedPaid),
              if (remaining > 0)
                (code: '1200', name: 'العملاء (الذمم المدينة)', debit: 0, credit: remaining),
              if (totalCost > 0)
                (code: '1300', name: 'المخزون', debit: totalCost, credit: 0),
              if (totalCost > 0)
                (code: '5000', name: 'تكلفة البضاعة المباعة', debit: 0, credit: totalCost),
            ],
          );
        }

        await logAudit(
          txn,
          companyId: companyId,
          userName: userName,
          action: isReturn ? 'CREATE_SALE_RETURN' : 'CREATE_SALE',
          entityType: 'invoice',
          entityId: invId,
          newValue: '$invNo | Total: $total $currency',
        );
        await enqueueSync(
          txn,
          entityType: 'invoice',
          entityId: invId,
          operation: 'insert',
          payload: {'invoice_no': invNo, 'total': total},
        );
      } else if (isQuotation) {
        await logAudit(
          txn,
          companyId: companyId,
          userName: userName,
          action: 'CREATE_QUOTATION',
          entityType: 'invoice',
          entityId: invId,
          newValue: '$invNo | Quote Total: $total $currency',
        );
      }

      return invId;
    });
  }

  Future<int> convertQuotationToSale({
    required int quoteId,
    required int warehouseId,
    required int cashAccountId,
    required String userName,
    required bool preventNegativeStock,
    bool isCash = true,
  }) async {
    final d = await db;
    final qRows = await d.query('invoices', where: 'id = ?', whereArgs: [quoteId]);
    if (qRows.isEmpty) throw Exception('عرض السعر غير موجود');
    final quote = InvoiceModel.fromMap(qRows.first);
    if (quote.type != 'quotation') throw Exception('هذا المستند ليس عرض سعر');

    final itemRows = await d.query('invoice_items', where: 'invoice_id = ?', whereArgs: [quoteId]);
    final allProds = await getProducts(quote.companyId);
    final drafts = <InvoiceLineDraft>[];
    for (final r in itemRows) {
      final pid = (r['product_id'] as num).toInt();
      final prod = asmFirstOrNull(allProds, (p) => p.id == pid);
      if (prod == null) continue;
      drafts.add(InvoiceLineDraft(
        product: prod,
        unitLabel: '${r['unit_label']}',
        unitMultiplier: ((r['unit_multiplier'] as num?) ?? 1).toDouble(),
        quantity: ((r['quantity'] as num?) ?? 1).toDouble(),
        unitPrice: ((r['unit_price'] as num?) ?? prod.salePrice).toDouble(),
        discount: ((r['discount'] as num?) ?? 0).toDouble(),
      ));
    }
    if (drafts.isEmpty) throw Exception('أصناف عرض السعر غير موجودة بالمخزون');

    final newInvId = await postSale(
      companyId: quote.companyId,
      branchId: quote.branchId,
      warehouseId: warehouseId,
      partyId: quote.partyId,
      partyName: quote.partyName,
      currency: quote.currency,
      exchangeRate: quote.exchangeRate,
      items: drafts,
      invoiceDiscount: quote.discount,
      paidAmount: isCash ? quote.total : 0,
      cashAccountId: cashAccountId,
      paymentMethod: isCash ? 'cash' : 'credit',
      userName: userName,
      preventNegativeStock: preventNegativeStock,
      notes: 'محوّل من عرض السعر ${quote.invoiceNo}',
    );

    await d.update('invoices', {'status': 'converted'}, where: 'id = ?', whereArgs: [quoteId]);
    return newInvId;
  }

  Future<int> postPurchase({
    required int companyId,
    required int branchId,
    required int warehouseId,
    required int? partyId,
    required String partyName,
    required String currency,
    required double exchangeRate,
    required List<InvoiceLineDraft> items,
    required double extraCost,
    required double paidAmount,
    required int cashAccountId,
    required String userName,
    bool isReturn = false,
    String notes = '',
  }) async {
    if (items.isEmpty) throw Exception('فاتورة الشراء فارغة');
    final database = await db;

    return database.transaction<int>((txn) async {
      final now = AsmFormatters.isoNow();
      await _assertPeriodOpen(txn, companyId, now);

      double subtotal = 0;
      double totalTax = 0;
      double totalBaseQty = 0;
      for (final item in items) {
        subtotal += item.lineSubtotal;
        totalTax += item.taxAmount;
        totalBaseQty += item.baseQty;
      }

      final total = max(0.0, subtotal + totalTax + extraCost);
      final clampedPaid = min(paidAmount, total);
      final remaining = max(0.0, total - clampedPaid);
      if (remaining > 0 && partyId == null) {
        throw Exception('الشراء الآجل يتطلب تحديد المورد');
      }

      final invType = isReturn ? 'purchase_return' : 'purchase';
      final invNo = '${isReturn ? 'PR' : 'PUR'}-${DateTime.now().millisecondsSinceEpoch % 1000000}';

      final invId = await txn.insert('invoices', {
        'company_id': companyId,
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'invoice_no': invNo,
        'type': invType,
        'party_id': partyId,
        'party_name': partyName,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'subtotal': subtotal,
        'discount': 0,
        'tax_amount': totalTax,
        'extra_cost': extraCost,
        'total': total,
        'paid_amount': clampedPaid,
        'remaining_amount': remaining,
        'total_cost': total,
        'profit': 0,
        'payment_method': remaining > 0 ? 'credit' : 'cash',
        'cash_account_id': cashAccountId,
        'status': 'posted',
        'due_date': AsmFormatters.date(DateTime.now().add(const Duration(days: 30))),
        'notes': notes,
        'created_by': userName,
        'created_at': now,
      });

      final sign = isReturn ? -1.0 : 1.0;

      for (final item in items) {
        // Distribute extra landing cost proportionally
        final shareExtra = totalBaseQty > 0 ? (extraCost * (item.baseQty / totalBaseQty)) : 0.0;
        final effectiveUnitCost = (item.lineSubtotal + shareExtra) / max(1.0, item.baseQty);

        await txn.insert('invoice_items', {
          'invoice_id': invId,
          'product_id': item.product.id,
          'product_name': item.product.name,
          'unit_label': item.unitLabel,
          'quantity': item.quantity,
          'unit_multiplier': item.unitMultiplier,
          'unit_price': item.unitPrice,
          'unit_cost': effectiveUnitCost,
          'discount': item.discount,
          'tax_amount': item.taxAmount,
          'line_total': item.lineTotal,
        });

        // Weighted Average Cost update on purchase
        if (!isReturn) {
          final stRows = await txn.rawQuery(
            'SELECT COALESCE(SUM(quantity), 0) AS qty FROM warehouse_stock WHERE product_id = ?',
            [item.product.id],
          );
          final oldQty = max(0.0, ((stRows.first['qty'] as num?) ?? 0).toDouble());
          final newQty = oldQty + item.baseQty;
          if (newQty > 0) {
            final weightedCost =
                ((oldQty * item.product.costPrice) + (item.baseQty * effectiveUnitCost)) / newQty;
            await txn.update(
              'products',
              {'cost_price': double.parse(weightedCost.toStringAsFixed(2))},
              where: 'id = ?',
              whereArgs: [item.product.id],
            );
          }
        }

        final delta = item.baseQty * sign;
        await txn.rawInsert('''
          INSERT INTO warehouse_stock (warehouse_id, product_id, quantity)
          VALUES (?, ?, ?)
          ON CONFLICT(warehouse_id, product_id) DO UPDATE SET quantity = quantity + ?
        ''', [warehouseId, item.product.id, delta, delta]);

        await txn.insert('stock_movements', {
          'company_id': companyId,
          'branch_id': branchId,
          'warehouse_id': warehouseId,
          'product_id': item.product.id,
          'movement_type': invType,
          'quantity': delta,
          'unit_cost': effectiveUnitCost,
          'reference_no': invNo,
          'notes': partyName,
          'created_by': userName,
          'created_at': now,
        });
      }

      if (clampedPaid > 0) {
        await txn.rawUpdate(
          'UPDATE cash_accounts SET balance = balance - ? WHERE id = ?',
          [clampedPaid * sign, cashAccountId],
        );
      }
      if (partyId != null) {
        await txn.rawUpdate(
          'UPDATE parties SET balance = balance + ?, last_activity_at = ? WHERE id = ?',
          [remaining * sign, now, partyId],
        );
      }

      final invDebit = max(0.0, total - totalTax);
      if (!isReturn) {
        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'فاتورة مشتريات $invNo - $partyName',
          referenceType: 'invoice',
          referenceId: invId,
          currency: currency,
          exchangeRate: exchangeRate,
          createdBy: userName,
          lines: [
            (code: '1300', name: 'المخزون', debit: invDebit, credit: 0),
            if (totalTax > 0)
              (code: '2200', name: 'ضريبة المشتريات', debit: totalTax, credit: 0),
            if (clampedPaid > 0)
              (code: '1100', name: 'النقدية والصناديق', debit: 0, credit: clampedPaid),
            if (remaining > 0)
              (code: '2100', name: 'الموردون (الذمم الدائنة)', debit: 0, credit: remaining),
          ],
        );
      } else {
        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'مرتجع مشتريات $invNo - $partyName',
          referenceType: 'invoice',
          referenceId: invId,
          currency: currency,
          exchangeRate: exchangeRate,
          createdBy: userName,
          lines: [
            if (clampedPaid > 0)
              (code: '1100', name: 'النقدية والصناديق', debit: clampedPaid, credit: 0),
            if (remaining > 0)
              (code: '2100', name: 'الموردون (الذمم الدائنة)', debit: remaining, credit: 0),
            (code: '1300', name: 'المخزون', debit: 0, credit: invDebit),
            if (totalTax > 0)
              (code: '2200', name: 'ضريبة المشتريات', debit: 0, credit: totalTax),
          ],
        );
      }

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: isReturn ? 'CREATE_PURCHASE_RETURN' : 'CREATE_PURCHASE',
        entityType: 'invoice',
        entityId: invId,
        newValue: '$invNo | Total: $total $currency',
      );
      await enqueueSync(
        txn,
        entityType: 'invoice',
        entityId: invId,
        operation: 'insert',
        payload: {'invoice_no': invNo, 'total': total},
      );
      return invId;
    });
  }

  Future<int> postVoucher({
    required int companyId,
    required int branchId,
    required String type, // 'receipt', 'payment', 'expense', 'transfer'
    int? partyId,
    String partyName = '',
    required int cashAccountId,
    int? targetCashAccountId,
    String category = '',
    String costCenter = '',
    int? projectId,
    int? employeeId,
    required String currency,
    required double exchangeRate,
    required double amount,
    required String userName,
    String notes = '',
  }) async {
    if (amount <= 0) throw Exception('المبلغ يجب أن يكون أكبر من الصفر');
    final database = await db;

    return database.transaction<int>((txn) async {
      final now = AsmFormatters.isoNow();
      await _assertPeriodOpen(txn, companyId, now);

      final prefix = type == 'receipt'
          ? 'RCV'
          : type == 'payment'
              ? 'PAY'
              : type == 'transfer'
                  ? 'TRF'
                  : 'EXP';
      final vNo = '$prefix-${DateTime.now().millisecondsSinceEpoch % 1000000}';

      final vId = await txn.insert('vouchers', {
        'company_id': companyId,
        'branch_id': branchId,
        'voucher_no': vNo,
        'type': type,
        'party_id': partyId,
        'party_name': partyName,
        'cash_account_id': cashAccountId,
        'target_cash_account_id': targetCashAccountId,
        'category': category,
        'cost_center': costCenter,
        'project_id': projectId,
        'employee_id': employeeId,
        'currency': currency,
        'exchange_rate': exchangeRate,
        'amount': amount,
        'notes': notes,
        'created_by': userName,
        'created_at': now,
      });

      if (type == 'receipt') {
        await txn.rawUpdate(
          'UPDATE cash_accounts SET balance = balance + ? WHERE id = ?',
          [amount, cashAccountId],
        );
        if (partyId != null) {
          await txn.rawUpdate(
            'UPDATE parties SET balance = balance - ?, last_activity_at = ? WHERE id = ?',
            [amount, now, partyId],
          );
          // Settle open installments in order (partial payment recalculates remaining)
          var left = amount;
          final instRows = await txn.query(
            'installments',
            where: "party_id = ? AND status != 'paid'",
            whereArgs: [partyId],
            orderBy: 'due_date ASC',
          );
          for (final inst in instRows) {
            if (left <= 0) break;
            final instId = (inst['id'] as num).toInt();
            final instAmt = (inst['amount'] as num).toDouble();
            final instPaid = (inst['paid_amount'] as num).toDouble();
            final needed = max(0.0, instAmt - instPaid);
            final apply = min(left, needed);
            final newPaid = instPaid + apply;
            final newStatus = (newPaid + 0.01 >= instAmt) ? 'paid' : 'partial';
            await txn.update(
              'installments',
              {'paid_amount': newPaid, 'status': newStatus},
              where: 'id = ?',
              whereArgs: [instId],
            );
            left -= apply;
          }
        }
        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'سند قبض $vNo - $partyName',
          referenceType: 'voucher',
          referenceId: vId,
          currency: currency,
          exchangeRate: exchangeRate,
          createdBy: userName,
          lines: [
            (code: '1100', name: 'النقدية والصناديق', debit: amount, credit: 0),
            (
              code: partyId != null ? '1200' : '4100',
              name: partyId != null ? 'العملاء (الذمم المدينة)' : 'إيرادات أخرى',
              debit: 0,
              credit: amount
            ),
          ],
        );
      } else if (type == 'payment') {
        await txn.rawUpdate(
          'UPDATE cash_accounts SET balance = balance - ? WHERE id = ?',
          [amount, cashAccountId],
        );
        if (partyId != null) {
          await txn.rawUpdate(
            'UPDATE parties SET balance = balance - ?, last_activity_at = ? WHERE id = ?',
            [amount, now, partyId],
          );
        }
        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'سند صرف $vNo - $partyName',
          referenceType: 'voucher',
          referenceId: vId,
          currency: currency,
          exchangeRate: exchangeRate,
          createdBy: userName,
          lines: [
            (
              code: partyId != null ? '2100' : '5100',
              name: partyId != null ? 'الموردون (الذمم الدائنة)' : 'المصروفات التشغيلية',
              debit: amount,
              credit: 0
            ),
            (code: '1100', name: 'النقدية والصناديق', debit: 0, credit: amount),
          ],
        );
      } else if (type == 'expense') {
        await txn.rawUpdate(
          'UPDATE cash_accounts SET balance = balance - ? WHERE id = ?',
          [amount, cashAccountId],
        );
        if (projectId != null) {
          await txn.rawUpdate(
            'UPDATE projects SET actual_cost = actual_cost + ? WHERE id = ?',
            [amount, projectId],
          );
        }
        if (employeeId != null) {
          await txn.rawUpdate(
            'UPDATE employees SET advances_balance = advances_balance + ? WHERE id = ?',
            [amount, employeeId],
          );
        }
        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'مصروف $vNo ($category)',
          referenceType: 'voucher',
          referenceId: vId,
          currency: currency,
          exchangeRate: exchangeRate,
          createdBy: userName,
          lines: [
            (code: '5100', name: 'المصروفات التشغيلية', debit: amount, credit: 0),
            (code: '1100', name: 'النقدية والصناديق', debit: 0, credit: amount),
          ],
        );
      } else if (type == 'transfer') {
        if (targetCashAccountId == null || targetCashAccountId == cashAccountId) {
          throw Exception('اختر حساب وجهة مختلف للتحويل');
        }
        await txn.rawUpdate(
          'UPDATE cash_accounts SET balance = balance - ? WHERE id = ?',
          [amount, cashAccountId],
        );
        await txn.rawUpdate(
          'UPDATE cash_accounts SET balance = balance + ? WHERE id = ?',
          [amount, targetCashAccountId],
        );
        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'تحويل نقدي داخلي $vNo',
          referenceType: 'voucher',
          referenceId: vId,
          currency: currency,
          exchangeRate: exchangeRate,
          createdBy: userName,
          lines: [
            (code: '1110', name: 'الحساب المحول إليه', debit: amount, credit: 0),
            (code: '1100', name: 'الحساب المحول منه', debit: 0, credit: amount),
          ],
        );
      }

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: 'CREATE_VOUCHER_${type.toUpperCase()}',
        entityType: 'voucher',
        entityId: vId,
        newValue: '$vNo | $amount $currency',
      );
      await enqueueSync(
        txn,
        entityType: 'voucher',
        entityId: vId,
        operation: 'insert',
        payload: {'voucher_no': vNo, 'amount': amount},
      );
      return vId;
    });
  }

  Future<int> postManualJournal({
    required int companyId,
    required int branchId,
    required String description,
    required String currency,
    required String userName,
    required List<({int accountId, String code, String name, double debit, double credit})> lines,
    String costCenter = '',
  }) async {
    final database = await db;
    return database.transaction<int>((txn) async {
      final now = AsmFormatters.isoNow();
      await _assertPeriodOpen(txn, companyId, now);

      double totalDebit = 0;
      double totalCredit = 0;
      for (final l in lines) {
        totalDebit += l.debit;
        totalCredit += l.credit;
      }
      if (totalDebit <= 0 || (totalDebit - totalCredit).abs() > 0.01) {
        throw Exception('القيد اليدوي يجب أن يكون متوازناً (المدين = الدائن) وأكبر من صفر');
      }

      final entryNo = 'MJ-${DateTime.now().millisecondsSinceEpoch % 1000000}';
      final jId = await txn.insert('journal_entries', {
        'company_id': companyId,
        'branch_id': branchId,
        'entry_no': entryNo,
        'entry_date': now.substring(0, 10),
        'description': description,
        'reference_type': 'manual',
        'currency': currency,
        'exchange_rate': 1,
        'total_debit': totalDebit,
        'total_credit': totalCredit,
        'cost_center': costCenter,
        'created_by': userName,
        'created_at': now,
      });

      for (final l in lines) {
        await txn.insert('journal_lines', {
          'journal_id': jId,
          'account_id': l.accountId,
          'account_code': l.code,
          'account_name': l.name,
          'debit': l.debit,
          'credit': l.credit,
          'memo': description,
        });
        await txn.rawUpdate(
          'UPDATE accounts SET balance = balance + ? - ? WHERE id = ?',
          [l.debit, l.credit, l.accountId],
        );
      }

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: 'CREATE_MANUAL_JOURNAL',
        entityType: 'journal_entry',
        entityId: jId,
        newValue: '$entryNo | $totalDebit',
      );
      return jId;
    });
  }

  Future<void> softDeleteInvoice({
    required int invoiceId,
    required String userName,
    String reason = 'حذف من المستخدم',
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      final rows = await txn.query('invoices', where: 'id = ?', whereArgs: [invoiceId]);
      if (rows.isEmpty) return;
      final inv = InvoiceModel.fromMap(rows.first);
      if (((rows.first['is_deleted'] as num?) ?? 0) == 1) return;

      final items = await txn.query('invoice_items', where: 'invoice_id = ?', whereArgs: [invoiceId]);
      final whId = ((rows.first['warehouse_id'] as num?) ?? 1).toInt();
      final cashAccId = (rows.first['cash_account_id'] as num?)?.toInt();

      if (inv.status == 'posted') {
        for (final it in items) {
          final prodId = (it['product_id'] as num).toInt();
          final qty = (it['quantity'] as num).toDouble() * ((it['unit_multiplier'] as num?) ?? 1).toDouble();
          final revDelta = (inv.type == 'sale' || inv.type == 'purchase_return') ? qty : -qty;
          await txn.rawUpdate(
            'UPDATE warehouse_stock SET quantity = quantity + ? WHERE warehouse_id = ? AND product_id = ?',
            [revDelta, whId, prodId],
          );
        }

        if (cashAccId != null && inv.paidAmount > 0) {
          final cashRev = (inv.type == 'sale' || inv.type == 'purchase_return')
              ? -inv.paidAmount
              : inv.paidAmount;
          await txn.rawUpdate(
            'UPDATE cash_accounts SET balance = balance + ? WHERE id = ?',
            [cashRev, cashAccId],
          );
        }

        if (inv.partyId != null && inv.remainingAmount > 0) {
          final partyRev = (inv.type == 'sale' || inv.type == 'purchase')
              ? -inv.remainingAmount
              : inv.remainingAmount;
          await txn.rawUpdate(
            'UPDATE parties SET balance = balance + ? WHERE id = ?',
            [partyRev, inv.partyId],
          );
        }

        // Post reversing journal entry so Audit trail stays mathematically clean
        await _insertAutoJournal(
          txn,
          companyId: inv.companyId,
          branchId: inv.branchId,
          description: 'عكس فاتورة محذوفة ${inv.invoiceNo}',
          referenceType: 'invoice_void',
          referenceId: inv.id,
          currency: inv.currency,
          exchangeRate: inv.exchangeRate,
          createdBy: userName,
          lines: [
            (code: '4000', name: 'إيرادات المبيعات', debit: inv.total, credit: 0),
            (code: '1100', name: 'النقدية والصناديق', debit: 0, credit: inv.total),
          ],
        );
      }

      await txn.update(
        'invoices',
        {'is_deleted': 1, 'status': 'cancelled'},
        where: 'id = ?',
        whereArgs: [invoiceId],
      );

      await logAudit(
        txn,
        companyId: inv.companyId,
        userName: userName,
        action: 'SOFT_DELETE_INVOICE',
        entityType: 'invoice',
        entityId: invoiceId,
        oldValue: '${inv.invoiceNo} | ${inv.total}',
        reason: reason,
      );
    });
  }

  Future<void> adjustStock({
    required int companyId,
    required int branchId,
    required int warehouseId,
    required int productId,
    required double countedQty,
    required String userName,
    String notes = 'جرد يدوي',
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      final now = AsmFormatters.isoNow();
      final pRows = await txn.query('products', where: 'id = ?', whereArgs: [productId]);
      if (pRows.isEmpty) throw Exception('المنتج غير موجود');
      final prod = ProductModel.fromMap(pRows.first);

      final stRows = await txn.query(
        'warehouse_stock',
        where: 'warehouse_id = ? AND product_id = ?',
        whereArgs: [warehouseId, productId],
      );
      final currentQty = stRows.isEmpty ? 0.0 : (stRows.first['quantity'] as num).toDouble();
      final diff = countedQty - currentQty;
      if (diff.abs() < 0.0001) return;

      await txn.rawInsert('''
        INSERT INTO warehouse_stock (warehouse_id, product_id, quantity)
        VALUES (?, ?, ?)
        ON CONFLICT(warehouse_id, product_id) DO UPDATE SET quantity = ?
      ''', [warehouseId, productId, countedQty, countedQty]);

      await txn.insert('stock_movements', {
        'company_id': companyId,
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'product_id': productId,
        'movement_type': 'adjustment',
        'quantity': diff,
        'unit_cost': prod.costPrice,
        'reference_no': 'ADJ-${DateTime.now().millisecondsSinceEpoch % 100000}',
        'notes': notes,
        'created_by': userName,
        'created_at': now,
      });

      final val = (diff.abs()) * prod.costPrice;
      if (val > 0) {
        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'تسوية جرد: ${prod.name}',
          referenceType: 'stock_adjustment',
          referenceId: productId,
          currency: 'YER',
          exchangeRate: 1,
          createdBy: userName,
          lines: diff > 0
              ? [
                  (code: '1300', name: 'المخزون', debit: val, credit: 0),
                  (code: '5400', name: 'تسوية فروقات المخزون', debit: 0, credit: val),
                ]
              : [
                  (code: '5400', name: 'تسوية فروقات المخزون', debit: val, credit: 0),
                  (code: '1300', name: 'المخزون', debit: 0, credit: val),
                ],
        );
      }

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: 'STOCK_ADJUSTMENT',
        entityType: 'product',
        entityId: productId,
        oldValue: '$currentQty',
        newValue: '$countedQty',
        reason: notes,
      );
    });
  }

  Future<void> transferWarehouseStock({
    required int companyId,
    required int branchId,
    required int fromWarehouseId,
    required int toWarehouseId,
    required int productId,
    required double quantity,
    required String userName,
  }) async {
    if (fromWarehouseId == toWarehouseId) {
      throw Exception('اختر مستودعاً مختلفاً للتحويل');
    }
    if (quantity <= 0) throw Exception('الكمية غير صالحة');
    final database = await db;

    await database.transaction((txn) async {
      final stRows = await txn.query(
        'warehouse_stock',
        where: 'warehouse_id = ? AND product_id = ?',
        whereArgs: [fromWarehouseId, productId],
      );
      final avail = stRows.isEmpty ? 0.0 : (stRows.first['quantity'] as num).toDouble();
      if (avail < quantity) {
        throw Exception('الكمية المتوفرة في المستودع المصدر ($avail) غير كافية');
      }
      final now = AsmFormatters.isoNow();
      await txn.rawUpdate(
        'UPDATE warehouse_stock SET quantity = quantity - ? WHERE warehouse_id = ? AND product_id = ?',
        [quantity, fromWarehouseId, productId],
      );
      await txn.rawInsert('''
        INSERT INTO warehouse_stock (warehouse_id, product_id, quantity)
        VALUES (?, ?, ?)
        ON CONFLICT(warehouse_id, product_id) DO UPDATE SET quantity = quantity + ?
      ''', [toWarehouseId, productId, quantity, quantity]);

      await txn.insert('stock_movements', {
        'company_id': companyId,
        'branch_id': branchId,
        'warehouse_id': fromWarehouseId,
        'product_id': productId,
        'movement_type': 'transfer_out',
        'quantity': -quantity,
        'unit_cost': 0,
        'reference_no': 'WH-TRF',
        'notes': 'إلى مستودع #$toWarehouseId',
        'created_by': userName,
        'created_at': now,
      });
      await txn.insert('stock_movements', {
        'company_id': companyId,
        'branch_id': branchId,
        'warehouse_id': toWarehouseId,
        'product_id': productId,
        'movement_type': 'transfer_in',
        'quantity': quantity,
        'unit_cost': 0,
        'reference_no': 'WH-TRF',
        'notes': 'من مستودع #$fromWarehouseId',
        'created_by': userName,
        'created_at': now,
      });

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: 'WAREHOUSE_TRANSFER',
        entityType: 'product',
        entityId: productId,
        newValue: 'Qty: $quantity ($fromWarehouseId -> $toWarehouseId)',
      );
    });
  }

  Future<void> completeProductionOrder({
    required int orderId,
    required int warehouseId,
    required double wasteQty,
    required String userName,
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      final oRows = await txn.query('production_orders', where: 'id = ?', whereArgs: [orderId]);
      if (oRows.isEmpty) throw Exception('أمر الإنتاج غير موجود');
      final ord = oRows.first;
      if (ord['status'] == 'completed') throw Exception('تم إتمام أمر الإنتاج مسبقاً');

      final companyId = (ord['company_id'] as num).toInt();
      final branchId = (ord['branch_id'] as num).toInt();
      final finishedId = (ord['finished_product_id'] as num).toInt();
      final qtyPlanned = (ord['qty_planned'] as num).toDouble();
      final labor = (ord['labor_cost'] as num).toDouble();
      final overhead = (ord['overhead_cost'] as num).toDouble();
      final now = AsmFormatters.isoNow();

      final bomRows = await txn.query('bom_items', where: 'finished_product_id = ?', whereArgs: [finishedId]);
      double rawCost = 0;

      for (final b in bomRows) {
        final rawId = (b['raw_product_id'] as num).toInt();
        final reqQty = (b['qty_required'] as num).toDouble() * qtyPlanned;
        final rawP = await txn.query('products', where: 'id = ?', whereArgs: [rawId]);
        final unitCost = rawP.isEmpty ? 0.0 : (rawP.first['cost_price'] as num).toDouble();

        final st = await txn.query(
          'warehouse_stock',
          where: 'warehouse_id = ? AND product_id = ?',
          whereArgs: [warehouseId, rawId],
        );
        final avail = st.isEmpty ? 0.0 : (st.first['quantity'] as num).toDouble();
        if (avail < reqQty) {
          throw Exception('المادة الخام #$rawId غير كافية للإنتاج (المطلوب: $reqQty، المتاح: $avail)');
        }
        await txn.rawUpdate(
          'UPDATE warehouse_stock SET quantity = quantity - ? WHERE warehouse_id = ? AND product_id = ?',
          [reqQty, warehouseId, rawId],
        );
        rawCost += reqQty * unitCost;
      }

      final netProduced = max(0.0, qtyPlanned - wasteQty);
      final totalCost = rawCost + labor + overhead;
      final unitProducedCost = netProduced > 0 ? totalCost / netProduced : 0.0;

      await txn.rawInsert('''
        INSERT INTO warehouse_stock (warehouse_id, product_id, quantity)
        VALUES (?, ?, ?)
        ON CONFLICT(warehouse_id, product_id) DO UPDATE SET quantity = quantity + ?
      ''', [warehouseId, finishedId, netProduced, netProduced]);

      if (unitProducedCost > 0) {
        await txn.update(
          'products',
          {'cost_price': double.parse(unitProducedCost.toStringAsFixed(2))},
          where: 'id = ?',
          whereArgs: [finishedId],
        );
      }

      await txn.update(
        'production_orders',
        {
          'qty_produced': netProduced,
          'waste_qty': wasteQty,
          'total_cost': totalCost,
          'quality_status': 'passed',
          'status': 'completed',
        },
        where: 'id = ?',
        whereArgs: [orderId],
      );

      if (totalCost > 0) {
        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'إتمام تصنيع ${ord['order_no']} - ${ord['finished_product_name']}',
          referenceType: 'production',
          referenceId: orderId,
          currency: 'YER',
          exchangeRate: 1,
          createdBy: userName,
          lines: [
            (code: '1300', name: 'المخزون التام', debit: totalCost, credit: 0),
            (code: '5000', name: 'تكلفة الإنتاج والمواد', debit: 0, credit: totalCost),
          ],
        );
      }

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: 'COMPLETE_PRODUCTION',
        entityType: 'production_order',
        entityId: orderId,
        newValue: 'Produced: $netProduced | Cost: $totalCost',
      );
    });
  }

  Future<void> runMonthlyPayroll({
    required int companyId,
    required int branchId,
    required String monthKey,
    required int cashAccountId,
    required String userName,
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      final emps = await txn.query(
        'employees',
        where: 'company_id = ? AND is_active = 1',
        whereArgs: [companyId],
      );
      if (emps.isEmpty) throw Exception('لا يوجد موظفون نشطون لصرف رواتبهم');

      double totalNet = 0;
      final now = AsmFormatters.isoNow();

      for (final e in emps) {
        final empId = (e['id'] as num).toInt();
        final existing = await txn.query(
          'payroll_runs',
          where: 'employee_id = ? AND month_key = ?',
          whereArgs: [empId, monthKey],
        );
        if (existing.isNotEmpty) continue;

        final base = (e['base_salary'] as num).toDouble();
        final allow = (e['allowances'] as num).toDouble();
        final adv = (e['advances_balance'] as num).toDouble();
        final deductAdv = min(adv, base * 0.5);
        final net = max(0.0, base + allow - deductAdv);

        await txn.insert('payroll_runs', {
          'company_id': companyId,
          'branch_id': branchId,
          'month_key': monthKey,
          'employee_id': empId,
          'employee_name': e['name'] as String,
          'base_salary': base,
          'allowances': allow,
          'deductions': 0,
          'advances_deducted': deductAdv,
          'net_salary': net,
          'cash_account_id': cashAccountId,
          'created_at': now,
        });

        if (deductAdv > 0) {
          await txn.rawUpdate(
            'UPDATE employees SET advances_balance = advances_balance - ? WHERE id = ?',
            [deductAdv, empId],
          );
        }
        totalNet += net;
      }

      if (totalNet <= 0) {
        throw Exception('تم صرف رواتب هذا الشهر مسبقاً لجميع الموظفين');
      }

      await txn.rawUpdate(
        'UPDATE cash_accounts SET balance = balance - ? WHERE id = ?',
        [totalNet, cashAccountId],
      );

      await _insertAutoJournal(
        txn,
        companyId: companyId,
        branchId: branchId,
        description: 'مسير رواتب شهر $monthKey',
        referenceType: 'payroll',
        referenceId: 0,
        currency: 'YER',
        exchangeRate: 1,
        createdBy: userName,
        lines: [
          (code: '5200', name: 'الرواتب والأجور', debit: totalNet, credit: 0),
          (code: '1100', name: 'النقدية والصناديق', debit: 0, credit: totalNet),
        ],
      );

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: 'RUN_PAYROLL',
        entityType: 'payroll',
        newValue: '$monthKey | Total: $totalNet',
      );
    });
  }

  Future<void> postAssetDepreciation({
    required int assetId,
    required String userName,
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      final rows = await txn.query('fixed_assets', where: 'id = ?', whereArgs: [assetId]);
      if (rows.isEmpty) throw Exception('الأصل غير موجود');
      final a = rows.first;
      final cost = (a['cost'] as num).toDouble();
      final salvage = (a['salvage_value'] as num).toDouble();
      final lifeYears = max(1, (a['useful_life_years'] as num).toInt());
      final accum = (a['accumulated_depreciation'] as num).toDouble();
      final depreciable = max(0.0, cost - salvage);
      final monthly = double.parse((depreciable / (lifeYears * 12)).toStringAsFixed(2));
      final actualDep = min(monthly, max(0.0, depreciable - accum));
      if (actualDep <= 0) throw Exception('الأصل مهلك بالكامل');

      await txn.rawUpdate(
        'UPDATE fixed_assets SET accumulated_depreciation = accumulated_depreciation + ? WHERE id = ?',
        [actualDep, assetId],
      );

      final companyId = (a['company_id'] as num).toInt();
      final branchId = (a['branch_id'] as num).toInt();
      await _insertAutoJournal(
        txn,
        companyId: companyId,
        branchId: branchId,
        description: 'إهلاك شهري: ${a['name']}',
        referenceType: 'asset_depreciation',
        referenceId: assetId,
        currency: 'YER',
        exchangeRate: 1,
        createdBy: userName,
        lines: [
          (code: '5300', name: 'مصروف الإهلاك', debit: actualDep, credit: 0),
          (code: '1500', name: 'مجمع إهلاك الأصول', debit: 0, credit: actualDep),
        ],
      );

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: 'ASSET_DEPRECIATION',
        entityType: 'fixed_asset',
        entityId: assetId,
        newValue: 'Depreciated: $actualDep',
      );
    });
  }

  // ==================== READ QUERIES & SUMMARIES ====================

  Future<DashboardSummary> getDashboardSummary(int companyId, {int? branchId}) async {
    final d = await db;
    final branchFilter = branchId != null ? ' AND branch_id = $branchId' : '';

    final cashRes = await d.rawQuery(
        'SELECT COALESCE(SUM(balance), 0) AS total FROM cash_accounts WHERE company_id = ?$branchFilter',
        [companyId]);
    final salesRes = await d.rawQuery(
        "SELECT COALESCE(SUM(total), 0) AS total, COALESCE(SUM(profit), 0) AS profit FROM invoices WHERE company_id = ? AND is_deleted = 0 AND status = 'posted' AND type = 'sale'$branchFilter",
        [companyId]);
    final retRes = await d.rawQuery(
        "SELECT COALESCE(SUM(total), 0) AS total FROM invoices WHERE company_id = ? AND is_deleted = 0 AND status = 'posted' AND type = 'sale_return'$branchFilter",
        [companyId]);
    final purRes = await d.rawQuery(
        "SELECT COALESCE(SUM(total), 0) AS total FROM invoices WHERE company_id = ? AND is_deleted = 0 AND status = 'posted' AND type = 'purchase'$branchFilter",
        [companyId]);
    final expRes = await d.rawQuery(
        "SELECT COALESCE(SUM(amount), 0) AS total FROM vouchers WHERE company_id = ? AND is_deleted = 0 AND type = 'expense'$branchFilter",
        [companyId]);
    final recRes = await d.rawQuery(
        "SELECT COALESCE(SUM(balance), 0) AS total, COUNT(*) AS cnt FROM parties WHERE company_id = ? AND is_deleted = 0 AND type = 'customer'",
        [companyId]);
    final payRes = await d.rawQuery(
        "SELECT COALESCE(SUM(balance), 0) AS total, COUNT(*) AS cnt FROM parties WHERE company_id = ? AND is_deleted = 0 AND type = 'supplier'",
        [companyId]);
    final invValRes = await d.rawQuery('''
      SELECT COALESCE(SUM(ws.quantity * p.cost_price), 0) AS val, COUNT(DISTINCT p.id) AS cnt
      FROM products p
      LEFT JOIN warehouse_stock ws ON ws.product_id = p.id
      WHERE p.company_id = ? AND p.is_deleted = 0
    ''', [companyId]);
    final lowStockRes = await d.rawQuery('''
      SELECT COUNT(*) AS cnt FROM (
        SELECT p.id, p.min_stock, COALESCE(SUM(ws.quantity), 0) AS qty
        FROM products p
        LEFT JOIN warehouse_stock ws ON ws.product_id = p.id
        WHERE p.company_id = ? AND p.is_deleted = 0
        GROUP BY p.id
        HAVING qty <= p.min_stock
      )
    ''', [companyId]);
    final today = AsmFormatters.date(DateTime.now());
    final overdueRes = await d.rawQuery(
      "SELECT COUNT(*) AS cnt FROM installments WHERE company_id = ? AND status != 'paid' AND due_date < ?",
      [companyId, today],
    );

    final grossSales = ((salesRes.first['total'] as num?) ?? 0).toDouble() -
        ((retRes.first['total'] as num?) ?? 0).toDouble();
    final grossProfit = ((salesRes.first['profit'] as num?) ?? 0).toDouble();
    final totalExp = ((expRes.first['total'] as num?) ?? 0).toDouble();

    return DashboardSummary(
      totalCashAndBank: ((cashRes.first['total'] as num?) ?? 0).toDouble(),
      totalSales: grossSales,
      totalPurchases: ((purRes.first['total'] as num?) ?? 0).toDouble(),
      totalExpenses: totalExp,
      realProfit: grossProfit - totalExp,
      receivables: ((recRes.first['total'] as num?) ?? 0).toDouble(),
      payables: ((payRes.first['total'] as num?) ?? 0).toDouble(),
      inventoryValue: ((invValRes.first['val'] as num?) ?? 0).toDouble(),
      customerCount: ((recRes.first['cnt'] as num?) ?? 0).toInt(),
      supplierCount: ((payRes.first['cnt'] as num?) ?? 0).toInt(),
      productCount: ((invValRes.first['cnt'] as num?) ?? 0).toInt(),
      lowStockCount: ((lowStockRes.first['cnt'] as num?) ?? 0).toInt(),
      overdueDebtsCount: ((overdueRes.first['cnt'] as num?) ?? 0).toInt(),
    );
  }

  Future<List<ProductModel>> getProducts(int companyId, {String query = ''}) async {
    final d = await db;
    final rows = await d.rawQuery('''
      SELECT p.*, COALESCE(SUM(ws.quantity), 0) AS total_stock
      FROM products p
      LEFT JOIN warehouse_stock ws ON ws.product_id = p.id
      WHERE p.company_id = ? AND p.is_deleted = 0
      ${query.isNotEmpty ? "AND (p.name LIKE ? OR p.sku LIKE ? OR p.barcode LIKE ?)" : ""}
      GROUP BY p.id
      ORDER BY p.id DESC
    ''', query.isNotEmpty ? [companyId, '%$query%', '%$query%', '%$query%'] : [companyId]);
    return rows.map(ProductModel.fromMap).toList();
  }

  Future<List<PartyModel>> getParties(int companyId, String type, {String query = ''}) async {
    final d = await db;
    final rows = await d.query(
      'parties',
      where: query.isNotEmpty
          ? 'company_id = ? AND type = ? AND is_deleted = 0 AND (name LIKE ? OR phone LIKE ? OR code LIKE ?)'
          : 'company_id = ? AND type = ? AND is_deleted = 0',
      whereArgs: query.isNotEmpty
          ? [companyId, type, '%$query%', '%$query%', '%$query%']
          : [companyId, type],
      orderBy: 'id DESC',
    );
    return rows.map(PartyModel.fromMap).toList();
  }

  Future<List<InvoiceModel>> getInvoices(int companyId, {String? type, String? status}) async {
    final d = await db;
    final whereParts = <String>['company_id = ?', 'is_deleted = 0'];
    final args = <Object?>[companyId];
    if (type != null) {
      whereParts.add('type = ?');
      args.add(type);
    }
    if (status != null) {
      whereParts.add('status = ?');
      args.add(status);
    }
    final rows = await d.query(
      'invoices',
      where: whereParts.join(' AND '),
      whereArgs: args,
      orderBy: 'id DESC',
      limit: 150,
    );
    return rows.map(InvoiceModel.fromMap).toList();
  }

  // ==================== SYSTEM DOCTOR & BACKUP ====================

  Future<List<({String title, bool ok, String detail})>> runSystemDoctor(int companyId) async {
    final d = await db;
    final checks = <({String title, bool ok, String detail})>[];

    final pragma = await d.rawQuery('PRAGMA integrity_check');
    final integrity = pragma.isNotEmpty && pragma.first.values.first == 'ok';
    checks.add((
      title: 'سلامة قاعدة البيانات SQLite',
      ok: integrity,
      detail: integrity ? 'فحص PRAGMA integrity_check ناجح' : 'يوجد خلل في بنية القاعدة',
    ));

    final jeCheck = await d.rawQuery('''
      SELECT COALESCE(SUM(total_debit), 0) AS td, COALESCE(SUM(total_credit), 0) AS tc
      FROM journal_entries WHERE company_id = ? AND is_deleted = 0
    ''', [companyId]);
    final td = ((jeCheck.first['td'] as num?) ?? 0).toDouble();
    final tc = ((jeCheck.first['tc'] as num?) ?? 0).toDouble();
    final balanced = (td - tc).abs() < 0.05;
    checks.add((
      title: 'توازن ميزان المراجعة',
      ok: balanced,
      detail: 'إجمالي المدين: ${AsmFormatters.number(td)} | الدائن: ${AsmFormatters.number(tc)}',
    ));

    final negStock = await d.rawQuery(
      'SELECT COUNT(*) AS cnt FROM warehouse_stock WHERE quantity < 0',
    );
    final negCnt = ((negStock.first['cnt'] as num?) ?? 0).toInt();
    checks.add((
      title: 'فحص الكميات السالبة في المخزون',
      ok: negCnt == 0,
      detail: negCnt == 0 ? 'لا توجد كميات سالبة' : 'يوجد $negCnt سجل مخزون بكمية سالبة',
    ));

    final dupPhone = await d.rawQuery('''
      SELECT COUNT(*) AS cnt FROM (
        SELECT phone FROM parties WHERE phone != '' AND is_deleted = 0 GROUP BY phone HAVING COUNT(*) > 1
      )
    ''');
    final dupCnt = ((dupPhone.first['cnt'] as num?) ?? 0).toInt();
    checks.add((
      title: 'فحص تكرار أرقام الهواتف',
      ok: dupCnt == 0,
      detail: dupCnt == 0 ? 'لا توجد أرقام مكررة' : 'يوجد $dupCnt رقم مكرر',
    ));

    final syncPending = await d.rawQuery(
      "SELECT COUNT(*) AS cnt FROM sync_queue WHERE status = 'pending'",
    );
    final syncCnt = ((syncPending.first['cnt'] as num?) ?? 0).toInt();
    checks.add((
      title: 'طابور المزامنة Offline Queue',
      ok: true,
      detail: '$syncCnt عملية بانتظار المزامنة الشبكية/السحابية',
    ));

    final dupInv = await d.rawQuery('''
      SELECT COUNT(*) AS cnt FROM (
        SELECT party_name, total, substr(created_at, 1, 10) AS d
        FROM invoices
        WHERE company_id = ? AND is_deleted = 0 AND type IN ('sale', 'purchase')
        GROUP BY party_name, total, substr(created_at, 1, 10)
        HAVING COUNT(*) > 1
      )
    ''', [companyId]);
    final dupInvCnt = ((dupInv.first['cnt'] as num?) ?? 0).toInt();
    checks.add((
      title: 'كاشف الفواتير المكررة المحتملة',
      ok: dupInvCnt == 0,
      detail: dupInvCnt == 0
          ? 'لا توجد فواتير مطابقة لنفس الطرف والمبلغ في نفس اليوم'
          : 'رصد $dupInvCnt حالة تكرار محتملة بنفس الطرف والمبلغ واليوم — يُنصح بالمراجعة',
    ));

    final failedSync = await d.rawQuery(
      "SELECT COUNT(*) AS cnt FROM sync_queue WHERE retry_count >= 3 OR status = 'conflict'",
    );
    final conflictCnt = ((failedSync.first['cnt'] as num?) ?? 0).toInt();
    checks.add((
      title: 'تعارضات طابور المزامنة',
      ok: conflictCnt == 0,
      detail: conflictCnt == 0 ? 'لا توجد تعارضات مزامنة' : 'يوجد $conflictCnt عنصر متعارض أو متوقف في الطابور',
    ));

    return checks;
  }

  Future<String> exportBackupJson({String encryptionKey = ''}) async {
    final d = await db;
    final tables = [
      'companies',
      'branches',
      'users',
      'modules_registry',
      'currencies',
      'accounts',
      'accounting_periods',
      'journal_entries',
      'journal_lines',
      'parties',
      'warehouses',
      'products',
      'warehouse_stock',
      'stock_movements',
      'cash_accounts',
      'invoices',
      'invoice_items',
      'vouchers',
      'installments',
      'employees',
      'attendance_logs',
      'fixed_assets',
      'projects',
      'service_tickets',
      'production_orders',
      'crm_leads',
      'documents',
      'scheduled_reminders',
      'audit_log',
    ];
    final data = <String, dynamic>{};
    for (final t in tables) {
      data[t] = await d.query(t);
    }
    final rawJson = jsonEncode({
      'app': 'ASM_ARABIC_ACCOUNTANT_2026',
      'exported_at': AsmFormatters.isoNow(),
      'tables': data,
    });
    final checksum = sha256.convert(utf8.encode(rawJson)).toString();
    final encodedPayload = encryptionKey.isNotEmpty
        ? base64Encode(_xorBytes(utf8.encode(rawJson), utf8.encode(encryptionKey)))
        : rawJson;

    return jsonEncode({
      'encrypted': encryptionKey.isNotEmpty,
      'checksum': checksum,
      'payload': encodedPayload,
    });
  }

  Future<int> restoreBackupJson(String wrapperJson, {String encryptionKey = ''}) async {
    final decoded = jsonDecode(wrapperJson) as Map<String, dynamic>;
    final isEncrypted = decoded['encrypted'] == true;
    final expectedChecksum = decoded['checksum'] as String? ?? '';
    final payload = decoded['payload'] as String? ?? '';

    String rawJson;
    if (isEncrypted) {
      if (encryptionKey.isEmpty) {
        throw Exception('النسخة مشفرة — أدخل كلمة فك التشفير');
      }
      final bytes = _xorBytes(base64Decode(payload), utf8.encode(encryptionKey));
      rawJson = utf8.decode(bytes);
    } else {
      rawJson = payload;
    }

    final actualChecksum = sha256.convert(utf8.encode(rawJson)).toString();
    if (expectedChecksum.isNotEmpty && actualChecksum != expectedChecksum) {
      throw Exception('فشل التحقق من سلامة النسخة الاحتياطية (Checksum mismatch)');
    }

    final content = jsonDecode(rawJson) as Map<String, dynamic>;
    final tables = content['tables'] as Map<String, dynamic>;
    final d = await db;

    var totalRestored = 0;
    await d.transaction((txn) async {
      await txn.execute('PRAGMA foreign_keys = OFF');
      for (final entry in tables.entries) {
        final rows = (entry.value as List).cast<Map<String, dynamic>>();
        await txn.delete(entry.key);
        for (final row in rows) {
          await txn.insert(entry.key, row);
          totalRestored++;
        }
      }
      await txn.execute('PRAGMA foreign_keys = ON');
    });
    return totalRestored;
  }

  List<int> _xorBytes(List<int> data, List<int> key) {
    final out = List<int>.filled(data.length, 0);
    for (var i = 0; i < data.length; i++) {
      out[i] = data[i] ^ key[i % key.length];
    }
    return out;
  }

  Future<List<Map<String, Object?>>> globalSearch(int companyId, String rawQuery) async {
    final q = rawQuery.trim();
    if (q.isEmpty) return [];
    final d = await db;
    final results = <Map<String, Object?>>[];

    // Smart query e.g. "محمد 2500" or "> 100000"
    final tokens = q.split(RegExp(r'\s+')).where((e) => e.isNotEmpty).toList();
    double? numFilter;
    bool greaterThan = q.contains('>');
    final textTokens = <String>[];
    for (final tk in tokens) {
      final cleaned = tk.replaceAll('>', '').replaceAll(',', '');
      final parsed = double.tryParse(cleaned);
      if (parsed != null) {
        numFilter = parsed;
      } else if (tk != '>') {
        textTokens.add(tk);
      }
    }
    final textPattern = textTokens.isEmpty ? '%' : '%${textTokens.join('%')}%';

    final parties = await d.rawQuery(
      '''SELECT id, name, type, balance, currency FROM parties
         WHERE company_id = ? AND is_deleted = 0 AND (name LIKE ? OR phone LIKE ?)
         ${numFilter != null ? (greaterThan ? 'AND balance > $numFilter' : 'AND ABS(balance - $numFilter) < 1') : ''}
         LIMIT 20''',
      [companyId, textPattern, textPattern],
    );
    for (final pRow in parties) {
      results.add({
        'kind': pRow['type'] == 'customer' ? 'عميل' : 'مورد',
        'title': pRow['name'],
        'subtitle': 'الرصيد: ${pRow['balance']} ${pRow['currency']}',
        'route': 'parties',
      });
    }

    final invoices = await d.rawQuery(
      '''SELECT id, invoice_no, party_name, total, currency, type FROM invoices
         WHERE company_id = ? AND is_deleted = 0 AND (invoice_no LIKE ? OR party_name LIKE ?)
         ${numFilter != null ? (greaterThan ? 'AND total > $numFilter' : 'AND ABS(total - $numFilter) < 1') : ''}
         ORDER BY id DESC LIMIT 20''',
      [companyId, textPattern, textPattern],
    );
    for (final inv in invoices) {
      results.add({
        'kind': 'فاتورة',
        'title': '${inv['invoice_no']} — ${inv['party_name']}',
        'subtitle': 'الإجمالي: ${inv['total']} ${inv['currency']}',
        'route': 'pos',
      });
    }

    final products = await d.rawQuery(
      '''SELECT id, name, sku, sale_price FROM products
         WHERE company_id = ? AND is_deleted = 0 AND (name LIKE ? OR sku LIKE ? OR barcode LIKE ?)
         LIMIT 20''',
      [companyId, textPattern, textPattern, textPattern],
    );
    for (final pr in products) {
      results.add({
        'kind': 'منتج',
        'title': '${pr['name']} (${pr['sku']})',
        'subtitle': 'سعر البيع: ${pr['sale_price']}',
        'route': 'inventory',
      });
    }

    return results;
  }

  // ==================== V2 ADVANCED ERP ENGINE ====================

  Future<({ProductModel product, String unitLabel, double multiplier, double unitPrice})?> lookupBarcode(
    int companyId,
    String code,
  ) async {
    final q = code.trim();
    if (q.isEmpty) return null;
    final d = await db;

    // 1. Check multi-barcode table first
    final mb = await d.rawQuery('''
      SELECT pb.*, p.id AS pid
      FROM product_barcodes pb
      JOIN products p ON p.id = pb.product_id
      WHERE p.company_id = ? AND p.is_deleted = 0 AND pb.barcode = ?
      LIMIT 1
    ''', [companyId, q]);

    if (mb.isNotEmpty) {
      final pid = (mb.first['pid'] as num).toInt();
      final prods = await getProducts(companyId);
      final prod = asmFirstOrNull(prods, (e) => e.id == pid);
      if (prod != null) {
        final mult = (mb.first['multiplier'] as num).toDouble();
        final custom = (mb.first['custom_price'] as num).toDouble();
        return (
          product: prod,
          unitLabel: (mb.first['unit_label'] as String?) ?? prod.unit,
          multiplier: mult,
          unitPrice: custom > 0 ? custom : (prod.salePrice * mult),
        );
      }
    }

    // 2. Fallback to product main barcode or SKU
    final prods = await getProducts(companyId);
    final prod = asmFirstOrNull(prods, (p) => p.barcode == q || p.sku == q);
    if (prod != null) {
      return (
        product: prod,
        unitLabel: prod.unit,
        multiplier: 1.0,
        unitPrice: prod.salePrice,
      );
    }
    return null;
  }

  Future<List<StockVelocityModel>> getStockVelocity(int companyId) async {
    final d = await db;
    final prods = await getProducts(companyId);
    final cutoff = AsmFormatters.date(DateTime.now().subtract(const Duration(days: 30)));
    final salesRows = await d.rawQuery('''
      SELECT ii.product_id, COALESCE(SUM(ii.quantity * ii.unit_multiplier), 0) AS sold_qty
      FROM invoice_items ii
      JOIN invoices i ON i.id = ii.invoice_id
      WHERE i.company_id = ? AND i.is_deleted = 0 AND i.type = 'sale' AND i.created_at >= ?
      GROUP BY ii.product_id
    ''', [companyId, cutoff]);

    final soldMap = <int, double>{};
    for (final r in salesRows) {
      soldMap[(r['product_id'] as num).toInt()] = ((r['sold_qty'] as num?) ?? 0).toDouble();
    }

    return prods.map((p) {
      final sold = soldMap[p.id] ?? 0.0;
      final velocity = sold / 30.0;
      final daysLeft = velocity > 0 ? (p.totalStock / velocity) : 999.0;
      final target30 = velocity * 30.0;
      final reorder = max(0.0, max(target30, p.minStock * 2) - p.totalStock);
      return StockVelocityModel(
        product: p,
        sold30Days: sold,
        dailyVelocity: double.parse(velocity.toStringAsFixed(2)),
        daysRemaining: double.parse(daysLeft.toStringAsFixed(1)),
        suggestedReorderQty: double.parse(reorder.toStringAsFixed(0)),
      );
    }).toList();
  }

  Future<List<SmartAlertModel>> getSmartAlerts(int companyId) async {
    final d = await db;
    final alerts = <SmartAlertModel>[];
    final today = AsmFormatters.date(DateTime.now());

    // 1. Predictive Stock-Out (< 5 days) or Low Stock
    final vel = await getStockVelocity(companyId);
    for (final v in vel) {
      if (v.dailyVelocity > 0 && v.daysRemaining <= 5) {
        alerts.add(SmartAlertModel(
          kind: 'stock',
          title: 'نفاد وشيك: ${v.product.name}',
          detail: 'المتاح يكفي ${v.daysRemaining} يوم فقط — يُقترح شراء ${v.suggestedReorderQty} ${v.product.unit}',
          severity: 'high',
          targetRoute: 'purchases',
        ));
      } else if (v.product.totalStock <= v.product.minStock) {
        alerts.add(SmartAlertModel(
          kind: 'stock',
          title: 'حد أدنى: ${v.product.name}',
          detail: 'الرصيد ${v.product.totalStock} <= الحد الأدنى ${v.product.minStock}',
          severity: 'medium',
          targetRoute: 'inventory',
        ));
      }
    }

    // 2. Overdue installments
    final overdue = await d.rawQuery(
      "SELECT COUNT(*) AS cnt, COALESCE(SUM(amount - paid_amount), 0) AS rem FROM installments WHERE company_id = ? AND status != 'paid' AND due_date <= ?",
      [companyId, today],
    );
    final odCnt = ((overdue.first['cnt'] as num?) ?? 0).toInt();
    if (odCnt > 0) {
      alerts.add(SmartAlertModel(
        kind: 'debt',
        title: 'أقساط مستحقة اليوم/متأخرة ($odCnt)',
        detail: 'إجمالي المتبقي المستحق: ${AsmFormatters.number(((overdue.first['rem'] as num?) ?? 0).toDouble())}',
        severity: 'high',
        targetRoute: 'customers',
      ));
    }

    // 3. Open payment promises due today
    final promises = await d.rawQuery(
      "SELECT COUNT(*) AS cnt FROM debt_promises WHERE status = 'open' AND promised_date <= ?",
      [today],
    );
    final prCnt = ((promises.first['cnt'] as num?) ?? 0).toInt();
    if (prCnt > 0) {
      alerts.add(SmartAlertModel(
        kind: 'debt',
        title: 'وعود تحصيل مستحقة ($prCnt)',
        detail: 'لديك وعود دفع من عملاء حل موعدها للمتابعة',
        severity: 'medium',
        targetRoute: 'customers',
      ));
    }

    // 4. Low Cashboxes
    final lowCash = await d.rawQuery(
      'SELECT name, balance, min_alert, currency FROM cash_accounts WHERE company_id = ? AND min_alert > 0 AND balance < min_alert',
      [companyId],
    );
    for (final c in lowCash) {
      alerts.add(SmartAlertModel(
        kind: 'cash',
        title: 'انخفاض سيولة: ${c['name']}',
        detail: 'الرصيد ${c['balance']} أقل من الحد ${c['min_alert']} ${c['currency']}',
        severity: 'medium',
        targetRoute: 'cash_banks',
      ));
    }

    // 5. Due Recurring Entries
    final rec = await d.rawQuery(
      'SELECT COUNT(*) AS cnt FROM recurring_entries WHERE company_id = ? AND is_active = 1 AND next_due_date <= ?',
      [companyId, today],
    );
    final recCnt = ((rec.first['cnt'] as num?) ?? 0).toInt();
    if (recCnt > 0) {
      alerts.add(SmartAlertModel(
        kind: 'recurring',
        title: 'قيود/مصروفات دورية مستحقة ($recCnt)',
        detail: 'يوجد مصروفات دورية حان موعد ترحيلها الآن',
        severity: 'info',
        targetRoute: 'currencies',
      ));
    }

    // 6. Expiring Products (within 30 days)
    final soonDate = AsmFormatters.date(DateTime.now().add(const Duration(days: 30)));
    final expProds = await d.rawQuery(
      "SELECT name, expiry_date FROM products WHERE company_id = ? AND is_deleted = 0 AND expiry_date != '' AND expiry_date <= ? ORDER BY expiry_date ASC LIMIT 5",
      [companyId, soonDate],
    );
    for (final ep in expProds) {
      alerts.add(SmartAlertModel(
        kind: 'expiry',
        title: 'تنبيه صلاحية: ${ep['name']}',
        detail: 'تاريخ الانتهاء ${ep['expiry_date']} (قريب أو منتهٍ)',
        severity: 'high',
        targetRoute: 'inventory',
      ));
    }

    // 7. Scheduled WhatsApp Reminders due today
    final dueRem = await d.rawQuery(
      "SELECT COUNT(*) AS cnt FROM scheduled_reminders WHERE company_id = ? AND status = 'pending' AND scheduled_date <= ?",
      [companyId, today],
    );
    final remCnt = ((dueRem.first['cnt'] as num?) ?? 0).toInt();
    if (remCnt > 0) {
      alerts.add(SmartAlertModel(
        kind: 'whatsapp',
        title: 'رسائل WhatsApp مجدولة مستحقة ($remCnt)',
        detail: 'افتح مركز WhatsApp لإرسال التذكيرات المجدولة',
        severity: 'info',
        targetRoute: 'whatsapp',
      ));
    }

    return alerts;
  }

  Future<void> clearCheque({
    required int chequeId,
    required int cashAccountId,
    required String newStatus, // 'cleared' or 'bounced'
    required String userName,
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      final rows = await txn.query('cheques', where: 'id = ?', whereArgs: [chequeId]);
      if (rows.isEmpty) throw Exception('الشيك غير موجود');
      final ch = rows.first;
      if (ch['status'] != 'pending') throw Exception('تمت معالجة هذا الشيك مسبقاً');

      final companyId = (ch['company_id'] as num).toInt();
      final amt = (ch['amount'] as num).toDouble();
      final direction = ch['direction'] as String; // 'incoming' or 'outgoing'
      final currency = (ch['currency'] as String?) ?? 'YER';

      await txn.update('cheques', {'status': newStatus}, where: 'id = ?', whereArgs: [chequeId]);

      if (newStatus == 'cleared') {
        final delta = direction == 'incoming' ? amt : -amt;
        await txn.rawUpdate('UPDATE cash_accounts SET balance = balance + ? WHERE id = ?', [delta, cashAccountId]);

        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: 1,
          description: 'تحصيل/صرف شيك رقم ${ch['cheque_no']} (${ch['party_name']})',
          referenceType: 'cheque',
          referenceId: chequeId,
          currency: currency,
          exchangeRate: 1,
          createdBy: userName,
          lines: direction == 'incoming'
              ? [
                  (code: '1110', name: 'البنوك', debit: amt, credit: 0),
                  (code: '1200', name: 'العملاء', debit: 0, credit: amt),
                ]
              : [
                  (code: '2100', name: 'الموردون', debit: amt, credit: 0),
                  (code: '1110', name: 'البنوك', debit: 0, credit: amt),
                ],
        );
      }

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: 'CHEQUE_${newStatus.toUpperCase()}',
        entityType: 'cheque',
        entityId: chequeId,
        newValue: '${ch['cheque_no']} | $amt $currency',
      );
    });
  }

  Future<void> settleVanCustody({
    required int custodyId,
    required double cashHandedIn,
    required int mainCashAccountId,
    required String userName,
  }) async {
    final database = await db;
    await database.transaction((txn) async {
      final rows = await txn.query('van_custodies', where: 'id = ?', whereArgs: [custodyId]);
      if (rows.isEmpty) throw Exception('العهدة غير موجودة');
      final vc = rows.first;
      if (vc['status'] == 'settled') throw Exception('تمت تسوية العهدة مسبقاً');

      final vanCashId = (vc['cash_account_id'] as num).toInt();
      final vanCashRows = await txn.query('cash_accounts', where: 'id = ?', whereArgs: [vanCashId]);
      final expectedCash = vanCashRows.isEmpty ? 0.0 : (vanCashRows.first['balance'] as num).toDouble();
      final variance = cashHandedIn - expectedCash;

      if (cashHandedIn > 0) {
        await txn.rawUpdate('UPDATE cash_accounts SET balance = balance - ? WHERE id = ?', [expectedCash, vanCashId]);
        await txn.rawUpdate('UPDATE cash_accounts SET balance = balance + ? WHERE id = ?', [cashHandedIn, mainCashAccountId]);
      }

      await txn.update(
        'van_custodies',
        {
          'collected_cash': cashHandedIn,
          'variance': variance,
          'status': 'settled',
          'settled_at': AsmFormatters.isoNow(),
        },
        where: 'id = ?',
        whereArgs: [custodyId],
      );

      await logAudit(
        txn,
        companyId: (vc['company_id'] as num).toInt(),
        userName: userName,
        action: 'SETTLE_VAN_CUSTODY',
        entityType: 'van_custody',
        entityId: custodyId,
        newValue: 'Handed: $cashHandedIn | Expected: $expectedCash | Var: $variance',
      );
    });
  }

  Future<int> executeDueRecurringEntries(int companyId, int branchId, String userName) async {
    final d = await db;
    final today = AsmFormatters.date(DateTime.now());
    final due = await d.query(
      'recurring_entries',
      where: 'company_id = ? AND is_active = 1 AND next_due_date <= ?',
      whereArgs: [companyId, today],
    );
    var count = 0;
    for (final r in due) {
      await postVoucher(
        companyId: companyId,
        branchId: branchId,
        type: (r['voucher_type'] as String?) ?? 'expense',
        cashAccountId: (r['cash_account_id'] as num).toInt(),
        category: (r['category'] as String?) ?? 'دوري',
        currency: 'YER',
        exchangeRate: 1,
        amount: (r['amount'] as num).toDouble(),
        userName: '$userName (Auto)',
        notes: 'قيد دوري: ${r['title']}',
      );
      final freq = (r['frequency'] as String?) ?? 'monthly';
      final dt = AsmFormatters.parseDate(r['next_due_date'] as String?);
      final nextDt = freq == 'daily'
          ? dt.add(const Duration(days: 1))
          : freq == 'weekly'
              ? dt.add(const Duration(days: 7))
              : DateTime(dt.year, dt.month + 1, dt.day);
      await d.update(
        'recurring_entries',
        {'next_due_date': AsmFormatters.date(nextDt)},
        where: 'id = ?',
        whereArgs: [r['id']],
      );
      count++;
    }
    return count;
  }

  Future<int> repairSystemIssues(int companyId) async {
    final d = await db;
    var fixed = 0;
    await d.transaction((txn) async {
      // Fix negative stock entries to 0 if orphaned, or initialize missing warehouse stock rows
      final prods = await txn.query('products', where: 'company_id = ? AND is_deleted = 0', whereArgs: [companyId]);
      final whs = await txn.query('warehouses', where: 'company_id = ? AND is_main = 1', whereArgs: [companyId], limit: 1);
      if (whs.isNotEmpty) {
        final whId = (whs.first['id'] as num).toInt();
        for (final p in prods) {
          final pid = (p['id'] as num).toInt();
          final exists = await txn.query('warehouse_stock', where: 'warehouse_id = ? AND product_id = ?', whereArgs: [whId, pid]);
          if (exists.isEmpty) {
            await txn.insert('warehouse_stock', {'warehouse_id': whId, 'product_id': pid, 'quantity': 0});
            fixed++;
          }
        }
      }
      // Clean synced queue older items
      fixed += await txn.delete('sync_queue', where: "status = 'synced'");
    });
    return fixed;
  }

  // ==================== V3 MOBILE ERP FEATURES ====================

  Future<int> createCompanyWithDefaults({
    required String name,
    required String baseCurrency,
    String taxNumber = '',
    String phone = '',
  }) async {
    final d = await db;
    return d.transaction<int>((txn) async {
      final now = AsmFormatters.isoNow();
      final compId = await txn.insert('companies', {
        'name': name,
        'tax_number': taxNumber,
        'phone': phone,
        'email': '',
        'address': '',
        'country': 'اليمن',
        'city': 'صنعاء',
        'base_currency': baseCurrency,
        'fiscal_year_start': '01-01',
        'created_at': now,
      });

      final brId = await txn.insert('branches', {
        'company_id': compId,
        'name': 'الفرع الرئيسي - $name',
        'phone': phone,
        'address': '',
        'is_main': 1,
        'is_active': 1,
        'created_at': now,
      });

      await txn.insert('warehouses', {
        'company_id': compId,
        'branch_id': brId,
        'name': 'المستودع الرئيسي',
        'location': name,
        'is_main': 1,
        'created_at': now,
      });

      await txn.insert('cash_accounts', {
        'company_id': compId,
        'branch_id': brId,
        'name': 'الصندوق الرئيسي',
        'account_type': 'cashbox',
        'currency': baseCurrency,
        'balance': 0,
        'min_alert': 0,
        'created_at': now,
      });

      final year = DateTime.now().year;
      await txn.insert('accounting_periods', {
        'company_id': compId,
        'period_name': 'السنة المالية $year',
        'start_date': '$year-01-01',
        'end_date': '$year-12-31',
        'is_closed': 0,
        'closed_at': '',
      });

      final accounts = [
        ('1000', 'الأصول', 'Assets', 'asset', 1),
        ('1100', 'النقدية والصناديق', 'Cash on Hand', 'asset', 1),
        ('1110', 'البنوك', 'Bank Accounts', 'asset', 1),
        ('1200', 'العملاء (الذمم المدينة)', 'Accounts Receivable', 'asset', 1),
        ('1300', 'المخزون', 'Inventory', 'asset', 1),
        ('1500', 'الأصول الثابتة', 'Fixed Assets', 'asset', 1),
        ('2000', 'الخصوم', 'Liabilities', 'liability', 1),
        ('2100', 'الموردون (الذمم الدائنة)', 'Accounts Payable', 'liability', 1),
        ('2200', 'ضريبة القيمة المضافة المستحقة', 'Tax Payable', 'liability', 1),
        ('3000', 'حقوق الملكية ورأس المال', 'Owner Equity & Capital', 'equity', 1),
        ('4000', 'إيرادات المبيعات', 'Sales Revenue', 'revenue', 1),
        ('4100', 'إيرادات أخرى', 'Other Revenue', 'revenue', 1),
        ('5000', 'تكلفة البضاعة المباعة', 'Cost of Goods Sold', 'expense', 1),
        ('5100', 'المصروفات التشغيلية', 'Operating Expenses', 'expense', 1),
        ('5200', 'الرواتب والأجور', 'Salaries & Wages', 'expense', 1),
        ('5300', 'مصروف الإهلاك', 'Depreciation Expense', 'expense', 1),
        ('5400', 'تسوية فروقات المخزون', 'Inventory Variance', 'expense', 1),
      ];
      for (final a in accounts) {
        await txn.insert('accounts', {
          'company_id': compId,
          'code': a.$1,
          'name_ar': a.$2,
          'name_en': a.$3,
          'type': a.$4,
          'currency': baseCurrency,
          'balance': 0,
          'is_system': a.$5,
        });
      }
      return compId;
    });
  }

  Future<void> recordDamagedStock({
    required int companyId,
    required int branchId,
    required int warehouseId,
    required int productId,
    required double qty,
    required String reason,
    required String userName,
  }) async {
    if (qty <= 0) throw Exception('الكمية التالفة يجب أن تكون أكبر من الصفر');
    final d = await db;
    await d.transaction((txn) async {
      final pRows = await txn.query('products', where: 'id = ?', whereArgs: [productId]);
      if (pRows.isEmpty) throw Exception('المنتج غير موجود');
      final prod = ProductModel.fromMap(pRows.first);

      final stRows = await txn.query(
        'warehouse_stock',
        where: 'warehouse_id = ? AND product_id = ?',
        whereArgs: [warehouseId, productId],
      );
      final avail = stRows.isEmpty ? 0.0 : (stRows.first['quantity'] as num).toDouble();
      if (avail < qty) throw Exception('الكمية المتاحة ($avail) أقل من الكمية التالفة ($qty)');

      await txn.rawUpdate(
        'UPDATE warehouse_stock SET quantity = quantity - ?, damaged_qty = damaged_qty + ? WHERE warehouse_id = ? AND product_id = ?',
        [qty, qty, warehouseId, productId],
      );

      final now = AsmFormatters.isoNow();
      await txn.insert('stock_movements', {
        'company_id': companyId,
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'product_id': productId,
        'movement_type': 'damaged',
        'quantity': -qty,
        'unit_cost': prod.costPrice,
        'reference_no': 'DMG-${DateTime.now().millisecondsSinceEpoch % 100000}',
        'notes': reason,
        'created_by': userName,
        'created_at': now,
      });

      final lossVal = qty * prod.costPrice;
      if (lossVal > 0) {
        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'إتلاف مخزون: ${prod.name} ($reason)',
          referenceType: 'stock_damaged',
          referenceId: productId,
          currency: 'YER',
          exchangeRate: 1,
          createdBy: userName,
          lines: [
            (code: '5400', name: 'خسائر تالف ومنتهي الصلاحية', debit: lossVal, credit: 0),
            (code: '1300', name: 'المخزون', debit: 0, credit: lossVal),
          ],
        );
      }

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: 'DAMAGED_STOCK_WRITE_OFF',
        entityType: 'product',
        entityId: productId,
        newValue: '-$qty ${prod.unit} | $reason',
      );
    });
  }

  Future<void> restoreDeletedInvoice({
    required int invoiceId,
    required String userName,
  }) async {
    final d = await db;
    await d.transaction((txn) async {
      final rows = await txn.query('invoices', where: 'id = ?', whereArgs: [invoiceId]);
      if (rows.isEmpty) throw Exception('الفاتورة غير موجودة');
      final inv = InvoiceModel.fromMap(rows.first);
      if (((rows.first['is_deleted'] as num?) ?? 0) == 0) return;

      final items = await txn.query('invoice_items', where: 'invoice_id = ?', whereArgs: [invoiceId]);
      final whId = ((rows.first['warehouse_id'] as num?) ?? 1).toInt();
      final cashAccId = (rows.first['cash_account_id'] as num?)?.toInt();

      for (final it in items) {
        final prodId = (it['product_id'] as num).toInt();
        final qty = (it['quantity'] as num).toDouble() * ((it['unit_multiplier'] as num?) ?? 1).toDouble();
        final delta = (inv.type == 'sale' || inv.type == 'purchase_return') ? -qty : qty;
        await txn.rawUpdate(
          'UPDATE warehouse_stock SET quantity = quantity + ? WHERE warehouse_id = ? AND product_id = ?',
          [delta, whId, prodId],
        );
      }

      if (cashAccId != null && inv.paidAmount > 0) {
        final cashDelta = (inv.type == 'sale' || inv.type == 'purchase_return')
            ? inv.paidAmount
            : -inv.paidAmount;
        await txn.rawUpdate(
          'UPDATE cash_accounts SET balance = balance + ? WHERE id = ?',
          [cashDelta, cashAccId],
        );
      }

      if (inv.partyId != null && inv.remainingAmount > 0) {
        final partyDelta = (inv.type == 'sale' || inv.type == 'purchase')
            ? inv.remainingAmount
            : -inv.remainingAmount;
        await txn.rawUpdate(
          'UPDATE parties SET balance = balance + ? WHERE id = ?',
          [partyDelta, inv.partyId],
        );
      }

      await txn.update(
        'invoices',
        {'is_deleted': 0, 'status': inv.type == 'quotation' ? 'quotation' : 'posted'},
        where: 'id = ?',
        whereArgs: [invoiceId],
      );

      if (inv.type != 'quotation' && inv.total > 0) {
        await _insertAutoJournal(
          txn,
          companyId: inv.companyId,
          branchId: inv.branchId,
          description: 'استعادة فاتورة ${inv.invoiceNo}',
          referenceType: 'invoice_restore',
          referenceId: inv.id,
          currency: inv.currency,
          exchangeRate: inv.exchangeRate,
          createdBy: userName,
          lines: [
            (code: '1100', name: 'النقدية والصناديق', debit: inv.total, credit: 0),
            (code: '4000', name: 'إيرادات المبيعات', debit: 0, credit: inv.total),
          ],
        );
      }

      await logAudit(
        txn,
        companyId: inv.companyId,
        userName: userName,
        action: 'RESTORE_INVOICE',
        entityType: 'invoice',
        entityId: invoiceId,
        newValue: inv.invoiceNo,
      );
    });
  }

  Future<({List<Map<String, Object?>> topProducts, List<Map<String, Object?>> topCustomers})>
      getProfitabilityReport(int companyId) async {
    final d = await db;
    final topProducts = await d.rawQuery('''
      SELECT ii.product_name AS name,
             COALESCE(SUM(ii.quantity), 0) AS qty,
             COALESCE(SUM(ii.line_total), 0) AS revenue,
             COALESCE(SUM(ii.line_total - (ii.quantity * ii.unit_multiplier * ii.unit_cost)), 0) AS profit
      FROM invoice_items ii
      JOIN invoices i ON i.id = ii.invoice_id
      WHERE i.company_id = ? AND i.is_deleted = 0 AND i.type = 'sale' AND i.status = 'posted'
      GROUP BY ii.product_id
      ORDER BY profit DESC
      LIMIT 15
    ''', [companyId]);

    final topCustomers = await d.rawQuery('''
      SELECT party_name AS name,
             COUNT(*) AS invoices_count,
             COALESCE(SUM(total), 0) AS sales_total,
             COALESCE(SUM(profit), 0) AS total_profit
      FROM invoices
      WHERE company_id = ? AND is_deleted = 0 AND type = 'sale' AND status = 'posted'
      GROUP BY party_name
      ORDER BY total_profit DESC
      LIMIT 15
    ''', [companyId]);

    return (topProducts: topProducts, topCustomers: topCustomers);
  }

  Future<List<Map<String, Object?>>> getBranchPerformance(int companyId) async {
    final d = await db;
    return d.rawQuery('''
      SELECT b.id, b.name,
             COALESCE((SELECT SUM(total) FROM invoices i WHERE i.branch_id = b.id AND i.is_deleted = 0 AND i.type = 'sale' AND i.status = 'posted'), 0) AS sales,
             COALESCE((SELECT SUM(profit) FROM invoices i WHERE i.branch_id = b.id AND i.is_deleted = 0 AND i.type = 'sale' AND i.status = 'posted'), 0) AS profit,
             COALESCE((SELECT SUM(amount) FROM vouchers v WHERE v.branch_id = b.id AND v.is_deleted = 0 AND v.type = 'expense'), 0) AS expenses
      FROM branches b
      WHERE b.company_id = ?
      ORDER BY sales DESC
    ''', [companyId]);
  }

  Future<({double cashIn, double cashOut, double netCashFlow})> getCashFlowSummary(int companyId) async {
    final d = await db;
    final salesCash = await d.rawQuery(
      "SELECT COALESCE(SUM(paid_amount), 0) AS s FROM invoices WHERE company_id = ? AND is_deleted = 0 AND status = 'posted' AND type = 'sale'",
      [companyId],
    );
    final receiptsCash = await d.rawQuery(
      "SELECT COALESCE(SUM(amount), 0) AS s FROM vouchers WHERE company_id = ? AND is_deleted = 0 AND type = 'receipt'",
      [companyId],
    );
    final purCash = await d.rawQuery(
      "SELECT COALESCE(SUM(paid_amount), 0) AS s FROM invoices WHERE company_id = ? AND is_deleted = 0 AND status = 'posted' AND type = 'purchase'",
      [companyId],
    );
    final outVouchers = await d.rawQuery(
      "SELECT COALESCE(SUM(amount), 0) AS s FROM vouchers WHERE company_id = ? AND is_deleted = 0 AND type IN ('payment', 'expense')",
      [companyId],
    );
    final cashIn = ((salesCash.first['s'] as num?) ?? 0).toDouble() +
        ((receiptsCash.first['s'] as num?) ?? 0).toDouble();
    final cashOut = ((purCash.first['s'] as num?) ?? 0).toDouble() +
        ((outVouchers.first['s'] as num?) ?? 0).toDouble();
    return (cashIn: cashIn, cashOut: cashOut, netCashFlow: cashIn - cashOut);
  }

  // ==================== V4 ENTERPRISE ERP FEATURES ====================

  Future<({
    double salesBase,
    double outputVat,
    double salesReturnsBase,
    double salesReturnsVat,
    double purchasesBase,
    double inputVat,
    double netVatPayable,
    List<Map<String, Object?>> taxInvoices,
  })> getTaxDeclarationReport(int companyId, String fromDate, String toDate) async {
    final d = await db;
    final rows = await d.rawQuery('''
      SELECT id, invoice_no, type, party_name, subtotal, discount, tax_amount, total, created_at
      FROM invoices
      WHERE company_id = ? AND is_deleted = 0 AND status = 'posted'
        AND substr(created_at, 1, 10) >= ? AND substr(created_at, 1, 10) <= ?
      ORDER BY id DESC
    ''', [companyId, fromDate, toDate]);

    double salesBase = 0, outVat = 0, retBase = 0, retVat = 0, purBase = 0, inVat = 0;
    for (final r in rows) {
      final type = '${r['type']}';
      final tot = ((r['total'] as num?) ?? 0).toDouble();
      final vat = ((r['tax_amount'] as num?) ?? 0).toDouble();
      final base = max(0.0, tot - vat);
      if (type == 'sale') {
        salesBase += base;
        outVat += vat;
      } else if (type == 'sale_return') {
        retBase += base;
        retVat += vat;
      } else if (type == 'purchase') {
        purBase += base;
        inVat += vat;
      } else if (type == 'purchase_return') {
        purBase -= base;
        inVat -= vat;
      }
    }
    final netVat = (outVat - retVat) - inVat;
    return (
      salesBase: salesBase,
      outputVat: outVat,
      salesReturnsBase: retBase,
      salesReturnsVat: retVat,
      purchasesBase: purBase,
      inputVat: inVat,
      netVatPayable: netVat,
      taxInvoices: rows,
    );
  }

  Future<({double revenue, double expenses, double netProfit, int journalId})> closeFiscalYear({
    required int companyId,
    required int branchId,
    required String fiscalLabel,
    required String userName,
  }) async {
    final d = await db;
    return d.transaction((txn) async {
      final revRows = await txn.rawQuery(
        "SELECT COALESCE(SUM(balance), 0) AS s FROM accounts WHERE company_id = ? AND type = 'revenue'",
        [companyId],
      );
      final expRows = await txn.rawQuery(
        "SELECT COALESCE(SUM(balance), 0) AS s FROM accounts WHERE company_id = ? AND type = 'expense'",
        [companyId],
      );
      final rev = ((revRows.first['s'] as num?) ?? 0).toDouble();
      final exp = ((expRows.first['s'] as num?) ?? 0).toDouble();
      final netProfit = rev - exp;

      final retained = await txn.query('accounts', where: "company_id = ? AND code = '3200'", whereArgs: [companyId]);
      if (retained.isEmpty) {
        await txn.insert('accounts', {
          'company_id': companyId,
          'code': '3200',
          'name_ar': 'الأرباح المبقاة',
          'name_en': 'Retained Earnings',
          'type': 'equity',
          'currency': 'YER',
          'balance': 0,
          'is_system': 1,
        });
      }

      final lines = <({String code, String name, double debit, double credit})>[];
      if (rev > 0) lines.add((code: '4000', name: 'إقفال الإيرادات', debit: rev, credit: 0));
      if (exp > 0) lines.add((code: '5100', name: 'إقفال المصروفات', debit: 0, credit: exp));
      if (netProfit >= 0 && netProfit > 0) {
        lines.add((code: '3200', name: 'الأرباح المبقاة', debit: 0, credit: netProfit));
      } else if (netProfit < 0) {
        lines.add((code: '3200', name: 'الأرباح المبقاة (خسارة)', debit: netProfit.abs(), credit: 0));
      }

      int jeId = 0;
      if (lines.isNotEmpty) {
        jeId = await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'قيد إقفال السنة المالية: $fiscalLabel',
          referenceType: 'year_close',
          referenceId: companyId,
          currency: 'YER',
          exchangeRate: 1,
          createdBy: userName,
          lines: lines,
        );
      }

      await txn.update(
        'accounting_periods',
        {'is_closed': 1, 'closed_at': AsmFormatters.isoNow()},
        where: 'company_id = ? AND is_closed = 0',
        whereArgs: [companyId],
      );

      await logAudit(
        txn,
        companyId: companyId,
        userName: userName,
        action: 'CLOSE_FISCAL_YEAR',
        entityType: 'accounting_period',
        newValue: '$fiscalLabel | NetProfit: $netProfit',
      );
      return (revenue: rev, expenses: exp, netProfit: netProfit, journalId: jeId);
    });
  }

  Future<({
    int matchedCount,
    int unmatchedCount,
    List<({String rawLine, double amount, bool matched, String matchInfo})> results,
  })> reconcileBankStatement({
    required int companyId,
    required int branchId,
    required int cashAccountId,
    required String rawCsvOrLines,
    double bankFee = 0,
    required String userName,
  }) async {
    final d = await db;
    final vouchers = await d.query(
      'vouchers',
      where: 'company_id = ? AND cash_account_id = ? AND is_deleted = 0',
      whereArgs: [companyId, cashAccountId],
    );
    final invoices = await d.query(
      'invoices',
      where: 'company_id = ? AND cash_account_id = ? AND is_deleted = 0 AND paid_amount > 0',
      whereArgs: [companyId, cashAccountId],
    );

    final lines = rawCsvOrLines.split('\n').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
    final results = <({String rawLine, double amount, bool matched, String matchInfo})>[];
    var matchedCount = 0;
    var unmatchedCount = 0;

    for (final line in lines) {
      final numMatches = RegExp(r'[-+]?\d+(?:[.,]\d+)?').allMatches(line).map((m) => m.group(0)!).toList();
      double? amt;
      for (final tk in numMatches.reversed) {
        final v = double.tryParse(tk.replaceAll(',', ''));
        if (v != null && v.abs() > 0 && v.abs() < 1000000000) {
          amt = v.abs();
          break;
        }
      }
      if (amt == null) continue;

      String info = '';
      var matched = false;
      for (final v in vouchers) {
        final va = ((v['amount'] as num?) ?? 0).toDouble();
        if ((va - amt).abs() < 0.5) {
          matched = true;
          info = 'سند ${v['voucher_no']} (${v['party_name'] ?? v['category']})';
          break;
        }
      }
      if (!matched) {
        for (final inv in invoices) {
          final pa = ((inv['paid_amount'] as num?) ?? 0).toDouble();
          if ((pa - amt).abs() < 0.5) {
            matched = true;
            info = 'فاتورة ${inv['invoice_no']} (${inv['party_name']})';
            break;
          }
        }
      }
      if (matched) {
        matchedCount++;
      } else {
        unmatchedCount++;
      }
      results.add((rawLine: line, amount: amt, matched: matched, matchInfo: info));
    }

    await d.transaction((txn) async {
      if (bankFee > 0) {
        await txn.rawUpdate('UPDATE cash_accounts SET balance = balance - ? WHERE id = ?', [bankFee, cashAccountId]);
        await _insertAutoJournal(
          txn,
          companyId: companyId,
          branchId: branchId,
          description: 'عمولات ومصاريف تسوية بنكية',
          referenceType: 'bank_reconciliation',
          referenceId: cashAccountId,
          currency: 'YER',
          exchangeRate: 1,
          createdBy: userName,
          lines: [
            (code: '5100', name: 'عمولات ومصاريف بنكية', debit: bankFee, credit: 0),
            (code: '1110', name: 'البنوك', debit: 0, credit: bankFee),
          ],
        );
      }

      await txn.insert('bank_reconciliations', {
        'company_id': companyId,
        'cash_account_id': cashAccountId,
        'statement_date': AsmFormatters.date(DateTime.now()),
        'matched_count': matchedCount,
        'unmatched_count': unmatchedCount,
        'bank_fee': bankFee,
        'notes': 'Matched $matchedCount / Unmatched $unmatchedCount',
        'created_by': userName,
        'created_at': AsmFormatters.isoNow(),
      });
    });

    return (matchedCount: matchedCount, unmatchedCount: unmatchedCount, results: results);
  }

  Future<int> importProductsCsv({
    required int companyId,
    required int warehouseId,
    required String csvText,
    required String userName,
  }) async {
    final d = await db;
    final lines = csvText.replaceAll('\r', '').split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return 0;

    var count = 0;
    final now = AsmFormatters.isoNow();
    await d.transaction((txn) async {
      for (var i = 0; i < lines.length; i++) {
        final cols = lines[i].split(',').map((c) => c.trim().replaceAll('"', '')).toList();
        if (cols.length < 2) continue;
        // Skip header row
        final firstLower = cols[0].toLowerCase();
        if (i == 0 && (firstLower.contains('sku') || firstLower.contains('name') || firstLower.contains('اسم') || firstLower.contains('باركود'))) {
          continue;
        }
        // Expected columns: name, sku/barcode, cost_price, sale_price, qty, unit
        final name = cols[0];
        if (name.isEmpty) continue;
        final sku = cols.length > 1 && cols[1].isNotEmpty ? cols[1] : 'IMP-${DateTime.now().millisecondsSinceEpoch % 100000}-$i';
        final cost = cols.length > 2 ? (double.tryParse(cols[2]) ?? 0) : 0.0;
        final sale = cols.length > 3 ? (double.tryParse(cols[3]) ?? cost * 1.2) : cost * 1.2;
        final qty = cols.length > 4 ? (double.tryParse(cols[4]) ?? 0) : 0.0;
        final unit = cols.length > 5 && cols[5].isNotEmpty ? cols[5] : 'حبة';

        final pid = await txn.insert('products', {
          'company_id': companyId,
          'sku': sku,
          'barcode': sku,
          'name': name,
          'category': 'مستورد',
          'unit': unit,
          'cost_price': cost,
          'sale_price': sale,
          'wholesale_price': sale * 0.9,
          'tax_rate': 0,
          'min_stock': 5,
          'created_at': now,
        });
        await txn.insert('warehouse_stock', {
          'warehouse_id': warehouseId,
          'product_id': pid,
          'quantity': qty,
        });
        count++;
      }
      await logAudit(txn, companyId: companyId, userName: userName, action: 'IMPORT_PRODUCTS_CSV', newValue: 'Imported $count products');
    });
    return count;
  }

  Future<int> importPartiesCsv({
    required int companyId,
    required String partyType, // customer / supplier
    required String csvText,
    required String userName,
  }) async {
    final d = await db;
    final lines = csvText.replaceAll('\r', '').split('\n').where((l) => l.trim().isNotEmpty).toList();
    if (lines.isEmpty) return 0;

    var count = 0;
    final now = AsmFormatters.isoNow();
    await d.transaction((txn) async {
      for (var i = 0; i < lines.length; i++) {
        final cols = lines[i].split(',').map((c) => c.trim().replaceAll('"', '')).toList();
        if (cols.isEmpty || cols[0].isEmpty) continue;
        final firstLower = cols[0].toLowerCase();
        if (i == 0 && (firstLower.contains('name') || firstLower.contains('اسم'))) continue;

        final name = cols[0];
        final phone = cols.length > 1 ? cols[1] : '';
        final balance = cols.length > 2 ? (double.tryParse(cols[2]) ?? 0) : 0.0;
        final limit = cols.length > 3 ? (double.tryParse(cols[3]) ?? 0) : 0.0;

        await txn.insert('parties', {
          'company_id': companyId,
          'type': partyType,
          'name': name,
          'phone': phone,
          'whatsapp': phone,
          'balance': balance,
          'credit_limit': limit,
          'currency': 'YER',
          'created_at': now,
        });
        count++;
      }
      await logAudit(txn, companyId: companyId, userName: userName, action: 'IMPORT_PARTIES_CSV', newValue: '$partyType: $count');
    });
    return count;
  }

  Future<int> addDocumentAttachment({
    required int companyId,
    required String title,
    required String docType,
    int? refId,
    required String filePath,
    required String userName,
  }) async {
    final d = await db;
    return d.insert('documents', {
      'company_id': companyId,
      'title': title,
      'doc_type': docType,
      'ref_id': refId,
      'file_path': filePath,
      'created_by': userName,
      'created_at': AsmFormatters.isoNow(),
    });
  }

  Future<List<Map<String, Object?>>> getDocuments(int companyId, {String? docType, int? refId}) async {
    final d = await db;
    final parts = <String>['company_id = ?'];
    final args = <Object?>[companyId];
    if (docType != null) {
      parts.add('doc_type = ?');
      args.add(docType);
    }
    if (refId != null) {
      parts.add('ref_id = ?');
      args.add(refId);
    }
    return d.query('documents', where: parts.join(' AND '), whereArgs: args, orderBy: 'id DESC', limit: 60);
  }

  Future<int> createPurchaseOrder({
    required int companyId,
    required int branchId,
    required int? partyId,
    required String partyName,
    required String currency,
    required List<({int productId, String productName, double qty, double unitCost})> items,
    required String expectedDate,
    required String userName,
    String notes = '',
  }) async {
    if (items.isEmpty) throw Exception('أمر الشراء فارغ');
    final d = await db;
    return d.transaction((txn) async {
      final total = items.fold(0.0, (a, b) => a + (b.qty * b.unitCost));
      final poNo = 'PO-${DateTime.now().millisecondsSinceEpoch % 1000000}';
      final poId = await txn.insert('purchase_orders', {
        'company_id': companyId,
        'branch_id': branchId,
        'po_no': poNo,
        'party_id': partyId,
        'party_name': partyName,
        'currency': currency,
        'total': total,
        'status': 'pending',
        'expected_date': expectedDate,
        'notes': notes,
        'created_by': userName,
        'created_at': AsmFormatters.isoNow(),
      });
      for (final it in items) {
        await txn.insert('purchase_order_items', {
          'po_id': poId,
          'product_id': it.productId,
          'product_name': it.productName,
          'quantity': it.qty,
          'unit_cost': it.unitCost,
          'line_total': it.qty * it.unitCost,
        });
      }
      return poId;
    });
  }

  Future<int> convertPurchaseOrderToPurchase({
    required int poId,
    required int warehouseId,
    required int cashAccountId,
    required String userName,
    bool payNow = false,
  }) async {
    final d = await db;
    final poRows = await d.query('purchase_orders', where: 'id = ?', whereArgs: [poId]);
    if (poRows.isEmpty) throw Exception('أمر الشراء غير موجود');
    final po = poRows.first;
    final items = await d.query('purchase_order_items', where: 'po_id = ?', whereArgs: [poId]);
    final allProds = await getProducts((po['company_id'] as num).toInt());

    final drafts = <InvoiceLineDraft>[];
    for (final it in items) {
      final pid = (it['product_id'] as num).toInt();
      final prod = asmFirstOrNull(allProds, (p) => p.id == pid);
      if (prod == null) continue;
      drafts.add(InvoiceLineDraft(
        product: prod,
        unitLabel: prod.unit,
        unitMultiplier: 1,
        quantity: ((it['quantity'] as num?) ?? 1).toDouble(),
        unitPrice: ((it['unit_cost'] as num?) ?? prod.costPrice).toDouble(),
      ));
    }
    if (drafts.isEmpty) throw Exception('لا توجد أصناف صالحة للتحويل');

    final invId = await postPurchase(
      companyId: (po['company_id'] as num).toInt(),
      branchId: (po['branch_id'] as num).toInt(),
      warehouseId: warehouseId,
      partyId: (po['party_id'] as num?)?.toInt(),
      partyName: '${po['party_name']}',
      currency: '${po['currency']}',
      exchangeRate: 1,
      items: drafts,
      extraCost: 0,
      paidAmount: payNow ? ((po['total'] as num?) ?? 0).toDouble() : 0,
      cashAccountId: cashAccountId,
      userName: userName,
      notes: 'استلام أمر شراء ${po['po_no']}',
    );

    await d.update('purchase_orders', {'status': 'received'}, where: 'id = ?', whereArgs: [poId]);
    return invId;
  }

  Future<int> createDeliveryNote({
    required int companyId,
    required int invoiceId,
    required String customerName,
    required String driverName,
    required String address,
    String signatureData = '',
  }) async {
    final d = await db;
    final no = 'DN-${DateTime.now().millisecondsSinceEpoch % 1000000}';
    return d.insert('delivery_notes', {
      'company_id': companyId,
      'invoice_id': invoiceId,
      'note_no': no,
      'customer_name': customerName,
      'driver_name': driverName,
      'address': address,
      'status': signatureData.isNotEmpty ? 'delivered' : 'out_for_delivery',
      'signature_data': signatureData,
      'delivered_at': signatureData.isNotEmpty ? AsmFormatters.isoNow() : '',
      'created_at': AsmFormatters.isoNow(),
    });
  }

  Future<void> saveBatch({
    required int companyId,
    required int productId,
    required int warehouseId,
    required String batchNo,
    required String expiryDate,
    required double qty,
    required double costPrice,
  }) async {
    final d = await db;
    await d.insert('product_batches', {
      'company_id': companyId,
      'product_id': productId,
      'warehouse_id': warehouseId,
      'batch_no': batchNo,
      'expiry_date': expiryDate,
      'qty': qty,
      'cost_price': costPrice,
      'created_at': AsmFormatters.isoNow(),
    });
  }

  Future<void> saveSerial({
    required int companyId,
    required int productId,
    required int warehouseId,
    required String serialNo,
    required String warrantyUntil,
  }) async {
    final d = await db;
    await d.insert('product_serials', {
      'company_id': companyId,
      'product_id': productId,
      'warehouse_id': warehouseId,
      'serial_no': serialNo.trim(),
      'status': 'in_stock',
      'warranty_until': warrantyUntil,
      'created_at': AsmFormatters.isoNow(),
    });
  }

  Future<List<Map<String, Object?>>> searchSerials(int companyId, {String query = ''}) async {
    final d = await db;
    if (query.trim().isEmpty) {
      return d.rawQuery('''
        SELECT s.*, p.name AS product_name
        FROM product_serials s
        LEFT JOIN products p ON p.id = s.product_id
        WHERE s.company_id = ?
        ORDER BY s.id DESC LIMIT 80
      ''', [companyId]);
    }
    return d.rawQuery('''
      SELECT s.*, p.name AS product_name
      FROM product_serials s
      LEFT JOIN products p ON p.id = s.product_id
      WHERE s.company_id = ? AND (s.serial_no LIKE ? OR p.name LIKE ?)
      ORDER BY s.id DESC LIMIT 80
    ''', [companyId, '%${query.trim()}%', '%${query.trim()}%']);
  }

  Future<void> logRepVisit({
    required int companyId,
    required String repName,
    int? partyId,
    required String partyName,
    required String outcome,
    required String notes,
    required String locationCoords,
  }) async {
    final d = await db;
    await d.insert('rep_visits', {
      'company_id': companyId,
      'rep_name': repName,
      'party_id': partyId,
      'party_name': partyName,
      'outcome': outcome,
      'notes': notes,
      'location_coords': locationCoords,
      'visited_at': AsmFormatters.isoNow(),
    });
  }

  Future<int> createInvoiceFromStoreOrder({
    required int companyId,
    required int branchId,
    required int warehouseId,
    required int cashAccountId,
    required String customerName,
    required double totalAmount,
    required String currency,
    required String userName,
    required String notes,
  }) async {
    final d = await db;
    return d.transaction((txn) async {
      final invNo = 'WEB-${DateTime.now().millisecondsSinceEpoch % 1000000}';
      final now = AsmFormatters.isoNow();
      final invId = await txn.insert('invoices', {
        'company_id': companyId,
        'branch_id': branchId,
        'warehouse_id': warehouseId,
        'invoice_no': invNo,
        'type': 'sale',
        'party_name': customerName,
        'currency': currency,
        'exchange_rate': 1,
        'subtotal': totalAmount,
        'discount': 0,
        'tax_amount': 0,
        'extra_cost': 0,
        'total': totalAmount,
        'paid_amount': totalAmount,
        'remaining_amount': 0,
        'total_cost': 0,
        'profit': totalAmount * 0.2,
        'payment_method': 'online_store',
        'cash_account_id': cashAccountId,
        'status': 'posted',
        'due_date': AsmFormatters.date(DateTime.now()),
        'notes': notes,
        'created_by': userName,
        'created_at': now,
      });
      await txn.rawUpdate('UPDATE cash_accounts SET balance = balance + ? WHERE id = ?', [totalAmount, cashAccountId]);
      await _insertAutoJournal(
        txn,
        companyId: companyId,
        branchId: branchId,
        description: 'طلب متجر إلكتروني $invNo ($customerName)',
        referenceType: 'store_order',
        referenceId: invId,
        currency: currency,
        exchangeRate: 1,
        createdBy: userName,
        lines: [
          (code: '1110', name: 'البنوك / المتجر', debit: totalAmount, credit: 0),
          (code: '4000', name: 'إيرادات المبيعات', debit: 0, credit: totalAmount),
        ],
      );
      return invId;
    });
  }
}
