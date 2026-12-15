import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:moyasar/moyasar.dart';

import '../../../app/theme/app_theme.dart';
import '../data/listing_payment.dart';

/// معرف تاجر Apple Pay. يطابق `ios/Runner/Runner.entitlements` والشهادة المرفوعة
/// في لوحة ميسر.
const kApplePayMerchantId = String.fromEnvironment(
  'APPLE_PAY_MERCHANT_ID',
  defaultValue: 'merchant.com.nawadiraliibil.app',
);

/// ما تقوله مكتبة ميسر عن المحاولة. ليس إثبات دفع: الخادم وحده يقرر.
enum PaymentOutcome {
  succeeded,

  /// رُفضت قطعًا ولم يُخصم شيء.
  declined,

  /// لا نعرف النتيجة (انقطاع أو مهلة)؛ قد يكون المبلغ خُصم.
  unknown,
  canceled,
}

PaymentOutcome paymentOutcome(Object? result) => switch (result) {
  PaymentResponse(:final status) => switch (status) {
    PaymentStatus.paid ||
    PaymentStatus.authorized ||
    PaymentStatus.captured => PaymentOutcome.succeeded,
    PaymentStatus.failed => PaymentOutcome.declined,
    PaymentStatus.initiated => PaymentOutcome.unknown,
  },
  PaymentCanceledError() => PaymentOutcome.canceled,
  ValidationError() ||
  AuthError() ||
  UnprocessableTokenError() => PaymentOutcome.declined,
  _ => PaymentOutcome.unknown,
};

/// زر Apple Pay (على iOS) ونموذج البطاقة من مكتبة ميسر. حقول البطاقة وطلب الدفع
/// داخل المكتبة، فلا يقرأ التطبيق بياناتها ولا يخزنها.
class MoyasarPaymentForm extends StatelessWidget {
  const MoyasarPaymentForm({
    super.key,
    required this.checkout,
    required this.onOutcome,
  });

  final InAppCheckout checkout;
  final ValueChanged<PaymentOutcome> onOutcome;

  PaymentConfig get _config => PaymentConfig(
    publishableApiKey: checkout.publishableKey,
    amount: checkout.amountHalalas,
    description: 'اشتراك شهري لإعلان — نوادر الإبل',
    givenID: checkout.paymentId,
    metadata: {'payment_id': checkout.paymentId},
    supportedNetworks: const [
      PaymentNetwork.mada,
      PaymentNetwork.visa,
      PaymentNetwork.masterCard,
    ],
    creditCard: CreditCardConfig(saveCard: false, manual: false),
    applePay: ApplePayConfig(
      merchantId: kApplePayMerchantId,
      label: 'نوادر الإبل',
      manual: false,
      saveCard: false,
    ),
  );

  void _onResult(Object? result) => onOutcome(paymentOutcome(result));

  @override
  Widget build(BuildContext context) {
    final config = _config;
    // نموذج المكتبة بنصوص سوداء وحقول بيضاء ثابتة؛ نعرضه على سطح فاتح في
    // الوضعين حتى يبقى مقروءًا.
    return Theme(
      data: AppTheme.light,
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // يخفي نفسه على غير iOS وعلى جهاز لا يدعم Apple Pay.
              ApplePay(
                config: config,
                onPaymentResult: _onResult,
                buttonType: ApplePayButtonType.buy,
              ),
              if (defaultTargetPlatform == TargetPlatform.iOS)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 16),
                  child: Text(
                    'أو ادفع بالبطاقة',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.black54),
                  ),
                ),
              CreditCard(
                config: config,
                onPaymentResult: _onResult,
                locale: const Localization.ar(),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
