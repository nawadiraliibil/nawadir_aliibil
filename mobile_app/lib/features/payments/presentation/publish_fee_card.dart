import 'package:flutter/material.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../core/format/money.dart';
import '../data/listing_payment.dart';

/// رسوم النشر قبل الدفع: المبلغ والمدة وما يحدث بعده.
class PublishFeeCard extends StatelessWidget {
  const PublishFeeCard({super.key, required this.status});

  final ListingPaymentStatus status;

  @override
  Widget build(BuildContext context) => _PriceCard(
    title: 'رسوم نشر الإعلان',
    amountHalalas: status.amountHalalas,
    period: 'لمدة ${status.periodDays} يومًا',
    points: const [
      'يُنشر إعلانك مباشرة بعد الدفع',
      'تعدّل إعلانك خلال المدة دون رسوم إضافية',
      'دفع آمن داخل التطبيق',
    ],
  );
}

/// رأس شاشة الدفع.
class PaymentSummary extends StatelessWidget {
  const PaymentSummary({
    super.key,
    required this.amountHalalas,
    required this.publishes,
  });

  final int amountHalalas;
  final bool publishes;

  @override
  Widget build(BuildContext context) => _PriceCard(
    title: 'اشتراك شهري للإعلان',
    amountHalalas: amountHalalas,
    points: [if (publishes) 'يُنشر إعلانك مباشرة بعد نجاح الدفع'],
  );
}

class _PriceCard extends StatelessWidget {
  const _PriceCard({
    required this.title,
    required this.amountHalalas,
    required this.points,
    this.period,
  });

  final String title;
  final int amountHalalas;
  final String? period;
  final List<String> points;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final c = context.colors;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: c.tintGold,
        borderRadius: AppShapes.cardRadius,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 4),
          Wrap(
            crossAxisAlignment: WrapCrossAlignment.end,
            spacing: 8,
            children: [
              Text(
                '${formatHalalas(amountHalalas)} ريالًا',
                style: theme.textTheme.headlineMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (period != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(period!, style: theme.textTheme.bodyMedium),
                ),
            ],
          ),
          for (final point in points)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.check_circle, size: 18, color: c.gold),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(point, style: theme.textTheme.bodySmall),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
