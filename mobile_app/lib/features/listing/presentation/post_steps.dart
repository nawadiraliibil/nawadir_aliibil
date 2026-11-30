import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:latlong2/latlong.dart';

import '../../../app/theme/app_colors.dart';
import '../../../app/theme/app_shapes.dart';
import '../../../core/config/feature_flags.dart';
import '../../../core/format/money.dart';
import '../../../core/location/location_service.dart';
import '../../../core/location/map_widgets.dart';
import '../../../core/location/saudi_places.dart';
import '../../../core/settings/published_settings.dart';
import '../../../core/settings/settings_repository.dart';
import '../../../core/widgets/app_note.dart';
import '../../auth/domain/saudi_phone.dart';
import '../application/post_controller.dart';
import '../data/draft_form.dart';
import '../domain/draft_validation.dart';
import 'location_picker_screen.dart';
import 'step_widgets.dart';

/// الصفحة الأولى من «إعلان جديد»: كل ما يلزم لوصف العرض في شاشة واحدة.
/// الحقول الإلزامية فقط ظاهرة؛ العنوان والوصف والحالة الصحية واللون داخل
/// «تفاصيل إضافية» الاختيارية، ويُكمَل ما يطلبه الخادم منها تلقائيًا عند النشر.
class DetailsStep extends ConsumerStatefulWidget {
  const DetailsStep({super.key, required this.onSaveDraft, this.now});

  final Future<void> Function() onSaveDraft;

  /// الوقت الحالي للتحقق من مستقبلية الموعد؛ يُحقن في الاختبارات.
  final DateTime Function()? now;

  @override
  ConsumerState<DetailsStep> createState() => _DetailsStepState();
}

class _DetailsStepState extends ConsumerState<DetailsStep>
    with StepErrors<DetailsStep> {
  final _title = TextEditingController();
  final _note = TextEditingController();
  final _age = TextEditingController();
  final _color = TextEditingController();
  final _description = TextEditingController();
  final _health = TextEditingController();
  final _price = TextEditingController();
  final _venue = TextEditingController();
  late final bool _startExpanded;

  PostController get post => ref.read(postControllerProvider.notifier);
  DraftForm get form => ref.watch(postControllerProvider).form;
  PublishedSettings get settings => ref.watch(publishedSettingsProvider).value!;

  @override
  void initState() {
    super.initState();
    final f = ref.read(postControllerProvider).form;
    _title.text = f.title ?? '';
    _note.text = f.breedNote ?? '';
    _age.text = f.ageMonths?.toString() ?? '';
    _color.text = f.color ?? '';
    _description.text = f.description ?? '';
    _health.text = f.healthNotes ?? '';
    _price.text = f.price?.toString() ?? '';
    _venue.text = f.auctionVenue ?? '';
    _startExpanded = [
      f.title,
      f.description,
      f.healthNotes,
      f.color,
    ].any((v) => (v ?? '').trim().isNotEmpty);
    if (ref.read(postControllerProvider).listingId == null &&
        f.regionId == null) {
      _prefillPlace();
    }
  }

  /// إعلان جديد: المنطقة والمدينة تُملآن بأقرب مدينة لموقع الجهاز. عند رفض
  /// الإذن أو تعذر الموقع يبقى الاختيار يدويًا دون رسالة.
  Future<void> _prefillPlace() async {
    final at = await ref.read(deviceLocatorProvider)(askPermission: true);
    if (at == null || !mounted) return;
    final lookups = ref.read(publishedSettingsProvider).value?.lookups;
    if (lookups == null) return;
    final city = nearestCity(lookups, at);
    if (city == null) return;
    post.prefillPlace(regionId: city.regionId, cityId: city.id);
  }

  @override
  void dispose() {
    for (final c in [
      _title,
      _note,
      _age,
      _color,
      _description,
      _health,
      _price,
      _venue,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  DateTime _now() => (widget.now ?? DateTime.now)().toUtc();

  Future<void> _next(FieldErrors errors) async {
    if (!check(errors)) return;
    if (await post.save(DraftKeys.all)) post.goTo(PostStep.finish);
  }

  @override
  Widget build(BuildContext context) {
    final f = form;
    final s = settings;
    final errors = DraftValidation.details(f, s, _now());
    final breed = s.lookups.breed(f.breedId);
    return StepFrame(
      onContinue: () => _next(errors),
      continueLabel: 'التالي: الصور والتواصل',
      onSaveDraft: widget.onSaveDraft,
      children: [
        // «مزاد حضوري» موقوف حاليًا (kInPersonAuctionEnabled): لا يظهر الخيار
        // فيبقى «سعر محدد» دون سؤال. مسودة قديمة بمزاد تبقى قابلة للإكمال.
        if (kInPersonAuctionEnabled || f.isAuction)
          _OfferToggle(
            offerType: f.offerType ?? DraftForm.offerFixed,
            onChanged: post.setOfferType,
          ),
        DraftDropdown<int>(
          label: 'السلالة',
          value: f.breedId,
          items: {for (final b in s.lookups.breeds) b.id: b.nameAr},
          error: errorOf(errors, 'breed_id'),
          onChanged: (v) {
            final needsNote = s.lookups.breed(v)?.requiresNote ?? false;
            if (!needsNote) _note.clear();
            post.setAll({'breed_id': v, if (!needsNote) 'breed_note': null});
          },
        ),
        if (breed?.requiresNote ?? false)
          DraftTextField(
            controller: _note,
            label: 'اسم السلالة',
            maxLength: DraftValidation.breedNoteMax,
            error: errorOf(errors, 'breed_note'),
            onChanged: (v) => post.set('breed_note', v),
          ),
        // الجنس والعمر جنبًا إلى جنب، وفي عمود عند تكبير النص.
        LayoutBuilder(
          builder: (context, box) {
            final sex = DraftDropdown<String>(
              label: 'الجنس',
              value: f.sex,
              items: const {'MALE': 'ذكر', 'FEMALE': 'أنثى'},
              error: errorOf(errors, 'sex'),
              onChanged: (v) => post.set('sex', v),
            );
            final age = DraftTextField(
              controller: _age,
              label: 'العمر · شهر',
              hint: '36',
              keyboardType: TextInputType.number,
              ltr: true,
              error: errorOf(errors, 'age_months'),
              onChanged: (v) =>
                  post.set('age_months', DraftValidation.parseInt(v)),
            );
            final stacked = MediaQuery.textScalerOf(context).scale(14) > 18;
            if (stacked) {
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [sex, age],
              );
            }
            return Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(child: sex),
                const SizedBox(width: 12),
                Expanded(child: age),
              ],
            );
          },
        ),
        _PlacePickers(
          lookups: s.lookups,
          regionId: f.regionId,
          cityId: f.cityId,
          regionKey: 'region_id',
          cityKey: 'city_id',
          regionError: errorOf(errors, 'region_id'),
          cityError: errorOf(errors, 'city_id'),
          onChanged: post.setAll,
        ),
        if (f.isAuction)
          ..._auction(context, f, errors)
        else
          DraftTextField(
            controller: _price,
            label: 'السعر المطلوب · ريال',
            hint: '48,000',
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            ltr: true,
            error: errorOf(errors, 'price'),
            onChanged: (v) => post.set('price', DraftValidation.parsePrice(v)),
          ),
        _Optional(
          initiallyExpanded:
              _startExpanded || (showErrors && _hasOptionalError(errors)),
          children: [
            DraftTextField(
              controller: _title,
              label: 'عنوان الإعلان',
              hint: 'يُكتب لك تلقائيًا إن تركته فارغًا',
              maxLength: s.listing.titleMax,
              error: errorOf(errors, 'title'),
              onChanged: (v) => post.set('title', v),
            ),
            DraftTextField(
              controller: _description,
              label: 'الوصف',
              hint: 'أهم معلومات الإبل',
              maxLines: 4,
              maxLength: s.listing.descriptionMax,
              error: errorOf(errors, 'description'),
              onChanged: (v) => post.set('description', v),
            ),
            DraftTextField(
              controller: _health,
              label: 'الحالة الصحية والعيوب',
              hint: 'مثال: لا توجد عيوب معروفة',
              maxLines: 2,
              maxLength: DraftValidation.healthNotesMax,
              error: errorOf(errors, 'health_notes'),
              onChanged: (v) => post.set('health_notes', v),
            ),
            DraftTextField(
              controller: _color,
              label: 'اللون',
              hint: 'وضح',
              maxLength: DraftValidation.colorMax,
              error: errorOf(errors, 'color'),
              onChanged: (v) =>
                  post.set('color', v.trim().isEmpty ? null : v.trim()),
            ),
          ],
        ),
      ],
    );
  }

  bool _hasOptionalError(FieldErrors e) => e.keys.any(
    const {'title', 'description', 'health_notes', 'color'}.contains,
  );

  List<Widget> _auction(BuildContext context, DraftForm f, FieldErrors errors) {
    // الموعد المعروض بتوقيت السعودية (UTC+3).
    final local = f.auctionStartsAt?.add(const Duration(hours: 3));
    return [
      DraftTextField(
        controller: _venue,
        label: 'مكان المزاد',
        hint: 'اسم المكان أو العنوان',
        maxLines: 2,
        maxLength: DraftValidation.venueMax,
        error: errorOf(errors, 'auction_venue'),
        onChanged: (v) => post.set('auction_venue', v),
      ),
      _AuctionLocationField(
        lat: f.auctionLat,
        lng: f.auctionLng,
        error:
            errorOf(errors, 'auction_location') ??
            errorOf(errors, 'auction_lat') ??
            errorOf(errors, 'auction_lng'),
        onPicked: (p) => post.setAll({
          'auction_lat': p.latitude,
          'auction_lng': p.longitude,
        }),
      ),
      Row(
        children: [
          Expanded(
            child: _PickerField(
              label: 'التاريخ',
              icon: Icons.calendar_today_outlined,
              value: local == null
                  ? null
                  : '${local.day}/${local.month}/${local.year}',
              onTap: () => _pickDate(local),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: _PickerField(
              label: 'الوقت',
              icon: Icons.schedule_outlined,
              value: local == null ? null : clock12(local),
              onTap: () => _pickTime(local),
            ),
          ),
        ],
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 16),
        child: Text(
          errorOf(errors, 'auction_starts_at') ?? 'بتوقيت السعودية',
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
            color: errorOf(errors, 'auction_starts_at') != null
                ? context.colors.error
                : null,
          ),
        ),
      ),
    ];
  }

  Future<void> _pickDate(DateTime? local) async {
    final nowKsa = _now().add(const Duration(hours: 3));
    // تواريخ محلية صرفة (حقول فقط) لتفادي اختلاف المنطقة الزمنية بين الأجهزة.
    final first = DateTime(nowKsa.year, nowKsa.month, nowKsa.day);
    final last = DateTime(nowKsa.year + 2, 12, 31);
    // الموعد المحفوظ قد يكون في الماضي (مسودة قديمة)؛ ضمن النطاق دائمًا
    // وإلا يفشل فتح المنتقي بخطأ تأكيد على بعض الأجهزة.
    var initial = local == null
        ? first
        : DateTime(local.year, local.month, local.day);
    if (initial.isBefore(first)) initial = first;
    if (initial.isAfter(last)) initial = last;
    DateTime? picked;
    try {
      picked = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: first,
        lastDate: last,
        useRootNavigator: true,
      );
    } catch (_) {
      // احتياطيًا: اعرض المنتقي بالوضع النصي إن تعذر الوضع التقويمي.
      if (!mounted) return;
      picked = await showDatePicker(
        context: context,
        initialDate: initial,
        firstDate: first,
        lastDate: last,
        initialEntryMode: DatePickerEntryMode.input,
      );
    }
    if (picked == null) return;
    _setMoment(picked, local?.hour ?? 9, local?.minute ?? 0);
  }

  Future<void> _pickTime(DateTime? local) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: local?.hour ?? 9,
        minute: local?.minute ?? 0,
      ),
    );
    if (picked == null) return;
    final base = local ?? _now().add(const Duration(hours: 3));
    _setMoment(base, picked.hour, picked.minute);
  }

  void _setMoment(DateTime date, int hour, int minute) => post.set(
    'auction_starts_at',
    DraftValidation.auctionMoment(date, hour, minute),
  );
}

/// نوع العرض: خياران في صف واحد، «سعر محدد» مختار افتراضيًا.
class _OfferToggle extends StatelessWidget {
  const _OfferToggle({required this.offerType, required this.onChanged});

  final String offerType;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    return LabeledField(
      label: 'نوع العرض',
      child: SegmentedButton<String>(
        showSelectedIcon: false,
        segments: const [
          ButtonSegment(
            value: DraftForm.offerFixed,
            label: Text('سعر محدد'),
            icon: Icon(Icons.sell_outlined),
          ),
          ButtonSegment(
            value: DraftForm.offerAuction,
            label: Text('مزاد حضوري'),
            icon: Icon(Icons.schedule_outlined),
          ),
        ],
        selected: {offerType},
        onSelectionChanged: (v) => onChanged(v.first),
      ),
    );
  }
}

/// قسم «تفاصيل إضافية · اختياري» قابل للطي.
class _Optional extends StatelessWidget {
  const _Optional({required this.children, required this.initiallyExpanded});

  final List<Widget> children;
  final bool initiallyExpanded;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        key: const ValueKey('optional-details'),
        tilePadding: EdgeInsets.zero,
        childrenPadding: EdgeInsets.zero,
        initiallyExpanded: initiallyExpanded,
        title: Text(
          'تفاصيل إضافية · اختياري',
          style: Theme.of(context).textTheme.titleSmall,
        ),
        subtitle: const Text('العنوان، الوصف، الحالة الصحية، اللون'),
        children: children,
      ),
    );
  }
}

/// منطقة ثم مدينتها. تغيير المنطقة يمسح المدينة.
class _PlacePickers extends StatelessWidget {
  const _PlacePickers({
    required this.lookups,
    required this.regionId,
    required this.cityId,
    required this.regionKey,
    required this.cityKey,
    required this.onChanged,
    this.regionError,
    this.cityError,
  });

  final Lookups lookups;
  final int? regionId;
  final int? cityId;
  final String regionKey;
  final String cityKey;
  final String? regionError;
  final String? cityError;
  final void Function(Map<String, Object?>) onChanged;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        DraftDropdown<int>(
          // مفتاح يعيد بناء القائمة حين تُملأ المنطقة تلقائيًا من الموقع.
          key: ValueKey('region-$regionId'),
          label: 'المنطقة',
          value: regionId,
          items: {for (final r in lookups.regions) r.id: r.nameAr},
          error: regionError,
          onChanged: (v) => onChanged({regionKey: v, cityKey: null}),
        ),
        DraftDropdown<int>(
          // مفتاح يعيد بناء القائمة عند تغير المنطقة فتفرغ المدينة المختارة.
          key: ValueKey('city-$regionId'),
          label: 'المدينة',
          value: cityId,
          items: regionId == null
              ? const {}
              : {for (final c in lookups.citiesOf(regionId!)) c.id: c.nameAr},
          error: cityError,
          onChanged: (v) => onChanged({cityKey: v}),
        ),
      ],
    );
  }
}

/// الموقع الدقيق للمزاد: زر يفتح الخريطة، وبعد الاختيار معاينة مصغرة قابلة للتعديل.
class _AuctionLocationField extends StatelessWidget {
  const _AuctionLocationField({
    required this.lat,
    required this.lng,
    required this.error,
    required this.onPicked,
  });

  final double? lat;
  final double? lng;
  final String? error;
  final ValueChanged<LatLng> onPicked;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final point = lat != null && lng != null ? LatLng(lat!, lng!) : null;

    Future<void> pick() async {
      final picked = await Navigator.of(context).push<LatLng>(
        MaterialPageRoute(builder: (_) => LocationPickerScreen(initial: point)),
      );
      if (picked != null) onPicked(picked);
    }

    return LabeledField(
      label: 'الموقع الدقيق على الخريطة',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (point == null)
            OutlinedButton.icon(
              key: const ValueKey('pick-location'),
              onPressed: pick,
              icon: const Icon(Icons.add_location_alt_outlined),
              label: const Text('تحديد الموقع على الخريطة'),
            )
          else ...[
            MiniMap(
              key: const ValueKey('location-preview'),
              point: point,
              onTap: pick,
            ),
            TextButton.icon(
              key: const ValueKey('edit-location'),
              onPressed: pick,
              icon: const Icon(Icons.edit_location_alt_outlined),
              label: const Text('تعديل الموقع'),
            ),
          ],
          if (error != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                error!,
                style: Theme.of(
                  context,
                ).textTheme.bodySmall?.copyWith(color: c.error),
              ),
            ),
        ],
      ),
    );
  }
}

class _PickerField extends StatelessWidget {
  const _PickerField({
    required this.label,
    required this.icon,
    required this.value,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final String? value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LabeledField(
      label: label,
      child: Material(
        color: c.soft,
        borderRadius: BorderRadius.circular(AppShapes.field),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppShapes.field),
          child: Container(
            constraints: const BoxConstraints(
              minHeight: AppShapes.minTouchTarget,
            ),
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    value ?? 'اختر',
                    style: Theme.of(context).textTheme.bodyLarge?.copyWith(
                      color: value == null ? c.muted : null,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Icon(icon, size: 18, color: c.text),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// رقم اتصال ورقم واتساب مستقلان، ويلزم أحدهما (TEAM-DEC-012).
class ContactFields extends ConsumerStatefulWidget {
  const ContactFields({super.key, required this.errors, required this.show});

  final FieldErrors errors;
  final bool show;

  @override
  ConsumerState<ContactFields> createState() => _ContactFieldsState();
}

class _ContactFieldsState extends ConsumerState<ContactFields> {
  final _phone = TextEditingController();
  final _whatsapp = TextEditingController();

  static String _display(String? stored) =>
      stored == null ? '' : SaudiPhone.tryParse(stored)?.local ?? stored;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(postControllerProvider).form;
    _phone.text = _display(initial.contactPhone);
    _whatsapp.text = _display(initial.whatsappPhone);
  }

  @override
  void dispose() {
    _phone.dispose();
    _whatsapp.dispose();
    super.dispose();
  }

  String? _err(String key) => widget.show ? widget.errors[key] : null;

  @override
  Widget build(BuildContext context) {
    final post = ref.read(postControllerProvider.notifier);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DraftTextField(
          key: const ValueKey('contact-call-field'),
          controller: _phone,
          label: 'رقم الاتصال',
          hint: '5X XXX XXXX',
          keyboardType: TextInputType.phone,
          ltr: true,
          prefix: '+966 · ',
          error: _err('contact_phone'),
          onChanged: (v) {
            final parsed = SaudiPhone.tryParse(v);
            post.set('contact_phone', parsed?.local ?? (v.isEmpty ? null : v));
          },
        ),
        DraftTextField(
          key: const ValueKey('contact-whatsapp-field'),
          controller: _whatsapp,
          label: 'رقم واتساب',
          hint: '5X XXX XXXX',
          keyboardType: TextInputType.phone,
          ltr: true,
          prefix: '+966 · ',
          error: _err('contact_whatsapp_phone'),
          onChanged: (v) {
            final parsed = SaudiPhone.tryParse(v);
            post.set(
              'contact_whatsapp_phone',
              parsed?.local ?? (v.isEmpty ? null : v),
            );
          },
        ),
        if (_err('contact_channels') case final msg?) ...[
          AppNote(msg, kind: AppNoteKind.error),
          const SizedBox(height: 8),
        ],
        const AppNote(
          'يكفي رقم واحد. الأرقام تظهر في الإعلان لمن يشاهده، ولا يُؤخذ رقم دخولك تلقائيًا.',
        ),
      ],
    );
  }
}
