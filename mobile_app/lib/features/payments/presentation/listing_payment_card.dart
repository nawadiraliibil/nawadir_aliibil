import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/app_colors.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/errors/error_messages.dart';
import '../../../core/format/money.dart';
import '../../../core/widgets/app_note.dart';
import '../../../core/widgets/app_snack.dart';
import '../../browse/presentation/listing_detail_screen.dart'
    show externalLauncherProvider;
import '../../my_listings/application/my_listings_providers.dart';
import '../application/payments_providers.dart';

/// بطاقة الاشتراك الشهري لإعلان في «إعلاناتي» (TEAM-DEC-019).
///
/// تظهر فقط حين يفعّل الدفع في المنصة أو يوجد اشتراك مدفوع. الدفع في صفحة ميسر
/// المستضافة بالمتصفح؛ عند عودة التطبيق للواجهة نسأل الخادم عن النتيجة.
class ListingPaymentCard extends ConsumerStatefulWidget {
  const ListingPaymentCard({super.key, required this.listingId});

  final String listingId;

  @override
  ConsumerState<ListingPaymentCard> createState() => _ListingPaymentCardState();
}

class _ListingPaymentCardState extends ConsumerState<ListingPaymentCard>
    with WidgetsBindingObserver {
  bool _busy = false;

  /// فتحنا صفحة الدفع ولم نتحقق من نتيجتها بعد.
  bool _awaiting = false;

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
    if (state == AppLifecycleState.resumed && _awaiting && !_busy) {
      _check(quiet: false);
    }
  }

  Future<void> _pay() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final checkout = await ref
          .read(paymentsRepositoryProvider)
          .startCheckout(widget.listingId);
      final opened = await ref.read(externalLauncherProvider)(
        checkout.checkoutUrl,
      );
      if (opened) {
        _awaiting = true;
      } else {
        messenger.showApp('تعذّر فتح صفحة الدفع.', kind: AppNoteKind.error);
      }
    } on AppError catch (e) {
      messenger.showApp(errorMessage(e), kind: AppNoteKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// يسأل الخادم عن نتيجة الدفع. [quiet] يخفي رسالة «لم يصل التأكيد».
  Future<void> _check({required bool quiet}) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      final result = await ref
          .read(paymentsRepositoryProvider)
          .confirm(widget.listingId);
      if (result.paid) {
        _awaiting = false;
        ref.invalidate(listingPaymentStatusProvider(widget.listingId));
        ref.invalidate(myListingsProvider);
        messenger.showApp('تم الدفع. شكرًا لك.', kind: AppNoteKind.success);
      } else if (!quiet) {
        messenger.showApp(
          'لم يصلنا تأكيد الدفع بعد. إن أتممته فسيُفعَّل اشتراكك خلال لحظات.',
          kind: AppNoteKind.info,
        );
      }
    } on AppError catch (e) {
      if (!quiet) messenger.showApp(errorMessage(e), kind: AppNoteKind.error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(listingPaymentStatusProvider(widget.listingId));
    // الدفع ميزة جانبية: فشل قراءتها لا يعطل شاشة الإعلان.
    final s = status.value;
    if (s == null || !s.canPay || !s.visible) return const SizedBox.shrink();

    final theme = Theme.of(context);
    final c = context.colors;
    final price = '${formatHalalas(s.amountHalalas)} ريالًا';
    final paidUntil = s.paidUntil;

    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: c.tintGold,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('الاشتراك الشهري', style: theme.textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                s.active && paidUntil != null
                    ? 'مدفوع حتى ${formatSaudiMoment(paidUntil)}'
                    : '$price في الشهر لكل إعلان',
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const ValueKey('pay-button'),
                  onPressed: _busy ? null : _pay,
                  child: Text(
                    s.active ? 'تجديد الاشتراك ($price)' : 'ادفع $price',
                  ),
                ),
              ),
              if (_awaiting)
                TextButton(
                  key: const ValueKey('pay-check'),
                  onPressed: _busy ? null : () => _check(quiet: false),
                  child: const Text('أتممت الدفع؟ تحقق الآن'),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
