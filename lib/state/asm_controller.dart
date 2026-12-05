import 'dart:async';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../core/l10n/app_strings.dart';
import '../core/theme/asm_theme.dart';
import '../data/asm_database.dart';
import '../data/models/asm_models.dart';
import '../services/sound_service.dart';

class AsmController extends ChangeNotifier {
  final AsmDatabase _db = AsmDatabase.instance;

  bool isInitialized = false;
  bool isAr = true;
  ThemeMode themeMode = ThemeMode.light;
  AsmThemePreset themePreset = AsmThemePreset.purple;
  AsmSurfaceStyle surfaceStyle = AsmSurfaceStyle.glass;
  AsmHomeLayout homeLayout = AsmHomeLayout.bento;
  double fontScale = 1.0;
  double cornerRadius = 18.0;
  bool compactDensity = false;
  bool animationsEnabled = true;
  bool hideBalances = false;
  bool preventNegativeStock = true;
  double defaultTaxRate = 15.0;
  double monthlySalesTarget = 0.0;
  String receiptFooter = '';
  String invoicePrefix = 'ASM';

  // Sound & Haptics
  bool soundEnabled = true;
  bool hapticsEnabled = true;
  AsmSoundPack soundPack = AsmSoundPack.crystal;
  double soundVolume = 0.75;

  // Hardware & Biometric
  bool biometricEnabled = false;
  String printerAddress = '';
  String printerName = '';
  int printerWidthMm = 80;
  bool autoOpenDrawer = false;

  // Cloud & E-Commerce Sync
  String cloudSyncUrl = '';
  String cloudApiToken = '';
  String storePlatform = 'WooCommerce';
  String storeUrl = '';
  String storeApiKey = '';

  // Security & Lock
  String pinHash = '';
  bool isLocked = false;
  int autoLockMinutes = 0; // 0 = disabled
  DateTime? _pausedAt;
  int failedPinAttempts = 0;
  DateTime? lockoutUntil;

  // Active Context
  List<CompanyModel> companies = [];
  List<BranchModel> branches = [];
  List<UserModel> users = [];
  List<CurrencyModel> currencies = [];
  List<ModuleConfigModel> modules = [];
  int activeCompanyId = 1;
  int activeBranchId = 1;
  int activeUserId = 1;
  String activeCurrency = 'YER';

  // Dashboard live data
  DashboardSummary summary = DashboardSummary.empty;
  int pendingSyncCount = 0;

  // Offline 5-second rule
  bool _isConnected = true;
  bool showOfflineBanner = false;
  Timer? _offlineTimer;
  StreamSubscription<List<ConnectivityResult>>? _connSub;

  AppStrings get s => AppStrings(isAr);

  CompanyModel? get activeCompany => companies.isEmpty
      ? null
      : companies.firstWhere((c) => c.id == activeCompanyId, orElse: () => companies.first);

  BranchModel? get activeBranch => branches.isEmpty
      ? null
      : branches.firstWhere((b) => b.id == activeBranchId, orElse: () => branches.first);

  UserModel? get activeUser => users.isEmpty
      ? null
      : users.firstWhere((u) => u.id == activeUserId, orElse: () => users.first);

  Future<void> play(AsmSoundType type) => AsmSoundEngine.play(type);
  Future<void> tap() => AsmSoundEngine.play(AsmSoundType.tap);

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();
    isAr = prefs.getBool('asm_is_ar') ?? true;
    final tm = prefs.getString('asm_theme_mode') ?? 'light';
    themeMode = tm == 'dark'
        ? ThemeMode.dark
        : tm == 'system'
            ? ThemeMode.system
            : ThemeMode.light;
    final presetIdx = prefs.getInt('asm_theme_preset') ?? 0;
    themePreset = AsmThemePreset.values[presetIdx.clamp(0, AsmThemePreset.values.length - 1)];
    final surfIdx = prefs.getInt('asm_surface_style') ?? 0;
    surfaceStyle = AsmSurfaceStyle.values[surfIdx.clamp(0, AsmSurfaceStyle.values.length - 1)];
    final layoutIdx = prefs.getInt('asm_home_layout') ?? 0;
    homeLayout = AsmHomeLayout.values[layoutIdx.clamp(0, AsmHomeLayout.values.length - 1)];
    fontScale = prefs.getDouble('asm_font_scale') ?? 1.0;
    cornerRadius = prefs.getDouble('asm_corner_radius') ?? 18.0;
    compactDensity = prefs.getBool('asm_compact') ?? false;
    animationsEnabled = prefs.getBool('asm_anim') ?? true;
    hideBalances = prefs.getBool('asm_hide_balances') ?? false;
    preventNegativeStock = prefs.getBool('asm_prevent_neg_stock') ?? true;
    defaultTaxRate = prefs.getDouble('asm_tax_rate') ?? 0.0;
    monthlySalesTarget = prefs.getDouble('asm_sales_target') ?? 0.0;
    receiptFooter = prefs.getString('asm_receipt_footer') ?? '';
    invoicePrefix = prefs.getString('asm_inv_prefix') ?? 'ASM';

    soundEnabled = prefs.getBool('asm_sound_on') ?? true;
    hapticsEnabled = prefs.getBool('asm_haptics_on') ?? true;
    final spIdx = prefs.getInt('asm_sound_pack') ?? 0;
    soundPack = AsmSoundPack.values[spIdx.clamp(0, AsmSoundPack.values.length - 1)];
    soundVolume = prefs.getDouble('asm_sound_vol') ?? 0.75;
    _syncSoundEngine();

    biometricEnabled = prefs.getBool('asm_biometric') ?? false;
    printerAddress = prefs.getString('asm_printer_addr') ?? '';
    printerName = prefs.getString('asm_printer_name') ?? '';
    printerWidthMm = prefs.getInt('asm_printer_mm') ?? 80;
    autoOpenDrawer = prefs.getBool('asm_auto_drawer') ?? false;

    cloudSyncUrl = prefs.getString('asm_cloud_url') ?? '';
    cloudApiToken = prefs.getString('asm_cloud_token') ?? '';
    storePlatform = prefs.getString('asm_store_platform') ?? 'WooCommerce';
    storeUrl = prefs.getString('asm_store_url') ?? '';
    storeApiKey = prefs.getString('asm_store_key') ?? '';

    autoLockMinutes = prefs.getInt('asm_autolock_mins') ?? 0;
    activeCompanyId = prefs.getInt('asm_company_id') ?? 1;
    activeBranchId = prefs.getInt('asm_branch_id') ?? 1;
    activeUserId = prefs.getInt('asm_user_id') ?? 1;
    activeCurrency = prefs.getString('asm_currency') ?? 'YER';
    pinHash = prefs.getString('asm_pin_hash') ?? '';
    isLocked = pinHash.isNotEmpty || biometricEnabled;

    await reloadAll();
    _initConnectivity();
    isInitialized = true;
    notifyListeners();
  }

  void _syncSoundEngine() {
    AsmSoundEngine.soundEnabled = soundEnabled;
    AsmSoundEngine.hapticsEnabled = hapticsEnabled;
    AsmSoundEngine.pack = soundPack;
    AsmSoundEngine.volume = soundVolume;
  }

  void onAppLifecycleChanged(AppLifecycleState state) {
    if ((pinHash.isEmpty && !biometricEnabled) || autoLockMinutes <= 0) return;
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _pausedAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      if (_pausedAt != null) {
        final diff = DateTime.now().difference(_pausedAt!).inMinutes;
        if (diff >= autoLockMinutes) {
          isLocked = true;
          notifyListeners();
        }
        _pausedAt = null;
      }
    }
  }

  void unlockViaBiometric() {
    isLocked = false;
    failedPinAttempts = 0;
    lockoutUntil = null;
    play(AsmSoundType.unlock);
    notifyListeners();
  }

  void _initConnectivity() {
    final conn = Connectivity();
    conn.checkConnectivity().then(_handleConn);
    _connSub = conn.onConnectivityChanged.listen(_handleConn);
  }

  void _handleConn(List<ConnectivityResult> results) {
    final connected = results.isNotEmpty && !results.every((r) => r == ConnectivityResult.none);
    if (connected == _isConnected) return;
    _isConnected = connected;

    if (!connected) {
      _offlineTimer?.cancel();
      _offlineTimer = Timer(const Duration(seconds: 5), () {
        if (!_isConnected) {
          showOfflineBanner = true;
          notifyListeners();
        }
      });
    } else {
      _offlineTimer?.cancel();
      showOfflineBanner = false;
      processSyncQueue();
      notifyListeners();
    }
  }

  Future<void> processSyncQueue() async {
    try {
      final d = await _db.db;
      final pending = await d.query('sync_queue', where: "status = 'pending'");
      if (pending.isNotEmpty && _isConnected) {
        await d.update(
          'sync_queue',
          {'status': 'synced'},
          where: "status = 'pending'",
        );
      }
      final cntRes = await d.rawQuery("SELECT COUNT(*) AS c FROM sync_queue WHERE status = 'pending'");
      pendingSyncCount = ((cntRes.first['c'] as num?) ?? 0).toInt();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> reloadAll() async {
    final d = await _db.db;
    final compRows = await d.query('companies', orderBy: 'id ASC');
    companies = compRows.map(CompanyModel.fromMap).toList();
    if (companies.isNotEmpty && !companies.any((c) => c.id == activeCompanyId)) {
      activeCompanyId = companies.first.id;
    }

    final brRows = await d.query('branches', where: 'company_id = ? AND is_active = 1', whereArgs: [activeCompanyId]);
    branches = brRows.map(BranchModel.fromMap).toList();
    if (branches.isNotEmpty && !branches.any((b) => b.id == activeBranchId)) {
      activeBranchId = branches.first.id;
    }

    final uRows = await d.query('users', where: 'company_id = ? AND is_active = 1', whereArgs: [activeCompanyId]);
    users = uRows.map(UserModel.fromMap).toList();
    if (users.isNotEmpty && !users.any((u) => u.id == activeUserId)) {
      activeUserId = users.first.id;
    }

    final cRows = await d.query('currencies', where: 'is_active = 1');
    currencies = cRows.map(CurrencyModel.fromMap).toList();

    final mRows = await d.query('modules_registry', orderBy: 'sort_order ASC');
    modules = mRows.map(ModuleConfigModel.fromMap).toList();

    summary = await _db.getDashboardSummary(activeCompanyId);
    final cntRes = await d.rawQuery("SELECT COUNT(*) AS c FROM sync_queue WHERE status = 'pending'");
    pendingSyncCount = ((cntRes.first['c'] as num?) ?? 0).toInt();
    notifyListeners();
  }

  bool isModuleEnabled(String key) {
    final m = modules.where((e) => e.moduleKey == key);
    if (m.isEmpty) return true;
    return m.first.isEnabled && m.first.isImplemented;
  }

  bool hasRoleAccess(String moduleKey) {
    final role = activeUser?.role ?? UserRole.owner;
    if (role == UserRole.owner || role == UserRole.manager) return true;
    switch (role) {
      case UserRole.accountant:
        return ['dashboard', 'accounting', 'cash_banks', 'debts', 'currencies', 'expenses', 'reports', 'asm_ai', 'customers', 'suppliers'].contains(moduleKey);
      case UserRole.sales:
        return ['dashboard', 'pos', 'customers', 'debts', 'crm', 'whatsapp'].contains(moduleKey);
      case UserRole.warehouse:
        return ['dashboard', 'inventory', 'purchases', 'manufacturing'].contains(moduleKey);
      case UserRole.developer:
        return ['dashboard', 'system_doctor', 'reports'].contains(moduleKey);
      default:
        return true;
    }
  }

  Future<void> setLanguage(bool ar) async {
    isAr = ar;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('asm_is_ar', ar);
    play(AsmSoundType.tap);
    notifyListeners();
  }

  Future<void> setTheme({
    ThemeMode? mode,
    AsmThemePreset? preset,
    AsmSurfaceStyle? surface,
    AsmHomeLayout? layout,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (mode != null) {
      themeMode = mode;
      await prefs.setString('asm_theme_mode', mode == ThemeMode.dark ? 'dark' : mode == ThemeMode.system ? 'system' : 'light');
    }
    if (preset != null) {
      themePreset = preset;
      await prefs.setInt('asm_theme_preset', preset.index);
    }
    if (surface != null) {
      surfaceStyle = surface;
      await prefs.setInt('asm_surface_style', surface.index);
    }
    if (layout != null) {
      homeLayout = layout;
      await prefs.setInt('asm_home_layout', layout.index);
    }
    play(AsmSoundType.tap);
    notifyListeners();
  }

  Future<void> setSoundPrefs({
    bool? sound,
    bool? haptics,
    AsmSoundPack? pack,
    double? volume,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (sound != null) {
      soundEnabled = sound;
      await prefs.setBool('asm_sound_on', sound);
    }
    if (haptics != null) {
      hapticsEnabled = haptics;
      await prefs.setBool('asm_haptics_on', haptics);
    }
    if (pack != null) {
      soundPack = pack;
      await prefs.setInt('asm_sound_pack', pack.index);
    }
    if (volume != null) {
      soundVolume = volume.clamp(0.0, 1.0);
      await prefs.setDouble('asm_sound_vol', soundVolume);
    }
    _syncSoundEngine();
    notifyListeners();
  }

  Future<void> setHardwareAndCloudPrefs({
    bool? biometric,
    String? printerAddr,
    String? pName,
    int? printerMm,
    bool? drawer,
    String? cloudUrl,
    String? cloudToken,
    String? sPlatform,
    String? sUrl,
    String? sKey,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (biometric != null) {
      biometricEnabled = biometric;
      await prefs.setBool('asm_biometric', biometric);
    }
    if (printerAddr != null) {
      printerAddress = printerAddr;
      await prefs.setString('asm_printer_addr', printerAddr);
    }
    if (pName != null) {
      printerName = pName;
      await prefs.setString('asm_printer_name', pName);
    }
    if (printerMm != null) {
      printerWidthMm = printerMm;
      await prefs.setInt('asm_printer_mm', printerMm);
    }
    if (drawer != null) {
      autoOpenDrawer = drawer;
      await prefs.setBool('asm_auto_drawer', drawer);
    }
    if (cloudUrl != null) {
      cloudSyncUrl = cloudUrl;
      await prefs.setString('asm_cloud_url', cloudUrl);
    }
    if (cloudToken != null) {
      cloudApiToken = cloudToken;
      await prefs.setString('asm_cloud_token', cloudToken);
    }
    if (sPlatform != null) {
      storePlatform = sPlatform;
      await prefs.setString('asm_store_platform', sPlatform);
    }
    if (sUrl != null) {
      storeUrl = sUrl;
      await prefs.setString('asm_store_url', sUrl);
    }
    if (sKey != null) {
      storeApiKey = sKey;
      await prefs.setString('asm_store_key', sKey);
    }
    notifyListeners();
  }

  Future<void> setUiPrefs({
    double? font,
    double? radius,
    bool? compact,
    bool? anim,
    bool? hideBal,
    bool? negStock,
    double? tax,
    double? salesTarget,
    String? footer,
    String? prefix,
    int? autoLock,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    if (font != null) {
      fontScale = font;
      await prefs.setDouble('asm_font_scale', font);
    }
    if (radius != null) {
      cornerRadius = radius;
      await prefs.setDouble('asm_corner_radius', radius);
    }
    if (compact != null) {
      compactDensity = compact;
      await prefs.setBool('asm_compact', compact);
    }
    if (anim != null) {
      animationsEnabled = anim;
      await prefs.setBool('asm_anim', anim);
    }
    if (hideBal != null) {
      hideBalances = hideBal;
      await prefs.setBool('asm_hide_balances', hideBal);
    }
    if (negStock != null) {
      preventNegativeStock = negStock;
      await prefs.setBool('asm_prevent_neg_stock', negStock);
    }
    if (tax != null) {
      defaultTaxRate = tax;
      await prefs.setDouble('asm_tax_rate', tax);
    }
    if (salesTarget != null) {
      monthlySalesTarget = salesTarget;
      await prefs.setDouble('asm_sales_target', salesTarget);
    }
    if (footer != null) {
      receiptFooter = footer;
      await prefs.setString('asm_receipt_footer', footer);
    }
    if (prefix != null) {
      invoicePrefix = prefix;
      await prefs.setString('asm_inv_prefix', prefix);
    }
    if (autoLock != null) {
      autoLockMinutes = autoLock;
      await prefs.setInt('asm_autolock_mins', autoLock);
    }
    notifyListeners();
  }

  Future<void> switchContext({int? companyId, int? branchId, int? userId, String? currency}) async {
    final prefs = await SharedPreferences.getInstance();
    if (companyId != null) {
      activeCompanyId = companyId;
      await prefs.setInt('asm_company_id', companyId);
    }
    if (branchId != null) {
      activeBranchId = branchId;
      await prefs.setInt('asm_branch_id', branchId);
    }
    if (userId != null) {
      activeUserId = userId;
      await prefs.setInt('asm_user_id', userId);
    }
    if (currency != null) {
      activeCurrency = currency;
      await prefs.setString('asm_currency', currency);
    }
    play(AsmSoundType.tap);
    await reloadAll();
  }

  Future<void> setPin(String newPin) async {
    final prefs = await SharedPreferences.getInstance();
    pinHash = newPin.isEmpty ? '' : AsmDatabase.hashPin(newPin);
    await prefs.setString('asm_pin_hash', pinHash);
    isLocked = false;
    failedPinAttempts = 0;
    notifyListeners();
  }

  bool verifyPin(String input) {
    if (lockoutUntil != null && DateTime.now().isBefore(lockoutUntil!)) {
      play(AsmSoundType.error);
      return false;
    }
    if (AsmDatabase.hashPin(input) == pinHash) {
      isLocked = false;
      failedPinAttempts = 0;
      lockoutUntil = null;
      play(AsmSoundType.unlock);
      notifyListeners();
      return true;
    } else {
      failedPinAttempts++;
      play(AsmSoundType.error);
      if (failedPinAttempts >= 5) {
        lockoutUntil = DateTime.now().add(const Duration(seconds: 30));
      }
      notifyListeners();
      return false;
    }
  }

  void lockApp() {
    if (pinHash.isNotEmpty || biometricEnabled) {
      isLocked = true;
      play(AsmSoundType.tap);
      notifyListeners();
    }
  }

  Future<void> toggleModule(String key, {bool? enabled, bool? pinned}) async {
    final d = await _db.db;
    final updates = <String, Object?>{};
    if (enabled != null) updates['is_enabled'] = enabled ? 1 : 0;
    if (pinned != null) updates['is_pinned'] = pinned ? 1 : 0;
    if (updates.isNotEmpty) {
      await d.update('modules_registry', updates, where: 'module_key = ?', whereArgs: [key]);
      play(AsmSoundType.tap);
      await reloadAll();
    }
  }

  @override
  void dispose() {
    _offlineTimer?.cancel();
    _connSub?.cancel();
    super.dispose();
  }
}
