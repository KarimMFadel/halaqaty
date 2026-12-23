import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:halaqaty_mobile/core/phone_time_zone.dart';
import 'package:halaqaty_mobile/features/scheduling/application/calendar_controller.dart';
import 'package:halaqaty_mobile/features/sessions/presentation/floating_menu_field.dart';
import 'package:timezone/timezone.dart' as tz;

/// Cities of the Arab world, listed first and named in Arabic.
const _arabCities = {
  'Africa/Cairo': 'القاهرة',
  'Asia/Riyadh': 'الرياض',
  'Asia/Dubai': 'دبي',
  'Asia/Kuwait': 'الكويت',
  'Asia/Qatar': 'الدوحة',
  'Asia/Bahrain': 'المنامة',
  'Asia/Muscat': 'مسقط',
  'Asia/Aden': 'صنعاء',
  'Asia/Baghdad': 'بغداد',
  'Asia/Amman': 'عمّان',
  'Asia/Damascus': 'دمشق',
  'Asia/Beirut': 'بيروت',
  'Asia/Jerusalem': 'القدس',
  'Asia/Gaza': 'غزة',
  'Africa/Khartoum': 'الخرطوم',
  'Africa/Tripoli': 'طرابلس',
  'Africa/Tunis': 'تونس',
  'Africa/Algiers': 'الجزائر',
  'Africa/Casablanca': 'الدار البيضاء',
  'Africa/Nouakchott': 'نواكشوط',
  'Africa/Mogadishu': 'مقديشو',
  'Africa/Djibouti': 'جيبوتي',
};

/// Zones whose English name is not the last part of their ID.
const _englishCities = {
  'Asia/Qatar': 'Doha',
  'Asia/Bahrain': 'Manama',
  'Asia/Aden': "Sana'a",
};

/// Other words people may search for.
const _searchWords = {
  'Asia/Riyadh': 'مكة المدينة المنورة جدة السعودية makkah mecca madinah jeddah',
  'Africa/Cairo': 'مصر egypt',
  'Asia/Dubai': 'أبوظبي الإمارات abu dhabi uae',
  'Asia/Qatar': 'قطر',
  'Asia/Aden': 'عدن اليمن yemen',
};

const _areas = {
  'Africa',
  'America',
  'Asia',
  'Atlantic',
  'Australia',
  'Europe',
  'Indian',
  'Pacific',
};

/// Arab cities, then the rest by name. Universal time is not offered, because
/// the server stores it for a person who has not chosen a zone.
final List<String> _zones = () {
  initializeCalendarTimeZones();
  final rest = tz.timeZoneDatabase.locations.keys
      .where((zone) =>
          _areas.contains(zone.split('/').first) &&
          !_arabCities.containsKey(zone))
      .toList()
    ..sort((a, b) => timeZoneCity(a, false).compareTo(timeZoneCity(b, false)));
  return [..._arabCities.keys, ...rest];
}();

/// The name people know a time zone by: its city.
String timeZoneCity(String zone, bool rtl) {
  if (zone == 'UTC') return rtl ? 'التوقيت العالمي' : 'Universal time';
  final arabic = rtl ? _arabCities[zone] : null;
  return arabic ??
      _englishCities[zone] ??
      zone.split('/').last.replaceAll('_', ' ');
}

/// City of [zone] with its difference from UTC today.
String timeZoneLabel(String zone, bool rtl) {
  final city = timeZoneCity(zone, rtl);
  return _zones.contains(zone) ? '$city · ${_offset(zone)}' : city;
}

/// Calculated for today, because daylight saving changes it.
String _offset(String zone) {
  final offset = calendarTimeInZone(DateTime.now(), zone).timeZoneOffset;
  if (offset == Duration.zero) return 'UTC';
  final minutes = offset.inMinutes.abs();
  final rest =
      minutes % 60 == 0 ? '' : ':${(minutes % 60).toString().padLeft(2, '0')}';
  // Isolated, so the sign stays before the number in Arabic text.
  return '\u2066UTC${offset.isNegative ? '-' : '+'}${minutes ~/ 60}$rest\u2069';
}

/// Hides spelling differences that should not hide a city from the search.
String _searchable(String text) => text
    .toLowerCase()
    .replaceAll(RegExp('[أإآ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll('\u0651', '')
    .replaceAll('_', ' ')
    .trim();

/// Chooses a time zone by city from a small searchable menu that suggests the
/// phone's own zone first.
class TimeZoneField extends ConsumerWidget {
  const TimeZoneField({
    super.key,
    required this.value,
    required this.onChanged,
    this.errorText,
  });

  /// An IANA name.
  final String value;
  final ValueChanged<String> onChanged;
  final String? errorText;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final reported = ref.watch(phoneTimeZoneProvider).valueOrNull;
    final phone = _zones.contains(reported) ? reported : null;
    final zones = [
      if (phone != null) phone,
      ..._zones.where((zone) => zone != phone),
    ];
    final selected = zones.indexOf(value);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FloatingMenuField(
          label: rtl ? 'المنطقة الزمنية' : 'Time zone',
          value: timeZoneLabel(value, rtl),
          itemCount: zones.length,
          selectedIndex: selected < 0 ? null : selected,
          choiceAt: (index) {
            final zone = zones[index];
            final offset = _offset(zone);
            return (
              title: timeZoneCity(zone, rtl),
              detail: zone == phone
                  ? '${rtl ? 'منطقة هاتفك' : 'Your phone'} · $offset'
                  : offset,
            );
          },
          onSelected: (index) => onChanged(zones[index]),
          searchLabel: rtl ? 'ابحث عن مدينة' : 'Search for a city',
          matches: (query, index) {
            final zone = zones[index];
            return _searchable('$zone ${timeZoneCity(zone, true)} '
                    '${timeZoneCity(zone, false)} ${_searchWords[zone] ?? ''}')
                .contains(_searchable(query));
          },
        ),
        if (errorText case final error?)
          Semantics(
            liveRegion: true,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
              child: Text(
                error,
                style: Theme.of(context)
                    .textTheme
                    .bodySmall
                    ?.copyWith(color: Theme.of(context).colorScheme.error),
              ),
            ),
          ),
      ],
    );
  }
}
