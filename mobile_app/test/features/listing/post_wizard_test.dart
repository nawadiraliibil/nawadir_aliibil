import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:nawadir_aliibil/core/config/feature_flags.dart';
import 'package:nawadir_aliibil/features/listing/application/post_controller.dart';
import 'package:nawadir_aliibil/core/settings/published_settings.dart';
import 'package:nawadir_aliibil/features/listing/data/draft_form.dart';
import 'package:nawadir_aliibil/features/listing/data/media_models.dart';
import 'package:nawadir_aliibil/features/listing/domain/draft_validation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/fake_auth_backend.dart';
import '../../helpers/fake_media.dart';
import '../../helpers/fake_rpc.dart';
import '../../helpers/pump_app.dart';

PublishedSettings get _settings => PublishedSettings.fromJson(
  Map<String, dynamic>.from(fixture('published-settings') as Map),
);

Future<FakeListingServer> _openWizard(
  WidgetTester tester, {
  FakeListingServer? server,
}) async {
  final s = server ?? FakeListingServer();
  await pumpApp(
    tester,
    auth: FakeAuthBackend(signedIn: true),
    rpc: FakeRpc(s.handlers),
    media: FakeMediaBackend(),
    photos: FakePhotoSource(
      gallery: [
        for (var i = 1; i <= 3; i++)
          PickedImage(
            name: '$i.jpg',
            bytes: jpegBytes(seed: i),
          ),
      ],
    ),
  );
  await tester.tap(find.bySemanticsLabel('أضف إعلان'));
  await tester.pumpAndSettle();
  return s;
}

Future<void> _pick(WidgetTester tester, String label, String option) async {
  await tester.tap(_field<DropdownButtonFormField<int>>(label));
  await tester.pumpAndSettle();
  // عناصر القائمة تُبنى كسولًا: نمرر القائمة حتى يظهر الخيار.
  for (var i = 0; i < 10 && find.text(option).evaluate().isEmpty; i++) {
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -200));
    await tester.pumpAndSettle();
  }
  await tester.ensureVisible(find.text(option).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

Future<void> _pickString(
  WidgetTester tester,
  String label,
  String option,
) async {
  await tester.tap(_field<DropdownButtonFormField<String>>(label));
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

Future<void> _type(WidgetTester tester, String label, String text) async {
  await tester.enterText(_field<TextField>(label), text);
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

/// الحقول الإلزامية فقط في الصفحة الأولى (سعر محدد).
Future<void> _fillRequired(WidgetTester tester) async {
  await _pick(tester, 'السلالة', 'الوضح');
  await _pickString(tester, 'الجنس', 'أنثى');
  await _type(tester, 'العمر · شهر', '٣٦');
  await _pick(tester, 'المنطقة', 'الرياض');
  await _pick(tester, 'المدينة', 'الدرعية');
  await _type(tester, 'السعر المطلوب · ريال', '48,000');
}

const _next = 'التالي: الصور والتواصل';

void main() {
  group('نموذج المسودة', () {
    test('الفرق يحمل ما تغير فقط ضمن مفاتيح الخطوة', () {
      const saved = DraftForm({'title': 'قديم', 'color': 'سوداء'});
      final form = saved.setAll({'title': 'جديد', 'color': 'بيضاء'});
      expect(form.diff(saved, DraftKeys.data), {
        'title': 'جديد',
        'color': 'بيضاء',
      });
      expect(form.diff(saved, {'title'}), {'title': 'جديد'});
      expect(form.diff(saved, DraftKeys.location), isEmpty);
      // مسح قيمة يرسل null صراحة.
      expect(form.set('color', null).diff(saved, {'color'}), {'color': null});
    });

    test('موعد المزاد يرسل بصيغة ISO بالتوقيت العالمي', () {
      final at = DraftValidation.auctionMoment(DateTime(2026, 12, 1), 18, 30);
      // 18:30 بتوقيت السعودية = 15:30 UTC.
      expect(at, DateTime.utc(2026, 12, 1, 15, 30));
      final patch = const DraftForm().set('auction_starts_at', at).diff(
        const DraftForm(),
        {'auction_starts_at'},
      );
      expect(patch['auction_starts_at'], '2026-12-01T15:30:00.000Z');
    });

    test('التحليل من رد الخادم يطابق مثال العقد', () {
      final o = OwnerListing.fromJson(
        Map<String, dynamic>.from(fixture('listing-owner-draft') as Map),
      );
      expect(o.status, 'DRAFT');
      expect(o.mediaCount, 3);
      expect(o.form.title, 'ناقة مجاهيم للبيع');
      expect(o.form.offerType, DraftForm.offerFixed);
      expect(o.form.price, 25000);
      expect(o.form.ownerDeclaration, isTrue); // أقر قبل الإرسال في المثال
    });
  });

  group('التحقق', () {
    final s = _settings;

    test('السعر', () {
      expect(DraftValidation.parsePrice('48,000'), 48000);
      expect(DraftValidation.parsePrice('٤٨٠٠٠'), 48000);
      expect(DraftValidation.parsePrice('1250.5'), 1250.5);
      expect(DraftValidation.parsePrice('1.234'), isNull); // ثلاث منازل
      expect(DraftValidation.parsePrice('abc'), isNull);
      expect(DraftValidation.parsePrice('-5'), isNull);
      expect(DraftValidation.price(const DraftForm({'price': 0})), isNotEmpty);
      expect(DraftValidation.price(const DraftForm({'price': 25000})), isEmpty);
    });

    test(
      'العنوان والوصف والحالة الصحية اختيارية، وما يُكتب منها يُتحقق منه',
      () {
        const bare = DraftForm({
          'breed_id': 2,
          'sex': 'FEMALE',
          'age_months': 36,
        });
        expect(DraftValidation.data(bare, s), isEmpty);
        expect(DraftValidation.description(bare, s), isEmpty);
        expect(
          DraftValidation.description(bare.set('description', 'قصير'), s),
          contains('description'),
        );
      },
    );

    test('الإكمال التلقائي يملأ الفارغ ولا يستبدل ما كتبه المعلن', () {
      const form = DraftForm({
        'breed_id': 2,
        'sex': 'FEMALE',
        'age_months': 36,
        'region_id': 1,
        'city_id': 2,
        'offer_type': DraftForm.offerFixed,
      });
      final d = DraftValidation.defaults(form, s);
      expect((d['title'] as String).length, greaterThanOrEqualTo(10));
      expect((d['title'] as String).length, lessThanOrEqualTo(80));
      expect((d['description'] as String).length, greaterThanOrEqualTo(20));
      expect(d['health_notes'], isNotEmpty);

      final own = form.setAll({
        'title': 'عنواني الخاص للإعلان',
        'description': 'وصفي الخاص للإعلان كاملًا',
        'health_notes': 'سليمة',
      });
      expect(DraftValidation.defaults(own, s), isEmpty);
    });

    test('النص المولد يبلغ الحد الأدنى مهما رُفع (INT-011)', () {
      const form = DraftForm({
        'breed_id': 2,
        'sex': 'FEMALE',
        'region_id': 1,
        'city_id': 2,
        'offer_type': DraftForm.offerFixed,
      });
      final json = Map<String, dynamic>.from(
        fixture('published-settings') as Map,
      );
      final settings = Map<String, dynamic>.from(json['settings'] as Map);
      settings['listing'] = {
        ...Map<String, dynamic>.from(settings['listing'] as Map),
        'title_min': 60,
        'description_min': 200,
      };
      json['settings'] = settings;
      final raised = PublishedSettings.fromJson(json);
      final d = DraftValidation.defaults(form, raised);
      expect((d['title'] as String).length, greaterThanOrEqualTo(60));
      expect((d['description'] as String).length, greaterThanOrEqualTo(200));
    });

    test('بيانات الإبل: حدود العنوان والعمر و«أخرى» تتطلب اسم السلالة', () {
      const ok = DraftForm({
        'title': 'ناقة وضح أصيلة للبيع',
        'breed_id': 2,
        'sex': 'FEMALE',
        'age_months': 36,
      });
      expect(DraftValidation.data(ok, s), isEmpty);
      expect(
        DraftValidation.data(ok.set('title', 'قصير'), s),
        contains('title'),
      );
      expect(
        DraftValidation.data(ok.set('age_months', 601), s),
        contains('age_months'),
      );
      expect(
        DraftValidation.data(ok.set('age_months', 0), s),
        contains('age_months'),
      );
      // السلالة «أخرى» (13) تتطلب نصًا.
      final other = ok.set('breed_id', 13);
      expect(DraftValidation.data(other, s), contains('breed_note'));
      expect(DraftValidation.data(other.set('breed_note', 'هجين'), s), isEmpty);
    });

    test('المدينة يجب أن تتبع المنطقة', () {
      final riyadhCity = s.lookups.cities.firstWhere((c) => c.regionId == 1);
      final other = s.lookups.regions.firstWhere((r) => r.id != 1);
      expect(
        DraftValidation.location(
          DraftForm({'region_id': 1, 'city_id': riyadhCity.id}),
          s,
        ),
        isEmpty,
      );
      expect(
        DraftValidation.location(
          DraftForm({'region_id': other.id, 'city_id': riyadhCity.id}),
          s,
        ),
        contains('city_id'),
      );
    });

    test('المزاد: موعد قادم ومكان ومدينة', () {
      final now = DateTime.utc(2026, 11, 23, 12);
      final city = s.lookups.cities.firstWhere((c) => c.regionId == 1);
      final ok = DraftForm({
        'auction_region_id': 1,
        'auction_city_id': city.id,
        'auction_venue': 'سوق الإبل',
        'auction_starts_at': DateTime.utc(2026, 12, 1),
        'auction_lat': 24.713552,
        'auction_lng': 46.675297,
      });
      expect(DraftValidation.auction(ok, s, now), isEmpty);
      expect(
        DraftValidation.auction(ok.set('auction_lat', null), s, now),
        contains('auction_location'),
      );
      expect(
        DraftValidation.auction(ok.set('auction_lng', null), s, now),
        contains('auction_location'),
      );
      expect(
        DraftValidation.auction(
          ok.set('auction_starts_at', DateTime.utc(2026, 11, 23, 11)),
          s,
          now,
        ),
        contains('auction_starts_at'),
      );
      expect(
        DraftValidation.auction(ok.set('auction_venue', '  '), s, now),
        contains('auction_venue'),
      );
    });

    test('التواصل: رقمان مستقلان ويلزم أحدهما بصيغة سعودية صالحة', () {
      const ok = DraftForm({'contact_phone': '0500000009'});
      expect(DraftValidation.contact(ok), isEmpty);
      // واتساب وحده يكفي، ويجوز أن يختلف عن رقم الاتصال.
      expect(
        DraftValidation.contact(
          const DraftForm({'contact_whatsapp_phone': '0500000010'}),
        ),
        isEmpty,
      );
      expect(
        DraftValidation.contact(ok.set('contact_whatsapp_phone', '0500000010')),
        isEmpty,
      );
      expect(
        DraftValidation.contact(ok.set('contact_phone', '123')),
        contains('contact_phone'),
      );
      expect(
        DraftValidation.contact(ok.set('contact_whatsapp_phone', '123')),
        contains('contact_whatsapp_phone'),
      );
      expect(
        DraftValidation.contact(const DraftForm({})),
        contains('contact_channels'),
      );
    });
  });

  testWidgets('الصفحة الأولى: الحقول الإلزامية ظاهرة والاختيارية مطوية', (
    tester,
  ) async {
    await _openWizard(tester);
    expect(find.text('بيانات الإعلان'), findsOneWidget);
    expect(find.text('1 / 2'), findsOneWidget);
    expect(_field<DropdownButtonFormField<int>>('السلالة'), findsOneWidget);
    expect(_field<TextField>('السعر المطلوب · ريال'), findsOneWidget);
    // «سعر محدد» افتراضي دون سؤال، و«مزاد حضوري» موقوف بعلَم الميزة.
    expect(find.text('مزاد حضوري'), findsNothing);
    // الاختياري مطوي ويُعلَّم بأنه اختياري.
    expect(find.text('تفاصيل إضافية · اختياري'), findsOneWidget);
    expect(_field<TextField>('عنوان الإعلان'), findsNothing);
  });

  testWidgets('الحقول الإلزامية وحدها تكفي للانتقال، دون عنوان ولا وصف', (
    tester,
  ) async {
    final server = await _openWizard(tester);

    // متابعة فارغة: تعرض الأخطاء ولا تحفظ شيئًا.
    await _tap(tester, _next);
    expect(server.createCalls, 0);
    expect(find.text('اختر السلالة.'), findsOneWidget);
    expect(find.text('اختر الجنس.'), findsOneWidget);
    // لا خطأ لحقول اختيارية.
    expect(find.textContaining('عنوان الإعلان من'), findsNothing);

    await _fillRequired(tester);
    await _tap(tester, _next);

    expect(server.createCalls, 1);
    expect(server.patches, hasLength(1));
    expect(server.patches.single, {
      'offer_type': 'FIXED_PRICE',
      'breed_id': 2,
      'sex': 'FEMALE',
      'age_months': 36,
      'region_id': 1,
      'city_id': 2,
      'price': 48000,
    });
    expect(find.text('الصور والنشر'), findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('التفاصيل الاختيارية تُحفظ إن كُتبت', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = await _openWizard(tester);
    await _fillRequired(tester);
    await _tap(tester, 'تفاصيل إضافية · اختياري');
    await _type(tester, 'عنوان الإعلان', 'ناقة وضح أصيلة للبيع');
    await _type(tester, 'اللون', 'وضح');
    await _tap(tester, _next);
    expect(
      server.patches.single,
      containsPair('title', 'ناقة وضح أصيلة للبيع'),
    );
    expect(server.patches.single, containsPair('color', 'وضح'));
  });

  testWidgets('عنوان اختياري قصير جدًا يُبلَّغ عنه ولا يمنع إن حُذف', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final server = await _openWizard(tester);
    await _fillRequired(tester);
    await _tap(tester, 'تفاصيل إضافية · اختياري');
    await _type(tester, 'عنوان الإعلان', 'قصير');
    await _tap(tester, _next);
    expect(find.textContaining('عنوان الإعلان من'), findsOneWidget);
    expect(server.patches, isEmpty);

    await _type(tester, 'عنوان الإعلان', '');
    await _tap(tester, _next);
    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('السلالة «أخرى» تظهر حقل الاسم وتخفيه عند تغيير السلالة', (
    tester,
  ) async {
    await _openWizard(tester);

    await _pick(tester, 'السلالة', 'أخرى');
    expect(_field<TextField>('اسم السلالة'), findsOneWidget);
    // القائمة مفتوحة على «أخرى» في آخرها فيصعب النقر على خيار علوي؛ نستدعي التغيير مباشرة.
    tester
        .widget<DropdownButtonFormField<int>>(
          _field<DropdownButtonFormField<int>>('السلالة'),
        )
        .onChanged!(3);
    await tester.pumpAndSettle();
    expect(_field<TextField>('اسم السلالة'), findsNothing);
  });

  testWidgets(
    'مسار المزاد: موعد مستقبلي ومكان وموقع على الخريطة',
    (tester) async {
      // شاشة طويلة ليظهر كل الحقول دون تمرير.
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final server = await _openWizard(tester);
      await _tap(tester, 'مزاد حضوري');
      await _pick(tester, 'السلالة', 'الوضح');
      await _pickString(tester, 'الجنس', 'أنثى');
      await _type(tester, 'العمر · شهر', '٣٦');
      await _pick(tester, 'المنطقة', 'الرياض');
      await _pick(tester, 'المدينة', 'الدرعية');

      // نوع المزاد لا يعرض حقل السعر.
      expect(_field<TextField>('مكان المزاد'), findsOneWidget);
      expect(find.textContaining('السعر المطلوب'), findsNothing);

      await _tap(tester, _next);
      expect(find.text('اكتب اسم المكان أو العنوان.'), findsOneWidget);
      expect(find.text('اختر تاريخًا ووقتًا قادمين.'), findsOneWidget);
      expect(find.text('حدد موقع المزاد على الخريطة.'), findsOneWidget);
      expect(server.patches, isEmpty);

      await _type(tester, 'مكان المزاد', 'سوق الإبل');
      // منتقيا التاريخ والوقت (حواران من Material) لا يُختبران هنا؛ نضبط الموعد
      // بما يضبطانه: لحظة UTC محسوبة من تاريخ ووقت بتوقيت السعودية.
      ProviderScope.containerOf(
          tester.element(find.byType(Scaffold).last),
        ).read(postControllerProvider.notifier)
        ..set(
          'auction_starts_at',
          DraftValidation.auctionMoment(DateTime(2099, 1, 5), 18, 30),
        )
        ..setAll({'auction_lat': 24.713552, 'auction_lng': 46.675297});
      await tester.pumpAndSettle();
      expect(find.text('5/1/2099'), findsOneWidget);
      expect(find.text('6:30 م'), findsOneWidget);
      expect(find.byKey(const ValueKey('location-preview')), findsOneWidget);

      await _tap(tester, _next);
      expect(server.patches.last, containsPair('auction_venue', 'سوق الإبل'));
      expect(
        server.patches.last,
        containsPair('auction_starts_at', '2099-01-05T15:30:00.000Z'),
      );
      expect(find.text('2 / 2'), findsOneWidget);
    },
    skip: !kInPersonAuctionEnabled,
  );

  testWidgets('«مزاد حضوري» موقوف: لا يظهر خيار نوع العرض', (tester) async {
    await _openWizard(tester);
    expect(find.text('نوع العرض'), findsNothing);
    expect(find.text('مزاد حضوري'), findsNothing);
  }, skip: kInPersonAuctionEnabled);

  testWidgets('خطأ الخادم يعرض رسالته ويبقى في الصفحة ثم ينجح إعادة الحفظ', (
    tester,
  ) async {
    final server = FakeListingServer();
    await _openWizard(tester, server: server);
    await _fillRequired(tester);

    server.failNextSave = const PostgrestException(
      message: 'DRAFT_LIMIT_REACHED',
      code: 'P0001',
      details: '{"limit": 20}',
    );
    await _tap(tester, _next);
    expect(find.textContaining('بلغت الحد الأقصى من المسودات'), findsOneWidget);
    expect(find.text('بيانات الإعلان'), findsOneWidget);

    await _tap(tester, _next);
    expect(find.text('الصور والنشر'), findsOneWidget);
  });

  testWidgets('فشل الإنشاء ثم إعادة المحاولة لا ينشئ مسودة ثانية', (
    tester,
  ) async {
    final server = FakeListingServer();
    var fail = true;
    final handlers = {...server.handlers};
    final create = handlers['create_listing_draft']!;
    handlers['create_listing_draft'] = (p) {
      if (fail) {
        fail = false;
        // الخادم أنشأ المسودة لكن الرد ضاع: المحاولة الثانية بالمعرف نفسه.
        create(p);
        throw const PostgrestException(message: 'INTERNAL_ERROR');
      }
      return create(p);
    };
    await pumpApp(
      tester,
      auth: FakeAuthBackend(signedIn: true),
      rpc: FakeRpc(handlers),
    );
    await tester.tap(find.bySemanticsLabel('أضف إعلان'));
    await tester.pumpAndSettle();

    await _fillRequired(tester);
    await _tap(tester, _next);
    expect(find.text('بيانات الإعلان'), findsOneWidget); // بقي في الصفحة
    await _tap(tester, _next);
    expect(find.text('الصور والنشر'), findsOneWidget);
    expect(server.createRequestIds, hasLength(2));
    expect(server.createRequestIds.toSet(), hasLength(1));
  });

  testWidgets('الرجوع من الصفحة الثانية يعيد إلى الأولى بما أُدخل', (
    tester,
  ) async {
    await _openWizard(tester);
    await _fillRequired(tester);
    await _tap(tester, _next);
    await tester.tap(find.byTooltip('رجوع'));
    await tester.pumpAndSettle();
    expect(find.text('بيانات الإعلان'), findsOneWidget);
    expect(find.text('48000'), findsOneWidget);
  });

  testWidgets('المغادرة بلا تغييرات تغلق دون سؤال', (tester) async {
    await _openWizard(tester);
    await tester.tap(find.byTooltip('رجوع'));
    await tester.pumpAndSettle();
    expect(find.text('حفظ المسودة؟'), findsNothing);
    expect(find.text('بيانات الإعلان'), findsNothing);
  });

  testWidgets('المغادرة بتغييرات: D12 يحفظ أو يتجاهل أو يتابع التحرير', (
    tester,
  ) async {
    final server = await _openWizard(tester);
    await _pickString(tester, 'الجنس', 'أنثى');

    await tester.tap(find.byTooltip('رجوع'));
    await tester.pumpAndSettle();
    expect(find.text('حفظ المسودة؟'), findsOneWidget);

    await tester.tap(find.text('متابعة التحرير'));
    await tester.pumpAndSettle();
    expect(find.text('بيانات الإعلان'), findsOneWidget);

    await tester.tap(find.byTooltip('رجوع'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ ومغادرة'));
    await tester.pumpAndSettle();
    expect(server.patches.last, containsPair('sex', 'FEMALE'));
    expect(find.text('بيانات الإعلان'), findsNothing);
  });

  testWidgets('تجاهل التغييرات يغادر دون حفظ', (tester) async {
    final server = await _openWizard(tester);
    await _pickString(tester, 'الجنس', 'ذكر');
    await tester.tap(find.byTooltip('رجوع'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تجاهل التغييرات'));
    await tester.pumpAndSettle();
    expect(find.text('حفظ المسودة؟'), findsNothing);
    expect(server.patches.any((p) => p.containsKey('sex')), isFalse);
  });

  testWidgets('لا تتجاوز الصفحتان الحدود في عرض 320 مع تكبير النص', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
      tester.platformDispatcher.clearTextScaleFactorTestValue();
    });
    await _openWizard(tester);
    expect(tester.takeException(), isNull);
    ProviderScope.containerOf(
      tester.element(find.byType(Scaffold).last),
    ).read(postControllerProvider.notifier).goTo(PostStep.finish);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

/// الحقل [T] داخل خانة التسمية `field:<label>` (التسمية فوق الحقل في التصميم).
Finder _field<T extends Widget>(String label) => find.descendant(
  of: find.byKey(ValueKey('field:$label')),
  matching: find.byType(T),
);
