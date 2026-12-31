import 'package:material_ui/material_ui.dart';

import '../sync/sync_controller.dart';
import 'glass.dart';
import 'storage.dart';
import 'theme.dart';

/// Signs in with Google when nobody is, and syncs otherwise.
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
        message: login ? 'Sign in with Google and sync' : 'Sync now',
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
                          ? const CustomPaint(painter: GoogleLogo())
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

/// Google's G in its own colours, as on their sign-in buttons.
class GoogleLogo extends CustomPainter {
  const GoogleLogo();

  /// Drawn on a square of 48.
  static final _parts = <(Color, Path)>[
    (
      const Color(0xFFEA4335),
      Path()
        ..moveTo(24, 9.5)
        ..relativeCubicTo(3.54, 0, 6.71, 1.22, 9.21, 3.6)
        ..relativeLineTo(6.85, -6.85)
        ..cubicTo(35.9, 2.38, 30.47, 0, 24, 0)
        ..cubicTo(14.62, 0, 6.51, 5.38, 2.56, 13.22)
        ..relativeLineTo(7.98, 6.19)
        ..cubicTo(12.43, 13.72, 17.74, 9.5, 24, 9.5)
        ..close(),
    ),
    (
      const Color(0xFF4285F4),
      Path()
        ..moveTo(46.98, 24.55)
        ..relativeCubicTo(0, -1.57, -0.15, -3.09, -0.38, -4.55)
        ..lineTo(24, 20)
        ..relativeLineTo(0, 9.02)
        ..relativeLineTo(12.94, 0)
        ..relativeCubicTo(-0.58, 2.96, -2.26, 5.48, -4.78, 7.18)
        ..relativeLineTo(7.73, 6)
        ..relativeCubicTo(4.51, -4.18, 7.09, -10.36, 7.09, -17.65)
        ..close(),
    ),
    (
      const Color(0xFFFBBC05),
      Path()
        ..moveTo(10.53, 28.59)
        ..relativeCubicTo(-0.48, -1.45, -0.76, -2.99, -0.76, -4.59)
        ..relativeCubicTo(0, -1.6, 0.27, -3.14, 0.76, -4.59)
        ..relativeLineTo(-7.98, -6.19)
        ..cubicTo(0.92, 16.46, 0, 20.12, 0, 24)
        ..relativeCubicTo(0, 3.88, 0.92, 7.54, 2.56, 10.78)
        ..relativeLineTo(7.97, -6.19)
        ..close(),
    ),
    (
      const Color(0xFF34A853),
      Path()
        ..moveTo(24, 48)
        ..relativeCubicTo(6.48, 0, 11.93, -2.13, 15.89, -5.81)
        ..relativeLineTo(-7.73, -6)
        ..relativeCubicTo(-2.15, 1.45, -4.92, 2.3, -8.16, 2.3)
        ..relativeCubicTo(-6.26, 0, -11.57, -4.22, -13.47, -9.91)
        ..relativeLineTo(-7.98, 6.19)
        ..cubicTo(6.51, 42.62, 14.62, 48, 24, 48)
        ..close(),
    ),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);
    for (final (color, path) in _parts) {
      canvas.drawPath(path, Paint()..color = color);
    }
  }

  @override
  bool shouldRepaint(GoogleLogo old) => false;
}
