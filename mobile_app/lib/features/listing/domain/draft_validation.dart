import '../../../core/format/digits.dart';
import '../../../core/settings/published_settings.dart';
import '../../auth/domain/saudi_phone.dart';
import '../data/draft_form.dart';

/// أخطاء حقول خطوة: مفتاح الحقل (كما في الرقعة) ورسالة عربية. خريطة فارغة
/// تعني أن الخطوة صالحة. تطابق قواعد `submit_listing` في الخادم، والخادم هو
/// المرجع النهائي.
typedef FieldErrors = Map<String, String>;

abstract final class DraftValidation {
  static const ageMax = 600;
  static const breedNoteMax = 80;
  static const colorMax = 60;
  static const healthNotesMax = 2000;
  static const venueMax = 300;

  /// سقف السعر: 999 مليون ريال.
  static const priceMax = 999000000;

  /// الصيغة التي يقبلها الخادم لسعر موجب بمنزلتين عشريتين كحد أقصى.
  static final _priceFormat = RegExp(r'^[0-9]{1,10}(\.[0-9]{1,2})?$');

  static FieldErrors data(DraftForm f, PublishedSettings s) {
    final e = <String, String>{};
    final title = f.title?.trim() ?? '';
    final l = s.listing;
    // العنوان اختياري: يُولَّد عند النشر إن تُرك فارغًا.
    if (title.isNotEmpty &&
        (title.length < l.titleMin || title.length > l.titleMax)) {
      e['title'] = 'عنوان الإعلان من ${l.titleMin} إلى ${l.titleMax} حرفًا.';
    }
    final breed = s.lookups.breed(f.breedId);
    if (breed == null) {
      e['breed_id'] = 'اختر السلالة.';
    } else if (breed.requiresNote) {
      final note = f.breedNote?.trim() ?? '';
      if (note.isEmpty) {
        e['breed_note'] = 'اكتب اسم السلالة.';
      } else if (note.length > breedNoteMax) {
        e['breed_note'] = 'لا يزيد على $breedNoteMax حرفًا.';
      }
    }
    if (f.sex == null) e['sex'] = 'اختر الجنس.';
    final age = f.ageMonths;
    if (age == null || age < 1 || age > ageMax) {
      e['age_months'] = 'العمر بالأشهر من 1 إلى $ageMax.';
    }
    if ((f.color?.length ?? 0) > colorMax) {
      e['color'] = 'لا يزيد على $colorMax حرفًا.';
    }
    return e;
  }

  static FieldErrors description(DraftForm f, PublishedSettings s) {
    final e = <String, String>{};
    final l = s.listing;
    final d = f.description?.trim() ?? '';
    // الوصف اختياري: يُولَّد عند النشر إن تُرك فارغًا.
    if (d.isNotEmpty &&
        (d.length < l.descriptionMin || d.length > l.descriptionMax)) {
      e['description'] =
          'الوصف من ${l.descriptionMin} إلى ${l.descriptionMax} حرفًا.';
    }
    final h = f.healthNotes?.trim() ?? '';
    if (h.length > healthNotesMax) {
      e['health_notes'] = 'لا يزيد على $healthNotesMax حرف.';
    }
    return e;
  }

  /// الصفحة الأولى كاملة: البيانات والموقع والسعر أو المزاد.
  static FieldErrors details(DraftForm f, PublishedSettings s, DateTime now) =>
      {
        ...data(f, s),
        ...description(f, s),
        ...location(f, s),
        ...(f.isAuction ? auction(f, s, now) : price(f)),
      };

  /// قيم يطلبها الخادم عند النشر ولا يلزم المعلن كتابتها: تُولَّد من بقية
  /// البيانات إن تُركت فارغة، ولا تُستبدل قيمة كتبها المعلن.
  static Map<String, Object?> defaults(DraftForm f, PublishedSettings s) {
    final l = s.listing;
    final out = <String, Object?>{};
    final breedRow = s.lookups.breed(f.breedId);
    final breed = breedRow == null
        ? 'إبل'
        : (breedRow.requiresNote
              ? (f.breedNote ?? breedRow.nameAr)
              : breedRow.nameAr);
    final sex = f.sex == 'MALE' ? 'ذكر' : 'أنثى';
    final city = s.lookups.city(f.cityId)?.nameAr;
    final region = s.lookups.region(f.regionId)?.nameAr;

    if ((f.title?.trim() ?? '').isEmpty) {
      var t = '$breed $sex ${f.isAuction ? 'في مزاد' : 'للبيع'}';
      if (city != null) t = '$t في $city';
      // تكرار التكملة حتى بلوغ الحد الأدنى مهما رُفع من الإعدادات (INT-011).
      while (t.length < l.titleMin) {
        t = '$t - نوادر الإبل';
      }
      if (t.length > l.titleMax) t = t.substring(0, l.titleMax);
      out['title'] = t;
    }
    if ((f.description?.trim() ?? '').isEmpty) {
      final parts = [
        'السلالة: $breed',
        'الجنس: $sex',
        if (f.ageMonths != null) 'العمر: ${f.ageMonths} شهرًا',
        if ((f.color ?? '').trim().isNotEmpty) 'اللون: ${f.color!.trim()}',
        if (region != null || city != null)
          'الموقع: ${[?region, ?city].join(' · ')}',
      ];
      var d = parts.join('، ');
      while (d.length < l.descriptionMin) {
        d = '$d. للتواصل استخدم أرقام الإعلان.';
      }
      if (d.length > l.descriptionMax) d = d.substring(0, l.descriptionMax);
      out['description'] = d;
    }
    if ((f.healthNotes?.trim() ?? '').isEmpty) {
      out['health_notes'] = 'لم يذكر المعلن تفاصيل';
    }
    return out;
  }

  static FieldErrors location(DraftForm f, PublishedSettings s) =>
      _place(f.regionId, f.cityId, s, 'region_id', 'city_id');

  static FieldErrors price(DraftForm f) {
    final p = f.price;
    if (p == null || p <= 0 || !_priceFormat.hasMatch(_plain(p))) {
      return {'price': 'أدخل مبلغًا موجبًا بمنزلتين عشريتين كحد أقصى.'};
    }
    if (p > priceMax) {
      return {'price': 'أعلى سعر مسموح 999 مليون ريال.'};
    }
    return {};
  }

  static FieldErrors auction(DraftForm f, PublishedSettings s, DateTime now) {
    // منطقة المزاد ومدينته تؤخذان من موقع الإعلان (خطوة «الموقع»).
    final e = <String, String>{};
    final venue = f.auctionVenue?.trim() ?? '';
    if (venue.isEmpty) {
      e['auction_venue'] = 'اكتب اسم المكان أو العنوان.';
    } else if (venue.length > venueMax) {
      e['auction_venue'] = 'لا يزيد على $venueMax حرف.';
    }
    if (!f.hasAuctionLocation) {
      e['auction_location'] = 'حدد موقع المزاد على الخريطة.';
    }
    final at = f.auctionStartsAt;
    if (at == null || !at.isAfter(now)) {
      e['auction_starts_at'] = 'اختر تاريخًا ووقتًا قادمين.';
    }
    return e;
  }

  /// رقم اتصال ورقم واتساب مستقلان (TEAM-DEC-012): كلاهما اختياري، ويلزم
  /// أحدهما على الأقل، وما أُدخل منهما يجب أن يكون رقمًا سعوديًا صالحًا.
  static FieldErrors contact(DraftForm f) {
    final e = <String, String>{};
    const invalid = 'أدخل رقم جوال سعوديًا يبدأ بـ5 ويتكون من 9 أرقام.';
    final call = (f.contactPhone ?? '').trim();
    final wa = (f.whatsappPhone ?? '').trim();
    if (call.isNotEmpty && SaudiPhone.tryParse(call) == null) {
      e['contact_phone'] = invalid;
    }
    if (wa.isNotEmpty && SaudiPhone.tryParse(wa) == null) {
      e['contact_whatsapp_phone'] = invalid;
    }
    if (call.isEmpty && wa.isEmpty) {
      e['contact_channels'] = 'أدخل رقم اتصال أو رقم واتساب على الأقل.';
    }
    return e;
  }

  static FieldErrors _place(
    int? regionId,
    int? cityId,
    PublishedSettings s,
    String regionKey,
    String cityKey,
  ) {
    final e = <String, String>{};
    if (s.lookups.region(regionId) == null) e[regionKey] = 'اختر المنطقة.';
    final city = s.lookups.city(cityId);
    if (city == null || city.regionId != regionId) {
      e[cityKey] = 'اختر المدينة.';
    }
    return e;
  }

  /// تحويل إدخال المستخدم إلى عدد صحيح، أو `null`.
  static int? parseInt(String raw) =>
      int.tryParse(toWesternDigits(raw).replaceAll(RegExp(r'[\s,٬]'), ''));

  /// تحويل إدخال السعر إلى عدد، أو `null`. يقبل فاصل الآلاف والفاصلة العربية.
  static num? parsePrice(String raw) {
    final t = toWesternDigits(
      raw,
    ).replaceAll(RegExp(r'[\s,٬]'), '').replaceAll('٫', '.');
    if (!_priceFormat.hasMatch(t)) return null;
    return num.parse(t);
  }

  /// نص عددي بلا أس علمي (25000 لا 2.5e4).
  static String _plain(num n) => n == n.truncate()
      ? n.truncate().toString()
      : n.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '');

  /// موعد المزاد من تاريخ ووقت يختارهما المستخدم، بتوقيت السعودية (UTC+3).
  static DateTime auctionMoment(DateTime date, int hour, int minute) =>
      DateTime.utc(
        date.year,
        date.month,
        date.day,
        hour,
        minute,
      ).subtract(const Duration(hours: 3));
}
