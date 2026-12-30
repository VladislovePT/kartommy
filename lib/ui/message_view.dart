import 'package:material_ui/material_ui.dart';

import '../competition/pit_watch.dart';
import '../live/team_message.dart';
import 'theme.dart';

/// Yellow for a normal message, red for an urgent one.
class MessageDot extends StatelessWidget {
  const MessageDot({super.key, required this.urgent, this.size = 12});

  final bool urgent;
  final double size;

  @override
  Widget build(BuildContext context) => Icon(
    Icons.circle,
    size: size,
    color: urgent ? MessageView.red : Kt.slow,
    semanticLabel: urgent ? 'Urgent' : 'Normal',
  );
}

/// What the driver can do about a message, before it goes away by itself.
class MessageAction {
  const MessageAction(
    this.label,
    this.onPressed, {
    required this.left,
    required this.of,
  });

  final String label;
  final VoidCallback onPressed;
  final Duration left, of;
}

/// A bar that gets shorter until the time is up.
class TimeBar extends StatelessWidget {
  const TimeBar({
    super.key,
    required this.left,
    required this.of,
    required this.color,
    this.height = 12,
  });

  /// Only counts when the bar appears.
  final Duration left;
  final Duration of;
  final Color color;
  final double height;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: TweenAnimationBuilder<double>(
      tween: Tween(
        begin: (left.inMilliseconds / of.inMilliseconds).clamp(0, 1),
        end: 0,
      ),
      duration: left.isNegative ? Duration.zero : left,
      builder: (context, share, _) => Align(
        alignment: Alignment.centerLeft,
        heightFactor: 1,
        child: FractionallySizedBox(
          widthFactor: share,
          child: Container(height: height, color: color),
        ),
      ),
    ),
  );
}

/// A message the way the driver sees it, as large as the room allows.
class MessageView extends StatefulWidget {
  const MessageView(this.message, {super.key, this.color, this.action});

  final TeamMessage message;

  /// Behind white words, instead of yellow or red.
  final Color? color;

  /// The button below the words and how long it is there.
  final MessageAction? action;

  static const red = Color(0xFFE3141E), _dark = Color(0xFF4A0207);

  @override
  State<MessageView> createState() => _MessageViewState();
}

class _MessageViewState extends State<MessageView>
    with SingleTickerProviderStateMixin {
  /// Red and dark together. That is 1.4 flashes a second: more than three can
  /// cause seizures.
  late final _flash = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 700),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _run();
  }

  @override
  void didUpdateWidget(MessageView old) {
    super.didUpdateWidget(old);
    _run();
  }

  void _run() {
    final run =
        widget.message.urgent && !MediaQuery.disableAnimationsOf(context);
    if (run == _flash.isAnimating) return;
    run ? _flash.repeat() : _flash.reset();
  }

  @override
  void dispose() {
    _flash.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final TeamMessage(:title, :text, :urgent) = widget.message;
    final fill = widget.color, action = widget.action;
    final color = urgent || fill != null ? Colors.white : Colors.black;
    return Semantics(
      liveRegion: true,
      child: AnimatedBuilder(
        animation: _flash,
        builder: (context, words) => ColoredBox(
          color: !urgent
              ? fill ?? Kt.slow
              : _flash.value < 0.5
              ? MessageView.red
              : MessageView._dark,
          child: words,
        ),
        child: LayoutBuilder(
          builder: (context, room) {
            final size = room.biggest;
            final edge = size.shortestSide * 0.07;
            // Sideways the button is a zone on the right, not below the words.
            final wide = action != null && size.width > size.height;
            final wordsWidth = wide
                ? size.width * _ActionZone.left
                : size.width;
            final words = Padding(
              padding: MediaQuery.paddingOf(context) + EdgeInsets.all(edge),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Flexible(
                    flex: 3,
                    child: FittedBox(
                      child: Text(
                        // Upright two words are larger below each other.
                        size.height > size.width
                            ? title.toUpperCase().replaceAll(' ', '\n')
                            : title.toUpperCase(),
                        textAlign: TextAlign.center,
                        textScaler: TextScaler.noScaling,
                        style: Kt.time(
                          size.shortestSide * 0.62,
                          color: color,
                        ).copyWith(height: 0.95),
                      ),
                    ),
                  ),
                  if (text.isNotEmpty)
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxWidth: wordsWidth - 2 * edge,
                          ),
                          child: Text(
                            text,
                            textAlign: TextAlign.center,
                            textScaler: TextScaler.noScaling,
                            style: TextStyle(
                              color: color,
                              fontSize: size.shortestSide * 0.105,
                              height: 1.15,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  if (action != null && !wide) ...[
                    SizedBox(height: edge * 0.6),
                    // Large, for gloves.
                    SizedBox(
                      width: double.infinity,
                      height: (size.shortestSide * 0.2).clamp(56, 96),
                      child: FilledButton(
                        style: FilledButton.styleFrom(
                          backgroundColor: color,
                          foregroundColor: color == Colors.white
                              ? Colors.black
                              : Colors.white,
                        ),
                        onPressed: action.onPressed,
                        child: FittedBox(
                          child: Text(
                            action.label,
                            textScaler: TextScaler.noScaling,
                            style: const TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            );
            return action == null
                ? words
                : Stack(
                    fit: StackFit.expand,
                    children: [
                      if (wide)
                        Align(
                          alignment: Alignment.centerLeft,
                          child: SizedBox(width: wordsWidth, child: words),
                        )
                      else
                        words,
                      Align(
                        alignment: Alignment.bottomLeft,
                        child: SizedBox(
                          // Up to the zone, which has the same colour.
                          width: wordsWidth,
                          child: TimeBar(
                            left: action.left,
                            of: action.of,
                            color: color,
                          ),
                        ),
                      ),
                      if (wide) _ActionZone(action, color: color),
                    ],
                  );
          },
        ),
      ),
    );
  }
}

/// The right side of a sideways message, cut off at a slant. All of it is the
/// button, so that a glove cannot miss it.
class _ActionZone extends StatelessWidget {
  const _ActionZone(this.action, {required this.color});

  final MessageAction action;
  final Color color;

  /// Where the slant ends, at the bottom, as a share of the width.
  static const left = 0.69;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: action.label,
    onTap: action.onPressed,
    excludeSemantics: true,
    child: ClipPath(
      clipper: const _SlantClip(),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        // Not only when the finger comes up in the same place.
        onTapDown: (_) => action.onPressed(),
        child: CustomPaint(
          painter: _SlantPainter(color),
          child: Padding(
            padding: MediaQuery.paddingOf(context).copyWith(left: 0),
            child: Align(
              alignment: Alignment.centerRight,
              child: FractionallySizedBox(
                widthFactor: 0.2,
                heightFactor: 0.8,
                child: RotatedBox(
                  quarterTurns: 3,
                  child: FittedBox(
                    child: Text(
                      action.label.toUpperCase(),
                      textScaler: TextScaler.noScaling,
                      style: Kt.time(
                        60,
                        color: color == Colors.white
                            ? Colors.black
                            : Colors.white,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}

/// What is right of a slanted line, [shift] of the width further to the right.
Path _slant(Size size, [double shift = 0]) => Path()
  ..moveTo(size.width * (_ActionZone.left + 0.095 + shift), 0)
  ..lineTo(size.width, 0)
  ..lineTo(size.width, size.height)
  ..lineTo(size.width * (_ActionZone.left + shift), size.height)
  ..close();

class _SlantClip extends CustomClipper<Path> {
  const _SlantClip();

  @override
  Path getClip(Size size) => _slant(size);

  @override
  bool shouldReclip(_SlantClip old) => false;
}

/// The zone, with a racing stripe along its edge.
class _SlantPainter extends CustomPainter {
  const _SlantPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    canvas
      ..drawPath(
        Path.combine(
          PathOperation.difference,
          _slant(size),
          _slant(size, 0.012),
        ),
        paint,
      )
      ..drawPath(_slant(size, 0.026), paint);
  }

  @override
  bool shouldRepaint(_SlantPainter old) => old.color != color;
}

/// Shows what the team says over live timing, for a few seconds each.
class DriverMessages extends StatefulWidget {
  const DriverMessages(this.inbox, {super.key, this.pit, required this.child});

  final TeamInbox inbox;

  /// Its notice comes before anything that the team says.
  final PitWatch? pit;
  final Widget child;

  /// For what the app itself noticed.
  static const blue = Color(0xFF1257C9);

  @override
  State<DriverMessages> createState() => _DriverMessagesState();
}

class _DriverMessagesState extends State<DriverMessages> {
  late final AppLifecycleListener _lifecycle;
  bool _inFront = true;

  @override
  void initState() {
    super.initState();
    widget.pit?.addListener(_look);
    final state = WidgetsBinding.instance.lifecycleState;
    _inFront = state == null || state == AppLifecycleState.resumed;
    _lifecycle = AppLifecycleListener(
      onStateChange: (state) {
        _inFront = state == AppLifecycleState.resumed;
        _look();
      },
    );
  }

  /// A message counts as shown, so it waits while something else is on the
  /// screen.
  void _look() => widget.inbox.visible =
      mounted &&
      _inFront &&
      (ModalRoute.of(context)?.isCurrent ?? true) &&
      widget.pit?.notice != PitNotice.entered;

  @override
  void didUpdateWidget(DriverMessages old) {
    super.didUpdateWidget(old);
    if (old.pit == widget.pit) return;
    old.pit?.removeListener(_look);
    widget.pit?.addListener(_look);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Also when a dialog opens or closes.
    ModalRoute.isCurrentOf(context);
    // Not while the widgets are being built.
    WidgetsBinding.instance.addPostFrameCallback((_) => _look());
  }

  @override
  void dispose() {
    widget.pit?.removeListener(_look);
    widget.inbox.visible = false;
    _lifecycle.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Stack(
    fit: StackFit.expand,
    children: [
      widget.child,
      ListenableBuilder(
        listenable: Listenable.merge([widget.inbox, widget.pit]),
        builder: (context, _) {
          final pit = widget.pit, inbox = widget.inbox;
          if (pit?.notice == PitNotice.entered) {
            return MessageView(
              key: const ValueKey('pit'),
              const TeamMessage('Pit', 'Your pit time is running'),
              color: DriverMessages.blue,
              action: MessageAction(
                'Undo',
                pit!.undo,
                left: pit.noticeLeft,
                of: PitWatch.undoTime,
              ),
            );
          }
          return switch (inbox.current) {
            final message? => MessageView(
              key: ObjectKey(message),
              message,
              action: MessageAction(
                'Dismiss',
                inbox.dismiss,
                left: inbox.left,
                of: message.time,
              ),
            ),
            null => const SizedBox.shrink(),
          };
        },
      ),
    ],
  );
}
