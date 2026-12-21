# مصادر القرآن والحديث لحلقاتي | ٢٠ ديسمبر ٢٠٢٦

**ترشيحي لـ[FR‑013](../../../specs/007-student-progress-tracking/spec.md#L151)** هو مصحف المدينة حفص من [مجمع الملك فهد](https://qurancomplex.gov.sa/mushaf-printing) كمرجع، وجدول [Quran for Android][A] كمرشح للأرقام بعد حسم حق نقله. أفضّل نسخة مراجَعة في قاعدة بياناتنا عشان اختيار الشيخ وحساب التقدّم يفضلوا ثابتين وقت الأعطال. **مش برشّح اعتماد ملف Tanzil زي ما هو** بسبب الحجر ٤٩. الاختيار النهائي لكريم.

مؤكد = شفته في المصدر. مرجّح = استنتاج من الأدلة. مالقيتش = مفيش دليل كفاية. «خدمة مباشرة» أو API معناها التطبيق بيطلب المعلومة من الموقع وقت الحاجة. «نسخة» معناها محفوظة عندنا.

## المقارنة الفعلية

**مؤكد** قارنت كل بداية برقم السورة والآية في الخمسة. أول آية ظاهرة في كل صفحة من [١](https://quran.com/rub/1) لـ[٢٤٠](https://quran.com/rub/240) على Quran.com مقابل الجداول أدناه. **٢٣٩ متطابقة، وده الفرق الوحيد**. النهايات شاملة آخر آية قبل بداية الربع التالي.

| المصدر | نهاية ١٠٥ | بداية ١٠٦ | نهاية ١٠٦ |
|---|---|---|---|
| [Quran.com][Q] و[أندرويد][A] | الحجر ٤٨ | **الحجر ٤٩** | الحجر ٩٩ |
| [Tanzil][T] و[AlQuran Cloud][C] و[Quran‑Meta حفص][M] | الحجر ٤٩ | **الحجر ٥٠** | الحجر ٩٩ |

- **مرجّح بقوة** الحجر ٤٩. علامة ۞ قبلها في [جامعة الملك سعود](https://quran.ksu.edu.sa/tafseer/tabary/sura15-aya49.html) و[نسخة حفص المنقولة عن المجمع، ص ٢٦٤][F] و[Quran.com][Q]. الفرق بيغيّر الربع اللي بتتحسب فيه آية واحدة داخل الحزب ٢٧ والجزء ١٤. مش خلاف في نص القرآن. جامعة الملك سعود [بتنسب النص لتنزيل](https://quran.ksu.edu.sa/index.php?l=e)، فدي مش شهادات مستقلة بالكامل.
- **مؤكد** [Tanzil][T] فيه ١١٤ سورة مجموعها ٦٬٢٣٦ آية. بدايات أجزائه الـ٣٠ مطابقة لـ[Cloud][C] و[Quran‑Meta][M] وكل تامن ربع بدءًا من الأول. كل ٤ أرباع حزب، وكل ٨ جزء، فبدايات الـ٦٠ حزب والـ٣٠ جزء المستنتجة من الجداول الخمسة متفقة. [تعريف الربع](https://qul.tarteel.ai/resources/quran-metadata/rub) و[الحزب](https://legacy.alquran.cloud/api). آخر نطاق بينتهي بالناس ٦ حسب [عدد الآيات][T].
- **تنبيه** في [نسخة حفص ٢٫٠ المنقولة][F] لقيت ١٩٩ علامة ۞، كلها وافقت أندرويد. الـ٤١ الباقيين بدايات سور من غير العلامة، فالنص لوحده مش كفاية. خانة رقم الجزء فيها بتبدأ الرابع من آل عمران ٩٢ والحادي عشر من التوبة ٩٤. العلامة في نفس النسخة و[الربع ٢٥](https://quran.com/rub/25) و[الربع ٨١](https://quran.com/rub/81) بتقول آل عمران ٩٣ والتوبة ٩٣. **دول فرقين في خانة الجزء، مش فرقين إضافيين بين جداول الأرباع**. ما راجعتش مصحف ورقي.

## المصادر واستخدامها

| المصدر ومين بيستخدمه | اللي بيوفّره والمخاطرة |
|---|---|
| [المجمع](https://qurancomplex.gov.sa/) و[جامعة الملك سعود](https://quran.ksu.edu.sa/index.php?l=e) | صور المدينة حفص الرسمية مرجع. [إذن مجاني للبرامج والجهات الخاصة](https://qurancomplex.gov.sa/mushaf-printing) يخص النسخة المحددة للطباعة. |
| [تنزيل، مشروع مستقل](https://tanzil.net/docs/credits) | [النص حفص المدينة](https://tanzil.net/docs/medina_mushaf)، و[ملف تقسيمات مستقل](https://tanzil.net/docs/Quran_Metadata). جامعة الملك سعود بتستخدم النص. ترخيص الحدود تحت. |
| [QUL من ترتيل](https://qul.tarteel.ai/faq)، بيستخدمها ترتيل وQuran for Android | ملفات [جزء](https://qul.tarteel.ai/resources/quran-metadata/juz) و[حزب](https://qul.tarteel.ai/resources/quran-metadata/hizb) و[ربع](https://qul.tarteel.ai/resources/quran-metadata/rub) فيها أول وآخر آية. التحميل بحساب. الرخصة غير مؤكدة، ومفيش تحديد للطبعة على صفحات الجداول. |
| [Quran Foundation بتدير Quran.com](https://quran.com/en/about-us) | [خدمة ٢٤٠ ربع](https://api-docs.quran.foundation/docs/content_apis_versioned/4.0.0/get-rub-el-hizb/). [تطبيق مدفوع مسموح بشروط][D] منها ذكر المصدر ومنع بيع البيانات. التخزين العادي أسبوع، والنسخ الطويلة للمحتوى المتاح للمزامنة بتتحدّث كل ٧ أيام عند الاتصال. مش مصدر لجدول دائم بلا تحديث. |
| [Islamic Network، موقع وتطبيق الويب AlQuran Cloud](https://alquran.cloud/terms-and-conditions) | [خدمة مجانية بلا مفتاح][C] وبلا ضمان. إذن تخزين النص بحاله واضح، مالقيتش إذن منفصل لبيع جدول التقسيمات أو تحديد طبعة الجدول. |
| [Quran for Android](https://github.com/quran/quran_android) | [جدول مدني جاهز][A]، ٦٠ مجموعة في كل واحدة ٤ بدايات. مطابق لـQuran.com. مالقيتش إذن تجاري مستقل للجدول أو سند طبعة بعينها. |
| [Quran‑Meta ومستخدموه Koran Center وVisual Quran](https://github.com/quran-center/quran-meta#data-sources-and-verification) | جدول حفص من Quranpedia حسب المشروع. [ترخيص MIT](https://github.com/quran-center/quran-meta/blob/master/LICENSE) بيسمح بالاستخدام مع حفظ الإشعار. حقوق الأصل محتاجة تمييز عن ترخيص البرنامج. نفس فرق ١٠٦. |

### التبويبات التلاتة اللي فتحتها

| الأداة | أصل المحتوى المعلن |
|---|---|
| [Quran Tab](https://muslimdailytools.com/resources/) | [نص حفص من المجمع عبر QUL](https://qul.tarteel.ai/resources/quran-script/86)، [خط حفص](https://qul.tarteel.ai/resources/font/245) و[عناوين السور](https://qul.tarteel.ai/resources/font/458) و[التقسيمات](https://qul.tarteel.ai/resources/quran-metadata). [QuranEnc][E] للترجمة و[EveryAyah][V] للتلاوات وفهرس القراء. [تجميعة التفسير](https://github.com/spa5k/tafsir_api#data-generation) معظمها من QUL وفيها أخطاء ربط معلنة لبعض التفاسير. |
| [Ayah Flow](https://muslimdailytools.com/resources?tool=ayah-flow) | [صوت الكلمات والتوقيتات](https://api-docs.quran.foundation/docs/sdk/javascript/audio/) من المؤسسة، [سور كاملة](https://www.quranicaudio.com/about)، ونفس نص وخط حفص مع [توقيتات QUL](https://qul.tarteel.ai/resources/recitation) و[ترجمة صحيح إنترناشونال](https://qul.tarteel.ai/resources/translation/193). |
| [Quran Station](https://muslimdailytools.com/resources?tool=quran-station) | [MP3Quran](https://www.mp3quran.net/eng/about) للتلاوات وبيانات السور. [توقيت الآية](https://www.mp3quran.net/ar/timing-api) بيسمح بتحديد مكانها في السورة، مش دليل إن لكل آية ملف منفصل. |

## للمستقبل

| الاستخدام | ترشيحي وليه |
|---|---|
| النص | نسخة [تنزيل](https://tanzil.net/docs/Text_License) حرفية مع الإشعار والاسم والرابط، عشان ثبات النص. [OQ‑022 وOQ‑023](../../management/product/MVP_DECISION_REGISTER.md) اختاروا النص وأجّلوا الصوت. |
| شكل الصفحة | نسخة [المجمع](https://qurancomplex.gov.sa/mushaf-printing) عشان السطور تفضل ثابتة. [QUL](https://qul.tarteel.ai/resources/mushaf-layout) بيفرّق بين الطبعات، الخط لوحده مش كفاية. |
| التفسير والترجمات | نسخة قابلة للتحديث من [الميسّر](https://quranenc.com/en/browse/arabic_moyassar) و[QuranEnc][E] لتفادي انقطاع القراءة. حفظ المحتوى والناشر والمصدر والإصدار، إبلاغ الملاحظات والتحديث ومنع الإعلانات غير اللائقة. الإذن مكتوب للترجمات، والتجاري والتفسير تحديدًا محتاجين وضوح. |
| صوت آية | بث من [Quran Foundation][D] لتقليل التخزين، مع ذكر المؤسسة والقارئ ومنع إعادة الاستضافة. تنزيل شخصي داخل التطبيق بشروط. [QuranicAudio](https://www.quranicaudio.com/about) بيمنع التجاري رغم شمول نطاقه بشروط المؤسسة، فأتجنب تسجيلاته تجاريًا لحد حسم التعارض. |
| حديث مختار بشرح | نسخة محدّثة من [HadeethEnc](https://hadeethenc.com/ar/home) للقراءة بلا اتصال. [شركاؤه](https://hadeethenc.com/en/home/about) وجمعية خدمة المحتوى والربوة مرتبطين كمان بـ[QuranEnc][E]. الإذن للترجمات مع حفظ النص وبيانات النسخة ونسبتها والتحديث والإبلاغ وضوابط الإعلان. مالقيتش تصريح تجاري منفصل أو إذن شامل لكل أصل عربي. |
| البحث والحكم على الحديث | [الدرر][R] مباشر عشان الحكم يفضل محدث. [تطبيق المؤسسة](https://play.google.com/store/apps/details?hl=ar&id=com.zad.hadith) بيستخدم موسوعتها. [Tadhkir](https://apps.apple.com/us/app/tadhkir/id6806399849) بيربط بـ[Sunnah.com](https://sunnah.com/about) للمراجعة، وده مش إثبات إنه نسخ قاعدة البيانات. |

## مقارنة بالبحث السابق وإجابات a–j

متفق مع [البحث السابق](QURAN-HADITH-SOURCES-2026-12-20.md) في النسخة المحلية، مصادر التبويبات، وفصل ترخيص النص عن الحدود. مختلف في ترجيح تنزيل بلا تصحيح. **مالقيتش غلط في الـ١٤ عيّنة**. المعلومة اللي اتغيّرت عن قسم الأعطال هي وجود صفحة حالة فعلًا. واختصار قاعدة الأسبوع محتاج استثناءات للخطوط والصور وصوت المستخدم [حسب الشروط][D].

| السؤال | النتيجة |
|---|---|
| a. تجاري لتنزيل؟ | **مرجّح بشروط، مش محسوم**. السطر التاني من [الملف نفسه][T] بيقول `license="cc-by"` بلا رقم إصدار. [٣٫٠](https://creativecommons.org/licenses/by/3.0/) و[٤٫٠](https://creativecommons.org/licenses/by/4.0/) بيسمحوا بالتجاري مع النسبة. لكن [الأسئلة](https://tanzil.net/docs/FAQ) بتذكر غير التجاري و[الموارد](https://tanzil.net/docs/Resources) تشمل الحدود. [نسبة ٣٫٠ لمشروع تاني](https://github.com/mjmirza/quran-dataset) مش إثبات للإصدار. ما أعتمدش تجاريًا من غير توضيح من تنزيل. |
| b. الـ١٤؟ | **مؤكد ١٤/١٤** من [ملف تنزيل][T] وصفحات Quran.com للأرباع [2](https://quran.com/rub/2)، [5](https://quran.com/rub/5)، [9](https://quran.com/rub/9)، [19](https://quran.com/rub/19)، [41](https://quran.com/rub/41)، [57](https://quran.com/rub/57)، [100](https://quran.com/rub/100)، [121](https://quran.com/rub/121)، [153](https://quran.com/rub/153)، [177](https://quran.com/rub/177)، [200](https://quran.com/rub/200)، [221](https://quran.com/rub/221)، [239](https://quran.com/rub/239)، [240](https://quran.com/rub/240). |
| c. الـ٢٤٠؟ | **مؤكد** الفرق الوحيد [١٠٦][Q] في الجدول فوق. QUL خارج المقارنة عشان الحساب. |
| d. أصل الحدود؟ | **مالقيتش** سند مباشر عند [Quran.com](https://quran.com/en/about-us) أو [Cloud](https://alquran.cloud/credits) أو [أندرويد](https://github.com/quran/quran_android#readme). الاعتمادات بتخص النص والصور والترجمة. اتفاق مجموعتين مش دليل نسخ ولا استقلال. |
| e. المجمع؟ | **مؤكد** [نسخة رقمية وإذنها](https://qurancomplex.gov.sa/mushaf-printing). [منصة المطورين](https://qurancomplex.gov.sa/) مكتوب عليها قريبًا. [الرابط القديم](https://download.qurancomplex.gov.sa/resources_dev/UthmanicHafs_v2-0.zip) رجع ٤٠٤، يعني الملف مش موجود في العنوان. **مالقيتش** ملف رسمي مباشر جامع للثلاثة بترخيص محدد. [النسخة المنقولة][F] قرينة بس. |
| f. الأسماء؟ | **مالقيتش** قائمة ٣٠ اسم معتمدة. [عبد الرحمن الأهدل](https://consquran.com/q/7125) بيشرح إن التسمية اجتهادية بأول كلمات أو اسم السورة، و[Greentech](https://gtaf.org/support/why-do-the-starting-ayahs-of-some-juz-differ/) بيوضح اختلاف البدايات. ترشيحي عرض الرقم ومعاه الاسم المشهور بعد مراجعتك للقائمة، من غير وصفه بأنه معتمد. |
| g. الحديث؟ | **مؤكد** [الدرر][R] تمنع السحب الجماعي والتخزين الكامل وبيع البيانات أو فرض رسوم حصرية عليها. مؤقت للأداء فقط، النص بيقول ٢٤–٤٨ ساعة، مع التحديث والحذف عند الإنهاء. اسم الدرر ورابط قابل للضغط وحكم المحدّث مع كل حديث. ٦٠ طلب في الدقيقة ومراجعة قبل النشر. [Sunnah](https://sunnah.com/developers) بمفتاح لجزء مراجع من المحتوى. **مالقيتش** شروط معلنة حاسمة للتخزين والتجاري والنسبة. [طلب إذن منشور](https://github.com/sunnah-com/api/issues/4189) مش موافقة. |
| h. ملكية التسجيلات؟ | **مؤكد** [MP3Quran يتيح حقوق الموقع حتى تجاريًا](https://www.mp3quran.net/ar/contact-us/). **مالقيتش** سلسلة ملكية كل تسجيل أو إذن منفصل لإعادة استضافته. [EveryAyah][V] فيه روايات مختلفة وملفات ناقصة، و[QUL](https://qul.tarteel.ai/credits) بينسب له جمع تلاوات. مالقيتش ترخيص تطبيق تجاري أو مالك كل تسجيل. البث نفسه محتاج حق استخدام. |
| i. الأعطال؟ | **مؤكد** [Islamic Network](https://islamic.network/services.html) بتنشر [صفحة حالة](https://status.islamic.network/). [بلاغ ١٥ أكتوبر ٢٠٢٦](https://community.islamic.network/d/312-quran-cloud-api-returning-http-503-the-port-is-closed) عن تعذّر الخدمة، مش إثبات انقطاع شامل. [الدرر][R] بتخطر بالإيقاف المجدول بالبريد. **مالقيتش** سجل عام موثوق للباقي. |
| j. اعتماد علمي؟ | **مالقيتش** اعتماد هيئة لنسخة محددة من جدول الأرباع. [مراجعة المؤسسة للمحتوى][D] و[مراجعة تنزيل للنص](https://tanzil.net/docs/credits) ما يثبتوش ده. |

**حدود البحث** بدأت بالمواقع قبل التقرير السابق. بعد إذن الاطلاع الموسّع قريت البيانات في الذاكرة. ما عملتش حساب أو مفتاح ولا ضغطت قبول. استعلمت مباشرة عن [بيانات Cloud][C] رغم إن [شروط الموقع](https://alquran.cloud/terms-and-conditions) بتعتبر الاستخدام موافقة. بعض صفحات MP3Quran، منها التواصل والتوقيتات، ظهرت في فهرس البحث وتعذّر فتحها مباشرة. مفيش تحايل على حظر. ما قستش نسبة التشغيل. اللي لسه مفتوح هو حقوق الجداول والتسجيلات، سند الطبعة والاعتماد، وقائمة الأسماء. القرار لكريم.

[T]: https://tanzil.net/res/text/metadata/quran-data.xml
[A]: https://github.com/quran/quran_android/blob/main/pages/data/madani/src/main/kotlin/com/quran/labs/androidquran/pages/data/madani/MadaniDataSource.kt
[C]: https://api.alquran.cloud/v1/meta
[Q]: https://quran.com/rub/106
[M]: https://github.com/quran-center/quran-meta/blob/master/src/lists/HafsLists.ts
[F]: https://github.com/quran-center/quran-meta/blob/master/examples/data-check/data/hafsData_v2-0.json
[D]: https://api-docs.quran.foundation/legal/developer-terms/
[E]: https://quranenc.com/en/home/about
[V]: https://everyayah.com/recitations_ayat.html
[R]: https://dorar.net/api-services/terms
