import 'package:material_ui/material_ui.dart';

import '../sync/sync_controller.dart';
import 'pages.dart';
import 'theme.dart';

/// Says what goes and what stays before the user deletes the account.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen(this.sync, {super.key});

  final SyncController sync;

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  bool _downloading = false;
  String? _problem;

  Future<void> _download() async {
    setState(() {
      _downloading = true;
      _problem = null;
    });
    String? problem;
    for (final s in widget.sync.local.onlyInCloud) {
      problem = await widget.sync.fetchOwn(s);
      if (problem != null || !mounted) break;
    }
    if (!mounted) return;
    setState(() {
      _downloading = false;
      _problem = problem;
    });
  }

  Future<void> _delete() async {
    final lost = widget.sync.local.onlyInCloud.length;
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Text(
          'This cannot be undone.'
          '${lost == 0 ? '' : ' ${_onlyThere(lost)} and will be lost.'}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: _danger,
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _problem = null);
    final messenger = ScaffoldMessenger.of(context);
    final problem = await widget.sync.deleteAccount();
    if (!mounted) return;
    if (problem != null) return setState(() => _problem = problem);
    messenger.showSnackBar(
      const SnackBar(
        content: Text(
          'Your account is deleted. The sessions on this phone are still here.',
        ),
      ),
    );
    Navigator.pop(context);
  }

  static final _danger = FilledButton.styleFrom(
    backgroundColor: Kt.danger,
    foregroundColor: Colors.black,
  );

  static String _onlyThere(int n) =>
      '${n == 1 ? 'One session is' : '$n sessions are'} only in the cloud';

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.sync,
    builder: (context, _) {
      final sync = widget.sync, busy = _downloading || sync.deleting;
      final lost = sync.local.onlyInCloud.length;
      final heading = Theme.of(context).textTheme.titleMedium;
      return PopScope(
        canPop: !sync.deleting,
        child: ListPage(
          title: 'Delete account',
          body: (context, padding) => ListView(
            padding: padding,
            children: [
              Text(
                sync.email ?? '',
                style: Theme.of(context).textTheme.titleLarge,
              ),
              Text(sync.address ?? '', style: Kt.label),
              const SizedBox(height: 20),
              Text('Deleted from the server, for good', style: heading),
              const SizedBox(height: 8),
              const _Point('Your sessions and tracks in the cloud'),
              const _Point('Your driver profile and your friends'),
              const _Point('Your laps on the leaderboards'),
              const _Point(
                'Your place and your drives in team events. An event that you '
                'made goes to the next person in the team.',
              ),
              const SizedBox(height: 16),
              Text('What stays', style: heading),
              const SizedBox(height: 8),
              const _Point(
                'Everything that is saved on your phones',
                stays: true,
              ),
              const _Point(
                'What friends downloaded or got from you',
                stays: true,
              ),
              const _Point(
                'Tracks that you sent in and that were approved, without your '
                'name',
                stays: true,
              ),
              const SizedBox(height: 16),
              const Text(
                'Your other phones are signed out. Signing in there again makes '
                'a new account.',
                style: Kt.label,
              ),
              if (lost > 0) ...[
                const SizedBox(height: 16),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(_onlyThere(lost), style: heading),
                        const SizedBox(height: 4),
                        const Text(
                          'Download to this phone first what you want to keep.',
                          style: Kt.label,
                        ),
                        const SizedBox(height: 12),
                        OutlinedButton(
                          onPressed: busy ? null : _download,
                          child: Text(
                            _downloading ? 'Downloading…' : 'Download',
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
              const SizedBox(height: 24),
              if (_problem case final problem?) ...[
                Text(problem, style: const TextStyle(color: Kt.danger)),
                const SizedBox(height: 16),
              ],
              FilledButton(
                style: _danger,
                onPressed: busy ? null : _delete,
                child: Text(sync.deleting ? 'Deleting…' : 'Delete my account'),
              ),
            ],
          ),
        ),
      );
    },
  );
}

class _Point extends StatelessWidget {
  const _Point(this.text, {this.stays = false});

  final String text;
  final bool stays;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          stays ? Icons.check : Icons.delete_outline,
          size: 22,
          color: stays ? Kt.good : Kt.danger,
        ),
        const SizedBox(width: 12),
        Expanded(child: Text(text, style: const TextStyle(height: 1.4))),
      ],
    ),
  );
}
