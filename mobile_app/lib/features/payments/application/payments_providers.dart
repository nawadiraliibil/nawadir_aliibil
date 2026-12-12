import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/supabase/rpc.dart';
import '../../../core/supabase/supabase_providers.dart';
import '../data/listing_payment.dart';
import '../data/payments_repository.dart';

/// منفذ دوال Edge؛ يُستبدل في الاختبارات.
final edgeInvokerProvider = Provider<EdgeInvoker>(
  (ref) => edgeInvokerFor(ref.watch(supabaseClientProvider)),
);

final paymentsRepositoryProvider = Provider<PaymentsRepository>(
  (ref) => PaymentsRepository(
    ref.watch(rpcProvider),
    ref.watch(edgeInvokerProvider),
  ),
);

/// حالة اشتراك إعلان. تُبطَل بعد الدفع.
final listingPaymentStatusProvider = FutureProvider.autoDispose
    .family<ListingPaymentStatus, String>(
      (ref, listingId) =>
          ref.watch(paymentsRepositoryProvider).status(listingId),
    );
