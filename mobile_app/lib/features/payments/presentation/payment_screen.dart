import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/widgets/app_note.dart';
import '../../../core/widgets/app_snack.dart';
import '../../my_listings/application/my_listings_providers.dart';
import '../application/payments_providers.dart';
import '../data/listing_payment.dart';
import 'moyasar_payment_form.dart';
import 'publish_fee_card.dart';

typedef PaymentFormBuilder =
    Widget Function(
      InAppCheckout checkout,
      ValueChanged<PaymentOutcome> onOutcome,
    );

/// نموذج الدفع؛ يُستبدل في الاختبارات.
final paymentFormBuilderProvider = Provider<PaymentFormBuilder>(
  (ref) =>
      (checkout, onOutcome) => MoyasarPaymentForm(
        key: ValueKey(checkout.paymentId),
        checkout: checkout,
        onOutcome: onOutcome,
      ),
);

/// الدفع داخل التطبيق (TEAM-DEC-021). تُغلق بقيمة `true` حين يؤكد الخادم الدفع.
class PaymentScreen extends ConsumerStatefulWidget {
  const PaymentScreen({
    super.key,
    required this.listingId,
    this.publishes = false,
  });

  final String listingId;

  /// دفع لنشر مسودة: يُنشر الإعلان فور تأكيده.
  final bool publishes;

  @override
  ConsumerState<PaymentScreen> createState() => _PaymentScreenState();
}

class _PaymentScreenState extends ConsumerState<PaymentScreen> {
  InAppCheckout? _checkout;
  String? _loadError;
  String? _note;
  bool _checking = false;

  /// لم يُحسم مصير المحاولة؛ نعرض زر التحقق.
  bool _unresolved = false;

  @override
  void initState() {
    super.initState();
    _start();
  }

  /// كل محاولة مرفوضة تحتاج معرف دفعة جديدًا.
  Future<void> _start() async {
    setState(() {
      _checkout = null;
      _loadError = null;
    });
    try {
      final checkout = await ref
          .read(paymentsRepositoryProvider)
          .startCheckout(widget.listingId);
      if (mounted) setState(() => _checkout = checkout);
    } on AppError catch (e) {
      if (mounted) setState(() => _loadError = errorMessage(e));
    }
  }

  Future<void> _onOutcome(PaymentOutcome outcome) async {
    if (!mounted || outcome == PaymentOutcome.canceled) return;
    final paid = await _confirm();
    if (!mounted || paid) return;
    if (outcome == PaymentOutcome.declined) {
      setState(() {
        _unresolved = false;
        _note =
            'لم تتم عملية الدفع. تحقق من بيانات البطاقة أو جرّب بطاقة أخرى.';
      });
      await _start();
    } else {
      // نُبقي المعرف نفسه: ميسر يرفض تكراره فلا يُخصم المبلغ مرتين.
      setState(() {
        _unresolved = true;
        _note = 'لم يصلنا تأكيد الدفع بعد. تحقق قبل أن تعيد المحاولة.';
      });
    }
  }

  /// يسأل الخادم، ويغلق الشاشة إن تأكد الدفع.
  Future<bool> _confirm() async {
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    setState(() => _checking = true);
    try {
      final result = await ref
          .read(paymentsRepositoryProvider)
          .confirm(widget.listingId);
      if (!mounted || !result.paid) return false;
      ref.invalidate(listingPaymentStatusProvider(widget.listingId));
      ref.invalidate(myListingsProvider);
      messenger.showApp('تم الدفع. شكرًا لك.', kind: AppNoteKind.success);
      navigator.pop(true);
      return true;
    } on AppError {
      return false;
    } finally {
      if (mounted) setState(() => _checking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final checkout = _checkout;

    return Scaffold(
      appBar: AppBar(title: const Text('الدفع')),
      body: SafeArea(
        child: Stack(
          children: [
            ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (checkout != null) ...[
                  PaymentSummary(
                    amountHalalas: checkout.amountHalalas,
                    publishes: widget.publishes,
                  ),
                  const SizedBox(height: 16),
                ],
                if (_note != null) ...[
                  AppNote(_note!, kind: AppNoteKind.error),
                  const SizedBox(height: 12),
                ],
                if (_unresolved) ...[
                  OutlinedButton(
                    key: const ValueKey('payment-verify'),
                    onPressed: _checking ? null : _confirm,
                    child: const Text('تحقق من الدفع الآن'),
                  ),
                  const SizedBox(height: 12),
                ],
                if (_loadError != null) ...[
                  AppNote(_loadError!, kind: AppNoteKind.error),
                  const SizedBox(height: 12),
                  FilledButton(
                    key: const ValueKey('payment-retry'),
                    onPressed: _start,
                    child: const Text('إعادة المحاولة'),
                  ),
                ] else if (checkout == null)
                  const Center(
                    child: Padding(
                      padding: EdgeInsets.all(32),
                      child: CircularProgressIndicator(),
                    ),
                  )
                else
                  ref.watch(paymentFormBuilderProvider)(checkout, _onOutcome),
              ],
            ),
            if (_checking)
              const Positioned.fill(
                child: AbsorbPointer(
                  child: ColoredBox(
                    color: Color(0x66000000),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
