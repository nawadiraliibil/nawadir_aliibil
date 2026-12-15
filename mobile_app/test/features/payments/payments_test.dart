import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moyasar/moyasar.dart';
import 'package:nawadir_aliibil/app/theme/app_theme.dart';
import 'package:nawadir_aliibil/core/errors/app_error.dart';
import 'package:nawadir_aliibil/core/errors/error_messages.dart';
import 'package:nawadir_aliibil/core/format/money.dart';
import 'package:nawadir_aliibil/core/supabase/rpc.dart';
import 'package:nawadir_aliibil/features/payments/application/payments_providers.dart';
import 'package:nawadir_aliibil/features/payments/data/listing_payment.dart';
import 'package:nawadir_aliibil/features/payments/data/payments_repository.dart';
import 'package:nawadir_aliibil/features/payments/presentation/listing_payment_card.dart';
import 'package:nawadir_aliibil/features/payments/presentation/moyasar_payment_form.dart';
import 'package:nawadir_aliibil/features/payments/presentation/payment_screen.dart';

import '../../helpers/fake_rpc.dart';

const _listing = '4670cf73-a453-4293-927d-d97e0a512f14';

Map<String, dynamic> _status({
  bool enforced = true,
  bool active = false,
  String? paidUntil,
  bool canPay = true,
}) => {
  'listing_id': _listing,
  'enforced': enforced,
  'amount_halalas': 2300,
  'currency': 'SAR',
  'period_days': 30,
  'paid_until': paidUntil,
  'active': active,
  'can_pay': canPay,
};

class _Edge {
  _Edge({this.confirmPaid = false});

  final bool confirmPaid;
  final calls = <(String, Map<String, dynamic>)>[];

  Future<dynamic> call(String name, Map<String, dynamic> body) async {
    calls.add((name, body));
    return switch (name) {
      'create-payment' => {
        'payment_id': 'pay-${calls.where((c) => c.$1 == name).length}',
        'amount_halalas': 2300,
        'publishable_key': 'pk_test_fake',
      },
      'confirm-payment' => {
        'paid': confirmPaid,
        'paid_until': confirmPaid ? '2026-12-07T10:00:00Z' : null,
      },
      _ => throw StateError('edge غير مضبوط: $name'),
    };
  }
}

void main() {
  _moyasarFormTests();

  group('المبلغ', () {
    test('الهللات إلى ريالات', () {
      expect(formatHalalas(2300), '23');
      expect(formatHalalas(2350), '23.50');
    });
  });

  group('رمز الخطأ PAYMENT_REQUIRED', () {
    test('رسالة بالمبلغ من التفاصيل، وبدونه تبقى مفهومة', () {
      final withAmount = errorMessage(
        const AppError(
          AppErrorCode.paymentRequired,
          details: {'amount_halalas': 2300, 'currency': 'SAR'},
        ),
      );
      expect(withAmount, contains('23 ريالًا'));
      expect(withAmount, contains('إعلاناتي'));
      expect(
        errorMessage(const AppError(AppErrorCode.paymentRequired)),
        isNot(contains('null')),
      );
    });

    test('يُحلَّل من رد PostgREST', () {
      expect(
        AppErrorCode.tryParse('PAYMENT_REQUIRED'),
        AppErrorCode.paymentRequired,
      );
    });
  });

  group('النموذج والمستودع', () {
    test('يحلل رد الحالة، ويخفي البطاقة حين لا إنفاذ ولا اشتراك', () {
      final s = ListingPaymentStatus.fromJson(
        _status(active: true, paidUntil: '2026-12-31T00:00:00Z'),
      );
      expect(s.amountHalalas, 2300);
      expect(s.active, isTrue);
      expect(s.paidUntil, DateTime.utc(2026, 12, 31));
      expect(
        ListingPaymentStatus.fromJson(_status(enforced: false)).visible,
        isFalse,
      );
    });

    test('ينادي الدوال بالمعاملات الصحيحة', () async {
      final rpc = FakeRpc({'get_listing_payment_status': (_) => _status()});
      final edge = _Edge(confirmPaid: true);
      final repo = PaymentsRepository(rpc.caller, edge.call);

      await repo.status(_listing);
      expect(rpc.paramsOf('get_listing_payment_status').single, {
        'p_listing_id': _listing,
      });

      final checkout = await repo.startCheckout(_listing);
      expect(checkout.paymentId, 'pay-1');
      expect(checkout.publishableKey, 'pk_test_fake');
      expect(edge.calls.single.$1, 'create-payment');
      expect(edge.calls.single.$2, {'listing_id': _listing, 'in_app': true});

      final confirmation = await repo.confirm(_listing);
      expect(confirmation.paid, isTrue);
      expect(confirmation.paidUntil, DateTime.utc(2026, 12, 7, 10));
    });

    test('رد لا يطابق العقد يصير خطأ توافق', () async {
      final repo = PaymentsRepository(
        FakeRpc({
          'get_listing_payment_status': (_) => {'x': 1},
        }).caller,
        _Edge().call,
      );
      await expectLater(
        repo.status(_listing),
        throwsA(
          isA<AppError>().having((e) => e.code, 'code', AppErrorCode.unknown),
        ),
      );
    });
  });

  group('نتيجة مكتبة ميسر', () {
    test('الإلغاء والرفض والانقطاع لا تعد نجاحًا', () {
      expect(paymentOutcome(PaymentCanceledError()), PaymentOutcome.canceled);
      expect(paymentOutcome(AuthError('x')), PaymentOutcome.declined);
      expect(paymentOutcome(NetworkError()), PaymentOutcome.unknown);
      expect(paymentOutcome(null), PaymentOutcome.unknown);
    });
  });

  group('بطاقة الدفع', () {
    /// نموذج مزيف مكان نموذج ميسر: زر لكل نتيجة.
    Widget fakeForm(
      InAppCheckout checkout,
      ValueChanged<PaymentOutcome> onOutcome,
    ) => Column(
      children: [
        Text(checkout.paymentId),
        for (final o in PaymentOutcome.values)
          TextButton(
            key: ValueKey('fake-${o.name}'),
            onPressed: () => onOutcome(o),
            child: Text(o.name),
          ),
      ],
    );

    Future<_Edge> pump(
      WidgetTester tester, {
      required Map<String, dynamic> status,
      bool confirmPaid = false,
    }) async {
      final edge = _Edge(confirmPaid: confirmPaid);
      final rpc = FakeRpc({'get_listing_payment_status': (_) => status});
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            rpcProvider.overrideWithValue(rpc.caller),
            edgeInvokerProvider.overrideWithValue(edge.call),
            paymentFormBuilderProvider.overrideWithValue(fakeForm),
          ],
          child: MaterialApp(
            theme: AppTheme.light,
            home: const Scaffold(body: ListingPaymentCard(listingId: _listing)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return edge;
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      await tester.tap(find.byKey(ValueKey(key)));
      await tester.pumpAndSettle();
    }

    testWidgets('لا تظهر حين الدفع غير مفعّل ولا اشتراك', (tester) async {
      await pump(tester, status: _status(enforced: false));
      expect(find.byKey(const ValueKey('pay-button')), findsNothing);
    });

    testWidgets('لا تظهر لإعلان لا يحق الدفع عنه (مخفي)', (tester) async {
      await pump(tester, status: _status(canPay: false));
      expect(find.byKey(const ValueKey('pay-button')), findsNothing);
    });

    testWidgets('تعرض 23 ريالًا وتفتح شاشة الدفع داخل التطبيق', (tester) async {
      final edge = await pump(tester, status: _status());
      expect(find.text('ادفع 23 ريالًا'), findsOneWidget);
      expect(find.text('23 ريالًا في الشهر لكل إعلان'), findsOneWidget);

      await tapKey(tester, 'pay-button');

      expect(find.byType(PaymentScreen), findsOneWidget);
      expect(edge.calls.single.$1, 'create-payment');
      expect(find.text('pay-1'), findsOneWidget);
    });

    testWidgets('نجاح يؤكده الخادم يغلق الشاشة', (tester) async {
      final edge = await pump(tester, status: _status(), confirmPaid: true);
      await tapKey(tester, 'pay-button');
      await tapKey(tester, 'fake-succeeded');

      expect(edge.calls.map((c) => c.$1), [
        'create-payment',
        'confirm-payment',
      ]);
      expect(find.byType(PaymentScreen), findsNothing);
      expect(find.text('تم الدفع. شكرًا لك.'), findsOneWidget);
    });

    testWidgets('نجاح لا يؤكده الخادم لا يعد دفعًا', (tester) async {
      await pump(tester, status: _status());
      await tapKey(tester, 'pay-button');
      await tapKey(tester, 'fake-succeeded');

      expect(find.byType(PaymentScreen), findsOneWidget);
      expect(find.text('تم الدفع. شكرًا لك.'), findsNothing);
      expect(find.byKey(const ValueKey('payment-verify')), findsOneWidget);
      // المعرف نفسه حتى لا يُخصم مرتين.
      expect(find.text('pay-1'), findsOneWidget);
    });

    testWidgets('الرفض يبدأ محاولة بمعرف جديد', (tester) async {
      await pump(tester, status: _status());
      await tapKey(tester, 'pay-button');
      await tapKey(tester, 'fake-declined');

      expect(find.textContaining('لم تتم عملية الدفع'), findsOneWidget);
      expect(find.text('pay-2'), findsOneWidget);
    });

    testWidgets('الإلغاء لا يسأل الخادم، والخروج يبقي زر التحقق', (
      tester,
    ) async {
      final edge = await pump(tester, status: _status());
      await tapKey(tester, 'pay-button');
      await tapKey(tester, 'fake-canceled');
      expect(edge.calls.map((c) => c.$1), ['create-payment']);

      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('pay-check')), findsOneWidget);
    });

    testWidgets('اشتراك ساري: يعرض الانتهاء ويعرض زر التجديد', (tester) async {
      await pump(
        tester,
        status: _status(active: true, paidUntil: '2099-01-05T15:30:00Z'),
      );
      expect(find.textContaining('مدفوع حتى 5/1/2099'), findsOneWidget);
      expect(find.text('تجديد الاشتراك (23 ريالًا)'), findsOneWidget);
    });
  });
}

void _moyasarFormTests() {
  testWidgets('نموذج ميسر يعرض حقول البطاقة بالعربية وبالمبلغ', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.dark,
        home: Scaffold(
          body: ListView(
            children: [
              MoyasarPaymentForm(
                checkout: const InAppCheckout(
                  paymentId: '7b0e4f3a-1111-4222-8333-944455556666',
                  amountHalalas: 2300,
                  publishableKey: 'pk_test_fake',
                ),
                onOutcome: (_) {},
              ),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(CreditCard), findsOneWidget);
    expect(find.text('الاسم على البطاقة'), findsWidgets);
    expect(find.text('23.00'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
