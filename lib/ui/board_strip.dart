import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/venues.dart';
import '../leaderboard/leaderboard.dart';
import 'leaderboard_screen.dart';
import 'theme.dart';

/// The user's place on the track's own leaderboard, in one line of a live
/// dashboard. Opens the whole leaderboard.
class BoardStrip extends StatelessWidget {
  const BoardStrip(
    this.app,
    this.venue, {
    super.key,
    required this.text,
    required this.muted,
  });

  final AppController app;
  final Venue venue;
  final Color text, muted;

  @override
  Widget build(BuildContext context) {
    final follower = app.boardAt(venue);
    return InkWell(
      onTap: () => Navigator.push<void>(
        context,
        MaterialPageRoute(builder: (_) => LeaderboardScreen(app, venue)),
      ),
      child: SizedBox(
        height: 40,
        child: ListenableBuilder(
          listenable: follower,
          builder: (context, _) {
            final board = follower.board;
            final offline = follower.problem != null;
            final me = app.meAt(venue)?.$1;
            if (board == null || me == null) {
              return _line(switch (board) {
                null when offline => 'Leaderboard: no connection',
                null => 'Leaderboard: loading',
                _ when board.rows.isEmpty => 'Leaderboard: nobody on the track',
                _ => 'Leaderboard: tap to find yourself',
              }, muted);
            }
            final place = placeOf(board, me);
            return Row(
              children: [
                Text(
                  'P${place.position}',
                  textScaler: TextScaler.noScaling,
                  style: Kt.time(36, color: text),
                ),
                const SizedBox(width: 6),
                Text(
                  'of ${board.rows.length}',
                  textScaler: TextScaler.noScaling,
                  style: Kt.label.copyWith(color: muted),
                ),
                if (offline) ...[
                  const SizedBox(width: 8),
                  Icon(Icons.cloud_off, size: 20, color: muted),
                ],
                const SizedBox(width: 14),
                Expanded(
                  child: _line(
                    [
                      if (place.ahead case final gap?)
                        '$gap to P${place.position - 1}',
                      if (place.behind case final gap?)
                        '$gap clear of P${place.position + 1}',
                    ].join(',  '),
                    text,
                    right: true,
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  static Widget _line(String line, Color color, {bool right = false}) => Align(
    alignment: right ? Alignment.centerRight : Alignment.centerLeft,
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Text(
        line,
        maxLines: 1,
        style: TextStyle(
          color: color,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          fontFeatures: Kt.digits,
        ),
      ),
    ),
  );
}
