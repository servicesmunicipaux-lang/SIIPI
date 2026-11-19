// ignore: unused_import
import 'package:intl/intl.dart' as intl;

import 'textes.dart';

// ignore_for_file: type=lint

/// The translations for Arabic (`ar`).
class TextesAr extends Textes {
  TextesAr([String locale = 'ar']) : super(locale);

  @override
  String get titreApplication => 'SIIPI ميداني';

  @override
  String get connexionTitre => 'تسجيل الدخول';

  @override
  String get connexionExplication =>
      'سجّل الدخول مرة واحدة مع اتصال بالشبكة. يمكنك بعد ذلك الجمع دون شبكة لمدة 7 أيام بعد آخر مزامنة.';

  @override
  String get adresseServeur => 'عنوان SIIPI';

  @override
  String get identifiant => 'المعرّف';

  @override
  String get motDePasse => 'كلمة المرور';

  @override
  String get seConnecter => 'دخول';

  @override
  String get connexionEnCours => 'جارٍ الدخول…';

  @override
  String erreurReseau(String detail) {
    return 'الشبكة غير متاحة: $detail';
  }

  @override
  String erreurConnexion(String detail) {
    return 'تم رفض الدخول: $detail';
  }

  @override
  String get accueilFormulaires => 'الاستمارات';

  @override
  String get accueilCollectes => 'عمليات الجمع على هذا الهاتف';

  @override
  String get aucunFormulaire =>
      'لا توجد استمارة على هذا الهاتف. قم بالمزامنة مع اتصال بالشبكة.';

  @override
  String get aucuneCollecte => 'لا توجد عملية جمع على هذا الهاتف.';

  @override
  String get synchroniser => 'مزامنة';

  @override
  String get synchroEnCours => 'جارٍ المزامنة…';

  @override
  String synchroFaite(int formulaires, int listes) {
    return 'تمت المزامنة: تحديث $formulaires استمارة و$listes قائمة.';
  }

  @override
  String derniereSynchro(String date) {
    return 'آخر مزامنة: $date';
  }

  @override
  String get jamaisSynchronise => 'لم تتم أي مزامنة';

  @override
  String get saisieBloquee =>
      'مرّت أكثر من 7 أيام دون مزامنة: قم بالمزامنة قبل عملية جمع جديدة. عملياتك الجارية تبقى محفوظة.';

  @override
  String get nouvelleCollecte => 'عملية جمع جديدة';

  @override
  String versionNumero(int numero) {
    return 'النسخة $numero';
  }

  @override
  String get etatBrouillon => 'مسودة';

  @override
  String get etatTerminee => 'منتهية';

  @override
  String get etatEnCoursEnvoi => 'قيد الإرسال';

  @override
  String get etatEnvoyee => 'مُرسلة';

  @override
  String get etatRecue => 'استلمها SIIPI';

  @override
  String get fileAJour => 'تم إرسال كل شيء.';

  @override
  String get fileEnvoi => 'جارٍ الإرسال…';

  @override
  String get fileHorsReseau =>
      'لا توجد شبكة: سينطلق الإرسال تلقائيا عند عودتها.';

  @override
  String get fileAttenteWifi => 'أُرسلت البيانات؛ الوسائط تنتظر شبكة Wi-Fi.';

  @override
  String get fileReconnexion =>
      'انتهت صلاحية الدخول: أعد تسجيل الدخول للإرسال. لم يضع شيء.';

  @override
  String get fileNouvelEssai => 'تعذّر الوصول إلى SIIPI: محاولة جديدة تلقائية.';

  @override
  String get reconnecter => 'إعادة الدخول';

  @override
  String collecteDu(String date) {
    return 'بدأت في $date';
  }

  @override
  String derniereErreur(String motif) {
    return 'رفض SIIPI: $motif';
  }

  @override
  String get terminer => 'إنهاء';

  @override
  String get rouvrir => 'إعادة الفتح';

  @override
  String get enregistreAuFurEtAMesure => 'تُحفظ كل إجابة على الهاتف.';

  @override
  String get anomaliesTitre => 'لا يمكن إنهاء عملية الجمع';

  @override
  String anomaliesExplication(int nombre) {
    return '$nombre إجابة يجب مراجعتها:';
  }

  @override
  String get compris => 'حسنا';

  @override
  String get collecteTerminee => 'انتهت عملية الجمع: ستُرسل حالما تسمح الشبكة.';

  @override
  String get collecteNonModifiable => 'لم تعد عملية الجمع هذه قابلة للتعديل.';

  @override
  String get choisir => 'اختر…';

  @override
  String get rechercher => 'بحث';

  @override
  String get aucunChoix => 'لا يوجد اختيار يوافق الإجابات السابقة.';

  @override
  String listeAbsente(String liste) {
    return 'القائمة $liste غير موجودة على الهاتف: قم بالمزامنة.';
  }

  @override
  String get effacerReponse => 'مسح الإجابة';

  @override
  String get prendrePhoto => 'التقاط صورة';

  @override
  String get reprendrePhoto => 'إعادة التقاط الصورة';

  @override
  String get photoEnregistree => 'تم حفظ الصورة';

  @override
  String get prendrePosition => 'تسجيل موقعي';

  @override
  String get positionIndisponible => 'الموقع غير متاح: فعّل تحديد الموقع.';

  @override
  String precisionMetres(String metres) {
    return 'الدقة $metres م';
  }

  @override
  String get trajetEnF4 =>
      'سيُسجَّل المسار تلقائيا على الخريطة (المرحلة F4). لا يُدخَل هنا.';

  @override
  String get sonEnF5 => 'التسجيل الصوتي يأتي مع الوسائط (المرحلة F5).';

  @override
  String ajouterInstance(String groupe) {
    return 'إضافة: $groupe';
  }

  @override
  String instanceNumero(String groupe, int numero) {
    return '$groupe رقم $numero';
  }

  @override
  String get retirerInstance => 'حذف';

  @override
  String get confirmerRetrait => 'حذف هذا الإدخال؟ لن تُرسل إجاباته.';

  @override
  String get annuler => 'إلغاء';

  @override
  String get confirmer => 'تأكيد';

  @override
  String get choisirDate => 'اختر التاريخ';

  @override
  String get choisirHeure => 'اختر الساعة';

  @override
  String get expressionIllisible =>
      'تعذّرت قراءة قاعدة من الاستمارة على الهاتف: أبلغ البلدية بذلك.';

  @override
  String get carteRecentrer => 'التمركز على موقعي';

  @override
  String get carteAttribution => '© المساهمون في OpenStreetMap';

  @override
  String get cartePositionAttente => 'في انتظار الموقع…';

  @override
  String get parametres => 'الإعدادات';

  @override
  String get langue => 'اللغة';

  @override
  String get langueSysteme => 'لغة الهاتف';

  @override
  String get wifiSeulement => 'الوسائط عبر Wi-Fi فقط';

  @override
  String get wifiSeulementExplication =>
      'تُرسل البيانات عبر أي شبكة؛ الصور والأصوات تنتظر Wi-Fi.';

  @override
  String get licences => 'تراخيص المكوّنات';

  @override
  String get seDeconnecter => 'تسجيل الخروج';

  @override
  String aPropos(String version) {
    return 'SIIPI ميداني $version — FNCT';
  }

  @override
  String get requise => 'إلزامية';

  @override
  String get fileRefusees =>
      'رفض SIIPI عملية جمع: افتحها وصحّحها حسب السبب ثم أنهِها من جديد.';

  @override
  String get anomalieRequise => 'هذه الإجابة مطلوبة';

  @override
  String get anomalieEntier => 'أدخل عددا صحيحا';

  @override
  String get anomalieNombre => 'أدخل عددا';

  @override
  String get anomalieContrainte => 'قيمة مرفوضة';

  @override
  String get anomalieContrainteIllisible =>
      'تعذّرت قراءة قاعدة هذا السؤال على الهاتف: أبلغ البلدية بذلك.';

  @override
  String get anomaliePrecisionAutre => 'اخترت «أخرى»: اكتب ما رأيته.';

  @override
  String get choixAutre => 'أخرى';

  @override
  String get precisezAutre => 'حدّد (خارج القائمة)';

  @override
  String get interditFormulaireAbsent =>
      'هذه الاستمارة لم تعد على الهاتف: قم بالمزامنة.';

  @override
  String get interditCollecteAbsente => 'عملية الجمع هذه لم تعد على الهاتف.';

  @override
  String get interditNonModifiable =>
      'عملية الجمع هذه لم تعد مسودة: لا يمكن تعديلها.';

  @override
  String get interditNonTerminable => 'لا تُنهى إلا المسودة.';

  @override
  String get interditDejaPartie =>
      'بدأ إرسال عملية الجمع هذه إلى SIIPI: لا يمكن إعادة فتحها.';

  @override
  String get interditPasUnePhoto => 'هذا السؤال لا يقبل صورة.';

  @override
  String get interditPhotoTropLourde =>
      'رُفضت الصورة: حجمها يتجاوز 8 ميغابايت. أعد التقاطها.';

  @override
  String get interditCollecteTropLourde =>
      'رُفضت الصورة: ستتجاوز وسائط عملية الجمع هذه 200 ميغابايت.';

  @override
  String get refusSansCommune =>
      'هذا الحساب غير مرتبط بأي بلدية: التطبيق الميداني يعمل لفائدة بلدية.';

  @override
  String refusCollectesAutreCommune(int nombre) {
    return 'لا تزال $nombre عملية جمع تابعة لبلدية أخرى على هذا الهاتف. أعد ربط حساب تلك البلدية وأنهِها واتركها تُرسل أولا.';
  }

  @override
  String refusEnvoisEnAttente(int nombre) {
    return '$nombre عملية جمع تنتظر الإرسال: اتركها تُرسل قبل تسجيل الخروج.';
  }
}
