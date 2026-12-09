import 'package:flutter/material.dart';
import 'package:ionicons/ionicons.dart';

import '../../../core/theme/app_tokens.dart';
import '../../../core/ui/bu_kit.dart';
import '../../owner/widgets/photo_field.dart';
import '../../server_desk/widgets/desk_chip.dart';
import '../logic/event_states.dart';
import '../logic/organizer_events_rules.dart';
import '../logic/private_address_rules.dart';

/// One event: what a guest would see (title, when, where, capacity), its state, and, for a draft only, Edit and Remove.
class EventCard extends StatelessWidget {
  const EventCard({super.key, required this.event, required this.onEdit, required this.onRemove, this.onTickets, this.info, this.onBlockerAction, this.onCopyLink, this.onGuestList, this.place, this.onPrivateAddress});

  final OrgEvent event;
  final VoidCallback onEdit;
  final VoidCallback onRemove;

  /// Opens the event's ticket types. Offered for every event (the screen says when it has ended and nothing can change).
  final VoidCallback? onTickets;

  /// Copies the public link of a live event. Offered only for an event that is live on the website.
  final VoidCallback? onCopyLink;

  /// Turns "Who's going" on or off. Null when it is not offered (a past event, or a server that does not have it).
  final ValueChanged<bool>? onGuestList;

  /// The event's private address, when it has one.
  final PrivatePlace? place;

  /// Opens the private address screen. Null when it is not offered (a published event, or a server that does not have it).
  final VoidCallback? onPrivateAddress;

  /// Where the event stands and what blocks publishing it, when the database could say. Without it the card shows the plain status.
  final EventStateInfo? info;

  /// Called with where to go when the person taps the button next to a blocker.
  final void Function(BlockerAction action)? onBlockerAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = info?.state;
    final label = state?.label ?? event.status.label;
    final note = state?.note ?? event.status.note;
    final bu = context.bu;
    final color = switch (state) {
      EventState.live => bu.green,
      EventState.readyToPublish => bu.green,
      EventState.ended => bu.muted,
      EventState.awaitingVenueApproval => bu.orangeSoft,
      EventState.draft => bu.amber,
      null => event.isDraft ? bu.amber : bu.green,
    };
    final blockers = info == null || event.isDraft == false ? const <String>[] : blockerSentences(info!);
    final action = info == null || !event.isDraft ? null : blockerAction(info!);
    return BuCard(
      key: Key('event-${event.eventId}'),
      margin: const EdgeInsets.only(bottom: BuSpace.m),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (event.coverImageUrl != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: PhotoThumb(key: Key('thumb-${event.eventId}'), url: event.coverImageUrl!)),
          Row(
            children: [
              Expanded(child: Text(event.title, style: theme.textTheme.titleMedium, overflow: TextOverflow.ellipsis)),
              const SizedBox(width: 8),
              DeskChip(key: Key('status-${event.eventId}'), text: label, color: color),
            ],
          ),
          const SizedBox(height: 4),
          Text(formatEventWhen(event.startDate, event.endDate), style: theme.textTheme.bodyMedium),
          Text(event.address == null ? event.venueName : '${event.venueName}, ${event.address}', style: theme.textTheme.bodySmall),
          if (event.capacity != null) Text('Capacity ${event.capacity}', style: theme.textTheme.bodySmall),
          Text(event.ticketTierCount == 0 ? 'No ticket types yet' : (event.ticketTierCount == 1 ? '1 ticket type' : '${event.ticketTierCount} ticket types'), key: Key('tiers-count-${event.eventId}'), style: theme.textTheme.bodySmall),
          const SizedBox(height: 6),
          Text(note, key: Key('note-${event.eventId}'), style: theme.textTheme.bodySmall),
          if (blockers.isNotEmpty) ...[
            const SizedBox(height: 6),
            Text('What is blocking publishing', style: theme.textTheme.labelLarge),
            for (var i = 0; i < blockers.length; i++) Text('• ${blockers[i]}', key: Key('blocker-${event.eventId}-$i'), style: theme.textTheme.bodySmall),
            if (action != null && onBlockerAction != null)
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton(key: Key('blocker-action-${event.eventId}'), onPressed: () => onBlockerAction!(action.action), child: Text(action.label)),
              ),
          ],
          if (onPrivateAddress != null || place != null)
            ListTile(
              key: Key('private-${event.eventId}'),
              contentPadding: EdgeInsets.zero,
              leading: Icon(place == null ? Ionicons.lock_open_outline : Ionicons.lock_closed_outline, size: 20),
              title: const Text('Private address'),
              subtitle: Text(place == null ? 'Off' : '${place!.address}\n${privatePlaceSummary(place!)}', key: Key('private-line-${event.eventId}')),
              trailing: onPrivateAddress == null ? null : const Icon(Ionicons.chevron_forward, size: 18),
              onTap: onPrivateAddress,
            ),
          if (onGuestList != null)
            SwitchListTile(
              key: Key('guest-list-${event.eventId}'),
              contentPadding: EdgeInsets.zero,
              value: event.guestList,
              onChanged: onGuestList,
              title: const Text("Who's going"),
              subtitle: const Text('Ticket holders can see who chose to be shown, once profiles are open in the BottlesUp app.'),
            ),
          if (event.isLive && onCopyLink != null)
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(key: Key('copy-link-${event.eventId}'), onPressed: onCopyLink, icon: const Icon(Ionicons.link_outline, size: 18), label: const Text('Copy event link')),
            ),
          if (event.isDraft || onTickets != null)
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (onTickets != null) TextButton.icon(key: Key('tickets-${event.eventId}'), onPressed: onTickets, icon: const Icon(Ionicons.ticket_outline, size: 18), label: const Text('Tickets')),
                if (event.isDraft) ...[
                  TextButton(key: Key('edit-${event.eventId}'), onPressed: onEdit, child: const Text('Edit')),
                  TextButton(
                    key: Key('remove-${event.eventId}'),
                    style: TextButton.styleFrom(foregroundColor: bu.red),
                    onPressed: onRemove,
                    child: const Text('Remove'),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }
}
