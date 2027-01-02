import 'package:material_ui/material_ui.dart';

import '../sync/sync_controller.dart';
import 'glass.dart';
import 'storage.dart';
import 'theme.dart';

/// Signs in when nobody is, and syncs otherwise.
class SyncButton extends StatelessWidget {
  const SyncButton(this.sync, {super.key});

  final SyncController sync;

  Future<void> _press(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    await (sync.signedIn && !sync.needsSignIn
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
        message: login ? 'Sign in and sync' : 'Sync now',
        child: Glass(
          radius: 24,
          child: InkWell(
            onTap: busy ? null : () => _press(context),
            child: SizedBox(
              height: 48,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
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
                    const SizedBox(width: 9),
                    Text(
                      sync.needsSignIn ? 'Sign in' : 'Sync',
                      textScaler: TextScaler.noScaling,
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                        color: sync.needsSignIn ? Kt.slow : Kt.text,
                      ),
                    ),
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
