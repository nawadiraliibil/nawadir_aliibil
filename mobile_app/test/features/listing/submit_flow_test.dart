import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:nawadir_aliibil/core/errors/app_error.dart';
import 'package:nawadir_aliibil/features/listing/application/post_controller.dart';
import 'package:nawadir_aliibil/features/listing/data/media_models.dart';
import 'package:nawadir_aliibil/features/listing/presentation/preview_step.dart';
import 'package:nawadir_aliibil/features/payments/application/payments_providers.dart';
import 'package:nawadir_aliibil/features/payments/presentation/moyasar_payment_form.dart';
import 'package:nawadir_aliibil/features/payments/presentation/payment_screen.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../helpers/fake_auth_backend.dart';
import '../../helpers/fake_media.dart';
import '../../helpers/fake_rpc.dart';
import '../../helpers/pump_app.dart';

/// ما أدخله المعلن في الصفحة الأولى: الإلزامي فقط، دون عنوان ولا وصف.
const _requiredForm = <String, Object?>{
  'offer_type': 'FIXED_PRICE',
  'breed_id': 2,
  'sex': 'FEMALE',
  'age_months': 36,
  'region_id': 1,
  'city_id': 2,
  'price': 48000,
  'contact_phone': '0500000009',
};

const _declare = 'أقر بصحة البيانات وأحقيتي في العرض';

ProviderContainer _container(WidgetTester tester) =>
    ProviderScope.containerOf(tester.element(find.byType(Scaffold).last));

/// يفتح المعالج، يحفظ الصفحة الأولى، ثم يصل إلى صفحة الصور والنشر ويضيف
/// ثلاث صور جاهزة.
Future<FakeListingServer> _openFinish(
  WidgetTester tester, {
  Map<String, dynamic>? account,
  Map<String, Object?> form = _requiredForm,
  FakeListingServer? server,
  bool withPhotos = true,
  List<Override> overrides = const [],
}) async {
  // شاشة طويلة: القائمة كسولة ولا تبني ما خارج الإطار.
  tester.view.physicalSize = const Size(800, 2600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final s = server ?? FakeListingServer();
  final rpc = FakeRpc({
    ...s.handlers,
    'get_my_account': (_) => account ?? fixture('account-ready'),
    'update_my_profile': (_) => <String, dynamic>{},
    'accept_policies': (_) => <String, dynamic>{},
  });
  await pumpApp(
    tester,
    auth: FakeAuthBackend(signedIn: true),
    rpc: rpc,
    media: FakeMediaBackend(),
    extraOverrides: overrides,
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
  final post = _container(tester).read(postControllerProvider.notifier);
  post.setAll(form);
  // ما تحفظه الصفحة الأولى عند «التالي».
  await post.save({'offer_type'});
  s.patches.clear();
  post.goTo(PostStep.finish);
  await tester.pumpAndSettle();
  if (withPhotos) {
    await tester.tap(find.text('إضافة صور'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('من المعرض'));
    await tester.pumpAndSettle();
  }
  return s;
}

Future<void> _tapText(WidgetTester tester, String text) async {
  final f = find.text(text);
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  test('كل حقل يرده الخادم يوجَّه إلى صفحته', () {
    expect(stepForField('title'), PostStep.details);
    expect(stepForField('breed_note'), PostStep.details);
    expect(stepForField('health_notes'), PostStep.details);
    expect(stepForField('city_id'), PostStep.details);
    expect(stepForField('auction_starts_at'), PostStep.details);
    expect(stepForField('price'), PostStep.details);
    expect(stepForField('offer_type'), PostStep.details);
    expect(stepForField('contact_channels'), PostStep.finish);
    expect(stepForField('images'), PostStep.finish);
    expect(stepForField('cover'), PostStep.finish);
  });

  testWidgets('الصفحة الثانية: صور ورقم تواصل وإقرار وزر نشر فقط', (
    tester,
  ) async {
    await _openFinish(tester);
    expect(find.text('الصور والنشر'), findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
    expect(find.text('الصور'), findsOneWidget);
    expect(find.text('رقم التواصل'), findsOneWidget);
    expect(find.text(_declare), findsOneWidget);
    expect(find.text('نشر الإعلان'), findsOneWidget);
  });

  testWidgets('لا إرسال قبل الإقرار', (tester) async {
    final server = await _openFinish(tester);
    await _tapText(tester, 'نشر الإعلان');
    expect(server.submitRequestIds, isEmpty);
    expect(find.text('أقرّ بصحة البيانات لإتمام النشر.'), findsOneWidget);
    expect(find.text('تم نشر إعلانك'), findsNothing);
  });

  testWidgets('لا إرسال دون رقم تواصل', (tester) async {
    final server = await _openFinish(
      tester,
      form: {..._requiredForm, 'contact_phone': null},
    );
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');
    expect(
      find.text('أدخل رقم اتصال أو رقم واتساب على الأقل.'),
      findsOneWidget,
    );
    expect(server.submitRequestIds, isEmpty);
  });

  testWidgets('لا إرسال دون الحد الأدنى من الصور', (tester) async {
    final server = await _openFinish(tester, withPhotos: false);
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');
    expect(find.text('أضف 3 صور على الأقل.'), findsOneWidget);
    expect(server.submitRequestIds, isEmpty);
  });

  testWidgets('الإقرار ثم النشر: يكمل الاختياري تلقائيًا ويعرض شاشة الإرسال', (
    tester,
  ) async {
    final server = await _openFinish(tester);
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');

    // العنوان والوصف والحالة الصحية لم يكتبها المعلن: تُرسل مولَّدة.
    final patch = server.patches.last;
    expect(patch, containsPair('owner_declaration', true));
    expect(patch['title'], isA<String>());
    expect((patch['title'] as String).length, greaterThanOrEqualTo(10));
    expect((patch['description'] as String).length, greaterThanOrEqualTo(20));
    expect(patch['health_notes'], isNotEmpty);
    expect(server.submitRequestIds, hasLength(1));
    expect(find.text('تم نشر إعلانك'), findsOneWidget);
    expect(
      find.text(
        'إعلانك ظاهر الآن للجميع. تجد حالته وتستطيع تعديله أو إيقافه من «إعلاناتي».',
      ),
      findsOneWidget,
    );

    await tester.tap(find.text('إعلاناتي'));
    await tester.pumpAndSettle();
    expect(find.text('لا توجد إعلانات بعد'), findsOneWidget);
  });

  testWidgets('ما كتبه المعلن لا يُستبدل بالمولَّد', (tester) async {
    final server = await _openFinish(
      tester,
      form: {
        ..._requiredForm,
        'title': 'ناقة وضح أصيلة للبيع',
        'description': 'ناقة هادئة الطباع ومعتادة على الحلب',
        'health_notes': 'لا توجد عيوب معروفة',
      },
    );
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');
    final patch = server.patches.last;
    expect(patch, containsPair('title', 'ناقة وضح أصيلة للبيع'));
    expect(
      patch,
      containsPair('description', 'ناقة هادئة الطباع ومعتادة على الحلب'),
    );
    expect(patch, containsPair('health_notes', 'لا توجد عيوب معروفة'));
    expect(find.text('تم نشر إعلانك'), findsOneWidget);
  });

  testWidgets('انقطاع أثناء الإرسال ثم إعادة المحاولة بمعرف الطلب نفسه', (
    tester,
  ) async {
    final server = FakeListingServer()
      ..submitFailures.add(const PostgrestException(message: 'INTERNAL_ERROR'));
    await _openFinish(tester, server: server);
    await _tapText(tester, _declare);

    await _tapText(tester, 'نشر الإعلان');
    expect(find.textContaining('حدث خطأ غير متوقع'), findsOneWidget);
    expect(find.text('تم نشر إعلانك'), findsNothing);

    await _tapText(tester, 'نشر الإعلان');
    expect(find.text('تم نشر إعلانك'), findsOneWidget);
    expect(server.submitRequestIds, hasLength(2));
    expect(server.submitRequestIds.toSet(), hasLength(1));
  });

  testWidgets('رفض الخادم لبيانات الصفحة الأولى يعرض زر العودة إليها', (
    tester,
  ) async {
    final server = FakeListingServer()
      ..submitFailures.add(
        const PostgrestException(
          message: 'VALIDATION_FAILED',
          code: 'P0001',
          details: '{"fields": ["title", "contact_phone"]}',
        ),
      );
    await _openFinish(tester, server: server);
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');

    expect(find.textContaining('تحقق من البيانات'), findsOneWidget);
    expect(find.text('عدّل بيانات الإعلان'), findsOneWidget);

    await _tapText(tester, 'عدّل بيانات الإعلان');
    expect(find.text('1 / 2'), findsOneWidget);
  });

  testWidgets('MEDIA_NOT_READY يعرض تنبيه الصور في الصفحة نفسها', (
    tester,
  ) async {
    final server = FakeListingServer()
      ..submitFailures.add(
        const PostgrestException(message: 'MEDIA_NOT_READY', code: 'P0001'),
      );
    await _openFinish(tester, server: server);
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');
    expect(find.text('انتظر اكتمال رفع الصور.'), findsOneWidget);
    expect(find.text('2 / 2'), findsOneWidget);
  });

  testWidgets('تحديد حد الإرسال RATE_LIMITED يعرض رسالته', (tester) async {
    final server = FakeListingServer()
      ..submitFailures.add(
        const PostgrestException(
          message: 'RATE_LIMITED',
          code: 'P0001',
          details: '{"limit": 5, "window_hours": 24}',
        ),
      );
    await _openFinish(tester, server: server);
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');
    expect(find.textContaining('تجاوزت الحد المسموح'), findsOneWidget);
  });

  testWidgets('حساب غير مكتمل: تفتح شاشة الإكمال ثم يتابع الإرسال', (
    tester,
  ) async {
    final account = Map<String, dynamic>.from(fixture('account-new') as Map);
    final server = FakeListingServer();
    await _openFinish(tester, account: account, server: server);
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');

    // A04 مفتوحة فوق المعالج، ولم يرسل شيء بعد.
    expect(find.text('إكمال الحساب'), findsWidgets);
    expect(server.submitRequestIds, isEmpty);

    await tester.enterText(find.byType(TextField), 'سالم');
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الرياض').last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('policy-check-TERMS')));
    await tester.tap(find.byKey(const ValueKey('policy-check-PRIVACY')));
    await tester.pump();
    await tester.tap(find.text('حفظ ومتابعة'));
    await tester.pumpAndSettle();

    // عاد إلى المعالج وأكمل الإرسال تلقائيًا.
    expect(server.submitRequestIds, hasLength(1));
    expect(find.text('تم نشر إعلانك'), findsOneWidget);
  });

  testWidgets('الدفع مطلوب: يدفع ثم يُنشر الإعلان مباشرة', (tester) async {
    final server = FakeListingServer()
      ..submitFailures.add(
        const PostgrestException(message: 'PAYMENT_REQUIRED', code: 'P0001'),
      );
    var confirms = 0;
    await _openFinish(
      tester,
      server: server,
      overrides: [
        // لا دفعة سابقة في السؤال الأول، والثاني يجدها مدفوعة.
        edgeInvokerProvider.overrideWithValue((name, body) async {
          if (name == 'create-payment') {
            return {
              'payment_id': 'pay-1',
              'amount_halalas': 2300,
              'publishable_key': 'pk_test_fake',
            };
          }
          return {'paid': ++confirms > 1, 'paid_until': null};
        }),
        paymentFormBuilderProvider.overrideWithValue(
          (checkout, onOutcome) => TextButton(
            onPressed: () => onOutcome(PaymentOutcome.succeeded),
            child: const Text('ادفع الآن'),
          ),
        ),
      ],
    );
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');

    expect(find.byType(PaymentScreen), findsOneWidget);
    expect(find.text('يُنشر إعلانك مباشرة بعد نجاح الدفع'), findsOneWidget);
    await _tapText(tester, 'ادفع الآن');

    expect(find.byType(PaymentScreen), findsNothing);
    expect(find.text('تم نشر إعلانك'), findsOneWidget);
    expect(server.submitRequestIds, hasLength(2));
  });

  testWidgets('إغلاق شاشة الدفع يبقي المسودة دون نشر', (tester) async {
    final server = FakeListingServer()
      ..submitFailures.add(
        const PostgrestException(message: 'PAYMENT_REQUIRED', code: 'P0001'),
      );
    await _openFinish(
      tester,
      server: server,
      overrides: [
        edgeInvokerProvider.overrideWithValue(
          (name, body) async => name == 'create-payment'
              ? {
                  'payment_id': 'pay-1',
                  'amount_halalas': 2300,
                  'publishable_key': 'pk_test_fake',
                }
              : {'paid': false, 'paid_until': null},
        ),
        paymentFormBuilderProvider.overrideWithValue(
          (checkout, onOutcome) => const SizedBox(),
        ),
      ],
    );
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');
    await tester.tap(find.byType(BackButton));
    await tester.pumpAndSettle();

    expect(find.textContaining('لم يكتمل الدفع'), findsOneWidget);
    expect(find.text('تم نشر إعلانك'), findsNothing);
    expect(server.submitRequestIds, hasLength(1));
  });

  testWidgets('الحساب الموقوف: تنبيه H08 ولا زر نشر', (tester) async {
    final account = Map<String, dynamic>.from(fixture('account-ready') as Map)
      ..['status'] = 'SUSPENDED';
    final server = await _openFinish(tester, account: account);
    expect(find.textContaining('الحساب موقوف'), findsOneWidget);
    expect(find.text('نشر الإعلان'), findsNothing);
    expect(server.submitRequestIds, isEmpty);
  });

  testWidgets('خطأ AppError من الحفظ لا يمر كإرسال', (tester) async {
    final server = FakeListingServer();
    await _openFinish(tester, server: server);
    // حفظ الحقول والإقرار قبل الإرسال هو الذي يفشل.
    server.failNextSave = const PostgrestException(
      message: 'ACCOUNT_SUSPENDED',
    );
    await _tapText(tester, _declare);
    await _tapText(tester, 'نشر الإعلان');
    expect(find.textContaining('حسابك معلّق'), findsOneWidget);
    expect(server.submitRequestIds, isEmpty);
    expect(
      _container(tester).read(postControllerProvider).error?.code,
      AppErrorCode.accountSuspended,
    );
  });
}
