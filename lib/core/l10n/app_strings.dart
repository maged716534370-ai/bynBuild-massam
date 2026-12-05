class AppStrings {
  final bool isAr;
  const AppStrings(this.isAr);

  String t(String ar, String en) => isAr ? ar : en;

  String get appTitle => t('ASM المحاسب العربي', 'ASM Arabic Accountant');
  String get appSubtitle => t(
      'عملاق التجارة وإدارة الأعمال — ASM OS',
      'Commerce & Business OS — ASM 2026');

  // Navigation Groups
  String get home => t('الرئيسية', 'Home');
  String get quickOps => t('العمليات السريعة', 'Quick Actions');
  String get management => t('الإدارة', 'Management');
  String get finance => t('المالية', 'Finance');
  String get commerce => t('التجارة', 'Commerce');
  String get inventoryNav => t('المخزون', 'Inventory');
  String get business => t('الأعمال', 'Business');
  String get advancedOps => t('العمليات المتقدمة', 'Advanced Ops');
  String get communication => t('التواصل', 'Communication');
  String get system => t('النظام', 'System');
  String get developer => t('المطور', 'Developer');

  // Common labels
  String get save => t('حفظ', 'Save');
  String get cancel => t('إلغاء', 'Cancel');
  String get confirm => t('تأكيد', 'Confirm');
  String get edit => t('تعديل', 'Edit');
  String get delete => t('حذف', 'Delete');
  String get search => t('بحث', 'Search');
  String get add => t('إضافة', 'Add');
  String get close => t('إغلاق', 'Close');
  String get printPdf => t('طباعة / PDF', 'Print / PDF');
  String get share => t('مشاركة', 'Share');
  String get offlineBanner => t(
      'أنت تعمل بدون إنترنت — يتم حفظ العمليات في طابور المزامنة',
      'Offline Mode — Operations are saved to Sync Queue');
  String get noData => t('لا توجد بيانات بعد', 'No records yet');
  String get hiddenAmount => '••••••';
}
