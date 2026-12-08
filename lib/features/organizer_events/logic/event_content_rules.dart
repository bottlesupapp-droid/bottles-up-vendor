// What a guest sees on the event page beyond the basics: "Your night", "Good to know", house rules and extra photos. Pure Dart, tested
// without a screen. The limits are the database's (website repo, 20261209100000_event_content_guest_list.sql; a test compares them when
// the website repo is checked out beside this app).

class ContentLimits {
  const ContentLimits._();

  static const int lines = 10;
  static const int lineLength = 200;
  static const int night = 20;
  static const int nightText = 80;
  static const int photos = 8;
}

class NightLine {
  const NightLine({this.time = '', this.title = ''});

  /// 24-hour "22:00", or empty while not chosen.
  final String time;
  final String title;

  NightLine copyWith({String? time, String? title}) => NightLine(time: time ?? this.time, title: title ?? this.title);

  @override
  bool operator ==(Object other) => other is NightLine && other.time == time && other.title == title;

  @override
  int get hashCode => Object.hash(time, title);
}

/// [goodToKnow] and [houseRules] are as typed into their boxes, one point per line.
class EventContent {
  const EventContent({this.night = const [], this.goodToKnow = '', this.houseRules = '', this.photos = const []});

  final List<NightLine> night;
  final String goodToKnow;
  final String houseRules;
  final List<String> photos;

  EventContent copyWith({List<NightLine>? night, String? goodToKnow, String? houseRules, List<String>? photos}) => EventContent(
        night: night ?? this.night,
        goodToKnow: goodToKnow ?? this.goodToKnow,
        houseRules: houseRules ?? this.houseRules,
        photos: photos ?? this.photos,
      );
}

List<String> contentLines(String text) => [
      for (final l in text.split('\n'))
        if (l.trim().isNotEmpty) l.trim(),
    ];

/// Rows left completely empty are dropped. The order is the one typed: a night runs past midnight, so sorting by the clock would be wrong.
List<NightLine> nightLines(List<NightLine> rows) => [
      for (final r in rows)
        if (r.time.trim().isNotEmpty || r.title.trim().isNotEmpty) NightLine(time: r.time.trim(), title: r.title.trim()),
    ];

/// The content columns of one list_org_events row. Anything missing or odd reads as empty.
EventContent parseEventContent(Map<String, dynamic> r) {
  List<String> texts(Object? v) => [
        if (v is List)
          for (final t in v)
            if (t is String && t.isNotEmpty) t,
      ];
  final night = r['itinerary'];
  return EventContent(
    night: [
      if (night is List)
        for (final n in night)
          if (n is Map && n['time'] is String && n['title'] is String) NightLine(time: n['time'] as String, title: n['title'] as String),
    ],
    goodToKnow: texts(r['good_to_know']).join('\n'),
    houseRules: texts(r['house_rules']).join('\n'),
    photos: texts(r['gallery']),
  );
}

List<String> validateEventContent(EventContent c) {
  final p = <String>[];
  for (final (label, text) in [('Good to know', c.goodToKnow), ('House rules', c.houseRules)]) {
    final lines = contentLines(text);
    if (lines.length > ContentLimits.lines) p.add('$label can have ${ContentLimits.lines} lines at most.');
    if (lines.any((l) => l.length > ContentLimits.lineLength)) p.add('Each line of $label must be ${ContentLimits.lineLength} characters or fewer.');
  }
  final night = nightLines(c.night);
  if (night.length > ContentLimits.night) p.add('Your night can have ${ContentLimits.night} lines at most.');
  if (night.any((r) => r.time.isEmpty || r.title.isEmpty)) p.add('Each line of Your night needs a time and what happens.');
  if (night.any((r) => r.title.length > ContentLimits.nightText)) p.add('Each line of Your night must be ${ContentLimits.nightText} characters or fewer.');
  if (c.photos.length > ContentLimits.photos) p.add('You can add ${ContentLimits.photos} extra photos at most.');
  return p;
}

/// The content fields to send. A server that has not been given the content migration refuses these names, so an empty one is sent only
/// when [sendEmpty] says the server has them (the event came back with them), which is also how something saved gets cleared.
Map<String, dynamic> contentPayload(EventContent c, {required bool sendEmpty}) {
  final night = nightLines(c.night);
  final good = contentLines(c.goodToKnow);
  final rules = contentLines(c.houseRules);
  return {
    if (sendEmpty || night.isNotEmpty) 'itinerary': [for (final r in night) {'time': r.time, 'title': r.title}],
    if (sendEmpty || good.isNotEmpty) 'good_to_know': good,
    if (sendEmpty || rules.isNotEmpty) 'house_rules': rules,
    if (sendEmpty || c.photos.isNotEmpty) 'gallery': c.photos,
  };
}
