import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/venues.dart';
import '../sync/supported_tracks.dart';
import '../sync/sync_controller.dart';
import 'pages.dart';
import 'theme.dart';
import 'track_detail_screen.dart';

/// The officially supported tracks on the server, to put on the user's own
/// list. Pops with true when the user picks one for the next session.
class SupportedTracksScreen extends StatefulWidget {
  const SupportedTracksScreen(this.app, {super.key});

  final AppController app;

  @override
  State<SupportedTracksScreen> createState() => _SupportedTracksScreenState();
}

class _SupportedTracksScreenState extends State<SupportedTracksScreen> {
  final _search = TextEditingController();

  /// The tracks that are being downloaded.
  final _busy = <String>{};
  String? _problem;
  bool _loading = false;

  /// Whose server the list is from.
  String? _from;

  SyncController? get _sync => widget.app.sync;

  @override
  void initState() {
    super.initState();
    _sync?.addListener(_accountChanged);
    _from = _sync?.address;
    if (_sync != null) unawaited(_refresh());
  }

  @override
  void dispose() {
    _sync?.removeListener(_accountChanged);
    _search.dispose();
    super.dispose();
  }

  /// Another server may have other tracks.
  void _accountChanged() {
    if (_sync?.address == _from) return;
    _from = _sync?.address;
    unawaited(_refresh());
  }

  Future<void> _refresh() async {
    setState(() => _loading = true);
    final problem = await _sync!.refreshTracks();
    if (!mounted) return;
    setState(() {
      _loading = false;
      _problem = problem;
    });
  }

  Future<void> _download(TrackOffer offer) async {
    setState(() => _busy.add(offer.id));
    final problem = await _sync!.downloadTrack(offer);
    if (!mounted) return;
    setState(() {
      _busy.remove(offer.id);
      _problem = problem;
    });
  }

  Future<void> _open(TrackOffer offer) async {
    final venue = venues.firstWhere((v) => v.id == offer.id);
    final chosen = await Navigator.push<bool>(
      context,
      MaterialPageRoute(builder: (_) => TrackDetailScreen(widget.app, venue)),
    );
    if ((chosen ?? false) && mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => ListPage(
    app: widget.app,
    title: 'Find tracks',
    body: (context, padding) => ListenableBuilder(
      listenable: Listenable.merge([widget.app.supported, _search]),
      builder: (context, _) {
        final search = _search.text.trim(), tracks = widget.app.supported;
        final all = tracks.mainOffers;
        final found = [
          for (final o in all)
            if ([o, ...tracks.layoutsOf(o)].any((t) => t.matches(search))) o,
        ];
        final list = ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: padding,
          children: [
            const Text(
              'Officially supported tracks. Download one before you go, and it '
              'works without a connection.',
              style: Kt.label,
            ),
            const SizedBox(height: 16),
            if (_problem case final problem?) ...[
              Text(problem, style: const TextStyle(color: Kt.danger)),
              const SizedBox(height: 16),
            ],
            if (all.isNotEmpty) ...[
              TextField(
                controller: _search,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Name, town or country',
                  prefixIcon: Icon(Icons.search),
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 16),
            ] else if (_loading)
              const Center(child: CircularProgressIndicator())
            else if (_problem == null)
              const Text(
                'The server offers no tracks yet. Pull down to look again.',
                style: Kt.label,
              ),
            for (final o in found) _tile(o),
            if (all.isNotEmpty && found.isEmpty)
              const Text(
                'No supported track matches. You can draw it yourself with '
                '"New track".',
                style: Kt.label,
              ),
          ],
        );
        return _sync == null
            ? list
            : RefreshIndicator(onRefresh: _refresh, child: list);
      },
    ),
  );

  Widget _tile(TrackOffer offer) {
    final here = widget.app.supported.has(offer);
    final busy = _busy.contains(offer.id);
    final layouts = widget.app.supported.layoutsOf(offer).length + 1;
    final place = [offer.place, if (layouts > 1) '$layouts layouts'].join('\n');
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          title: Text(offer.name),
          subtitle: Text(
            here || offer.readable
                ? place
                : '$place\nNeeds a newer version of KarTommy',
          ),
          trailing: here
              ? const Icon(
                  Icons.check_circle,
                  color: Kt.good,
                  semanticLabel: 'On your list',
                )
              : !offer.readable
              ? null
              : TextButton(
                  onPressed: busy ? null : () => _download(offer),
                  child: Text(busy ? 'Downloading…' : 'Download'),
                ),
          onTap: here ? () => _open(offer) : null,
        ),
      ),
    );
  }
}
