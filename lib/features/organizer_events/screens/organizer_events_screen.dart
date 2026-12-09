import '../../agreements/screens/agreements_screen.dart';
import '../../../core/theme/app_tokens.dart';
import '../../../core/ui/bu_kit.dart';
import '../../business/widgets/business_status_card.dart';
import '../../door_staff/screens/organizer_team_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';

import '../../../core/utils/date_time_picker.dart';
import '../../owner/widgets/setup_common.dart' show confirmRemove;
import '../../workspace/models/workspace.dart';
import '../logic/event_states.dart';
import '../logic/organizer_events_rules.dart';
import '../logic/private_address_rules.dart';
import '../providers/organizer_events_providers.dart';
import '../services/organizer_events_service.dart';
import '../widgets/event_card.dart';
import 'event_form_screen.dart';
import 'event_tickets_screen.dart';
import 'private_address_screen.dart';

/// Home and Events (organizer): the business's events, with a way to create one, change or remove a draft, and a plain "contact
/// BottlesUp" on a published one. The database decides what this person may do; nothing here grants access. Drafts stay private
/// until the BottlesUp team publishes them.
class OrganizerEventsScreen extends ConsumerStatefulWidget {
  const OrganizerEventsScreen({super.key, required this.workspace, this.pickDateTime = pickDateAndTime, this.clock = DateTime.now});

  final Workspace workspace;
  final DateTimePicker pickDateTime;
  final DateTime Function() clock;

  @override
  ConsumerState<OrganizerEventsScreen> createState() => _OrganizerEventsScreenState();
}

class _OrganizerEventsScreenState extends ConsumerState<OrganizerEventsScreen> {
  String get _orgId => widget.workspace.orgId;

  void _say(String message) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));

  Future<void> _openForm(OrgEvent? event) async {
    final saved = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => EventFormScreen(
          orgId: _orgId,
          event: event,
          pickDateTime: widget.pickDateTime,
          clock: widget.clock,
          privateAddress: event != null && (ref.read(organizerPrivatePlacesProvider(_orgId)).valueOrNull?.containsKey(event.eventId) ?? false),
        ),
      ),
    );
    if (saved != true || !mounted) return;
    ref.invalidate(organizerEventsProvider(_orgId));
    ref.invalidate(organizerEventStatesProvider(_orgId));
    ref.invalidate(organizerPrivatePlacesProvider(_orgId));
    _say(event == null ? 'Draft created. It stays private until the BottlesUp team publishes it.' : 'Draft saved.');
  }

  Future<void> _openTickets(OrgEvent e) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => EventTicketsScreen(orgId: _orgId, event: e, pickDateTime: widget.pickDateTime, clock: widget.clock)),
    );
    if (mounted) ref.invalidate(organizerEventsProvider(_orgId));
  }

  /// The button next to a blocker: the club agreements are where a club is asked, and where its answer is seen.
  Future<void> _copyLink(OrgEvent e) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await Clipboard.setData(ClipboardData(text: eventLink(e.eventId)));
      messenger.showSnackBar(const SnackBar(content: Text('Link copied. Anyone with it can open the event page.')));
    } catch (_) {
      messenger.showSnackBar(SnackBar(content: Text('The link could not be copied. It is ${eventLink(e.eventId)}')));
    }
  }

  /// The organizer's door staff, event by event (the same screen as More > Team).
  void _openTeam() {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(appBar: AppBar(title: const Text('Door staff')), body: SafeArea(child: OrganizerTeamScreen(workspace: widget.workspace))),
      ),
    );
  }

  void _openBlocker(BlockerAction action) {
    if (action != BlockerAction.agreements) return;
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => Scaffold(appBar: AppBar(title: const Text('Venue agreements')), body: SafeArea(child: AgreementsScreen(workspace: widget.workspace))),
      ),
    ).then((_) {
      if (mounted) ref.invalidate(organizerEventStatesProvider(_orgId));
    });
  }

  Future<void> _remove(OrgEvent e) async {
    final yes = await confirmRemove(context, title: 'Remove ${e.title}?', body: 'The draft is deleted. This cannot be undone.');
    if (!yes || !mounted) return;
    try {
      await ref.read(organizerEventsServiceProvider).remove(_orgId, e.eventId);
      if (!mounted) return;
      ref.invalidate(organizerEventsProvider(_orgId));
      ref.invalidate(organizerEventStatesProvider(_orgId));
      _say('Event removed.');
    } on OrganizerEventsActionException catch (ex) {
      if (mounted) _say(ex.message);
    }
  }

  Future<void> _openPrivateAddress(OrgEvent e, PrivatePlace? place) async {
    final saved = await Navigator.of(context, rootNavigator: true).push<bool>(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PrivateAddressScreen(orgId: _orgId, event: e, place: place, pickDateTime: widget.pickDateTime),
      ),
    );
    if (saved != true || !mounted) return;
    // The event too: making it private clears its public address.
    ref.invalidate(organizerEventsProvider(_orgId));
    ref.invalidate(organizerPrivatePlacesProvider(_orgId));
    _say('Saved.');
  }

  Future<void> _setGuestList(OrgEvent e, bool on) async {
    try {
      await ref.read(organizerEventsServiceProvider).setGuestList(_orgId, e.eventId, on);
      if (!mounted) return;
      ref.invalidate(organizerEventsProvider(_orgId));
      _say(on ? "Who's going is on for ${e.title}." : "Who's going is off for ${e.title}.");
    } on OrganizerEventsActionException catch (ex) {
      if (mounted) _say(ex.message);
    }
  }

  Widget _heading(BuildContext context, String text) =>
      Padding(padding: const EdgeInsets.only(top: BuSpace.l, bottom: BuSpace.s), child: BuEyebrow(text));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final events = ref.watch(organizerEventsProvider(_orgId));
    final states = ref.watch(organizerEventStatesProvider(_orgId));
    final infos = states.valueOrNull ?? const <String, EventStateInfo>{};
    final placesAsync = ref.watch(organizerPrivatePlacesProvider(_orgId));
    // Null while loading or on a server without private addresses: nothing about them is offered.
    final places = placesAsync.hasError ? null : placesAsync.valueOrNull;
    final placesError = placesAsync.error;
    return events.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) {
        final e = error is OrganizerEventsLoadException ? error : const OrganizerEventsLoadException(unavailable: false, accessEnded: false);
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(BuSpace.page),
            child: BuCard(
              padding: const EdgeInsets.all(BuSpace.xl),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(e.message, key: const Key('events-error'), textAlign: TextAlign.center),
                  if (!e.unavailable) ...[
                    const SizedBox(height: BuSpace.m),
                    OutlinedButton(key: const Key('events-retry'), onPressed: () => ref.invalidate(organizerEventsProvider(_orgId)), child: const Text('Try again')),
                  ],
                ],
              ),
            ),
          ),
        );
      },
      data: (list) {
        final g = groupEvents(list, widget.clock());
        return ListView(
          padding: const EdgeInsets.fromLTRB(BuSpace.page, BuSpace.l, BuSpace.page, BuSpace.xl),
          children: [
            BusinessStatusCard(orgId: _orgId),
            const BuPageHeader(eyebrow: 'Organizer', title: 'Your events'),
            const SizedBox(height: BuSpace.xs),
            Text('Create your events here. They stay private drafts until the BottlesUp team publishes them. Add tickets to an event from its card.', style: theme.textTheme.bodyMedium?.copyWith(color: context.bu.muted)),
            const SizedBox(height: BuSpace.l),
            Wrap(
              spacing: BuSpace.s,
              runSpacing: BuSpace.s,
              children: [
                FilledButton.icon(key: const Key('create-event'), onPressed: () => _openForm(null), icon: const Icon(Ionicons.add, size: 18), label: const Text('Create event')),
                OutlinedButton.icon(key: const Key('invite-team'), onPressed: _openTeam, icon: const Icon(Ionicons.person_add_outline, size: 18), label: const Text('Invite door staff')),
              ],
            ),
            if (states.hasError && list.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(child: Text('Where each event stands could not be loaded.', key: const Key('states-error'), style: theme.textTheme.bodySmall)),
                    TextButton(key: const Key('states-retry'), onPressed: () => ref.invalidate(organizerEventStatesProvider(_orgId)), child: const Text('Try again')),
                  ],
                ),
              ),
            if (placesError is OrganizerEventsLoadException && !placesError.unavailable && list.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Row(
                  children: [
                    Expanded(child: Text('Private addresses could not be loaded.', key: const Key('places-error'), style: theme.textTheme.bodySmall)),
                    TextButton(key: const Key('places-retry'), onPressed: () => ref.invalidate(organizerPrivatePlacesProvider(_orgId)), child: const Text('Try again')),
                  ],
                ),
              ),
            if (list.isEmpty)
              BuCard(
                key: const Key('no-events'),
                margin: const EdgeInsets.only(top: BuSpace.l),
                padding: const EdgeInsets.all(BuSpace.xl),
                child: const Text('No events yet. Create your first event. It stays a private draft until the BottlesUp team publishes it.', textAlign: TextAlign.center),
              ),
            for (final (title, group) in [('Drafts', g.drafts), ('Upcoming', g.upcoming), ('Past', g.past)])
              if (group.isNotEmpty) ...[
                _heading(context, title),
                for (final e in group)
                  EventCard(
                    event: e,
                    info: infos[e.eventId],
                    onBlockerAction: _openBlocker,
                    onEdit: () => _openForm(e),
                    onRemove: () => _remove(e),
                    onTickets: () => _openTickets(e),
                    onCopyLink: () => _copyLink(e),
                    onGuestList: e.hasContent && !hasEnded(e, widget.clock()) ? (on) => _setGuestList(e, on) : null,
                    place: places?[e.eventId],
                    onPrivateAddress: places != null && e.isDraft ? () => _openPrivateAddress(e, places[e.eventId]) : null,
                  ),
              ],
          ],
        );
      },
    );
  }
}
