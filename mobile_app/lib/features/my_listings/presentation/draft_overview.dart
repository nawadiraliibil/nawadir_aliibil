import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/routes.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../core/format/money.dart';
import '../../../core/widgets/app_badge.dart';
import '../../listing/presentation/media_image.dart';
import '../../payments/application/payments_providers.dart';
import '../../payments/presentation/publish_fee_card.dart';
import '../data/my_listing.dart';
import '../application/my_listings_providers.dart';
import 'my_listings_screen.dart';

/// صفحة المسودة: صورة الغلاف وملخصها، ورسوم النشر، وزر واحد يكمل النشر.
/// الدفع والنشر في صفحة «الصور والنشر» نفسها، بعد اجتياز فحوص الإعلان.
class DraftOverview extends ConsumerWidget {
  const DraftOverview({
    super.key,
    required this.listing,
    required this.title,
    required this.offerLine,
    required this.onDeleted,
  });

  final MyListing listing;
  final String title;
  final String offerLine;
  final VoidCallback onDeleted;

  Future<void> _publish(BuildContext context, WidgetRef ref) async {
    await context.push(
      Uri(
        path: Routes.postAd,
        queryParameters: {'draft': listing.listingId, 'publish': '1'},
      ).toString(),
    );
    if (!context.mounted) return;
    ref.invalidate(listingPaymentStatusProvider(listing.listingId));
    ref.invalidate(myListingsProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final c = context.colors;
    final status = ref
        .watch(listingPaymentStatusProvider(listing.listingId))
        .value;
    final due = status != null && status.enforced && !status.active;
    final paidUntil = status != null && status.active ? status.paidUntil : null;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              ClipRRect(
                borderRadius: AppShapes.cardRadius,
                child: AspectRatio(
                  aspectRatio: 16 / 10,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      ExcludeSemantics(
                        child: MediaImage(
                          bucket: listing.coverBucket,
                          path: listing.coverPath,
                        ),
                      ),
                      const PositionedDirectional(
                        top: 12,
                        start: 12,
                        child: AppBadge(
                          label: 'مسودة',
                          kind: AppBadgeKind.neutral,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Text(title, style: theme.textTheme.headlineSmall),
              if (offerLine.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  offerLine,
                  style: theme.textTheme.titleLarge?.copyWith(color: c.gold),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                'إعلانك محفوظ ولا يظهر للمشترين حتى تنشره.',
                style: theme.textTheme.bodyMedium?.copyWith(color: c.muted),
              ),
              const SizedBox(height: 16),
              if (due) PublishFeeCard(status: status),
              if (paidUntil != null)
                Text(
                  'رسوم النشر مدفوعة حتى ${formatSaudiMoment(paidUntil)}',
                  style: theme.textTheme.bodyMedium?.copyWith(color: c.green),
                ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          resumeListingDraft(context, ref, listing),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('تعديل'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(foregroundColor: c.error),
                      onPressed: () async {
                        final deleted = await confirmDeleteListing(
                          context,
                          ref,
                          listing,
                        );
                        if (deleted && context.mounted) onDeleted();
                      },
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('حذف'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const ValueKey('draft-publish'),
              onPressed: () => _publish(context, ref),
              child: Text(
                due
                    ? 'ادفع ${formatHalalas(status.amountHalalas)} ريالًا وانشر'
                    : 'متابعة ونشر الإعلان',
              ),
            ),
          ),
        ),
      ],
    );
  }
}
