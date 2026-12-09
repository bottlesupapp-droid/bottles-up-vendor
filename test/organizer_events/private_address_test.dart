import 'dart:io';

import 'package:bottles_up_vendor/features/organizer_events/logic/private_address_rules.dart';
import 'package:bottles_up_vendor/features/organizer_events/providers/organizer_events_providers.dart';
import 'package:bottles_up_vendor/features/organizer_events/screens/organizer_events_screen.dart';
import 'package:bottles_up_vendor/features/workspace/models/workspace.dart';
import 'package:bottles_up_vendor/features/workspace/models/workspace_role.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'fake_organizer_events_backend.dart';

late FakeOrganizerEventsBackend db;
late List<DateTime?> picks;

const orgWs = Workspace(membershipId: 'm-g', orgId: 'o1', orgName: 'Night Events', orgKind: 'organizer', role: WorkspaceRole.organizer);
final fixedNow = DateTime(2031, 10, 1, 12);
final start = DateTime.parse('2031-10-24T22:00:00Z');

Future<void> open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(800, 3600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [organizerEventsServiceProvider.overrideWithValue(db.service)],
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

String textOf(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(Key(key))).data!;

Map<String, dynamic> sentLocation() => db.paramsOf('set_org_event_location').last!;

void main() {
  setUp(() {
    db = FakeOrganizerEventsBackend();
    picks = [];
  });

  group('the rules', () {
    String? problem(PrivateAddressForm f, {String venue = 'Secret spot'}) {
      final p = validatePrivateAddress(f, venueName: venue, start: start);
      return p.isEmpty ? null : p.first;
    }

    test('says what is wrong in the words the database uses', () {
      final problems = [
        problem(const PrivateAddressForm(on: true, address: ' a ')),
        problem(PrivateAddressForm(on: true, address: 'x' * 201)),
        problem(const PrivateAddressForm(on: true, address: '48 Hidden Lane'), venue: 'Party at 48 HIDDEN LANE'),
        problem(const PrivateAddressForm(on: true, address: '48 Hidden Lane', hours: 0)),
        problem(const PrivateAddressForm(on: true, address: '48 Hidden Lane', hours: 169)),
        problem(PrivateAddressForm(on: true, address: '48 Hidden Lane', atSetTime: true, revealAt: start.add(const Duration(minutes: 1)))),
      ];
      expect(problems, everyElement(isNotNull));
      expect(problem(const PrivateAddressForm(on: true, address: '48 Hidden Lane', atSetTime: true)), 'Choose when ticket holders see the address.');
      expect(problem(PrivateAddressForm(on: true, address: '48 Hidden Lane', atSetTime: true, revealAt: start)), isNull);
      expect(problem(const PrivateAddressForm()), isNull);

      final sql = File('../bottles-up-website-main/supabase/migrations/20261211100000_private_event_address.sql');
      if (!sql.existsSync()) {
        markTestSkipped('the website repo with private addresses is not checked out beside this app');
        return;
      }
      final words = sql.readAsStringSync().replaceAll("''", "'");
      for (final p in problems) {
        expect(words, contains(p!));
      }
    });

    test('sends the trimmed address with hours or a time, and only "off" when switched off', () {
      expect(privateAddressParams(const PrivateAddressForm(on: true, address: ' 48 Hidden Lane ', hours: 6)), {'p_private': true, 'p_address': '48 Hidden Lane', 'p_hours': 6, 'p_reveal_at': null});
      final at = DateTime(2031, 10, 23, 18);
      expect(privateAddressParams(PrivateAddressForm(on: true, address: 'a st', atSetTime: true, revealAt: at))['p_reveal_at'], at.toUtc().toIso8601String());
      expect(privateAddressParams(const PrivateAddressForm(address: 'a st')), {'p_private': false});
    });

    test('reads the list and words each choice', () {
      final places = parsePrivatePlaces([
        {'event_id': 'e1', 'address': 'a st', 'reveal_hours_before': 48, 'reveal_at': null, 'shows_at': '2031-10-22T22:00:00Z'},
        {'event_id': 'e2', 'address': ''},
        'junk',
      ]);
      expect(places.keys, ['e1']);
      expect(privatePlaceSummary(places['e1']!), 'Ticket holders see it 2 days before the start.');
      expect(privatePlaceSummary(const PrivatePlace(address: 'a', hoursBefore: 1)), 'Ticket holders see it 1 hour before the start.');
      expect(privatePlaceSummary(const PrivatePlace(address: 'a', hoursBefore: 168)), 'Ticket holders see it a week before the start.');
      expect(privatePlaceSummary(PrivatePlace(address: 'a', revealAt: DateTime(2031, 10, 23, 18), showsAt: DateTime(2031, 10, 23, 18))), 'Ticket holders see it from Thu, Oct 23, 6:00 PM.');
      expect(parsePrivatePlaces(null), isEmpty);
    });
  });

  group('the screens', () {
    testWidgets('a draft can be made private, starting from its public address', (tester) async {
      db.events.add(eventRow('e1', 'Warehouse', venue: 'Secret spot', address: '48 Hidden Lane'));
      await open(tester);
      expect(textOf(tester, 'private-line-e1'), 'Off');

      await tapKey(tester, 'private-e1');
      await tapKey(tester, 'private-switch');
      expect(tester.widget<TextField>(find.byKey(const Key('private-address'))).controller!.text, '48 Hidden Lane');
      expect(textOf(tester, 'private-venue-note'), contains('Secret spot'));
      await tapKey(tester, 'save-private');

      expect(sentLocation(), {'p_org': 'o1', 'p_event': 'e1', 'p_private': true, 'p_address': '48 Hidden Lane', 'p_hours': 24, 'p_reveal_at': null});
      expect(textOf(tester, 'private-line-e1'), '48 Hidden Lane\nTicket holders see it 24 hours before the start.');
    });

    testWidgets('a set time is picked and sent', (tester) async {
      db.events.add(eventRow('e1', 'Warehouse'));
      picks = [DateTime(2031, 10, 23, 18)];
      await open(tester);
      await tapKey(tester, 'private-e1');
      await tapKey(tester, 'private-switch');
      await tester.enterText(find.byKey(const Key('private-address')), '48 Hidden Lane');
      await tapKey(tester, 'private-when');
      await tester.tap(find.text('At a set time').last);
      await tester.pumpAndSettle();
      await tapKey(tester, 'save-private');
      expect(find.text('Choose when ticket holders see the address.'), findsOneWidget);
      expect(db.count('set_org_event_location'), 0);

      await tapKey(tester, 'pick-reveal');
      await tapKey(tester, 'save-private');
      expect(sentLocation()['p_reveal_at'], DateTime(2031, 10, 23, 18).toUtc().toIso8601String());
    });

    testWidgets('a private draft shows no address box in Edit, and saving it sends no address', (tester) async {
      db.events.add(eventRow('e1', 'Warehouse'));
      db.places.add({'event_id': 'e1', 'address': '48 Hidden Lane', 'reveal_hours_before': 24, 'reveal_at': null, 'shows_at': null});
      await open(tester);
      await tapKey(tester, 'edit-e1');
      expect(find.byKey(const Key('field-address')), findsNothing);
      expect(find.byKey(const Key('address-is-private')), findsOneWidget);
      await tapKey(tester, 'save-event');
      expect((db.paramsOf('save_org_event').last!['p_details'] as Map)['address'], isNull);
    });

    testWidgets('switching it off says the address is removed, and sends only that', (tester) async {
      db.events.add(eventRow('e1', 'Warehouse'));
      db.places.add({'event_id': 'e1', 'address': '48 Hidden Lane', 'reveal_hours_before': 5, 'reveal_at': null, 'shows_at': null});
      await open(tester);
      await tapKey(tester, 'private-e1');
      expect(find.text('5 hours before'), findsOneWidget);
      await tapKey(tester, 'private-switch');
      expect(find.byKey(const Key('private-off-note')), findsOneWidget);
      await tapKey(tester, 'save-private');
      expect(sentLocation(), {'p_org': 'o1', 'p_event': 'e1', 'p_private': false});
      expect(textOf(tester, 'private-line-e1'), 'Off');
    });

    testWidgets('a refusal stays on the screen with what was typed', (tester) async {
      db.events.add(eventRow('e1', 'Warehouse'));
      await open(tester);
      await tapKey(tester, 'private-e1');
      await tapKey(tester, 'private-switch');
      await tester.enterText(find.byKey(const Key('private-address')), '48 Hidden Lane');
      db.beforeCall = (fn) {
        if (fn == 'set_org_event_location') throw refuse('this event is published, so only BottlesUp can change it');
      };
      await tapKey(tester, 'save-private');
      expect(find.text('This event is published, so only BottlesUp can change it.'), findsOneWidget);
      expect(find.text('48 Hidden Lane'), findsOneWidget);
    });

    testWidgets('a published event only says that it is private', (tester) async {
      db.events.add(eventRow('e1', 'Warehouse', status: 'published'));
      db.events.add(eventRow('e2', 'Open', status: 'published'));
      db.places.add({'event_id': 'e1', 'address': '48 Hidden Lane', 'reveal_hours_before': 24, 'reveal_at': null, 'shows_at': null});
      await open(tester);
      expect(textOf(tester, 'private-line-e1'), contains('48 Hidden Lane'));
      expect(tester.widget<ListTile>(find.byKey(const Key('private-e1'))).onTap, isNull);
      expect(find.byKey(const Key('private-e2')), findsNothing);
    });

    testWidgets('a server without private addresses offers nothing and says nothing', (tester) async {
      db.hasPrivate = false;
      db.events.add(eventRow('e1', 'Warehouse'));
      await open(tester);
      expect(find.byKey(const Key('private-e1')), findsNothing);
      expect(find.byKey(const Key('places-error')), findsNothing);
    });

    testWidgets('any other failure is said, with a way to try again', (tester) async {
      db.events.add(eventRow('e1', 'Warehouse'));
      var fail = true;
      db.beforeCall = (fn) {
        if (fail && fn == 'list_org_event_locations') throw StateError('offline');
      };
      await open(tester);
      expect(find.byKey(const Key('places-error')), findsOneWidget);
      expect(find.byKey(const Key('private-e1')), findsNothing);
      fail = false;
      await tapKey(tester, 'places-retry');
      expect(find.byKey(const Key('private-e1')), findsOneWidget);
    });
  });
}
