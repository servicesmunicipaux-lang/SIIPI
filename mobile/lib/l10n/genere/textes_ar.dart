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
  String get etatTerminee => 'طُلب الإرسال';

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
  String get collecteTerminee =>
      'حُفظت عملية الجمع على الهاتف وهي جاهزة للإرسال. لا تُرسل إلا إذا اخترت «إرسال».';

  @override
  String get collecteNonModifiable => 'لم تعد عملية الجمع هذه قابلة للتعديل.';

  @override
  String get collectePreteAChoisir =>
      'محفوظة على الهاتف وغير مُرسلة: يمكنك تعديلها أو إرسالها.';

  @override
  String get collectePlusPrete =>
      'لم تعد عملية الجمع هذه جاهزة للإرسال: هي في قائمة الإرسال أو أُرسلت.';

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
      'رفض SIIPI عملية جمع: افتحها وصحّحها حسب السبب ثم أنهِها من جديد وأرسلها.';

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
      'بدأ إرسال عملية الجمع هذه إلى SIIPI: لم تعد قابلة للتعديل على الهاتف. تصحّحها البلدية في SIIPI (الرفوعات الميدانية).';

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
    return '$nombre عملية جمع جاهزة أو تنتظر الإرسال: أرسلها واتركها تُرسل قبل تسجيل الخروج.';
  }

  @override
  String get trajetDepuisCarte =>
      'يُسجَّل المسار من الخريطة (الزر ▶)؛ لا يُدخَل هنا.';

  @override
  String get traceLancer => 'بدء تسجيل المسار';

  @override
  String get tracePause => 'إيقاف المسار مؤقتا';

  @override
  String get traceReprendre => 'استئناف المسار';

  @override
  String get traceCouper => 'قطع هنا (المقطع التالي)';

  @override
  String get poserPoint => 'وضع نقطة هنا';

  @override
  String get pointPose => 'تم وضع النقطة: أكمل أسئلتها أدناه.';

  @override
  String get traceTitre => 'المسار';

  @override
  String get traceEtatEnCours => 'المسار قيد التسجيل';

  @override
  String get traceEtatPause => 'المسار متوقف مؤقتا';

  @override
  String get traceEtatArrete => 'المسار متوقف';

  @override
  String get traceAucun => 'لم يبدأ تسجيل المسار بعد';

  @override
  String traceResume(int points, String distance) {
    return '$points نقطة · $distance كم';
  }

  @override
  String tracePrecision(String metres) {
    return '± $metres م';
  }

  @override
  String traceVitesse(String vitesse) {
    return '$vitesse كم/س';
  }

  @override
  String traceTroncon(int numero) {
    return 'المقطع $numero';
  }

  @override
  String traceEcartes(int nombre) {
    return '$nombre نقطة مستبعدة من الخط (دقة تتجاوز 15 م أو غير معروفة): محفوظة في البيانات.';
  }

  @override
  String get traceIntervalle => 'فاصل التسجيل';

  @override
  String get traceModeSecondes => 'ثوانٍ';

  @override
  String get traceModeMetres => 'أمتار';

  @override
  String traceValeurSecondes(int valeur) {
    return 'نقطة كل $valeur ث';
  }

  @override
  String traceValeurMetres(int valeur) {
    return 'نقطة كل $valeur م';
  }

  @override
  String get traceOrigineFormulaire => 'قيمة الاستمارة';

  @override
  String get traceOrigineAgent => 'قيمة مختارة على الهاتف';

  @override
  String traceBatterie(int pourcentage) {
    return 'البطارية المستهلكة منذ البداية: $pourcentage %';
  }

  @override
  String get traceBatterieNonMesuree =>
      'البطارية المستهلكة: غير مقاسة (الهاتف وُضع في الشحن، أو المستوى غير مقروء).';

  @override
  String get traceTroncons => 'المقاطع';

  @override
  String traceTronconDetail(int points, String distance) {
    return '$points نقطة · $distance كم';
  }

  @override
  String traceCoupurePlusTot(int numero) {
    return 'إنهاء المقطع $numero بنقطة أبكر';
  }

  @override
  String traceCoupurePlusTard(int numero) {
    return 'إنهاء المقطع $numero بنقطة لاحقة';
  }

  @override
  String traceQuestionsTroncon(int numero) {
    return 'المقطع $numero: أسئلته';
  }

  @override
  String get traceARenseigner => 'للتعبئة';

  @override
  String get traceRenseigne => 'مُعبّأ';

  @override
  String get traceEnregistrerTroncon => 'حفظ المقطع';

  @override
  String get traceExporterGpx => 'تصدير المسار (GPX)';

  @override
  String traceGpxExporte(String chemin) {
    return 'تم تصدير المسار على الهاتف: $chemin';
  }

  @override
  String get traceFondHorsLigne =>
      'خلفية الخريطة دون اتصال: ليست متاحة بعد. تبقى المربعات التي سبق عرضها مخزنة على الهاتف؛ والتنزيل المسبق ينتظر مربعات تقدمها الجامعة (F4.6).';

  @override
  String get traceNotifTitre => 'SIIPI Terrain — المسار';

  @override
  String get traceNotifEnCours => 'يُسجَّل المسار، حتى مع إطفاء الشاشة.';

  @override
  String get traceNotifPause => 'المسار متوقف مؤقتا.';

  @override
  String get traceRelance =>
      'استؤنف المسار بعد توقف التطبيق: لم تُفقد أي نقطة سبق تسجيلها.';

  @override
  String get traceNotifGpsCoupe =>
      'الموقع مقطوع: لم يعد المسار يُسجَّل. أعد تفعيل تحديد الموقع.';

  @override
  String get traceGpsCoupe => 'الموقع مقطوع: لا تُسجَّل أي نقطة';

  @override
  String get traceOrigineDefaut =>
      'القيمة الافتراضية لـ SIIPI (لا يحدد النموذج قيمة)';

  @override
  String traceCoupureCurseur(int numero, int rang) {
    return 'نهاية المقطع $numero: النقطة $rang';
  }

  @override
  String get traceCoupureSurCarte =>
      'القطع الذي تنقله مُعلَّم على الخريطة في الأعلى.';

  @override
  String gpxPoint(int numero) {
    return 'نقطة $numero';
  }

  @override
  String gpxDescription(int traces, int ecartes) {
    return '$traces نقطة مرسومة، $ecartes مستبعدة بسبب دقتها (محفوظة في SIIPI)';
  }

  @override
  String get interditTraceSansTrajet => 'هذه الاستمارة لا تتضمن مسارا.';

  @override
  String get interditTraceSansEngin =>
      'اختر الآلية أولا: المسار يتبع عملية الجمع وآليتها.';

  @override
  String get interditTraceFormulaireSansEngin =>
      'هذه الاستمارة لا تحدد أي آلية: لا يُسجَّل المسار.';

  @override
  String get interditTraceEnginDecritSansType =>
      'اختر أولا نوع الآلية (« أخرى » مقبول): مع أرقام لوحة التسجيل يصف آلية المسار.';

  @override
  String get interditTraceEnginDecritSansMatricule =>
      'أدخل أولا أرقام لوحة التسجيل: مع نوع الآلية تصف آلية المسار.';

  @override
  String get interditTraceEnginDecritSansTypeNiMatricule =>
      'اختر أولا نوع الآلية وأدخل أرقام لوحة التسجيل: فهي تصف آلية المسار.';

  @override
  String get interditTraceEnginDecritMatriculeIllisible =>
      'تُكتب لوحة التسجيل بالأرقام فقط (دون الرمز): صحّحها لبدء المسار.';

  @override
  String get interditTraceEnginDecritMatriculeHorsContrainte =>
      'لوحة التسجيل لا تحترم قاعدة الاستمارة (انظر سؤالها): أكملها لبدء المسار.';

  @override
  String get interditTraceAutreCollecte =>
      'يوجد مسار قيد التسجيل لعملية جمع أخرى: أوقفه أولا.';

  @override
  String get interditTracePosition =>
      'الموقع مرفوض أو معطّل: اسمح به لتسجيل المسار.';

  @override
  String get interditTraceSansPoints => 'هذه الاستمارة لا تتضمن نقاطا للوضع.';

  @override
  String get interditTraceEtat => 'هذا الإجراء لا يتوافق مع حالة المسار.';

  @override
  String get interditTraceGpsDesactive =>
      'تحديد الموقع معطَّل: فعّله لتسجيل المسار.';

  @override
  String get interditTracePositionPerimee =>
      'الموقع قديم جدًا (أكثر من 30 ثانية): انتظر حتى تستعيد الخريطة موقعك لوضع النقطة.';

  @override
  String get coupureAucunTroncon => 'ابدأ المسار قبل القطع.';

  @override
  String get coupureTronconVide => 'المقطع الحالي لا يحتوي على أي نقطة بعد.';

  @override
  String get coupureHorsBornes => 'يحتفظ كل مقطع بنقطة واحدة على الأقل.';

  @override
  String get coupurePasUneCoupure => 'لا يوجد قطع في هذا الموضع.';

  @override
  String get positionPasEncore =>
      'الموقع غير معروف بعد: انتظر ظهوره على الخريطة.';

  @override
  String get terminerArreteTrajet => 'الإنهاء يوقف المسار.';

  @override
  String get anomalieTrajetAbsent =>
      'المسار مطلوب: ابدأه واتركه يسجل نقطة موثوقة واحدة على الأقل.';

  @override
  String anomalieTronconARenseigner(int numero) {
    return 'يجب ملؤها للمقطع $numero';
  }

  @override
  String get anomalieEnginAbsent =>
      'لم تعد الآلية مختارة: المسار يخص الجمع وآليته. اخترها من جديد.';

  @override
  String get anomalieEnginDecritIncomplet =>
      'نوع الآلية وأرقام لوحة التسجيل يصفان آلية المسار: أدخلهما من جديد.';

  @override
  String get fermer => 'إغلاق';

  @override
  String get objetLibre => 'عنصر حر: ملاحظة، صوت، صورة، فيديو';

  @override
  String get objetNote => 'ملاحظة مكتوبة';

  @override
  String get objetSon => 'صوت';

  @override
  String get objetPhoto => 'صورة';

  @override
  String get objetVideo => 'فيديو';

  @override
  String get objetChoisir => 'التقاط عنصر حر دون مغادرة الجمع';

  @override
  String get objetNoteAide => 'ما رأيته';

  @override
  String get objetGarder => 'حفظ';

  @override
  String objetSonEnCours(int secondes, int max) {
    return 'تسجيل: $secondes ث من $max ث';
  }

  @override
  String get objetSonArreter => 'إيقاف وحفظ';

  @override
  String get objetGarde => 'تم حفظ العنصر في موقعه على الخريطة.';

  @override
  String get objetGardeSansPosition =>
      'تم حفظ العنصر بدون موقع: لم يكن للخريطة موقع حديث (أقل من 30 ث).';

  @override
  String get objetRefusCollecteFigee => 'الجمع منتهٍ: أعد فتحه لالتقاط عنصر.';

  @override
  String get objetRefusNoteVide => 'الملاحظة فارغة.';

  @override
  String objetRefusNoteTropLongue(int max) {
    return 'الملاحظة طويلة جدًا: $max حرفًا على الأكثر.';
  }

  @override
  String objetRefusTropLourd(int max) {
    return 'الملف ثقيل جدًا: $max م.ب على الأكثر. أعد التقاطه أقصر.';
  }

  @override
  String objetRefusTropLong(int max) {
    return 'طويل جدًا: $max ث على الأكثر. أعد التقاطه أقصر.';
  }

  @override
  String objetRefusCollecteTropLourde(int max) {
    return 'ستتجاوز وسائط هذا الجمع $max م.ب: احذف أحدها، أو أنهِ الجمع وابدأ جمعًا آخر.';
  }

  @override
  String get objetRefusFichierIllisible =>
      'لم يُرجع الجهاز شيئًا مقروءًا: أعد التقاط العنصر.';

  @override
  String get objetRefusMicro =>
      'الميكروفون مرفوض: اسمح به في إعدادات الهاتف لتسجيل صوت.';

  @override
  String get objetRefusAppareil =>
      'تعذّر على الجهاز التقاط العنصر (آلة التصوير أو الميكروفون مشغول أو مرفوض أو معطّل): أعد المحاولة.';

  @override
  String get objetsTitre => 'العناصر الحرة لهذا الجمع';

  @override
  String get objetsAucun => 'لا يوجد عنصر حر لهذا الجمع.';

  @override
  String objetTroncon(int numero) {
    return 'المقطع $numero';
  }

  @override
  String get objetSansPosition => 'بدون موقع';

  @override
  String objetDuree(int secondes) {
    return '$secondes ث';
  }

  @override
  String get objetRetirer => 'حذف';

  @override
  String get objetRetirerConfirmer =>
      'حذف هذا العنصر؟ لم يغادر الهاتف: لن يُرسل.';

  @override
  String get objetsRattachementApres =>
      'هذه العناصر لا تجيب عن أي سؤال: ستربطها SIIPI لاحقًا بعنصر من الدائرة.';

  @override
  String get etatPrete => 'جاهزة، غير مُرسلة';

  @override
  String accueilPretes(int nombre) {
    return 'جاهزة للإرسال ($nombre)';
  }

  @override
  String get accueilPretesExplication =>
      'محفوظة على هذا الهاتف. لا يُرسل شيء إلى SIIPI ما لم تختر «إرسال».';

  @override
  String get envoyer => 'إرسال';

  @override
  String get envoyerTout => 'إرسال الكل';

  @override
  String get modifier => 'تعديل';

  @override
  String get voir => 'عرض';

  @override
  String termineeLe(String date) {
    return 'انتهت في $date';
  }

  @override
  String rappelPretes(int nombre) {
    return '$nombre عملية جمع جاهزة تنتظر منذ أكثر من 7 أيام: أرسلها، أو عدّلها قبل إرسالها. لا يُرسل شيء تلقائيا.';
  }

  @override
  String envoiDemande(int nombre) {
    return 'وُضعت $nombre عملية جمع في قائمة الإرسال: تُرسل حالما تسمح الشبكة.';
  }

  @override
  String filePretesNonEnvoyees(int nombre) {
    return 'قائمة الإرسال فارغة؛ $nombre عملية جمع جاهزة غير مُرسلة.';
  }

  @override
  String get importerFormulaire => 'استيراد استمارة';

  @override
  String get importerFormulaireAide =>
      'استمارة XLSForm ‏(‎.xlsx‎ أو ‎.xls‎) تختارها من ملفات الهاتف. يتحقق منها SIIPI كما في البوابة؛ وإن قُبلت، تصبح في الخدمة فورًا لبلديتك.';

  @override
  String get importEnCours => 'جارٍ الاستيراد…';

  @override
  String importReussi(String titre, int numero) {
    return 'استُوردت الاستمارة « $titre » (النسخة $numero): هي الآن في الخدمة لبلديتك.';
  }

  @override
  String importReussiSansSynchro(String titre, int numero) {
    return 'استُوردت الاستمارة « $titre » (النسخة $numero): ستظهر عند المزامنة القادمة.';
  }

  @override
  String importDejaEnService(String titre) {
    return 'هذا الملف في الخدمة مسبقًا لبلديتك (« $titre »): لم يُضف شيء.';
  }

  @override
  String get importHorsReseau =>
      'لا يوجد اتصال بالشبكة: يتطلب الاستيراد اتصالًا. لا يُحفظ شيء في الانتظار؛ أعد المحاولة مع اتصال بالشبكة.';

  @override
  String get importExtension => 'اختر مصنّف Excel ‏(‎.xlsx‎ أو ‎.xls‎).';

  @override
  String get importTropGros =>
      'الملف كبير جدًا: لا يتجاوز حجم الاستمارة 8 ميغابايت.';

  @override
  String get importLectureImpossible =>
      'تعذّرت قراءة الملف على الهاتف. أعد المحاولة، أو انسخه أولًا إلى ذاكرة الهاتف.';

  @override
  String importRefuseServeur(String message) {
    return 'رفض SIIPI الاستيراد: $message';
  }

  @override
  String get importRefuseTitre => 'استمارة مرفوضة';

  @override
  String importRefuseExplication(String fichier) {
    return 'رفض SIIPI الملف « $fichier »: لم يُسجَّل شيء. صحّح كل نقطة في جدول البيانات، ثم أعد الاستيراد.';
  }

  @override
  String importNombreErreurs(int nombre) {
    return '$nombre خطأ';
  }

  @override
  String get importLieuClasseur => 'المصنّف';

  @override
  String importLieuFeuille(String feuille) {
    return 'الورقة $feuille';
  }

  @override
  String importLieuLigne(String feuille, int ligne) {
    return 'الورقة $feuille، السطر $ligne';
  }

  @override
  String importLieuColonne(String colonne) {
    return 'العمود $colonne';
  }

  @override
  String get importMessagesEnFrancais => 'رسائل SIIPI محرّرة باللغة الفرنسية.';
}
