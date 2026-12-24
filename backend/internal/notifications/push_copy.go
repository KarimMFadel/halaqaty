package notifications

import "strings"

const (
	// languageEnglish is the profile value whose push text is the stored title
	// and body. Every other value gets Arabic, the profile default.
	languageEnglish = "en"
	// circleOwnerErasedSource starts the source event ID of the notices sent
	// when the owner of an archived circle is erased. They share their types
	// with other circle notices, so the prefix is what tells the texts apart.
	circleOwnerErasedSource = "circle_owner_erased:"
)

type pushText struct{ title, body string }

// arabicPushText holds the Arabic push text of every event type. It shows on
// lock screens: no name, circle, message text, grade, or decision. The app has
// its own copy for the in-app list (notification_copy.dart).
var arabicPushText = map[EventType]pushText{
	EventSessionReminder:            {"تذكير بجلسة قادمة", "ستبدأ الجلسة قريباً حسب جدول الحلقة."},
	EventGroupMessage:               {"رسالة جديدة في الحلقة", "توجد رسالة جديدة في محادثة الحلقة."},
	EventPrivateMessage:             {"رسالة خاصة جديدة", "توجد رسالة خاصة جديدة في محادثتك."},
	EventGradePosted:                {"نُشر تقييم تلاوتك", "أصبح تقييم تلاوتك متاحاً للاطلاع."},
	EventCircleInvitation:           {"دعوة إلى حلقة", "وصلتك دعوة للانضمام إلى حلقة."},
	EventQueueNextSoon:              {"اقترب دورك في التلاوة", "أنت التالي في دور التلاوة؛ استعد."},
	EventQueueYourTurn:              {"جاء دورك في التلاوة", "حان وقت تلاوتك الآن."},
	EventStudentJoinedCircle:        {"انضم عضو جديد إلى حلقتك", "انضم طالب إلى الحلقة التي تديرها."},
	EventCircleArchived:             {"أُرشفت الحلقة", "أُرشفت إحدى حلقاتك وتوقفت عن النشاط."},
	EventSessionStarted:             {"بدأت الجلسة", "بدأت جلسة الحلقة الآن؛ يمكنك الانضمام."},
	EventSessionEnded:               {"انتهت الجلسة", "انتهت جلسة الحلقة."},
	EventExcuseRequested:            {"طلب عذر جديد", "يوجد عذر في إحدى حلقاتك يحتاج إلى مراجعة."},
	EventExcuseDecided:              {"هناك تحديث على طلب العذر", "افتح الإشعار لمعرفة التفاصيل."},
	EventOwnershipTransferRequested: {"طلب جديد بخصوص حلقة", "افتح الإشعار للاطلاع عليه والرد."},
	EventOwnershipTransferDecided:   {"رد على طلبك", "افتح الإشعار لمعرفة التفاصيل."},
	EventCircleJoinRequested:        {"طلب انضمام جديد", "طلب شخص الانضمام إلى حلقتك. افتح الإشعار للرد."},
	EventCircleJoinResolved:         {"رد على طلب الانضمام", "افتح الإشعار لمعرفة التفاصيل."},
	EventCircleTakeoverAvailable:    {"حلقة تحتاج إلى من يتولّاها", "أُرشفت حلقة تعلّم أو تشرف فيها، ولم يعد صاحبها قادرًا على إدارتها. عندما يصبح تولّيها متاحًا يظهر زره في صفحة الحلقة."},
	EventCircleReopened:             {"فُتحت الحلقة من جديد", "عادت حلقة أنت عضو فيها مفتوحة."},
	EventReportReceived:             {"بلاغ جديد", "يوجد بلاغ ينتظر مراجعتك."},
	EventAccountWarning:             {"رسالة بخصوص حسابك", "افتح التطبيق لقراءة رسالة مهمة من فريق حلقتي."},
}

// arabicOwnerErasedText replaces arabicPushText for circleOwnerErasedSource.
var arabicOwnerErasedText = map[EventType]pushText{
	EventCircleArchived:          {"حلقتك المؤرشفة", "حُذف حساب صاحب حلقة انضممت إليها. تبقى الحلقة مؤرشفة حتى يتولّاها أحد معلميها أو مشرفيها."},
	EventCircleTakeoverAvailable: {"يمكنك أن تتولّى حلقة", "حُذف حساب صاحب حلقة تعلّم أو تشرف فيها. يمكنك أن تتولّاها وتعيد فتحها."},
}

// localizedPushText returns the push title and body in the recipient's
// language. The stored English text is used for English and for a type that
// has no Arabic text.
func localizedPushText(intent DispatchIntent, language string) (title, body string) {
	if language == languageEnglish {
		return intent.Title, intent.Body
	}
	if strings.HasPrefix(intent.SourceEventID, circleOwnerErasedSource) {
		if text, ok := arabicOwnerErasedText[intent.Type]; ok {
			return text.title, text.body
		}
	}
	if text, ok := arabicPushText[intent.Type]; ok {
		return text.title, text.body
	}
	return intent.Title, intent.Body
}
