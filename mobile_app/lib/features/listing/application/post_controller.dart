import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/app_error.dart';
import '../../my_listings/application/my_listings_providers.dart';
import '../data/draft_form.dart';
import '../data/listing_repository.dart';

/// صفحتا معالج «إعلان جديد»: [details] البيانات والموقع والسعر أو المزاد،
/// ثم [finish] الصور والتواصل والنشر. [number] ترقيم «n / 2».
enum PostStep {
  details(1),
  finish(2);

  const PostStep(this.number);
  final int number;

  static const total = 2;
}

class PostState {
  const PostState({
    this.form = const DraftForm({"offer_type": DraftForm.offerFixed}),
    this.saved = const DraftForm(),
    this.listingId,
    this.step = PostStep.details,
    this.busy = false,
    this.error,
    this.submitted = false,
    this.prefill = const {},
    this.isDraft = true,
  });

  /// ما يراه المستخدم الآن.
  final DraftForm form;

  /// آخر نسخة أكدها الخادم.
  final DraftForm saved;

  /// معرف المسودة في الخادم بعد أول حفظ.
  final String? listingId;
  final PostStep step;
  final bool busy;
  final AppError? error;

  /// هل الإعلان مسودة لم تُنشر بعد؟ الدفع يشترط لنشر المسودة فقط، لا لتعديل
  /// المنشور.
  final bool isDraft;

  /// نُشر الإعلان مباشرة (D11).
  final bool submitted;

  /// ما ملأه التطبيق من موقع الجهاز (المنطقة والمدينة) دون تدخل المستخدم.
  final Map<String, Object?> prefill;

  /// هل في الجهاز ما لم يحفظ بعد.
  bool get dirty {
    final patch = form.diff(saved, DraftKeys.all);
    // النوع الافتراضي «سعر محدد» ليس تغييرًا من المستخدم.
    if (saved.offerType == null && form.offerType == DraftForm.offerFixed) {
      patch.remove("offer_type");
    }
    // ما مُلئ تلقائيًا من الموقع ولم يغيره المستخدم ليس تغييرًا منه.
    patch.removeWhere(
      (k, _) => prefill.containsKey(k) && form.values[k] == prefill[k],
    );
    return patch.isNotEmpty;
  }

  PostState copyWith({
    DraftForm? form,
    DraftForm? saved,
    String? listingId,
    PostStep? step,
    bool? busy,
    AppError? error,
    bool? submitted,
    Map<String, Object?>? prefill,
    bool clearError = false,
  }) => PostState(
    form: form ?? this.form,
    saved: saved ?? this.saved,
    listingId: listingId ?? this.listingId,
    step: step ?? this.step,
    busy: busy ?? this.busy,
    error: clearError ? null : (error ?? this.error),
    submitted: submitted ?? this.submitted,
    prefill: prefill ?? this.prefill,
    isDraft: isDraft,
  );
}

/// حالة معالج الإعلان. تُتلف عند إغلاق المعالج، والمسودة المحفوظة تبقى في الخادم.
class PostController extends Notifier<PostState> {
  /// معرف طلب الإنشاء ثابت طوال عمر المعالج: إعادة المحاولة بعد انقطاع لا
  /// تنشئ مسودة ثانية (AD-NFR-005).
  late final String _createRequestId = const Uuid().v4();

  /// معرف طلب الإرسال ثابت: الضغط المكرر أو إعادة المحاولة بعد انقطاع لا ينشئ
  /// إرسالًا ثانيًا (AD-NFR-005).
  late final String _submitRequestId = const Uuid().v4();

  @override
  PostState build() => const PostState();

  void set(String key, Object? value) => setAll({key: value});

  void setAll(Map<String, Object?> changes) {
    var next = state.form.setAll(changes);
    // المزاد يُقام في منطقة الإعلان ومدينته: لا تُسأل عنهما مرتين، فتُنسخ
    // قيمتاهما إلى حقلي المزاد الذين يشترطهما الخادم.
    if (next.isAuction &&
        (changes.containsKey('region_id') || changes.containsKey('city_id'))) {
      next = next.setAll({
        'auction_region_id': next.regionId,
        'auction_city_id': next.cityId,
      });
    }
    state = state.copyWith(form: next, clearError: true);
  }

  /// يملأ المنطقة والمدينة من موقع الجهاز في إعلان جديد لم تُختر منطقته بعد.
  /// لا يمس اختيار المستخدم ولا مسودة محفوظة.
  void prefillPlace({required int regionId, required int cityId}) {
    if (state.listingId != null || state.form.regionId != null) return;
    final place = {'region_id': regionId, 'city_id': cityId};
    setAll(place);
    state = state.copyWith(prefill: place);
  }

  /// نوع العرض: حقول النوع الآخر تُمسح لأن الخادم يرفض إرسال قيمها.
  void setOfferType(String type) {
    if (type == state.form.offerType) return;
    setAll({
      'offer_type': type,
      if (type == DraftForm.offerFixed) ...{
        'auction_region_id': null,
        'auction_city_id': null,
        'auction_venue': null,
        'auction_starts_at': null,
        'auction_lat': null,
        'auction_lng': null,
      } else ...{
        'price': null,
        'auction_region_id': state.form.regionId,
        'auction_city_id': state.form.cityId,
      },
    });
  }

  /// يستأنف مسودة محفوظة: يملأ النموذج من الخادم ويبدأ من أول خطوة بعد نوع العرض.
  void resume(OwnerListing listing, {PostStep step = PostStep.details}) {
    state = PostState(
      // مسودة بلا نوع عرض تبدأ بالنوع الافتراضي.
      form: listing.form.offerType == null
          ? listing.form.set("offer_type", DraftForm.offerFixed)
          : listing.form,
      saved: listing.form,
      listingId: listing.id,
      step: step,
      isDraft: listing.status == 'DRAFT',
    );
  }

  void goTo(PostStep step) =>
      state = state.copyWith(step: step, clearError: true);

  /// يحفظ مفاتيح [keys] في الخادم وينشئ المسودة عند أول حفظ. يعيد `true`
  /// عند النجاح؛ عند الفشل يبقى الخطأ في [PostState.error].
  Future<bool> save(Set<String> keys) async {
    if (state.busy) return false;
    state = state.copyWith(busy: true, clearError: true);
    final repo = ref.read(listingRepositoryProvider);
    try {
      var id = state.listingId;
      if (id == null) {
        final created = await repo.createDraft(_createRequestId);
        id = created.id;
        state = state.copyWith(listingId: id, saved: created.form);
      }
      final patch = state.form.diff(state.saved, keys);
      if (patch.isNotEmpty) {
        final res = await repo.saveDraft(id, patch);
        state = state.copyWith(
          saved: res.form,
          form: state.form.adopt(res.form, keys),
        );
      }
      state = state.copyWith(busy: false);
      return true;
    } on AppError catch (e) {
      state = state.copyWith(busy: false, error: e);
      return false;
    }
  }

  /// يكمل ما تركه المعلن فارغًا مما يطلبه الخادم (العنوان والوصف والحالة
  /// الصحية) من بقية بياناته، دون المساس بما كتبه.
  void fillDefaults(Map<String, Object?> defaults) {
    if (defaults.isNotEmpty) setAll(defaults);
  }

  /// يحفظ كل الحقول والإقرار ثم ينشر الإعلان مباشرة. `true` عند النجاح؛ عند
  /// الفشل يبقى الخطأ في [PostState.error].
  Future<bool> submit() async {
    if (!await save({...DraftKeys.all, ...DraftKeys.declaration})) return false;
    final id = state.listingId!;
    state = state.copyWith(busy: true, clearError: true);
    try {
      await ref.read(listingRepositoryProvider).submit(id, _submitRequestId);
      state = state.copyWith(busy: false, submitted: true);
      ref.invalidate(myListingsProvider);
      return true;
    } on AppError catch (e) {
      state = state.copyWith(busy: false, error: e);
      return false;
    }
  }
}

final postControllerProvider =
    NotifierProvider.autoDispose<PostController, PostState>(PostController.new);
