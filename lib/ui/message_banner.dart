import 'package:material_ui/material_ui.dart';

import 'message_view.dart';
import 'theme.dart';

/// The third kind of message: a strip at the top, which leaves the rest of the
/// screen in sight. With one or two answers.
class MessageBanner extends StatelessWidget {
  const MessageBanner({
    super.key,
    required this.label,
    required this.title,
    required this.answers,
    this.color = Kt.slow,
    this.wrapTitle,
    this.left,
    this.of,
  });

  final String label, title;

  /// The first one is the usual one.
  final List<(String, VoidCallback)> answers;
  final Color color;

  /// Makes a button of the title, to change it.
  final Widget Function(Widget title)? wrapTitle;

  /// How long it stays. Null until there is an answer.
  final Duration? left, of;

  @override
  Widget build(BuildContext context) => Semantics(
    liveRegion: true,
    child: Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Kt.raised,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: color, width: 2),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          LayoutBuilder(
            builder: (context, room) {
              final words = Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(label, style: Kt.label),
                  (wrapTitle ?? (title) => title)(
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Kt.time(34, color: color),
                    ),
                  ),
                ],
              );
              final buttons = [
                for (final (i, (text, onPressed)) in answers.indexed)
                  i == 0
                      ? FilledButton(
                          onPressed: onPressed,
                          child: FittedBox(child: Text(text)),
                        )
                      : OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            minimumSize: const Size(64, 56),
                          ),
                          onPressed: onPressed,
                          child: FittedBox(child: Text(text)),
                        ),
              ];
              return Padding(
                padding: const EdgeInsets.fromLTRB(18, 10, 12, 10),
                child: room.maxWidth > 480 || buttons.length < 2
                    ? Row(
                        children: [
                          Expanded(child: words),
                          for (final b in buttons) ...[
                            const SizedBox(width: 10),
                            SizedBox(width: 120, child: b),
                          ],
                        ],
                      )
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          words,
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              for (final (i, b) in buttons.indexed) ...[
                                if (i > 0) const SizedBox(width: 10),
                                Expanded(child: b),
                              ],
                            ],
                          ),
                        ],
                      ),
              );
            },
          ),
          if ((left, of) case (final left?, final of?))
            TimeBar(left: left, of: of, color: color, height: 6),
        ],
      ),
    ),
  );
}
