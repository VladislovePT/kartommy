import 'package:material_ui/material_ui.dart';

import '../sync/sync_controller.dart';
import 'sync_screen.dart';
import 'theme.dart';

/// Says what an account is for, where somebody without one would use it.
class SignInInvite extends StatelessWidget {
  const SignInInvite(this.sync, this.text, {super.key});

  final SyncController? sync;
  final String text;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(text, style: Kt.label),
      if (sync case final sync?) ...[
        const SizedBox(height: 12),
        OutlinedButton(
          onPressed: () => openSyncScreen(context, sync),
          child: const Text('See what an account adds'),
        ),
      ],
    ],
  );
}
