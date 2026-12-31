import 'package:flutter/material.dart';
import 'kit.dart';

/// Embed in a bounded Material debug view. Only mount in trusted builds.
class DeepLinkPanel extends StatefulWidget {
  /// The caller owns the kit.
  const DeepLinkPanel({super.key, required this.kit});

  /// Timeline and simulation target.
  final DeepLinkTestkit kit;
  @override
  State<DeepLinkPanel> createState() => _PanelState();
}

class _PanelState extends State<DeepLinkPanel> {
  final _input = TextEditingController();
  bool _busy = false;
  String? _error;
  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final input = _input.text;
    _input.clear();
    try {
      await widget.kit.simulate(input);
    } catch (_) {
      _error = 'Simulation failed';
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      TextField(
        controller: _input,
        autocorrect: false,
        enableSuggestions: false,
        decoration: InputDecoration(labelText: 'Deep link', errorText: _error),
      ),
      Row(
        children: [
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: const Text('Simulate'),
          ),
          TextButton(onPressed: widget.kit.clear, child: const Text('Clear')),
        ],
      ),
      Expanded(
        child: ListenableBuilder(
          listenable: widget.kit,
          builder: (context, _) {
            final events = widget.kit.events;
            return ListView.builder(
              itemCount: events.length,
              itemBuilder: (context, index) {
                final event = events[events.length - index - 1];
                final source = switch (event.simulated) {
                  true => 'simulation',
                  false => 'app',
                  null => 'router',
                };
                return ListTile(
                  title: Text(
                    '${event.stage.name} · $source ${event.id ?? ""}',
                  ),
                  subtitle: Text(
                    '${event.time.toIso8601String()}\n${event.location}',
                  ),
                );
              },
            );
          },
        ),
      ),
    ],
  );
}
