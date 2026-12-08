import 'dart:io';
import 'dart:typed_data';

import 'package:bottles_up_vendor/features/organizer_events/logic/event_content_rules.dart';
import 'package:bottles_up_vendor/features/organizer_events/logic/organizer_events_rules.dart';
import 'package:bottles_up_vendor/features/organizer_events/providers/organizer_events_providers.dart';
import 'package:bottles_up_vendor/features/organizer_events/screens/organizer_events_screen.dart';
import 'package:bottles_up_vendor/features/organizer_events/widgets/event_content_fields.dart';
import 'package:bottles_up_vendor/features/owner/providers/owner_providers.dart';
import 'package:bottles_up_vendor/features/owner/widgets/photo_field.dart';
import 'package:bottles_up_vendor/features/workspace/models/workspace.dart';
import 'package:bottles_up_vendor/features/workspace/models/workspace_role.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import '../owner/fake_setup_backend.dart' show FakeMedia, jpegBytes;
import 'fake_organizer_events_backend.dart';

late FakeOrganizerEventsBackend db;
late FakeMedia media;
late List<Uint8List?> photos;
late List<String?> times;
late List<DateTime?> picks;

const orgWs = Workspace(membershipId: 'm-g', orgId: 'o1', orgName: 'Night Events', orgKind: 'organizer', role: WorkspaceRole.organizer);
final fixedNow = DateTime(2031, 10, 24, 12);

Map<String, dynamic> draft({String id = 'e1', String status = 'draft', String start = '2031-11-20T22:00:00Z', Map<String, dynamic> more = const {}}) => {
      'event_id': id, 'title': 'Neon', 'description': 'A night', 'venue_name': 'The Loft', 'address': null, 'start_date': start, 'end_date': null, 'category': null, 'capacity': null,
      'cover_image_url': null, 'status': status, 'ticket_tier_count': 0, ...more,
    };

Future<void> open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 3600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      organizerEventsServiceProvider.overrideWithValue(db.service),
      mediaServiceProvider.overrideWithValue(media.service),
      photoPickerProvider.overrideWithValue((_) async => photos.isEmpty ? null : photos.removeAt(0)),
      nightTimePickerProvider.overrideWithValue((_, __) async => times.isEmpty ? null : times.removeAt(0)),
    ],
    child: MaterialApp(
      theme: ThemeData.dark(),
      home: Scaffold(body: OrganizerEventsScreen(workspace: orgWs, clock: () => fixedNow, pickDateTime: (_, __) async => picks.isEmpty ? null : picks.removeAt(0))),
    ),
  ));
  await tester.pumpAndSettle();
}

Future<void> tapKey(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pump();
}

Map<String, dynamic> sent() => db.calls.lastWhere((c) => c.$1 == 'save_org_event').$2!['p_details'] as Map<String, dynamic>;

void main() {
  setUp(() {
    db = FakeOrganizerEventsBackend();
    media = FakeMedia();
    photos = [];
    times = [];
    picks = [];
  });

  group('the rules', () {
    test('one point per line, and the night in the order typed with empty rows dropped', () {
      expect(contentLines(' a \n\n b '), ['a', 'b']);
      expect(nightLines(const [NightLine(time: '22:00', title: ' Doors '), NightLine(), NightLine(time: '00:30', title: 'Last entry')]),
          const [NightLine(time: '22:00', title: 'Doors'), NightLine(time: '00:30', title: 'Last entry')]);
    });

    test('says each problem in words', () {
      expect(validateEventContent(const EventContent()), isEmpty);
      expect(validateEventContent(EventContent(houseRules: List.filled(11, 'x').join('\n'))), ['House rules can have 10 lines at most.']);
      expect(validateEventContent(EventContent(goodToKnow: 'x' * 201)), ['Each line of Good to know must be 200 characters or fewer.']);
      expect(validateEventContent(const EventContent(night: [NightLine(title: 'Doors')])), ['Each line of Your night needs a time and what happens.']);
      expect(validateEventContent(EventContent(night: [NightLine(time: '22:00', title: 'x' * 81)])), ['Each line of Your night must be 80 characters or fewer.']);
      expect(validateEventContent(EventContent(night: List.filled(21, const NightLine(time: '22:00', title: 'x')))), ['Your night can have 20 lines at most.']);
      expect(validateEventContent(EventContent(photos: List.filled(9, 'https://x'))), ['You can add 8 extra photos at most.']);
    });

    test('empty content is not sent to a server that may not know it, and is sent to one that does so it can be cleared', () {
      expect(contentPayload(const EventContent(), sendEmpty: false), isEmpty);
      expect(contentPayload(const EventContent(), sendEmpty: true).keys.toSet(), {'itinerary', 'good_to_know', 'house_rules', 'gallery'});
      expect(contentPayload(const EventContent(houseRules: 'No re-entry'), sendEmpty: false), {'house_rules': ['No re-entry']});
    });

    test('a row is read with anything odd left out', () {
      final c = parseEventContent({'itinerary': [{'time': '22:00', 'title': 'Doors'}, 'x', {'time': 1}], 'good_to_know': ['a', 2], 'house_rules': null, 'gallery': ['https://x']});
      expect(c.night, const [NightLine(time: '22:00', title: 'Doors')]);
      expect(c.goodToKnow, 'a');
      expect(c.houseRules, '');
      expect(c.photos, ['https://x']);
      expect(parseOrgEvent(draft())!.hasContent, isFalse);
      expect(parseOrgEvent(draft(more: {'house_rules': <String>[], 'guest_list_enabled': true}))!.guestList, isTrue);
    });

    final sql = File('../bottles-up-website-main/supabase/migrations/20261209100000_event_content_guest_list.sql');
    test('the limits are the database limits', () {
      final text = sql.readAsStringSync();
      expect(text, contains("'good_to_know', 'good to know', ${ContentLimits.lines}, ${ContentLimits.lineLength})"));
      expect(text, contains("'house_rules', 'house rules', ${ContentLimits.lines}, ${ContentLimits.lineLength})"));
      expect(text, contains('jsonb_array_length(v) > ${ContentLimits.night}'));
      expect(text, contains("'itinerary text', ${ContentLimits.nightText}, true"));
      expect(text, contains("'gallery', 'photos', ${ContentLimits.photos}, 500"));
      expect(text, contains('create function public.set_org_event_guest_list(p_org uuid, p_event uuid, p_on boolean)'));
    }, skip: sql.existsSync() ? false : 'the website repo with the event content migration is not checked out next to this app');
  });

  group('in the form', () {
    testWidgets('a new event sends what was filled in', (tester) async {
      await open(tester);
      await tapKey(tester, 'create-event');
      await type(tester, 'field-title', 'Neon');
      await type(tester, 'field-description', 'A night');
      await type(tester, 'field-venue', 'The Loft');
      picks = [DateTime(2031, 11, 20, 22)];
      await tapKey(tester, 'pick-start');
      times = ['22:00', '00:30'];
      await tapKey(tester, 'night-add');
      await tapKey(tester, 'night-time-0');
      await type(tester, 'night-title-0', 'Doors open');
      await tapKey(tester, 'night-add');
      await tapKey(tester, 'night-time-1');
      await type(tester, 'night-title-1', 'Last entry');
      await type(tester, 'field-house-rules', '19+ only\nNo re-entry');
      photos = [jpegBytes()];
      await tapKey(tester, 'more-photo-add');
      expect(find.byKey(const Key('more-photo-0')), findsOneWidget);
      await tapKey(tester, 'save-event');
      expect(sent()['itinerary'], [{'time': '22:00', 'title': 'Doors open'}, {'time': '00:30', 'title': 'Last entry'}]);
      expect(sent()['house_rules'], ['19+ only', 'No re-entry']);
      expect((sent()['gallery'] as List).length, 1);
      expect(sent().containsKey('good_to_know'), isFalse);
    });

    testWidgets('an existing draft shows what is saved, and clearing it clears it', (tester) async {
      db.events.add(draft(more: {
        'house_rules': ['No re-entry'], 'itinerary': [{'time': '22:00', 'title': 'Doors'}], 'good_to_know': <String>[], 'gallery': ['https://img.example/1.jpg'],
      }));
      await open(tester);
      await tapKey(tester, 'edit-e1');
      expect(find.text('22:00'), findsOneWidget);
      expect(tester.widget<TextField>(find.byKey(const Key('field-house-rules'))).controller!.text, 'No re-entry');
      await type(tester, 'field-house-rules', '');
      await tapKey(tester, 'night-remove-0');
      await tapKey(tester, 'more-photo-remove-0');
      await tapKey(tester, 'save-event');
      expect(sent()['house_rules'], isEmpty);
      expect(sent()['itinerary'], isEmpty);
      expect(sent()['gallery'], isEmpty);
    });

    testWidgets('a half-filled time is said before anything is sent', (tester) async {
      db.events.add(draft());
      await open(tester);
      await tapKey(tester, 'edit-e1');
      await tapKey(tester, 'night-add');
      await type(tester, 'night-title-0', 'Doors');
      await tapKey(tester, 'save-event');
      expect(find.text('Each line of Your night needs a time and what happens.'), findsOneWidget);
      expect(db.calls.where((c) => c.$1 == 'save_org_event'), isEmpty);
    });

    testWidgets('on a server without the content columns, an ordinary edit still saves', (tester) async {
      db.hasContent = false;
      db.events.add(draft());
      await open(tester);
      await tapKey(tester, 'edit-e1');
      await type(tester, 'field-title', 'Neon II');
      await tapKey(tester, 'save-event');
      expect(db.events.single['title'], 'Neon II');
    });
  });

  group("who's going", () {
    bool on(WidgetTester tester, String id) => tester.widget<SwitchListTile>(find.byKey(Key('guest-list-$id'))).value;

    testWidgets('can be switched on for a published event', (tester) async {
      db.events.add(draft(status: 'published'));
      await open(tester);
      expect(on(tester, 'e1'), isFalse);
      await tapKey(tester, 'guest-list-e1');
      expect(db.calls.lastWhere((c) => c.$1 == 'set_org_event_guest_list').$2, {'p_org': 'o1', 'p_event': 'e1', 'p_on': true});
      expect(on(tester, 'e1'), isTrue);
      expect(find.text("Who's going is on for Neon."), findsOneWidget);
    });

    testWidgets('a refusal is said and the switch stays as it was', (tester) async {
      db.events.add(draft(status: 'published'));
      db.beforeCall = (f) {
        if (f == 'set_org_event_guest_list') throw refuse('event not found');
      };
      await open(tester);
      await tapKey(tester, 'guest-list-e1');
      expect(find.text('Event not found.'), findsOneWidget);
      expect(on(tester, 'e1'), isFalse);
    });

    testWidgets('not offered for a past event, nor by a server that does not have it', (tester) async {
      db.events.add(draft(id: 'old', status: 'published', start: '2031-01-01T22:00:00Z'));
      await open(tester);
      expect(find.byKey(const Key('guest-list-old')), findsNothing);
      db.hasContent = false;
      db.events.add(draft(id: 'new', status: 'published'));
      await tester.pumpWidget(const SizedBox());
      await open(tester);
      expect(find.byKey(const Key('guest-list-new')), findsNothing);
    });
  });
}
