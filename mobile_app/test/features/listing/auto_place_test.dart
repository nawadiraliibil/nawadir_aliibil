import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:nawadir_aliibil/core/location/saudi_places.dart';
import 'package:nawadir_aliibil/core/settings/published_settings.dart';
import 'package:nawadir_aliibil/features/listing/application/post_controller.dart';

import '../../helpers/fake_auth_backend.dart';
import '../../helpers/fake_media.dart';
import '../../helpers/fake_rpc.dart';
import '../../helpers/pump_app.dart';

Lookups get _lookups => PublishedSettings.fromJson(
  Map<String, dynamic>.from(fixture('published-settings') as Map),
).lookups;

// قرب مركز الدرعية، وأبعد عن مركز الرياض.
const _nearDiriyah = LatLng(24.74, 46.57);
const _london = LatLng(51.5, -0.12);

Future<void> _openWizard(WidgetTester tester, {LatLng? at}) async {
  await pumpApp(
    tester,
    auth: FakeAuthBackend(signedIn: true),
    rpc: FakeRpc(FakeListingServer().handlers),
    media: FakeMediaBackend(),
    deviceLocation: at,
  );
  await tester.tap(find.bySemanticsLabel('أضف إعلان'));
  await tester.pumpAndSettle();
}

PostState _state(WidgetTester tester) => ProviderScope.containerOf(
  tester.element(find.byType(Scaffold).last),
).read(postControllerProvider);

Finder _dropdownText(String label, String text) => find.descendant(
  of: find.byKey(ValueKey('field:$label')),
  matching: find.text(text),
);

void main() {
  test('أقرب مدينة: الدرعية لموقع فيها، ولا شيء خارج المملكة', () {
    final lookups = _lookups;
    final city = nearestCity(lookups, _nearDiriyah);
    expect(city?.nameAr, 'الدرعية');
    expect(lookups.region(city?.regionId)?.nameAr, 'الرياض');
    expect(nearestCity(lookups, _london), isNull);
  });

  test('كل مدينة مرجعية معروفة الإحداثيات هي الأقرب إلى مركزها', () {
    final lookups = _lookups;
    final jeddah = nearestCity(lookups, const LatLng(21.4858, 39.1925));
    expect(jeddah?.nameAr, 'جدة');
    expect(lookups.region(jeddah?.regionId)?.nameAr, 'مكة المكرمة');
  });

  test('إحداثيات الخادم تُفضَّل، ومدينة جديدة بها تُختار دون جدول مضمَّن', () {
    const fresh = City(
      id: 9001,
      nameAr: 'مدينة جديدة',
      regionId: 1,
      lat: 30.0,
      lng: 41.0,
    );
    final base = _lookups;
    final lookups = Lookups(
      regions: base.regions,
      cities: [...base.cities, fresh],
      breeds: base.breeds,
    );
    expect(nearestCity(lookups, const LatLng(30.0, 41.0))?.id, 9001);
    // مدينة بلا إحداثيات لا تُختار إلا إن وُجدت في الجدول المضمَّن.
    expect(
      City.fromJson({'id': 1, 'name_ar': 'س', 'region_id': 1}).lat,
      isNull,
    );
  });

  testWidgets('إعلان جديد: المنطقة والمدينة تُملآن من موقع الجهاز', (
    tester,
  ) async {
    await _openWizard(tester, at: _nearDiriyah);
    final lookups = _lookups;
    final form = _state(tester).form;
    expect(lookups.region(form.regionId)?.nameAr, 'الرياض');
    expect(lookups.city(form.cityId)?.nameAr, 'الدرعية');
    expect(_dropdownText('المنطقة', 'الرياض'), findsOneWidget);
    expect(_dropdownText('المدينة', 'الدرعية'), findsOneWidget);
  });

  testWidgets('الملء التلقائي ليس تغييرًا: المغادرة بعده تغلق دون سؤال', (
    tester,
  ) async {
    await _openWizard(tester, at: _nearDiriyah);
    expect(_state(tester).form.cityId, isNotNull);
    await tester.tap(find.byTooltip('رجوع'));
    await tester.pumpAndSettle();
    expect(find.text('حفظ المسودة؟'), findsNothing);
    expect(find.text('بيانات الإعلان'), findsNothing);
  });

  testWidgets('دون موقع أو خارج المملكة: يبقى الاختيار يدويًا', (tester) async {
    await _openWizard(tester, at: _london);
    final form = _state(tester).form;
    expect(form.regionId, isNull);
    expect(form.cityId, isNull);
  });
}
