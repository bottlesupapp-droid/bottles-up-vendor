import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import '../../../core/utils/date_time_picker.dart';
import '../../owner/widgets/setup_common.dart' show ProblemsBox;
import '../logic/organizer_events_rules.dart';
import '../logic/private_address_rules.dart';
import '../providers/organizer_events_providers.dart';
import '../services/organizer_events_service.dart';

/// Keep a draft's address private and choose when ticket holders see it. Pops true once it is saved.
class PrivateAddressScreen extends ConsumerStatefulWidget {
  const PrivateAddressScreen({super.key, required this.orgId, required this.event, this.place, this.pickDateTime = pickDateAndTime});

  final String orgId;
  final OrgEvent event;

  /// What is saved now; null when the address is public.
  final PrivatePlace? place;
  final DateTimePicker pickDateTime;

  @override
  ConsumerState<PrivateAddressScreen> createState() => _PrivateAddressScreenState();
}

/// The dropdown's value for "At a set time"; every other value is a number of hours.
const int _setTime = 0;

class _PrivateAddressScreenState extends ConsumerState<PrivateAddressScreen> {
  late final PrivateAddressForm _initial = privateAddressFormFrom(widget.place);
  // A first private address starts from the public one, so it is not typed twice.
  late final _address = TextEditingController(text: widget.place == null ? (widget.event.address ?? '') : _initial.address);
  late bool _on = _initial.on;
  late int _choice = _initial.atSetTime ? _setTime : _initial.hours;
  late DateTime? _revealAt = _initial.revealAt;
  List<String> _problems = const [];
  bool _saving = false;

  @override
  void dispose() {
    _address.dispose();
    super.dispose();
  }

  PrivateAddressForm get _form => PrivateAddressForm(
        on: _on,
        address: _address.text,
        hours: _choice == _setTime ? 24 : _choice,
        atSetTime: _choice == _setTime,
        revealAt: _revealAt,
      );

  Future<void> _pick() async {
    final start = widget.event.startDate.toLocal();
    final picked = await widget.pickDateTime(context, _revealAt ?? start.subtract(const Duration(hours: 24)));
    if (picked == null || !mounted) return;
    setState(() => _revealAt = picked);
  }

  Future<void> _save() async {
    if (_saving) return;
    final problems = validatePrivateAddress(_form, venueName: widget.event.venueName, start: widget.event.startDate);
    if (problems.isNotEmpty) {
      setState(() => _problems = problems);
      return;
    }
    setState(() {
      _problems = const [];
      _saving = true;
    });
    try {
      await ref.read(organizerEventsServiceProvider).setPrivateAddress(widget.orgId, widget.event.eventId, privateAddressParams(_form));
      if (mounted) Navigator.of(context).pop(true);
    } on OrganizerEventsActionException catch (e) {
      if (!mounted) return;
      setState(() {
        _problems = [e.message];
        _saving = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    // The CMS can save any number of hours; show it as it is.
    final hours = {...revealHourChoices, if (_choice != _setTime) _choice}.toList()..sort();
    return Scaffold(
      appBar: AppBar(title: const Text('Private address')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(widget.event.title, style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          SwitchListTile(
            key: const Key('private-switch'),
            contentPadding: EdgeInsets.zero,
            value: _on,
            onChanged: _saving ? null : (v) => setState(() => _on = v),
            title: const Text('Keep the address private'),
            subtitle: const Text('Only ticket holders see it, in the BottlesUp app and under My tickets on the website, from the time you choose.'),
          ),
          if (_on) ...[
            const SizedBox(height: 8),
            Text('The venue name "${widget.event.venueName}" is still shown to everyone. Do not put the address in it.', key: const Key('private-venue-note'), style: theme.textTheme.bodySmall),
            const SizedBox(height: 12),
            TextField(key: const Key('private-address'), controller: _address, maxLength: 200, decoration: const InputDecoration(labelText: 'Address ticket holders will see', counterText: '')),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              key: const Key('private-when'),
              initialValue: _choice,
              decoration: const InputDecoration(labelText: 'They see it'),
              items: [
                for (final h in hours) DropdownMenuItem(value: h, child: Text(hoursBeforeLabel(h))),
                const DropdownMenuItem(value: _setTime, child: Text('At a set time')),
              ],
              onChanged: (v) => setState(() => _choice = v ?? _choice),
            ),
            if (_choice == _setTime) ...[
              const SizedBox(height: 12),
              OutlinedButton(
                key: const Key('pick-reveal'),
                onPressed: _pick,
                child: Text(_revealAt == null ? 'Choose the time' : DateFormat('EEE, MMM d, y, h:mm a', 'en_US').format(_revealAt!)),
              ),
            ],
          ] else if (widget.place != null) ...[
            const SizedBox(height: 8),
            Text('The private address is removed. To show an address to everyone, add it with Edit.', key: const Key('private-off-note'), style: theme.textTheme.bodySmall),
          ],
          const SizedBox(height: 16),
          ProblemsBox(problems: _problems),
          const SizedBox(height: 12),
          FilledButton(key: const Key('save-private'), onPressed: _saving ? null : _save, child: Text(_saving ? 'Saving…' : 'Save')),
        ],
      ),
    );
  }
}
