import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/errors/app_error.dart';
import '../../../core/supabase/rpc.dart';
import 'listing_payment.dart';

/// استدعاء دالة Edge بالاسم والجسم؛ يعيد جسم الرد. يُستبدل في الاختبارات.
typedef EdgeInvoker =
    Future<dynamic> Function(String name, Map<String, dynamic> body);

EdgeInvoker edgeInvokerFor(SupabaseClient client) =>
    (name, body) async =>
        (await client.functions.invoke(name, body: body)).data;

/// الدفع الشهري لكل إعلان عبر ميسر (TEAM-DEC-019، TEAM-DEC-021). بيانات البطاقة
/// تذهب من مكتبة ميسر في التطبيق إلى ميسر مباشرة ولا تمر بخادمنا، والخادم وحده
/// يقرر نتيجة الدفع.
class PaymentsRepository {
  PaymentsRepository(this._rpc, this._invoke);

  final RpcCaller _rpc;
  final EdgeInvoker _invoke;

  Future<ListingPaymentStatus> status(String listingId) => guardRpc(() async {
    final res = await _rpc(
      'get_listing_payment_status',
      params: {'p_listing_id': listingId},
    );
    return _parse(res, ListingPaymentStatus.fromJson);
  });

  /// يبدأ محاولة دفع جديدة ويعيد معرفها ومبلغها والمفتاح العام.
  Future<InAppCheckout> startCheckout(String listingId) => guardRpc(() async {
    final res = await _invoke('create-payment', {
      'listing_id': listingId,
      'in_app': true,
    });
    return _parse(res, InAppCheckout.fromJson);
  });

  /// يسأل الخادم هل دُفعت إحدى دفعات الإعلان المعلقة.
  Future<PaymentConfirmation> confirm(String listingId) => guardRpc(() async {
    final res = await _invoke('confirm-payment', {'listing_id': listingId});
    return _parse(res, PaymentConfirmation.fromJson);
  });

  /// رد لا يطابق العقد خطأ توافق لا خطأ شبكة.
  T _parse<T>(Object? res, T Function(Map<String, dynamic>) from) {
    try {
      return from(Map<String, dynamic>.from(res as Map));
    } on TypeError catch (e) {
      throw AppError(AppErrorCode.unknown, cause: e);
    } on FormatException catch (e) {
      throw AppError(AppErrorCode.unknown, cause: e);
    }
  }
}
