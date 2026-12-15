import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/errors/app_error.dart';
import '../application/payments_providers.dart';
import 'payment_screen.dart';

/// دفع رسوم نشر مسودة. يعيد `true` حين يؤكد الخادم الدفع.
///
/// يسأل الخادم أولًا عن دفعة سابقة (غادر المستخدم أثناء التحقق البنكي) حتى لا
/// يدفع مرتين، وكذلك بعد إغلاق شاشة الدفع دون تأكيد.
Future<bool> payForListing(
  BuildContext context,
  WidgetRef ref,
  String listingId,
) async {
  final payments = ref.read(paymentsRepositoryProvider);
  Future<bool> confirmed() async {
    try {
      return (await payments.confirm(listingId)).paid;
    } on AppError {
      return false;
    }
  }

  if (await confirmed()) return true;
  if (!context.mounted) return false;
  final paid = await Navigator.of(context, rootNavigator: true).push<bool>(
    MaterialPageRoute(
      builder: (_) => PaymentScreen(listingId: listingId, publishes: true),
    ),
  );
  return (paid ?? false) || await confirmed();
}
