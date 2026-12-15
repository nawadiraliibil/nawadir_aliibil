/// حالة اشتراك الدفع لإعلان المالك (رد `get_listing_payment_status`، العقد 1.7.0).
class ListingPaymentStatus {
  const ListingPaymentStatus({
    required this.listingId,
    required this.enforced,
    required this.amountHalalas,
    required this.periodDays,
    required this.paidUntil,
    required this.active,
    required this.canPay,
  });

  factory ListingPaymentStatus.fromJson(Map<String, dynamic> json) =>
      ListingPaymentStatus(
        listingId: json['listing_id'] as String,
        enforced: json['enforced'] as bool,
        amountHalalas: (json['amount_halalas'] as num).toInt(),
        periodDays: (json['period_days'] as num).toInt(),
        paidUntil: json['paid_until'] == null
            ? null
            : DateTime.parse(json['paid_until'] as String),
        active: json['active'] as bool,
        canPay: json['can_pay'] as bool,
      );

  final String listingId;

  /// هل الدفع مفعّل في المنصة؟ مغلق افتراضيًا فلا تظهر بطاقة الدفع.
  final bool enforced;

  /// المبلغ بالهللات بالريال السعودي (2300 = 23 ريالًا).
  final int amountHalalas;
  final int periodDays;
  final DateTime? paidUntil;

  /// هل الاشتراك ساري الآن؟
  final bool active;

  /// الإعلان بيد المالك (غير مخفي إداريًا) فيمكن الدفع عنه.
  final bool canPay;

  /// البطاقة تظهر حين يفعّل الدفع أو حين يوجد اشتراك مدفوع يستحق العرض.
  bool get visible => enforced || paidUntil != null;
}

/// نتيجة `create-payment` للدفع داخل التطبيق (العقد 1.9.0).
class InAppCheckout {
  const InAppCheckout({
    required this.paymentId,
    required this.amountHalalas,
    required this.publishableKey,
  });

  factory InAppCheckout.fromJson(Map<String, dynamic> json) => InAppCheckout(
    paymentId: json['payment_id'] as String,
    amountHalalas: (json['amount_halalas'] as num).toInt(),
    publishableKey: json['publishable_key'] as String,
  );

  /// معرف صف الدفعة عندنا، ويُرسل إلى ميسر `given_id` فيصير معرف الدفعة هناك.
  final String paymentId;
  final int amountHalalas;

  /// المفتاح العام `pk_…`.
  final String publishableKey;
}

/// نتيجة `confirm-payment`.
class PaymentConfirmation {
  const PaymentConfirmation({required this.paid, required this.paidUntil});

  factory PaymentConfirmation.fromJson(Map<String, dynamic> json) =>
      PaymentConfirmation(
        paid: json['paid'] as bool,
        paidUntil: json['paid_until'] == null
            ? null
            : DateTime.parse(json['paid_until'] as String),
      );

  final bool paid;
  final DateTime? paidUntil;
}
