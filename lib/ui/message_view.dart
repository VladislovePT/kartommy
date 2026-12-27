import 'package:material_ui/material_ui.dart';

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

/// A message the way the driver sees it, as large as the room allows.
class MessageView extends StatefulWidget {
  const MessageView(this.message, {super.key});

  final TeamMessage message;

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
    final color = urgent ? Colors.white : Colors.black;
    return Semantics(
      liveRegion: true,
      child: AnimatedBuilder(
        animation: _flash,
        builder: (context, words) => ColoredBox(
          color: !urgent
              ? Kt.slow
              : _flash.value < 0.5
              ? MessageView.red
              : MessageView._dark,
          child: words,
        ),
        child: LayoutBuilder(
          builder: (context, room) {
            final size = room.biggest;
            final edge = size.shortestSide * 0.07;
            return Padding(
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
                            maxWidth: size.width - 2 * edge,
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
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

/// Shows what the team says over live timing, for a few seconds each.
class DriverMessages extends StatefulWidget {
  const DriverMessages(this.inbox, {super.key, required this.child});

  final TeamInbox inbox;
  final Widget child;

  @override
  State<DriverMessages> createState() => _DriverMessagesState();
}

class _DriverMessagesState extends State<DriverMessages> {
  late final AppLifecycleListener _lifecycle;
  bool _inFront = true;

  @override
  void initState() {
    super.initState();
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
      mounted && _inFront && (ModalRoute.of(context)?.isCurrent ?? true);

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
        listenable: widget.inbox,
        builder: (context, _) => switch (widget.inbox.current) {
          final message? => AbsorbPointer(child: MessageView(message)),
          null => const SizedBox.shrink(),
        },
      ),
    ],
  );
}
