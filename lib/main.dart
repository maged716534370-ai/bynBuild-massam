import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'core/theme/asm_theme.dart';
import 'screens/business_ops_screen.dart';
import 'screens/dashboard_screen.dart';
import 'screens/finance_screen.dart';
import 'screens/inventory_screen.dart';
import 'screens/parties_screen.dart';
import 'screens/pos_sales_screen.dart';
import 'screens/purchases_screen.dart';
import 'screens/reports_ai_screen.dart';
import 'screens/system_settings_screen.dart';
import 'state/asm_controller.dart';
import 'widgets/asm_widgets.dart';

void main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final controller = AsmController();
  await controller.init();
  runApp(AsmArabicAccountantApp(controller: controller));
}

class AsmArabicAccountantApp extends StatefulWidget {
  final AsmController controller;
  const AsmArabicAccountantApp({super.key, required this.controller});

  @override
  State<AsmArabicAccountantApp> createState() => _AsmArabicAccountantAppState();
}

class _AsmArabicAccountantAppState extends State<AsmArabicAccountantApp> with WidgetsBindingObserver {
  String _currentRoute = 'dashboard';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    widget.controller.onAppLifecycleChanged(state);
  }

  void _navigate(String route) {
    if (_currentRoute == route) return;
    widget.controller.tap();
    setState(() => _currentRoute = route);
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.controller,
      builder: (context, _) {
        final ctrl = widget.controller;
        final screen = _buildCurrentScreen(ctrl);
        return MaterialApp(
          debugShowCheckedModeBanner: false,
          title: ctrl.s.appTitle,
          locale: Locale(ctrl.isAr ? 'ar' : 'en'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: const [
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          themeMode: ctrl.themeMode,
          theme: AsmTheme.build(
            brightness: Brightness.light,
            preset: ctrl.themePreset,
            surfaceStyle: ctrl.surfaceStyle,
            cornerRadius: ctrl.cornerRadius,
            compactDensity: ctrl.compactDensity,
          ),
          darkTheme: AsmTheme.build(
            brightness: Brightness.dark,
            preset: ctrl.themePreset,
            surfaceStyle: ctrl.surfaceStyle,
            cornerRadius: ctrl.cornerRadius,
            compactDensity: ctrl.compactDensity,
          ),
          builder: (context, child) {
            return MediaQuery(
              data: MediaQuery.of(context).copyWith(
                textScaler: TextScaler.linear(ctrl.fontScale),
              ),
              child: Directionality(
                textDirection: ctrl.isAr ? TextDirection.rtl : TextDirection.ltr,
                child: child ?? const SizedBox.shrink(),
              ),
            );
          },
          home: ctrl.isLocked
              ? AsmPinLockScreen(ctrl: ctrl)
              : AsmAppShell(
                  ctrl: ctrl,
                  currentRoute: _currentRoute,
                  onSelectRoute: _navigate,
                  child: ctrl.animationsEnabled
                      ? AnimatedSwitcher(
                          duration: const Duration(milliseconds: 240),
                          switchInCurve: Curves.easeOutCubic,
                          switchOutCurve: Curves.easeInCubic,
                          child: KeyedSubtree(key: ValueKey(_currentRoute), child: screen),
                        )
                      : screen,
                ),
        );
      },
    );
  }

  Widget _buildCurrentScreen(AsmController ctrl) {
    switch (_currentRoute) {
      case 'dashboard':
        return DashboardScreen(ctrl: ctrl, onNavigate: _navigate);
      case 'pos':
        return PosSalesScreen(ctrl: ctrl);
      case 'purchases':
        return PurchasesScreen(ctrl: ctrl);
      case 'customers':
      case 'parties':
        return PartiesScreen(ctrl: ctrl, partyType: 'customer');
      case 'suppliers':
        return PartiesScreen(ctrl: ctrl, partyType: 'supplier');
      case 'inventory':
        return InventoryScreen(ctrl: ctrl);
      case 'accounting':
        return AccountingScreen(ctrl: ctrl);
      case 'cash_banks':
        return CashBanksScreen(ctrl: ctrl);
      case 'currencies':
        return CurrenciesExpensesScreen(ctrl: ctrl);
      case 'business_ops':
        return BusinessOpsScreen(ctrl: ctrl);
      case 'manufacturing':
        return ManufacturingCrmScreen(ctrl: ctrl);
      case 'reports':
        return ReportsScreen(ctrl: ctrl);
      case 'ai':
        return AsmAiScreen(ctrl: ctrl);
      case 'whatsapp':
        return WhatsappCenterScreen(ctrl: ctrl);
      case 'settings':
        return SettingsModulesScreen(ctrl: ctrl);
      case 'doctor':
        return SystemDoctorScreen(ctrl: ctrl);
      default:
        return DashboardScreen(ctrl: ctrl, onNavigate: _navigate);
    }
  }
}
