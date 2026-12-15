import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/routes.dart';
import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../core/errors/app_error.dart';
import '../../../core/format/money.dart';
import '../../../core/settings/settings_repository.dart';
import '../../../core/widgets/app_note.dart';
import '../../../core/widgets/section_title.dart';
import '../../account/application/account_providers.dart';
import '../../payments/application/payments_providers.dart';
import '../../payments/presentation/publish_fee_card.dart';
import '../../payments/presentation/publish_payment.dart';
import '../application/media_controller.dart';
import '../application/post_controller.dart';
import '../domain/draft_validation.dart';
import 'media_step.dart';
import 'post_steps.dart' show ContactFields;
import 'preview_step.dart' show stepForField;
import 'step_widgets.dart';

/// الصفحة الثانية والأخيرة من «إعلان جديد»: الصور، ورقم التواصل، ثم النشر.
/// ما يرفضه الخادم من بيانات الصفحة الأولى يظهر أزرار انتقال إليها.
class FinishStep extends ConsumerStatefulWidget {
  const FinishStep({
    super.key,
    required this.onSaveDraft,
    this.autoPublish = false,
  });

  final Future<void> Function() onSaveDraft;

  /// يبدأ النشر فور فتح الصفحة (من زر صفحة المسودة).
  final bool autoPublish;

  @override
  ConsumerState<FinishStep> createState() => _FinishStepState();
}

class _FinishStepState extends ConsumerState<FinishStep> {
  String? _mediaBlocker;
  bool _showErrors = false;
  bool _arranging = false;

  /// يمنع تشغيلين متزامنين أثناء الفحوص وشاشة الدفع.
  bool _publishing = false;

  /// أُغلقت شاشة الدفع دون تأكيد.
  bool _unpaid = false;

  /// هل يحتاج الإصلاح العودة إلى الصفحة الأولى بحسب رد الخادم.
  bool _fixDetails = false;

  @override
  void initState() {
    super.initState();
    if (!widget.autoPublish) return;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      // حاجز الحساب يُقرأ قبل أول محاولة.
      await ref.read(myAccountProvider.future);
      if (!mounted) return;
      if (ref.read(myAccountProvider).value?.isSuspended ?? false) return;
      await _publish();
    });
  }

  Future<void> _publish() async {
    if (_publishing) return;
    setState(() => _publishing = true);
    try {
      await _runPublish();
    } finally {
      if (mounted) setState(() => _publishing = false);
    }
  }

  Future<void> _runPublish() async {
    final post = ref.read(postControllerProvider.notifier);
    final form = ref.read(postControllerProvider).form;
    final blocker = mediaBlocker(ref);
    final errors = DraftValidation.contact(form);
    setState(() {
      _mediaBlocker = blocker;
      _showErrors = true;
      _fixDetails = false;
      _unpaid = false;
    });
    if (blocker != null || errors.isNotEmpty || !form.ownerDeclaration) return;

    // حاجز الحساب: ملف ناقص أو نصوص لم يوافق عليها. الخادم يفرضه أيضًا.
    final account = await ref.read(myAccountProvider.future);
    if (!mounted) return;
    if (account != null && account.isSuspended) return;
    if (account != null && account.needsCompletion) {
      final done = await context.push<bool>(Routes.accountComplete);
      if (done != true || !mounted) return;
    }

    setState(() => _arranging = true);
    final arranged = await ref.read(mediaControllerProvider.notifier).arrange();
    if (!mounted) return;
    setState(() => _arranging = false);
    if (!arranged) return;

    // يُكمَل العنوان والوصف والحالة الصحية مما أدخله المعلن إن تركها فارغة.
    final settings = ref.read(publishedSettingsProvider).requireValue;
    post.fillDefaults(
      DraftValidation.defaults(ref.read(postControllerProvider).form, settings),
    );

    if (await post.submit() || !mounted) return;
    final error = ref.read(postControllerProvider).error;
    if (error == null) return;
    switch (error.code) {
      case AppErrorCode.validationFailed:
        final fields = (error.details['fields'] as List? ?? const []).map(
          (e) => e.toString(),
        );
        setState(
          () => _fixDetails = fields.any(
            (f) => stepForField(f) == PostStep.details,
          ),
        );
      case AppErrorCode.mediaNotReady:
        setState(() => _mediaBlocker = 'انتظر اكتمال رفع الصور.');
      case AppErrorCode.paymentRequired:
        await _payThenPublish();
      case AppErrorCode.profileIncomplete || AppErrorCode.policiesNotAccepted:
        ref.invalidate(myAccountProvider);
        await context.push<bool>(Routes.accountComplete);
      default:
        break;
    }
  }

  /// المسودة محفوظة والخادم يطلب الدفع: يدفع المعلن ثم يُنشر الإعلان مباشرة.
  Future<void> _payThenPublish() async {
    final post = ref.read(postControllerProvider.notifier);
    final id = ref.read(postControllerProvider).listingId;
    if (id == null) return;
    // الدفع يسبق فحص الخادم لبيانات الإعلان، فتُفحص هنا قبل أن يدفع المعلن.
    final invalid = DraftValidation.details(
      ref.read(postControllerProvider).form,
      ref.read(publishedSettingsProvider).requireValue,
      DateTime.now(),
    ).isNotEmpty;
    if (invalid) {
      post.goTo(PostStep.finish);
      setState(() => _fixDetails = true);
      return;
    }
    // يمسح خطأ «الدفع مطلوب» قبل فتح شاشة الدفع.
    post.goTo(PostStep.finish);
    final paid = await payForListing(context, ref, id);
    if (!mounted) return;
    if (!paid) {
      setState(() => _unpaid = true);
      return;
    }
    ref.invalidate(listingPaymentStatusProvider(id));
    await post.submit();
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(postControllerProvider);
    final post = ref.read(postControllerProvider.notifier);
    final form = state.form;
    final account = ref.watch(myAccountProvider).value;
    final suspended = account?.isSuspended ?? false;
    final errors = DraftValidation.contact(form);
    final listingId = state.listingId;
    // رسوم النشر: للمسودة فقط، وحين يفعّل الدفع ولا اشتراك ساري.
    final fee = !state.isDraft || listingId == null
        ? null
        : ref.watch(listingPaymentStatusProvider(listingId)).value;
    final due = fee != null && fee.enforced && !fee.active;

    return StepFrame(
      onContinue: suspended ? null : _publish,
      continueLabel: due
          ? 'ادفع ${formatHalalas(fee.amountHalalas)} ريالًا وانشر'
          : 'نشر الإعلان',
      onSaveDraft: widget.onSaveDraft,
      children: [
        if (suspended) ...[
          const AppNote(
            'الحساب موقوف: النشر والتعديل غير متاحين حاليًا.',
            kind: AppNoteKind.error,
          ),
          const SizedBox(height: 12),
        ],
        const SectionTitle('الصور'),
        const SizedBox(height: 8),
        MediaSection(blocker: _mediaBlocker),
        const SizedBox(height: 20),
        const SectionTitle('رقم التواصل'),
        const SizedBox(height: 8),
        ContactFields(errors: errors, show: _showErrors),
        const SizedBox(height: 12),
        DecoratedBox(
          decoration: BoxDecoration(
            color: context.colors.soft,
            borderRadius: BorderRadius.circular(AppShapes.field),
          ),
          child: CheckboxListTile(
            contentPadding: const EdgeInsetsDirectional.only(start: 8, end: 12),
            controlAffinity: ListTileControlAffinity.leading,
            value: form.ownerDeclaration,
            onChanged: state.busy
                ? null
                : (v) => post.set('owner_declaration', v ?? false),
            title: const Text('أقر بصحة البيانات وأحقيتي في العرض'),
          ),
        ),
        if (_showErrors && !form.ownerDeclaration) ...[
          const SizedBox(height: 8),
          const AppNote(
            'أقرّ بصحة البيانات لإتمام النشر.',
            kind: AppNoteKind.error,
          ),
        ],
        if (_fixDetails) ...[
          const SizedBox(height: 8),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: ActionChip(
              label: const Text('عدّل بيانات الإعلان'),
              onPressed: () => post.goTo(PostStep.details),
            ),
          ),
        ],
        if (due) ...[const SizedBox(height: 16), PublishFeeCard(status: fee)],
        if (_unpaid) ...[
          const SizedBox(height: 8),
          const AppNote(
            'لم يكتمل الدفع. إعلانك محفوظ مسودةً، ويُنشر فور الدفع.',
          ),
        ],
        if (_arranging) ...[
          const SizedBox(height: 8),
          const LinearProgressIndicator(),
        ],
      ],
    );
  }
}
