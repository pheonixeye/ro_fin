// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'app_localizations.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class AppLocalizationsAr extends AppLocalizations {
  AppLocalizationsAr([String locale = 'ar']) : super(locale);

  @override
  String get appName => 'فهيم افندي';

  @override
  String get appTagline => 'أموالك الشخصية والعملية في مكان واحد خاص.';

  @override
  String get save => 'حفظ';

  @override
  String get cancel => 'إلغاء';

  @override
  String get delete => 'حذف';

  @override
  String get edit => 'تعديل';

  @override
  String get editSpace => 'تعديل المساحة';

  @override
  String get add => 'إضافة';

  @override
  String get addSpace => 'إضافة مساحة';

  @override
  String get done => 'تم';

  @override
  String get next => 'التالي';

  @override
  String get back => 'رجوع';

  @override
  String get skip => 'تخطي';

  @override
  String get close => 'إغلاق';

  @override
  String get confirm => 'تأكيد';

  @override
  String get search => 'بحث';

  @override
  String get clear => 'مسح';

  @override
  String get all => 'الكل';

  @override
  String get none => 'بدون';

  @override
  String get apply => 'تطبيق';

  @override
  String get retry => 'إعادة المحاولة';

  @override
  String get loading => 'جارٍ التحميل…';

  @override
  String get optional => 'اختياري';

  @override
  String get today => 'اليوم';

  @override
  String get yesterday => 'أمس';

  @override
  String get thisMonth => 'هذا الشهر';

  @override
  String get currency => 'العملة';

  @override
  String get total => 'الإجمالي';

  @override
  String get unknown => 'غير معروف';

  @override
  String get custom => 'مخصص';

  @override
  String get dashboard => 'الرئيسية';

  @override
  String get transactions => 'المعاملات';

  @override
  String get reports => 'التقارير';

  @override
  String get settings => 'الإعدادات';

  @override
  String get accounts => 'الحسابات';

  @override
  String get categories => 'الفئات';

  @override
  String get budgets => 'الميزانيات';

  @override
  String get recurring => 'المتكررة';

  @override
  String get backup => 'النسخ الاحتياطي';

  @override
  String get backupAndRestore => 'النسخ والاستعادة';

  @override
  String get about => 'حول';

  @override
  String get onboarding => 'مرحباً';

  @override
  String get income => 'الدخل';

  @override
  String get expenses => 'المصروفات';

  @override
  String get expense => 'مصروف';

  @override
  String get transfer => 'تحويل';

  @override
  String get transfers => 'التحويلات';

  @override
  String get balance => 'الرصيد';

  @override
  String get totalBalance => 'إجمالي الرصيد';

  @override
  String get net => 'الصافي';

  @override
  String get netThisMonth => 'صافي هذا الشهر';

  @override
  String get showAmounts => 'إظهار المبالغ';

  @override
  String get hideAmounts => 'إخفاء المبالغ';

  @override
  String get incomeThisMonth => 'دخل هذا الشهر';

  @override
  String get expensesThisMonth => 'مصروفات هذا الشهر';

  @override
  String get amount => 'المبلغ';

  @override
  String get openingBalance => 'الرصيد الافتتاحي';

  @override
  String get accountBalance => 'رصيد الحساب';

  @override
  String get spent => 'المصروف';

  @override
  String get remaining => 'المتبقي';

  @override
  String get repeatEvery => 'يتكرر كل';

  @override
  String recurringEveryWeeks(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'كل $count أسابيع',
      one: 'كل أسبوع',
    );
    return '$_temp0';
  }

  @override
  String recurringEveryMonths(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'كل $count أشهر',
      one: 'كل شهر',
    );
    return '$_temp0';
  }

  @override
  String recurringEveryYears(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'كل $count سنوات',
      one: 'كل سنة',
    );
    return '$_temp0';
  }

  @override
  String get postNow => 'ترحيل الآن';

  @override
  String get postNowMessage =>
      'ستُضاف المعاملة بتاريخ اليوم وسيتم تقديم موعد الاستحقاق التالي.';

  @override
  String recurringPosted(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تم ترحيل $count معاملات',
      one: 'تم ترحيل معاملة واحدة',
    );
    return '$_temp0';
  }

  @override
  String get overBudget => 'تجاوزت الميزانية';

  @override
  String get budgetProgress => 'تقدم الميزانية';

  @override
  String ofBudget(String spent, String budget) {
    return '$spent من $budget';
  }

  @override
  String get personal => 'شخصي';

  @override
  String get business => 'العمل';

  @override
  String get allSpaces => 'كل المساحات';

  @override
  String get space => 'المساحة';

  @override
  String get spaceKind => 'نوع المساحة';

  @override
  String get spaceKindHint =>
      'اختر ما إذا كانت هذه المساحة لحياتك الشخصية أم لعملك.';

  @override
  String get spaceNameAr => 'اسم المساحة بالعربية';

  @override
  String get spaceNameEn => 'اسم المساحة بالإنجليزية';

  @override
  String get spaceSaved => 'تم حفظ المساحة';

  @override
  String get spaces => 'المساحات';

  @override
  String get spacesHint => 'افصل حياتك الشخصية عن عملك دون خلط الأرقام.';

  @override
  String get addTransaction => 'إضافة معاملة';

  @override
  String get editTransaction => 'تعديل المعاملة';

  @override
  String get transactionDetails => 'تفاصيل المعاملة';

  @override
  String get noTransactions => 'لا توجد معاملات بعد';

  @override
  String get noTransactionsBody => 'أضف أول دخل أو مصروف أو تحويل ليظهر هنا.';

  @override
  String get recentTransactions => 'أحدث المعاملات';

  @override
  String get viewAll => 'عرض الكل';

  @override
  String get searchTransactions => 'ابحث في المعاملات';

  @override
  String get filterByType => 'تصفية حسب النوع';

  @override
  String get allTypes => 'كل الأنواع';

  @override
  String get note => 'ملاحظة';

  @override
  String get noteHint => 'ما سبب هذه المعاملة؟';

  @override
  String get date => 'التاريخ';

  @override
  String get account => 'الحساب';

  @override
  String get fromAccount => 'من حساب';

  @override
  String get toAccount => 'إلى حساب';

  @override
  String get category => 'الفئة';

  @override
  String get selectAccount => 'اختر حساباً';

  @override
  String get selectCategory => 'اختر فئة';

  @override
  String get selectSpace => 'اختر مساحة';

  @override
  String get selectDate => 'اختر تاريخاً';

  @override
  String get saveTransaction => 'حفظ المعاملة';

  @override
  String get deleteTransactionTitle => 'حذف المعاملة؟';

  @override
  String get deleteTransactionMessage =>
      'ستُحذف هذه المعاملة نهائياً. لا يمكن التراجع عن ذلك.';

  @override
  String get transactionSaved => 'تم حفظ المعاملة';

  @override
  String get transactionDeleted => 'تم حذف المعاملة';

  @override
  String get transferHint =>
      'التحويلات تنقل المال بين حساباتك. ليست دخلاً أو مصروفاً — استخدمها لسحب المالك أو نقل النقد.';

  @override
  String get amountHint => '0.00';

  @override
  String get incomeShort => 'دخل';

  @override
  String get expenseShort => 'مصروف';

  @override
  String get transferShort => 'تحويل';

  @override
  String get searchHint => 'ابحث بالملاحظة أو الفئة أو الحساب';

  @override
  String resultsCount(int count) {
    return '$count نتيجة';
  }

  @override
  String transactionsCount(int count) {
    return '$count معاملة';
  }

  @override
  String get noResults => 'لا توجد نتائج';

  @override
  String get noResultsBody => 'جرّب بحثاً آخر أو امسح عوامل التصفية.';

  @override
  String get addAccount => 'إضافة حساب';

  @override
  String get editAccount => 'تعديل الحساب';

  @override
  String get accountNameAr => 'الاسم بالعربية';

  @override
  String get accountNameEn => 'الاسم بالإنجليزية';

  @override
  String get accountType => 'نوع الحساب';

  @override
  String get accountTypeCash => 'نقدي';

  @override
  String get accountTypeBank => 'بنكي';

  @override
  String get accountTypeCard => 'بطاقة';

  @override
  String get accountTypeWallet => 'محفظة';

  @override
  String get accountTypeOther => 'أخرى';

  @override
  String get accountColor => 'اللون';

  @override
  String get accountIcon => 'الأيقونة';

  @override
  String get archiveAccount => 'أرشفة الحساب';

  @override
  String get archiveAccountMessage =>
      'تبقى الحسابات المؤرشفة في سجلك لكنها تختفي من المعاملات الجديدة.';

  @override
  String get archived => 'مؤرشف';

  @override
  String get active => 'نشط';

  @override
  String get noAccounts => 'لا توجد حسابات بعد';

  @override
  String get noAccountsBody =>
      'أضف صندوقاً نقدياً أو حساباً بنكياً أو محفظة لتبدأ متابعة الأرصدة.';

  @override
  String get accountSaved => 'تم حفظ الحساب';

  @override
  String get accountDeleted => 'تم حذف الحساب';

  @override
  String get deleteAccountTitle => 'حذف الحساب؟';

  @override
  String get deleteAccountMessage =>
      'ستحتفظ المعاملات المرتبطة بهذا الحساب بسجلها لكنها لن تعرض حساباً. لا يمكن التراجع عن ذلك.';

  @override
  String get defaultAccount => 'الحساب الافتراضي';

  @override
  String get addCategory => 'إضافة فئة';

  @override
  String get editCategory => 'تعديل الفئة';

  @override
  String get categoryNameAr => 'الاسم بالعربية';

  @override
  String get categoryNameEn => 'الاسم بالإنجليزية';

  @override
  String get categoryKind => 'النوع';

  @override
  String get categoryScope => 'تنطبق على';

  @override
  String get scopePersonal => 'شخصي فقط';

  @override
  String get scopeBusiness => 'العمل فقط';

  @override
  String get scopeBoth => 'كلتا المساحتين';

  @override
  String get noCategories => 'لا توجد فئات بعد';

  @override
  String get noCategoriesBody => 'أضف فئة لتصبح معاملاتك أوضح.';

  @override
  String get categorySaved => 'تم حفظ الفئة';

  @override
  String get categoryDeleted => 'تم حذف الفئة';

  @override
  String get deleteCategoryTitle => 'حذف الفئة؟';

  @override
  String get deleteCategoryMessage =>
      'ستحتفظ المعاملات في هذه الفئة بسجلها لكنها ستظهر بدون فئة. لا يمكن التراجع عن ذلك.';

  @override
  String get systemCategory => 'فئة مدمجة';

  @override
  String get systemCategoryHint =>
      'لا يمكن حذف الفئات المدمجة، لكن يمكنك تعديل أسمائها.';

  @override
  String get customCategory => 'فئة مخصصة';

  @override
  String get monthlyBudgets => 'الميزانيات الشهرية';

  @override
  String get addBudget => 'إضافة ميزانية';

  @override
  String get editBudget => 'تعديل الميزانية';

  @override
  String get overallBudget => 'ميزانية إجمالية';

  @override
  String get categoryBudget => 'ميزانية فئة';

  @override
  String get noBudgets => 'لا توجد ميزانيات لهذا الشهر';

  @override
  String get noBudgetsBody => 'حدد سقفاً شهرياً للحفاظ على إنفاقك تحت السيطرة.';

  @override
  String get budgetAmount => 'مبلغ الميزانية';

  @override
  String get budgetSaved => 'تم حفظ الميزانية';

  @override
  String get budgetDeleted => 'تم حذف الميزانية';

  @override
  String get deleteBudgetTitle => 'حذف الميزانية؟';

  @override
  String get deleteBudgetMessage =>
      'سجل الإنفاق لن يتأثر. لا يمكن التراجع عن ذلك.';

  @override
  String budgetFor(String month) {
    return 'ميزانية $month';
  }

  @override
  String get selectMonth => 'اختر الشهر';

  @override
  String get monthlyBudgetHint =>
      'تتجدد الميزانيات كل شهر. يمكنك وضع سقف إجمالي أو سقوف لكل فئة.';

  @override
  String get budgetAlreadyExists =>
      'توجد ميزانية بالفعل لهذه المساحة وهذا الشهر وهذه الفئة.';

  @override
  String budgetsForSpace(String space) {
    return 'ميزانيات $space';
  }

  @override
  String get recurringRules => 'القواعد المتكررة';

  @override
  String get addRecurring => 'إضافة قاعدة متكررة';

  @override
  String get editRecurring => 'تعديل القاعدة المتكررة';

  @override
  String get noRecurring => 'لا توجد قواعد متكررة';

  @override
  String get noRecurringBody =>
      'أضف الإيجار أو الرواتب أو الاشتراكات مرة واحدة وسيسجلها فهيم افندي تلقائياً.';

  @override
  String get frequency => 'التكرار';

  @override
  String get weekly => 'أسبوعياً';

  @override
  String get monthly => 'شهرياً';

  @override
  String get yearly => 'سنوياً';

  @override
  String get interval => 'كل';

  @override
  String get dayOfMonth => 'يوم الشهر';

  @override
  String get nextDue => 'الاستحقاق القادم';

  @override
  String get startDate => 'تاريخ البداية';

  @override
  String get endDate => 'تاريخ النهاية';

  @override
  String get autoPost => 'تسجيل تلقائي';

  @override
  String get autoPostHint =>
      'يسجل فهيم افندي المعاملة عند استحقاقها. يمكنك إيقاف ذلك وتسجيلها يدوياً.';

  @override
  String get paused => 'متوقفة';

  @override
  String get recurringSaved => 'تم حفظ القاعدة المتكررة';

  @override
  String get recurringDeleted => 'تم حذف القاعدة المتكررة';

  @override
  String get deleteRecurringTitle => 'حذف القاعدة المتكررة؟';

  @override
  String get deleteRecurringMessage =>
      'لن تُسجل المعاملات المستقبلية. تبقى المعاملات السابقة. لا يمكن التراجع عن ذلك.';

  @override
  String get dueToday => 'مستحقة اليوم';

  @override
  String get upcoming => 'القادمة';

  @override
  String get reportsOverview => 'نظرة عامة على التقارير';

  @override
  String get sixMonthTrend => 'آخر 6 أشهر';

  @override
  String get spendingByCategory => 'الإنفاق حسب الفئة';

  @override
  String get incomeByCategory => 'الدخل حسب الفئة';

  @override
  String get topCategories => 'أعلى الفئات';

  @override
  String get noReportData => 'لا توجد بيانات بعد';

  @override
  String get noReportDataBody => 'أضف بعض المعاملات لهذا الشهر لعرض تقريرك.';

  @override
  String get totalIncome => 'إجمالي الدخل';

  @override
  String get totalExpenses => 'إجمالي المصروفات';

  @override
  String get netResult => 'النتيجة الصافية';

  @override
  String reportFor(String month) {
    return 'تقرير $month';
  }

  @override
  String get exportCsv => 'تصدير CSV';

  @override
  String get exportCsvHint => 'نزّل جدولاً بكل المعاملات للمحاسبة أو التحليل.';

  @override
  String get csvExported => 'تم تصدير CSV';

  @override
  String get csvExportFailed => 'تعذر تصدير CSV';

  @override
  String get appearance => 'المظهر';

  @override
  String get language => 'اللغة';

  @override
  String get theme => 'السمة';

  @override
  String get themeSystem => 'النظام';

  @override
  String get themeLight => 'فاتح';

  @override
  String get themeDark => 'داكن';

  @override
  String get arabic => 'العربية';

  @override
  String get english => 'English';

  @override
  String get currencyLabel => 'العملة الأساسية';

  @override
  String get currencyHint =>
      'تُستخدم للإجماليات والميزانيات والحسابات الجديدة.';

  @override
  String get security => 'الأمان';

  @override
  String get appLock => 'قفل التطبيق';

  @override
  String get appLockHint =>
      'اطلب رمز جهازك أو نمطه أو بصمتك عند فتح فهيم افندي.';

  @override
  String get autoLock => 'القفل التلقائي';

  @override
  String get lockImmediately => 'فوراً';

  @override
  String get lockAfter30s => 'بعد 30 ثانية';

  @override
  String get lockAfter1m => 'بعد دقيقة';

  @override
  String get lockAfter5m => 'بعد 5 دقائق';

  @override
  String get lockNow => 'اقفل الآن';

  @override
  String get hideInRecents => 'إخفاء في مبدل التطبيقات';

  @override
  String get hideInRecentsHint =>
      'يخفي فهيم افندي في التطبيقات الحديثة ويمنع لقطات الشاشة. يمكنك أخذ نسخ احتياطية يدوياً.';

  @override
  String get deviceAuthUnavailable => 'قفل الجهاز غير متاح';

  @override
  String get deviceAuthUnavailableHint =>
      'اضبط رمزاً أو نمطاً أو قفلاً حيوياً على جهازك لاستخدام قفل التطبيق.';

  @override
  String get data => 'البيانات';

  @override
  String get manageAccounts => 'الحسابات';

  @override
  String get manageCategories => 'الفئات';

  @override
  String get manageBudgets => 'الميزانيات';

  @override
  String get manageRecurring => 'المتكررة';

  @override
  String get backupRestore => 'النسخ الاحتياطي والاستعادة';

  @override
  String get backupRestoreHint => 'صدّر نسخة خاصة من كل بياناتك أو استعد نسخة.';

  @override
  String get resetData => 'مسح كل البيانات';

  @override
  String get resetDataTitle => 'مسح كل البيانات؟';

  @override
  String get resetDataMessage =>
      'سيتم حذف كل حساب ومعاملة وميزانية وإعداد من هذا الجهاز. لا يمكن التراجع عن ذلك.';

  @override
  String get resetDataConfirm => 'مسح';

  @override
  String get dataReset => 'تم مسح كل البيانات';

  @override
  String get aboutApp => 'حول فهيم افندي';

  @override
  String version(String version) {
    return 'الإصدار $version';
  }

  @override
  String get privacy => 'الخصوصية';

  @override
  String get privacyHint =>
      'يعمل فهيم افندي دون اتصال بالكامل. تبقى بياناتك على هذا الجهاز ومشفرة. لا حساب، لا سحابة، لا تتبع.';

  @override
  String get madeWith => 'صُنع للوظيفة والعمل.';

  @override
  String get settingsSaved => 'تم الحفظ';

  @override
  String get onboardingTitle => 'مكان واحد خاص لكل أموالك';

  @override
  String get onboardingSubtitle =>
      'تابع راتبك وعملك دون خلط بينهما — ودون إرسال بياناتك إلى أي مكان.';

  @override
  String get onboardingFeaturePrivateTitle => 'يعمل دون اتصال';

  @override
  String get onboardingFeaturePrivateBody =>
      'كل شيء محفوظ على جهازك في قاعدة بيانات مشفرة. لا حاجة لحساب سحابي.';

  @override
  String get onboardingFeatureSpacesTitle => 'الشخصي والعمل معاً';

  @override
  String get onboardingFeatureSpacesBody =>
      'احتفظ بدفاتر منفصلة وحسابات مشتركة وتقارير واضحة لكل جانب من حياتك.';

  @override
  String get onboardingFeatureSecureTitle => 'محمي بقفل جهازك';

  @override
  String get onboardingFeatureSecureBody =>
      'افتح فهيم افندي ببصمتك أو وجهك أو رمز جهازك. لا شيء آخر لتتذكره.';

  @override
  String get onboardingPreferencesTitle => 'اجعله على ذوقك';

  @override
  String get onboardingPreferencesBody =>
      'اختر شكل فهيم افندي ولغته. يمكنك تغيير كل ذلك لاحقاً من الإعدادات.';

  @override
  String get onboardingLanguage => 'اللغة';

  @override
  String get onboardingCurrency => 'العملة';

  @override
  String get onboardingTheme => 'السمة';

  @override
  String get getStarted => 'ابدأ الآن';

  @override
  String get onboardingNote =>
      'لا تغادر بياناتك هذا الجهاز إلا إذا صدّرت نسخة احتياطية.';

  @override
  String get onboardingWelcome => 'مرحباً بك في فهيم افندي';

  @override
  String onboardingStepOf(int current, int total) {
    return 'الخطوة $current من $total';
  }

  @override
  String get onboardingContinue => 'متابعة';

  @override
  String get onboardingLockTitle => 'احمِ فهيم افندي';

  @override
  String get onboardingLockBody =>
      'استخدم قفل جهازك للحفاظ على خصوصية أموالك. يمكنك إيقاف ذلك لاحقاً.';

  @override
  String get enableAppLock => 'تفعيل قفل التطبيق';

  @override
  String get notNow => 'ليس الآن';

  @override
  String get onboardingDone => 'كل شيء جاهز';

  @override
  String get lockTitle => 'فهيم افندي مقفل';

  @override
  String get lockSubtitle => 'افتح القفل برمز جهازك أو نمطه أو بصمتك.';

  @override
  String get unlock => 'فتح القفل';

  @override
  String get unlocking => 'جارٍ فتح القفل…';

  @override
  String get unlockPrompt => 'افتح قفل فهيم افندي للمتابعة';

  @override
  String get lockError => 'تعذر فتح القفل. حاول مرة أخرى.';

  @override
  String get lockUnavailable => 'قفل الجهاز غير متاح على هذا الجهاز.';

  @override
  String get tryAgain => 'إعادة المحاولة';

  @override
  String get appLocked => 'فهيم افندي مقفل';

  @override
  String get exportBackup => 'تصدير نسخة احتياطية';

  @override
  String get exportBackupHint =>
      'احفظ نسخة كاملة من بياناتك. احتفظ بها في مكان آمن.';

  @override
  String get importBackup => 'استيراد نسخة احتياطية';

  @override
  String get importBackupHint =>
      'استعد من ملف نسخة فهيم افندي. سيستبدل كل شيء على هذا الجهاز.';

  @override
  String get encryptBackup => 'تشفير بكلمة مرور';

  @override
  String get backupPassword => 'كلمة مرور النسخة';

  @override
  String get backupPasswordTooShort => 'استخدم 8 أحرف على الأقل.';

  @override
  String get backupPasswordHint =>
      'استخدم 8 أحرف على الأقل. ستحتاجها للاستعادة.';

  @override
  String get backupPasswordConfirm => 'تأكيد كلمة المرور';

  @override
  String get pageNotFound => 'الصفحة غير موجودة';

  @override
  String get passwordsDoNotMatch => 'كلمتا المرور غير متطابقتين';

  @override
  String get exportWithoutPassword => 'تصدير بدون كلمة مرور';

  @override
  String get backupExported => 'تم تصدير النسخة الاحتياطية';

  @override
  String get backupExportFailed => 'تعذر تصدير النسخة الاحتياطية';

  @override
  String get restoreTitle => 'استعادة النسخة الاحتياطية؟';

  @override
  String get restoreMessage =>
      'سيستبدل هذا كل الحسابات والمعاملات والميزانيات والإعدادات على هذا الجهاز.';

  @override
  String get restorePasswordPrompt =>
      'أدخل كلمة المرور المستخدمة عند إنشاء هذه النسخة.';

  @override
  String get restoreSuccess => 'تمت استعادة النسخة الاحتياطية';

  @override
  String get restoreFailed => 'تعذر استعادة النسخة الاحتياطية';

  @override
  String get invalidBackup => 'هذا الملف ليس نسخة فهيم افندي صالحة.';

  @override
  String get wrongPassword => 'كلمة مرور خاطئة أو نسخة تالفة.';

  @override
  String get passwordRequired => 'أدخل كلمة مرور النسخة الاحتياطية.';

  @override
  String get lastBackup => 'آخر نسخة احتياطية';

  @override
  String get neverBackedUp => 'أبداً';

  @override
  String get shareBackup => 'مشاركة النسخة';

  @override
  String get includeEverything =>
      'تشمل الحسابات والمعاملات والفئات والميزانيات والقواعد المتكررة والإعدادات.';

  @override
  String get backupWarning =>
      'النسخة غير مشفرة ما لم تضع كلمة مرور. احفظها بأمان.';

  @override
  String get export => 'تصدير';

  @override
  String get import => 'استيراد';

  @override
  String get saving => 'جارٍ الحفظ…';

  @override
  String savedTo(String path) {
    return 'تم الحفظ في $path';
  }

  @override
  String get chooseFile => 'اختر ملفاً';

  @override
  String get backupFileType => 'نسخة فهيم افندي';

  @override
  String get requiredField => 'هذا الحقل مطلوب';

  @override
  String get invalidAmount => 'أدخل مبلغاً صالحاً';

  @override
  String get amountMustBePositive => 'يجب أن يكون المبلغ أكبر من صفر';

  @override
  String get selectDifferentAccounts => 'اختر حسابين مختلفين';

  @override
  String get nameRequired => 'أدخل اسماً بلغة واحدة على الأقل';

  @override
  String get deleteCannotUndo => 'لا يمكن التراجع عن ذلك.';

  @override
  String get goodMorning => 'صباح الخير';

  @override
  String get goodAfternoon => 'مساء الخير';

  @override
  String get goodEvening => 'مساء الخير';

  @override
  String get overview => 'نظرة عامة';

  @override
  String get monthlyOverview => 'ملخص الشهر';

  @override
  String get seeAll => 'عرض الكل';

  @override
  String get unknownCategory => 'بدون فئة';

  @override
  String get noSpace => 'بدون مساحة';

  @override
  String get allTransactions => 'كل المعاملات';

  @override
  String get summary => 'الملخص';

  @override
  String get last3Months => 'آخر 3 أشهر';

  @override
  String get last6Months => 'آخر 6 أشهر';

  @override
  String get month => 'الشهر';

  @override
  String get ownerDrawHint => 'سحب المالك تحويل وليس مصروفاً.';

  @override
  String get unlockWithDevice => 'افتح بقفل الجهاز';

  @override
  String get backToDashboard => 'العودة للرئيسية';

  @override
  String get archiveSpace => 'أرشفة المساحة';

  @override
  String get unarchiveSpace => 'استعادة المساحة';

  @override
  String get spaceArchived => 'تمت أرشفة المساحة';

  @override
  String get spaceRestored => 'تمت استعادة المساحة';

  @override
  String get deleteSpaceTitle => 'حذف المساحة؟';

  @override
  String get deleteSpaceMessage =>
      'ستُحذف المساحة. ستحتفظ المعاملات والميزانيات والقواعد المتكررة داخلها بسجلها لكنها لن تنتمي إلى مساحة. فكّر في الأرشفة بدلاً من ذلك.';

  @override
  String get spaceDeleted => 'تم حذف المساحة';

  @override
  String get spaceInUseTitle => 'المساحة قيد الاستخدام';

  @override
  String spaceInUseMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count سجلات تستخدم هذه المساحة. أرشفها بدلاً من ذلك للحفاظ على سجلك.',
      one: 'سجل واحد يستخدم هذه المساحة. أرشفها بدلاً من ذلك للحفاظ على سجلك.',
    );
    return '$_temp0';
  }

  @override
  String get lastSpaceRequired => 'يجب الإبقاء على مساحة نشطة واحدة على الأقل.';

  @override
  String get spaceSystemProtected =>
      'يمكن أرشفة المساحات المدمجة لكن لا يمكن حذفها.';

  @override
  String get archiveCategory => 'أرشفة الفئة';

  @override
  String get unarchiveCategory => 'استعادة الفئة';

  @override
  String get categoryArchived => 'تمت أرشفة الفئة';

  @override
  String get categoryRestored => 'تمت استعادة الفئة';

  @override
  String get deleteCategoryInUseTitle => 'الفئة قيد الاستخدام';

  @override
  String deleteCategoryInUseMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count سجلات تستخدم هذه الفئة. أرشفها بدلاً من ذلك ليبقى سجلك مصنفاً.',
      one: 'سجل واحد يستخدم هذه الفئة. أرشفها بدلاً من ذلك ليبقى سجلك مصنفاً.',
    );
    return '$_temp0';
  }

  @override
  String get accountArchived => 'تمت أرشفة الحساب';

  @override
  String get deleteAccountInUseTitle => 'الحساب قيد الاستخدام';

  @override
  String deleteAccountInUseMessage(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other:
          '$count سجلات تستخدم هذا الحساب. أرشفه بدلاً من ذلك للحفاظ على سجلك.',
      one: 'سجل واحد يستخدم هذا الحساب. أرشفه بدلاً من ذلك للحفاظ على سجلك.',
    );
    return '$_temp0';
  }

  @override
  String get licenses => 'تراخيص المصادر المفتوحة';

  @override
  String get assistant => 'المساعد';

  @override
  String get assistantTitle => 'المساعد الذكي المحلي';

  @override
  String get assistantOfflineBadge => 'محلي ١٠٠٪';

  @override
  String get assistantSubtitle =>
      'تحدث أو اكتب أوامر لإضافة أو حذف أو حساب أو استخراج تقارير لمعاملاتك — بالكامل على جهازك.';

  @override
  String get assistantInputHint => 'اسأل أو قل أمراً مالياً…';

  @override
  String get assistantSend => 'إرسال';

  @override
  String get assistantMicStart => 'أمر صوتي';

  @override
  String get assistantMicStop => 'إيقاف وتحويل';

  @override
  String get assistantListening => 'جارٍ الاستماع… اضغط للإيقاف';

  @override
  String get assistantTranscribing => 'جارٍ التحويل محلياً…';

  @override
  String get assistantVoiceReady => 'الصوت المحلي جاهز';

  @override
  String get assistantVoiceNotSet => 'نموذج الصوت غير مرفق';

  @override
  String get assistantVoiceSetupHint =>
      'أرفق نموذج تعرف صوتي محلي (Whisper/ONNX) من ذاكرة الجهاز لاستخدام الأوامر الصوتية، أو اكتب أدناه في أي وقت.';

  @override
  String get assistantSetupVoice => 'إعداد الصوت والذكاء';

  @override
  String get assistantClearChat => 'مسح المحادثة';

  @override
  String get assistantExamplesTitle => 'جرّب أن تقول أو تكتب';

  @override
  String get assistantConfirmSave => 'تأكيد وحفظ';

  @override
  String get assistantEditForm => 'تعديل في النموذج';

  @override
  String get assistantSavedConfirmed => 'تم الحفظ في المعاملات';

  @override
  String get assistantUndo => 'تراجع';

  @override
  String get assistantUndone => 'تم التراجع';

  @override
  String get assistantCancelled => 'تم الإلغاء';

  @override
  String get assistantDeleteSelected => 'حذف المحدد';

  @override
  String assistantDeletedConfirmed(int count) {
    String _temp0 = intl.Intl.pluralLogic(
      count,
      locale: localeName,
      other: 'تم حذف $count معاملات',
      one: 'تم حذف معاملة واحدة',
    );
    return '$_temp0';
  }

  @override
  String get assistantRestored => 'تمت استعادة المعاملات المحذوفة';

  @override
  String get assistantNoMatches => 'لم يتم العثور على معاملات مطابقة.';

  @override
  String get assistantBreakdown => 'التفصيل';

  @override
  String get assistantMatchingTransactions => 'المعاملات المطابقة';

  @override
  String get assistantBySpace => 'الشخصي مقابل العمل';

  @override
  String get assistantSavingsMargin => 'نسبة الادخار';

  @override
  String get assistantShareReport => 'مشاركة الملخص';

  @override
  String get assistantReportShared => 'تم تصدير ملخص التقرير';

  @override
  String get assistantCountLabel => 'العدد';

  @override
  String get assistantAverageLabel => 'المتوسط';

  @override
  String get assistantMaxLabel => 'الأعلى';

  @override
  String get assistantMinLabel => 'الأقل';

  @override
  String get assistantSettingsTitle => 'الذكاء المحلي ونماذج الصوت';

  @override
  String get assistantEngineMode => 'محرك الفهم المالي';

  @override
  String get assistantEngineBuiltIn => 'محرك الفهم المالي المدمج';

  @override
  String get assistantEngineBuiltInHint =>
      'تحليل فوري ودقيق للعربية والإنجليزية دون ملفات إضافية.';

  @override
  String get assistantEngineHybrid => 'هجين (محرك مدمج + نموذج محلي)';

  @override
  String get assistantEngineHybridHint =>
      'يستخدم المحلل المدمج للتواريخ والفلاتر ويستعين بنموذج GGUF محلي للاستعلامات والتقارير والأوامر المعقدة.';

  @override
  String get assistantSttSection => 'التعرف الصوتي دون اتصال';

  @override
  String get assistantSttModelType => 'صيغة نموذج الصوت';

  @override
  String get assistantSttLanguage => 'لغة الصوت';

  @override
  String get assistantLangAuto => 'تلقائي (عربي / إنجليزي)';

  @override
  String get assistantSttAccuracyHint =>
      'نصيحة: اختر العربية أو الإنجليزية صراحةً. Whisper Small أدق للعربية، وTinyASR أصغر بكثير وأسرع على الهواتف محدودة الذاكرة.';

  @override
  String get assistantImportFolder => 'اختر مجلد النموذج';

  @override
  String get assistantImportWhisper => 'اختر ملفات نموذج الصوت المنزّلة';

  @override
  String get assistantImportSingle => 'اختر نموذج ONNX + tokens';

  @override
  String get assistantImportSttHint =>
      'اختر ملفات النموذج المنزّلة معاً (Whisper: encoder وdecoder وtokens؛ SenseVoice: model وtokens؛ TinyASR: ملف .tzf.gz).';

  @override
  String get assistantImportLlmHint =>
      'نزّل ملف .gguf من المتصفح ثم أرفقه هنا.';

  @override
  String get assistantModelDownloadsTitle => 'تنزيل النماذج';

  @override
  String get assistantModelDownloadsHint =>
      'تُفتح الروابط في المتصفح؛ تطبيق فهيم افندي لا يملك اتصالاً بالإنترنت. نزّل ملفات النموذج ثم استوردها هنا.';

  @override
  String get assistantModelOpenPage => 'صفحة التنزيل';

  @override
  String get assistantModelOpenFailed => 'تعذر فتح صفحة التنزيل.';

  @override
  String get assistantModelRecommended => 'موصى به';

  @override
  String assistantModelFiles(String files) {
    return 'الملفات: $files';
  }

  @override
  String get floatingAssistantSection => 'زر المساعد العائم';

  @override
  String get floatingAssistantToggleHint =>
      'إظهار زر ميكروفون متحرك فوق التطبيقات الأخرى. اضغط عليه للتحدث دون فتح فهيم افندي أو فتح قفله.';

  @override
  String get floatingAssistantPermissionDenied =>
      'يلزم إذن العرض فوق التطبيقات الأخرى لإظهار الزر العائم.';

  @override
  String get floatingAssistantEnableFailed => 'تعذر تشغيل الزر العائم.';

  @override
  String get floatingAssistantNeedModel =>
      'أضف نموذج تعرف صوتي أولاً ثم فعّل الزر العائم.';

  @override
  String get quickAssistantTitle => 'المساعد السريع';

  @override
  String get quickAssistantListeningHint =>
      'تحدث بأمرك ثم اضغط إيقاف وتحويل النص.';

  @override
  String get quickAssistantSpeakAgain => 'تحدث مرة أخرى';

  @override
  String get quickAssistantNeedModel =>
      'أضف نموذج صوت من إعدادات فهيم افندي قبل استخدام المساعد السريع.';

  @override
  String get assistantClearModel => 'إزالة نموذج الصوت';

  @override
  String get assistantModelImported => 'تم تحميل نموذج الصوت المحلي';

  @override
  String get assistantModelImportFailed =>
      'تعذر العثور على ملفات نموذج صوتي صالحة (ONNX + tokens.txt أو TinyASR ‏.tzf / .tzf.gz)';

  @override
  String get assistantLlmSection => 'نموذج لغة محلي اختياري';

  @override
  String get assistantPickLlmFile => 'إرفاق نموذج محلي (.gguf)';

  @override
  String get assistantLlmAttached => 'تم إرفاق ملف نموذج محلي';

  @override
  String get assistantLlmNotAttached =>
      'لا يوجد نموذج محلي مرفق (يعمل بالمحرك المدمج)';

  @override
  String get assistantEngineLocalLlm => 'نموذج محلي';

  @override
  String get assistantEngineBuiltInNlu => 'المحرك المدمج';

  @override
  String get assistantLlmStatusReady =>
      'جاهز — الاستعلامات والتقارير والأوامر المعقدة تستخدم هذا النموذج.';

  @override
  String get assistantLlmStatusDisabledByBuild =>
      'محرك النموذج المحلي معطّل في هذا الإصدار.';

  @override
  String get assistantLlmStatusUnsupported =>
      'النموذج المحلي غير مدعوم على هذا الجهاز.';

  @override
  String get assistantLlmStatusMissing =>
      'ملف النموذج غير موجود؛ أرفق ملف GGUF مرة أخرى.';

  @override
  String assistantLlmLastRun(
    String prompt,
    String completion,
    String tps,
    String rss,
  ) {
    return 'آخر تشغيل: $prompt رمز إدخال، $completion رمز إخراج، $tps رمز/ث، الذاكرة $rss م.ب';
  }

  @override
  String assistantLlmLastError(String error) {
    return 'فشل آخر تشغيل: $error';
  }

  @override
  String get assistantPeriodComparison => 'مقارنة الفترات';

  @override
  String get assistantChange => 'التغير';

  @override
  String get assistantPreviousPeriod => 'الفترة السابقة';

  @override
  String get assistantTinyAsrLanguageHint =>
      'يتعرف TinyASR على لغة واحدة لكل نموذج. استورد ملف العربية للعربية أو ملف الإنجليزية للإنجليزية، واختر اللغة المطابقة صراحةً؛ ملف VAD مضمّن.';

  @override
  String get assistantPeriodBreakdown => 'تفصيل الفترة';

  @override
  String get assistantLlmStatusInvalidModel =>
      'ملف النموذج ليس ملف GGUF صالحاً؛ أرفق ملف GGUF صحيحاً.';

  @override
  String get assistantLlmStatusLowMemory =>
      'الذاكرة المتاحة غير كافية لهذا النموذج؛ سيتم استخدام المحرك المدمج. أغلق تطبيقات أخرى أو أرفق نموذجاً أصغر.';

  @override
  String get assistantLlmStatusStorage =>
      'المساحة الحرة غير كافية لهذا النموذج؛ وفّر مساحة أو أرفق نموذجاً أصغر.';

  @override
  String get assistantLlmInvalidFile => 'الملف المختار ليس ملف GGUF صالحاً.';

  @override
  String get assistantResourcesTitle => 'استهلاك الجهاز';

  @override
  String get assistantResourcesActive => 'نشط';

  @override
  String get assistantResourcesIdle => 'خامل';

  @override
  String get assistantResourcesCpu => 'المعالج';

  @override
  String get assistantResourcesRam => 'الذاكرة';

  @override
  String get assistantResourcesGpu => 'كرت الرسوم';

  @override
  String get assistantResourcesPeak => 'الأقصى';

  @override
  String get assistantResourcesSystem => 'النظام';

  @override
  String get assistantResourcesAvailable => 'متاح';

  @override
  String get assistantResourcesGpuCpuOnly => 'المعالج فقط';

  @override
  String assistantResourcesGpuLayers(String layers) {
    return '$layers طبقات';
  }

  @override
  String assistantResourcesLlmLast(String tps, String rss) {
    return 'آخر تشغيل للنموذج: $tps رمز/ث · الذاكرة القصوى $rss م.ب';
  }

  @override
  String get assistantLlmFallbackNlu =>
      'النموذج المحلي غير متاح — يتم استخدام المحرك المدمج. اضغط لمراجعة الإعدادات.';

  @override
  String get assistantMicPermissionDenied =>
      'يلزم إذن الميكروفون لاستخدام الأوامر الصوتية.';

  @override
  String get assistantRecordingTooShort =>
      'التسجيل قصير جداً. تحدث لفترة أطول قليلاً.';

  @override
  String get assistantNoSpeechDetected =>
      'لم يتم التعرف على كلام. حاول التحدث بوضوح أو الكتابة.';

  @override
  String assistantSttError(String details) {
    return 'خطأ الصوت المحلي: $details';
  }

  @override
  String get assistantSettingsTile => 'الذكاء المحلي والصوت';

  @override
  String get assistantSettingsTileHint =>
      'إعداد نماذج الصوت المحلية ومحرك الذكاء الاصطناعي.';

  @override
  String get assistantInvalidDraftAmount =>
      'أدخل مبلغاً موجباً صالحاً قبل الحفظ.';
}
