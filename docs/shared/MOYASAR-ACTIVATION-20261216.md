# حزمة تفعيل حساب ميسر الإنتاجي — نوادر الإبل

ADMIN-POLICIES-20261216 — 2026-12-16 (Asia/Riyadh). القرارات: TEAM-DEC-019 وTEAM-DEC-021 وTEAM-DEC-023.

**الحالة: مسودة للمالك. لا ترسل إلى ميسر قبل إغلاق العوائق في القسم 1.** النص الإنجليزي في القسم 2 يكتب بلسان المنشأة، والحقول بين `[...]` بيانات لا يملكها المشروع ولا تخترع.

## 1. العوائق قبل الإرسال

| # | البند | الحالة | المسؤول |
|---|---|---|---|
| 1 | سجل تجاري أو وثيقة عمل حر سارية (تشترطها ميسر) | **متوفر:** مؤسسة نوادر البل، الرقم الوطني الموحد 7055680719، مؤسسة، نشط (شهادة 06/12/2026) | — |
| 2 | حساب بنكي تجاري باسم المنشأة لتسوية المبالغ | غير متوفر | المالك |
| 3 | بيانات المنشأة: الاسم القانوني، ورقم السجل، والرقم الوطني الموحد، والعنوان الوطني، ورقم خدمة العملاء، وساعات العمل | **أدخلت 2026-12-16:** الاسم القانوني والرقمان. **ناقص:** العنوان الوطني، ورقم خدمة العملاء، وساعات العمل | المالك يدخلها من اللوحة: السياسات ← بيانات المنشأة |
| 4 | ضريبة القيمة المضافة: هل المنشأة مسجلة؟ (إلزامي فوق 375 ألف ريال سنويًا) | قرار مفتوح | المالك ومحاسب |
| 5 | نشر الشروط والخصوصية والدفع والاسترداد والتواصل على `nawaderalibil.com` | مسودات فيها علامات استكمال | المالك يعتمد، ثم النشر من اللوحة |
| 6 | الموقع على الإنتاج: ترحيلات 1.10.0 على قاعدة الإنتاج، ومتغيرا البيئة في Vercel، ثم الرفع | لم ينفذ (INT-016 البند 7) | بموافقة المالك |
| 7 | إظهار ملخص الخدمة وخانة الموافقة قبل الدفع في التطبيق | الخادم جاهز ومغلق؛ واجهة الجوال INT-015 | MOBILE |
| 8 | وصف العملية: «اشتراك شهري لإعلان» يوحي بخصم متكرر، والخدمة دفعة واحدة لثلاثين يومًا بتجديد يدوي | مقترح التعديل في القسم 3 | MOBILE والخلفية |
| 9 | **قرار مسار الدفع في متجري التطبيقات** (Apple 3.1.1 و3.1.3(g)؛ Google Play Payments) | خطر عالٍ؛ تفاصيله في التقرير النهائي | المالك |
| 10 | السر `MOYASAR_PUBLISHABLE_KEY` على مشروع التطوير، ودفعة تجريبية كاملة بمفاتيح الاختبار | لم ينفذ (INT-013) | المالك |
| 11 | مفاتيح الإنتاج بعد التفعيل: أسرار Supabase فقط، لا في الشيفرة ولا في المستندات، مع Webhook الإنتاج وسره | بعد الموافقة | المالك |
| 12 | رابطا التطبيق في المتجرين | غير منشورين؛ يكفي مؤقتًا الموقع والفيديو | — |

## 2. الرد على ميسر (English)

> Subject: Nawader AlIbil — production activation: business model, flow of funds and policies
>
> Dear Moyasar team,
>
> Thank you for reviewing our account. Below is the information requested for production activation.
>
> **1. Business**
>
> - Nawader AlIbil (نوادر الإبل) is a Saudi classifieds marketplace for show camels (mazayin).
> - It is offered as a mobile app (Android and iOS) and a website: https://nawaderalibil.com.
> - Registered users publish listings for camels they offer at a fixed price, or announce in-person auctions that take place outside the platform.
> - Visitors browse listings by breed, region and price, and contact the advertiser directly through in-app chat, a phone call or WhatsApp.
> - Legal entity: مؤسسة نوادر البل (sole proprietorship), CR / unified national number 7055680719, national address [address].
>
> **2. What we charge for**
>
> One digital service only: publishing and displaying one listing on the platform for 30 days.
>
> - Price: SAR 23 per listing per 30-day period [VAT status].
> - Renewal is manual. There is no subscription, no recurring charge and no stored card. Renewing before expiry adds 30 days to the remaining period.
> - Editing a listing during its period is free. Browsing and contacting advertisers are free.
>
> **3. What we do not do**
>
> - We do not sell camels and we are not a party to any sale.
> - The price of an animal is agreed and paid directly between buyer and seller, outside the platform.
> - We do not collect sale proceeds, deposits or guarantees. We do not hold funds for others, operate wallets or escrow, or pay out to users.
> - Auctions are held in person; the platform only publishes the announcement.
>
> **4. Flow of funds**
>
> 1. The advertiser prepares a listing in the app and chooses "Pay and publish". The app shows the service summary (SAR 23, 30 days, manual renewal). The advertiser accepts the Terms and the Payment & Refund Policy; our server records that acceptance with the policy versions, amount and period.
> 2. Payment is made in the app by card (mada, Visa, Mastercard) or Apple Pay, through Moyasar's official SDK. Earlier app versions use Moyasar's hosted invoice page. Card data goes from the device to Moyasar directly; it never reaches our servers and cards are not saved.
> 3. Our server confirms each payment with Moyasar by retrieving it with our secret key and matching the amount and currency. The `payment_paid` webhook serves as a backup. Only then is the listing published or renewed for 30 days. Each payment is linked to one listing and counted once.
> 4. Moyasar settles the collected amounts, net of its fees, to the business bank account of مؤسسة نوادر البل [bank]. No funds are transferred to other users.
> 5. Refunds are issued from the Moyasar dashboard to the original payment method, under our published Payment & Refund Policy.
>
> **5. Transaction description**
>
> "Nawader AlIbil – listing fee (30 days)" / «رسوم نشر إعلان لمدة 30 يومًا — نوادر الإبل», with our internal payment ID as reference.
>
> **6. Policies and support**
>
> | Page | Link |
> |---|---|
> | Terms | https://nawaderalibil.com/terms |
> | Privacy | https://nawaderalibil.com/privacy |
> | Payment & Refund | https://nawaderalibil.com/refund-policy |
> | Complaints & contact | https://nawaderalibil.com/contact |
> | Account deletion | https://nawaderalibil.com/account-deletion |
>
> - Support: info@nawaderalibil.com, [customer service phone], [working hours].
> - Complaints are acknowledged and answered within [response time from the published Complaints policy].
> - Our refund policy covers duplicate charges, charges in a wrong amount, and service not delivered because of a fault on our side. [Keep this list identical to the published policy.]
>
> **7. Demo video**
>
> [link] — a 2–3 minute walkthrough recorded in test mode.
>
> We are happy to provide any further documents.
>
> Kind regards,
> [name, title] — مؤسسة نوادر البل

## 3. وصف العملية المقترح

| | الحالي | المقترح |
|---|---|---|
| `description` في الجوال (`moyasar_payment_form.dart`) وفي `create-payment` (الفاتورة) | اشتراك شهري لإعلان — نوادر الإبل | رسوم نشر إعلان لمدة 30 يومًا — نوادر الإبل |
| المعنى | يوحي باشتراك متجدد | دفعة واحدة لخدمة محددة المدة، مطابقة لسياسة الدفع |

التعديل في ملفات الجوال ودوال Edge، فلا ينفذ ضمن مهمة الإدارة (سجل في INTEGRATION).

## 4. مسار الأموال

```
المعلن ──(23 ر.س، بطاقة أو Apple Pay)──▶ ميسر ──(بعد رسوم ميسر)──▶ الحساب البنكي للمنشأة
   │                                     │
   │ موافقة على الشروط وسياسة الدفع       └─ تأكيد الدفعة ──▶ خادم نوادر الإبل ──▶ نشر الإعلان أو تجديده 30 يومًا
   ▼
خادم نوادر الإبل يسجل الموافقة (الإصدارات + المبلغ + المدة + الإعلان)

البائع ◀──── ثمن الإبل يدفع مباشرة خارج المنصة ────▶ المشتري   (لا تمر به المنصة)
```

## 5. نص فيديو العرض (دقيقتان ونصف تقريبًا)

يسجل بمفاتيح الاختبار وبطاقات ميسر التجريبية، بحساب تجريبي، دون أرقام جوال أو بيانات مستخدمين حقيقية، وتخفى أي بيانات تظهر. الرواية بالإنجليزية، ويمكن إضافة ترجمة عربية.

| الوقت | المشهد | الرواية |
|---|---|---|
| 0:00–0:15 | الموقع `nawaderalibil.com` ثم أيقونة التطبيق | "Nawader AlIbil is a Saudi marketplace app for show-camel listings." |
| 0:15–0:40 | التصفح والتصفية بالسلالة والمنطقة، وتفاصيل إعلان وأزرار المحادثة والاتصال وواتساب | "Anyone can browse for free and contact the advertiser directly. The sale itself happens between buyer and seller, outside the platform." |
| 0:40–1:05 | إنشاء إعلان: الصور، والسلالة، والسعر، ونوع العرض (سعر ثابت أو مزاد حضوري) | "Advertisers create a listing. In-person auctions are only announced here." |
| 1:05–1:45 | بطاقة الرسوم: 23 ر.س و30 يومًا وتجديد يدوي، وخانة الموافقة برابطي الشروط والاسترداد، والدفع ببطاقة اختبار أو Apple Pay، ونجاح الدفع ونشر الإعلان | "The only thing we charge for is displaying a listing for 30 days: 23 riyals, renewed manually, with no recurring charge. The advertiser accepts the Terms and the Refund Policy, pays through Moyasar, and the listing goes live once Moyasar confirms the payment." |
| 1:45–2:05 | «إعلاناتي»: الأيام المتبقية وزر التجديد، والتعديل دون دفع | "Editing is free. Renewal adds 30 days and is always started by the advertiser." |
| 2:05–2:25 | صفحات `/terms` و`/refund-policy` و`/contact` في الموقع، وشاشة السياسات في التطبيق | "Our policies and contact details are public on our website and inside the app." |
| 2:25–2:40 | شاشة المدفوعات في لوحة الإدارة (بيانات اختبار فقط) | "Every payment is linked to one listing and verified with Moyasar before activation." |

**شرط التصوير:** المشهدان 1:05 و2:05 يحتاجان إصدار الجوال من INT-015 والسياسات منشورة، والمشهد 0:00 يحتاج الموقع منشورًا.

## 6. ما لا يرسل

- مفاتيح ميسر (الاختبار أو الإنتاج) وسر الـWebhook: لا في البريد ولا في المستندات.
- بيانات مستخدمين أو دفعات حقيقية، أو لقطات من قاعدة الإنتاج.
- أي ادعاء بأن الدفع مفعّل أو مجرّب على الإنتاج: لم تجر دفعة حقيقية.
