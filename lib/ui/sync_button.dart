import 'package:material_ui/material_ui.dart';

import '../sync/sync_controller.dart';
import 'glass.dart';
import 'storage.dart';
import 'sync_screen.dart';
import 'theme.dart';

/// Syncs. Without an account it shows what one is for, and never pushes.
/// Only the cloud when signed in, to leave room on the main page.
class SyncButton extends StatelessWidget {
  const SyncButton(this.sync, {super.key});

  final SyncController sync;

  Future<void> _press(BuildContext context) async {
    if (!sync.signedIn) return openSyncScreen(context, sync);
    final messenger = ScaffoldMessenger.of(context);
    await (!sync.needsSignIn
        ? sync.syncNow()
        : sync.signIn(sync.address ?? SyncController.standardServer));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            sync.problem ??
                [
                  'Everything is synced.',
                  if (sync.cloud case final cloud?) '${storageUsed(cloud)}.',
                ].join(' '),
          ),
          action: switch (sync.support) {
            final page? when sync.serverDown || sync.serverFull =>
              SnackBarAction(
                label: 'Support',
                onPressed: () => openSupport(page),
              ),
            _ => null,
          },
        ),
      );
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: sync,
    builder: (context, _) {
      final busy = sync.syncing || sync.signingIn;
      final login = !sync.signedIn || sync.needsSignIn;
      return Tooltip(
        message: !sync.signedIn
            ? 'Account, optional'
            : login
            ? 'Sign in again'
            : 'Sync now',
        child: Glass(
          radius: 24,
          child: InkWell(
            onTap: busy ? null : () => _press(context),
            child: SizedBox(
              height: 48,
              child: Padding(
                // 13 on both sides of the 22 wide icon makes it round.
                padding: EdgeInsets.symmetric(horizontal: login ? 14 : 13),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    SizedBox.square(
                      dimension: 22,
                      child: busy
                          ? const CircularProgressIndicator(strokeWidth: 3)
                          : login
                          ? const Icon(Icons.account_circle_outlined, size: 22)
                          : Icon(
                              sync.problem == null
                                  ? Icons.cloud_done_outlined
                                  : Icons.sync_problem,
                              size: 22,
                              color: sync.problem == null ? Kt.good : Kt.danger,
                            ),
                    ),
                    if (login) ...[
                      const SizedBox(width: 9),
                      Text(
                        'Sign in',
                        textScaler: TextScaler.noScaling,
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: sync.needsSignIn ? Kt.slow : Kt.text,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    },
  );
}
