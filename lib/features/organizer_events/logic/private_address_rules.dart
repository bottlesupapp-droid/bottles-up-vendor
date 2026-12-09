// A private venue address (website repo, 20261211100000_private_event_address.sql). The address is never in the event itself, which anyone
// can read: the database keeps it apart and hands it to ticket holders from the chosen time. An organizer sets it on a draft; BottlesUp
// changes a published event. Each check here mirrors the database's, word for word (a test compares them).

import 'package:intl/intl.dart';

/// The private address saved on one event.
class PrivatePlace {
  const PrivatePlace({required this.address, this.hoursBefore = 24, this.revealAt, this.showsAt});

  final String address;
  final int hoursBefore;

  /// A set time, used instead of the hours when it is there.
  final DateTime? revealAt;

  /// When ticket holders start to see it, as the database worked it out.
  final DateTime? showsAt;
}

/// The rows of list_org_event_locations, by event id. A row without an id or an address is dropped.
Map<String, PrivatePlace> parsePrivatePlaces(Object? data) {
  final out = <String, PrivatePlace>{};
  if (data is! List) return out;
  for (final r in data) {
    if (r is! Map) continue;
    final id = r['event_id'];
    final address = r['address'];
    if (id is! String || id.isEmpty || address is! String || address.isEmpty) continue;
    DateTime? time(Object? v) => v is String ? DateTime.tryParse(v) : null;
    final hours = r['reveal_hours_before'];
    out[id] = PrivatePlace(address: address, hoursBefore: hours is int ? hours : 24, revealAt: time(r['reveal_at']), showsAt: time(r['shows_at']));
  }
  return out;
}

const List<int> revealHourChoices = [1, 3, 6, 12, 24, 48, 72, 168];

String hoursBeforeLabel(int hours) {
  if (hours == 1) return '1 hour before';
  if (hours == 168) return 'A week before';
  if (hours >= 48 && hours % 24 == 0) return '${hours ~/ 24} days before';
  return '$hours hours before';
}

String _when(DateTime t) => DateFormat('EEE, MMM d, h:mm a', 'en_US').format(t.toLocal());

/// One line for the event's card.
String privatePlaceSummary(PrivatePlace p) {
  final set = p.revealAt == null ? null : (p.showsAt ?? p.revealAt);
  if (set != null) return 'Ticket holders see it from ${_when(set)}.';
  final label = hoursBeforeLabel(p.hoursBefore);
  return 'Ticket holders see it ${label[0].toLowerCase()}${label.substring(1)} the start.';
}

class PrivateAddressForm {
  const PrivateAddressForm({this.on = false, this.address = '', this.hours = 24, this.atSetTime = false, this.revealAt});

  final bool on;
  final String address;
  final int hours;
  final bool atSetTime;

  /// The person's own clock, as the date picker gives it.
  final DateTime? revealAt;
}

PrivateAddressForm privateAddressFormFrom(PrivatePlace? p) => p == null
    ? const PrivateAddressForm()
    : PrivateAddressForm(on: true, address: p.address, hours: p.hoursBefore, atSetTime: p.revealAt != null, revealAt: p.revealAt?.toLocal());

/// Plain-language problems; an empty list means it can be sent. [venueName] and [start] are the saved event's.
List<String> validatePrivateAddress(PrivateAddressForm f, {required String venueName, required DateTime start}) {
  if (!f.on) return const [];
  final address = f.address.trim();
  if (address.length < 3 || address.length > 200) return const ['Write the private address (3 to 200 characters).'];
  return [
    if (venueName.toLowerCase().contains(address.toLowerCase())) 'The venue name is shown to everyone. Take the address out of it first.',
    if (!f.atSetTime && (f.hours < 1 || f.hours > 168)) 'The address can be shown 1 to 168 hours before the start.',
    if (f.atSetTime && f.revealAt == null) 'Choose when ticket holders see the address.',
    if (f.atSetTime && f.revealAt != null && f.revealAt!.isAfter(start)) 'The address must be shown before the event starts.',
  ];
}

/// The arguments of set_org_event_location. Only call this when [validatePrivateAddress] returned nothing. Switched off, nothing but that
/// is sent: the database throws the private address away.
Map<String, dynamic> privateAddressParams(PrivateAddressForm f) => {
      'p_private': f.on,
      if (f.on) ...{
        'p_address': f.address.trim(),
        'p_hours': f.atSetTime ? 24 : f.hours,
        'p_reveal_at': f.atSetTime ? f.revealAt!.toUtc().toIso8601String() : null,
      },
    };
