import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/lap_timer.dart';
import '../sync/transfers.dart';
import 'home_screen.dart';
import 'profile_screen.dart';
import 'theme.dart';

void _say(ScaffoldMessengerState messenger, String text) => messenger
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text)));

/// A session that a friend recorded while the user drove.
class OfferTile extends StatefulWidget {
  const OfferTile(this.app, this.offer, {super.key});

  final AppController app;
  final OfferedSession offer;

  @override
  State<OfferTile> createState() => _OfferTileState();
}

class _OfferTileState extends State<OfferTile> {
  bool _busy = false;

  Future<void> _answer(bool accept) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await widget.app.sync!.answer(widget.offer, accept: accept);
    if (mounted) setState(() => _busy = false);
    _say(
      messenger,
      problem ??
          (accept
              ? 'It is yours now. You find it under Tracks.'
              : 'Declined. It stays with ${widget.offer.from.name}.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final info = widget.offer.info;
    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${widget.offer.from.name} recorded your drive',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            const SizedBox(height: 4),
            Text(
              [
                info.track?.name ?? 'No track',
                ?info.kart,
                formatDate(info.startedAt),
                count(info.lapCount, 'lap', 'laps'),
                if (info.bestLapUs case final best?) 'best ${formatLap(best)}',
                if (info.simulated) 'simulated',
              ].join(', '),
              style: Kt.label,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: _busy ? null : () => _answer(false),
                    child: const Text('Decline'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton(
                    onPressed: _busy ? null : () => _answer(true),
                    child: const Text('Accept'),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// An offer of the user, on the page of the session.
class SentTile extends StatefulWidget {
  const SentTile(this.app, this.transfer, {super.key});

  final AppController app;
  final Transfer transfer;

  @override
  State<SentTile> createState() => _SentTileState();
}

class _SentTileState extends State<SentTile> {
  bool _busy = false;

  Future<void> _end() async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    final problem = await widget.app.sync!.takeBack(widget.transfer);
    if (mounted) setState(() => _busy = false);
    if (problem != null) _say(messenger, problem);
  }

  static String _clock(int timeUs) {
    final t = DateTime.fromMicrosecondsSinceEpoch(timeUs);
    return [t.hour, t.minute].map((n) => '$n'.padLeft(2, '0')).join(':');
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.transfer, name = t.to.name;
    final part = switch ((t.fromUs, t.toUs)) {
      (null, null) => 'The whole session',
      (final from?, null) => 'From ${_clock(from)} to the end',
      (null, final to?) => 'From the start to ${_clock(to)}',
      (final from?, final to?) => 'From ${_clock(from)} to ${_clock(to)}',
    };
    return ListTile(
      leading: const Icon(Icons.swap_horiz_rounded, color: Kt.slow),
      title: Text(switch (t.state) {
        TransferState.queued => 'For $name, not sent yet',
        TransferState.waiting => 'Waiting for $name to accept',
        TransferState.accepted => '$name accepted, moving it',
        TransferState.declined => '$name declined',
        TransferState.failed => 'Could not be offered to $name',
      }),
      subtitle: Text(part),
      trailing: t.state == TransferState.accepted
          ? null
          : TextButton(
              onPressed: _busy ? null : _end,
              child: Text(
                t.state == TransferState.declined ? 'Keep it' : 'Take back',
              ),
            ),
    );
  }
}
