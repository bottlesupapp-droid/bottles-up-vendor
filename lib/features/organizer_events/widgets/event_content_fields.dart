import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:ionicons/ionicons.dart';

import '../../../core/theme/app_tokens.dart';
import '../../owner/providers/owner_providers.dart';
import '../../owner/services/media_service.dart';
import '../../owner/widgets/photo_field.dart';
import '../logic/event_content_rules.dart';

/// Chooses a time of night, "22:00"; null leaves it as it was. Replaced in tests.
typedef NightTimePicker = Future<String?> Function(BuildContext context, String current);

Future<String?> pickNightTime(BuildContext context, String current) async {
  final parts = current.split(':');
  final initial = parts.length == 2 ? TimeOfDay(hour: int.tryParse(parts[0]) ?? 22, minute: int.tryParse(parts[1]) ?? 0) : const TimeOfDay(hour: 22, minute: 0);
  final picked = await showTimePicker(context: context, initialTime: initial);
  if (picked == null) return null;
  return '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
}

final nightTimePickerProvider = Provider<NightTimePicker>((ref) => pickNightTime);

/// The event page's own content inside the event form: "Your night", "Good to know", house rules and extra photos. Everything is
/// optional. It hands each change to the form; nothing is saved until the form is.
class EventContentFields extends ConsumerStatefulWidget {
  const EventContentFields({super.key, required this.orgId, required this.initial, required this.onChanged, required this.onBusyChanged});

  final String orgId;
  final EventContent initial;
  final ValueChanged<EventContent> onChanged;

  /// Told while a photo is uploading, so the form holds its Save button.
  final ValueChanged<bool> onBusyChanged;

  @override
  ConsumerState<EventContentFields> createState() => _EventContentFieldsState();
}

class _NightRow {
  _NightRow(NightLine line)
      : time = line.time,
        title = TextEditingController(text: line.title);

  String time;
  final TextEditingController title;
}

class _EventContentFieldsState extends ConsumerState<EventContentFields> {
  late final List<_NightRow> _night = [for (final l in widget.initial.night) _NightRow(l)];
  late final _good = TextEditingController(text: widget.initial.goodToKnow);
  late final _rules = TextEditingController(text: widget.initial.houseRules);
  late List<String> _photos = [...widget.initial.photos];
  bool _uploading = false;
  String? _photoError;

  @override
  void dispose() {
    _good.dispose();
    _rules.dispose();
    for (final r in _night) {
      r.title.dispose();
    }
    super.dispose();
  }

  void _report() => widget.onChanged(EventContent(
        night: [for (final r in _night) NightLine(time: r.time, title: r.title.text)],
        goodToKnow: _good.text,
        houseRules: _rules.text,
        photos: _photos,
      ));

  void _change(VoidCallback change) {
    setState(change);
    _report();
  }

  Future<void> _pickTime(_NightRow row) async {
    final time = await ref.read(nightTimePickerProvider)(context, row.time);
    if (time == null || !mounted) return;
    _change(() => row.time = time);
  }

  Future<void> _addPhoto() async {
    if (_uploading) return;
    final bytes = await ref.read(photoPickerProvider)(context);
    if (bytes == null || !mounted) return;
    setState(() {
      _uploading = true;
      _photoError = null;
    });
    widget.onBusyChanged(true);
    try {
      final url = await ref.read(mediaServiceProvider).uploadBusinessImage(widget.orgId, bytes);
      if (mounted) _change(() => _photos = [..._photos, url]);
    } on MediaException catch (e) {
      if (mounted) setState(() => _photoError = e.message);
    } finally {
      if (mounted) setState(() => _uploading = false);
      widget.onBusyChanged(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget box(Key key, TextEditingController c, String label, String hint) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: TextField(
            key: key,
            controller: c,
            minLines: 3,
            maxLines: 8,
            textCapitalization: TextCapitalization.sentences,
            onChanged: (_) => _report(),
            decoration: InputDecoration(labelText: label, hintText: hint, alignLabelWithHint: true),
          ),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text('Event page (optional)', style: theme.textTheme.titleMedium),
        const SizedBox(height: 4),
        Text('Guests see these on the event page in the BottlesUp app. Leave anything empty to leave it out.', style: theme.textTheme.bodySmall),
        const SizedBox(height: 12),
        Text('Your night', style: theme.textTheme.titleSmall),
        const SizedBox(height: 6),
        for (var i = 0; i < _night.length; i++)
          Padding(
            key: ObjectKey(_night[i]),
            padding: const EdgeInsets.only(bottom: 8),
            child: Row(
              children: [
                OutlinedButton(key: Key('night-time-$i'), onPressed: () => _pickTime(_night[i]), child: Text(_night[i].time.isEmpty ? 'Time' : _night[i].time)),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    key: Key('night-title-$i'),
                    controller: _night[i].title,
                    textCapitalization: TextCapitalization.sentences,
                    onChanged: (_) => _report(),
                    decoration: const InputDecoration(labelText: 'What happens', hintText: 'Doors open'),
                  ),
                ),
                IconButton(
                  key: Key('night-remove-$i'),
                  tooltip: 'Remove this time',
                  icon: const Icon(Ionicons.close),
                  onPressed: () => _change(() => _night.removeAt(i).title.dispose()),
                ),
              ],
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('night-add'),
            onPressed: _night.length >= ContentLimits.night ? null : () => _change(() => _night.add(_NightRow(const NightLine()))),
            icon: const Icon(Ionicons.add, size: 18),
            label: const Text('Add a time'),
          ),
        ),
        const SizedBox(height: 8),
        box(const Key('field-good-to-know'), _good, 'Good to know (one per line)', 'Coat check available'),
        box(const Key('field-house-rules'), _rules, 'House rules (one per line)', 'No re-entry'),
        Text('More photos', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (_photos.isNotEmpty)
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (var i = 0; i < _photos.length; i++)
                Column(
                  key: Key('more-photo-$i'),
                  children: [
                    SizedBox(width: 96, child: PhotoThumb(url: _photos[i], height: 72)),
                    TextButton(key: Key('more-photo-remove-$i'), onPressed: () => _change(() => _photos = [..._photos]..removeAt(i)), child: const Text('Remove')),
                  ],
                ),
            ],
          ),
        Row(
          children: [
            OutlinedButton(key: const Key('more-photo-add'), onPressed: _uploading || _photos.length >= ContentLimits.photos ? null : _addPhoto, child: const Text('Add photo')),
            if (_uploading) const Padding(padding: EdgeInsets.only(left: 12), child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))),
          ],
        ),
        if (_photoError != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(_photoError!, key: const Key('more-photo-error'), style: theme.textTheme.bodySmall?.copyWith(color: context.bu.red))),
      ],
    );
  }
}
