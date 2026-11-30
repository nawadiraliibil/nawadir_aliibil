import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router/routes.dart';
import '../../../core/widgets/wasm_ring.dart';
import '../../../app/theme/app_colors.dart';
import '../application/post_controller.dart';

/// الصفحة التي يُصلح فيها حقل رفضه الخادم عند الإرسال: الصور والتواصل في
/// الصفحة الثانية، وما عداها في الأولى.
PostStep stepForField(String field) {
  switch (field) {
    case 'contact_phone' ||
        'contact_whatsapp_phone' ||
        'contact_channels' ||
        'images' ||
        'media_ids' ||
        'cover_id' ||
        'cover' ||
        'owner_declaration':
      return PostStep.finish;
    default:
      return PostStep.details;
  }
}

/// D11 — تم نشر الإعلان مباشرة؛ يتحكم المشرف بظهوره لاحقًا بالإخفاء.
class SentView extends StatelessWidget {
  const SentView({super.key});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            WasmRing(
              size: 76,
              strokeWidth: 2,
              dashed: true,
              child: Icon(Icons.check, size: 30, color: context.colors.gold),
            ),
            const SizedBox(height: 16),
            Text('تم نشر إعلانك', style: theme.textTheme.titleLarge),
            const SizedBox(height: 8),
            Text(
              'إعلانك ظاهر الآن للجميع. تجد حالته وتستطيع تعديله أو إيقافه من «إعلاناتي».',
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 24),
            FilledButton(
              onPressed: () => context.go(Routes.myListings),
              child: const Text('إعلاناتي'),
            ),
            TextButton(
              onPressed: () => context.go(Routes.home),
              child: const Text('الرئيسية'),
            ),
          ],
        ),
      ),
    );
  }
}
