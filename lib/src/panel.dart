import 'package:flutter/foundation.dart';
// Use SDK Material across Flutter 3.35+ without a third-party dependency.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'kit.dart';

/// A bounded Material view. Builds no UI in release or profile builds.
class DeepLinkPanel extends StatelessWidget {
  /// The caller owns the kit.
  const DeepLinkPanel({super.key, required this.kit});

  /// Timeline and simulation target.
  final DeepLinkTestkit kit;

  @override
  Widget build(BuildContext context) => kDebugMode
      ? _DebugPanel(key: ObjectKey(kit), kit: kit)
      : const SizedBox.shrink();
}

class _DebugPanel extends StatefulWidget {
  const _DebugPanel({super.key, required this.kit});
  final DeepLinkTestkit kit;

  @override
  State<_DebugPanel> createState() => _PanelState();
}

enum _Filter { all, simulated, app, duplicates, failures, mismatches }

class _PanelState extends State<_DebugPanel> {
  final _input = TextEditingController();
  final _expected = TextEditingController();
  bool _busy = false;
  String? _error;
  _Filter _filter = _Filter.all;

  Future<void> _submit() async {
    if (!kDebugMode || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final input = _input.text;
    final expected = _expected.text;
    _input.clear();
    _expected.clear();
    FocusScope.of(context).unfocus();
    try {
      await widget.kit.simulate(
        input,
        expectedDestination: expected.isEmpty ? null : Uri.parse(expected),
      );
    } catch (_) {
      _error = 'Simulation failed';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copy() async {
    var message = 'Sanitized timeline copied';
    try {
      await Clipboard.setData(ClipboardData(text: widget.kit.exportLog()));
    } catch (_) {
      message = 'Clipboard unavailable';
    }
    if (mounted) {
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(message)));
    }
  }

  @override
  void dispose() {
    _input.dispose();
    _expected.dispose();
    super.dispose();
  }

  bool _show(List<LinkEvent> group) => switch (_filter) {
    _Filter.all => true,
    _Filter.simulated => group.first.simulated == true,
    _Filter.app => group.first.simulated == false,
    _Filter.duplicates => group.any((e) => e.stage == LinkStage.duplicate),
    _Filter.failures => group.any(
      (e) => e.stage == LinkStage.failed || e.stage == LinkStage.rejected,
    ),
    _Filter.mismatches => _destination(group)?.matches == false,
  };

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.kit,
    builder: (context, _) {
      final groups = <int?, List<LinkEvent>>{};
      for (final event in widget.kit.events.reversed) {
        (groups[event.id] ??= []).add(event);
      }
      final shown = groups.values.where(_show).toList();
      return ListView.builder(
        itemCount: shown.length + 1,
        itemBuilder: (context, index) {
          if (index > 0) return _RequestCard(events: shown[index - 1]);
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const Key('deep-link-input'),
                controller: _input,
                autocorrect: false,
                enableSuggestions: false,
                decoration: InputDecoration(
                  labelText: 'Deep link',
                  errorText: _error,
                  prefixIcon: const Icon(Icons.link),
                ),
              ),
              TextField(
                key: const Key('expected-destination'),
                controller: _expected,
                autocorrect: false,
                enableSuggestions: false,
                decoration: const InputDecoration(
                  labelText: 'Expected destination (optional)',
                  prefixIcon: Icon(Icons.flag_outlined),
                ),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  FilledButton(
                    onPressed: _busy ? null : _submit,
                    child: const Text('Simulate'),
                  ),
                  TextButton(
                    onPressed: () {
                      widget.kit.clear();
                      _expected.clear();
                      _input.clear();
                      setState(() {
                        _error = null;
                        _filter = _Filter.all;
                      });
                    },
                    child: const Text('Clear'),
                  ),
                  IconButton(
                    onPressed: groups.isEmpty ? null : _copy,
                    tooltip: 'Copy sanitized JSON',
                    icon: const Icon(Icons.copy_outlined),
                  ),
                  DropdownButton<_Filter>(
                    value: _filter,
                    items: [
                      for (final f in _Filter.values)
                        DropdownMenuItem(value: f, child: Text(f.name)),
                    ],
                    onChanged: (value) =>
                        setState(() => _filter = value ?? _Filter.all),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'TIMELINE  ·  ${shown.length} groups',
                style: Theme.of(context).textTheme.labelMedium,
              ),
              if (shown.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(16),
                  child: Text('No matching events'),
                ),
            ],
          );
        },
      );
    },
  );
}

LinkEvent? _destination(List<LinkEvent> events) =>
    events.where((e) => e.stage == LinkStage.destination).firstOrNull;

class _RequestCard extends StatelessWidget {
  const _RequestCard({required this.events});
  // Newest first, possibly truncated by the kit's capacity.
  final List<LinkEvent> events;

  @override
  Widget build(BuildContext context) {
    final latest = events.first;
    final actual = _destination(events);
    final finish = events
        .where(
          (e) => e.stage == LinkStage.dispatched || e.stage == LinkStage.failed,
        )
        .firstOrNull;
    final source = switch (latest.simulated) {
      true => 'Simulation',
      false => 'App',
      null => 'Router',
    };
    final duration = finish?.elapsed;
    final theme = Theme.of(context);
    final match = actual?.matches;
    final failed =
        latest.stage == LinkStage.failed || latest.stage == LinkStage.rejected;
    return Card(
      margin: const EdgeInsets.symmetric(vertical: 6),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    latest.id == null ? source : '#${latest.id}  ·  $source',
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                if (duration != null)
                  Text(
                    'Dispatch ${duration.inMilliseconds} ms',
                    style: theme.textTheme.labelMedium,
                  ),
              ],
            ),
            if (latest.expected != null) Text('Expected  ${latest.expected}'),
            if (latest.id != null)
              Text('Actual  ${actual?.location ?? "No observation"}'),
            if (failed || match != null)
              Text(
                failed
                    ? 'Failed'
                    : match == true
                    ? 'Matched'
                    : 'Mismatch',
                style: theme.textTheme.labelLarge?.copyWith(
                  color: failed || match == false
                      ? theme.colorScheme.error
                      : theme.colorScheme.primary,
                ),
              ),
            const Divider(),
            for (final event in events.reversed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SizedBox(
                      width: 80,
                      child: Text(
                        event.elapsed == null
                            ? event.time.toIso8601String().substring(11, 19)
                            : '+${event.elapsed!.inMilliseconds} ms',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                    Expanded(
                      child: Text(
                        '${event.stage.name}  ${event.location}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
