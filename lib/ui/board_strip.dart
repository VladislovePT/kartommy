import 'package:material_ui/material_ui.dart';

import '../app_controller.dart';
import '../core/venues.dart';
import '../leaderboard/leaderboard.dart';
import 'leaderboard_screen.dart';
import 'theme.dart';

/// The user's place on the track's own leaderboard and the driver in front, in
/// one line of a live dashboard. Opens the whole leaderboard.
class BoardStrip extends StatelessWidget {
  const BoardStrip(
    this.app,
    this.venue, {
    super.key,
    required this.text,
    required this.muted,
    required this.ahead,
    required this.behind,
  });

  final AppController app;
  final Venue venue;

  /// [behind] is for the gap to the driver in front, [ahead] for a lead.
  final Color text, muted, ahead, behind;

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
            return _place(board, me, offline);
          },
        ),
      ),
    );
  }

  Widget _place(Leaderboard board, BoardRow me, bool offline) {
    final (:position, :rival, :gap) = placeOf(board, me);
    return LayoutBuilder(
      builder: (context, room) => Row(
        children: [
          Text(
            'P$position',
            textScaler: TextScaler.noScaling,
            style: Kt.time(36, color: text),
          ),
          if (room.maxWidth > 300) ...[
            const SizedBox(width: 6),
            Text(
              'of ${board.rows.length}',
              textScaler: TextScaler.noScaling,
              style: Kt.label.copyWith(color: muted),
            ),
          ],
          if (offline) ...[
            const SizedBox(width: 8),
            Icon(Icons.cloud_off, size: 20, color: muted),
          ],
          const SizedBox(width: 14),
          Expanded(
            child: rival == null
                ? const SizedBox()
                : Text(
                    rival.name.isEmpty ? 'Kart ${rival.kart}' : rival.name,
                    textAlign: TextAlign.right,
                    textScaler: TextScaler.noScaling,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: text,
                      fontSize: 18,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
          ),
          if (gap != null) ...[
            const SizedBox(width: 10),
            Text(
              gap,
              textScaler: TextScaler.noScaling,
              style: Kt.time(32, color: gap.startsWith('+') ? behind : ahead),
            ),
          ],
        ],
      ),
    );
  }

  static Widget _line(String line, Color color) => Align(
    alignment: Alignment.centerLeft,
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
