import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/pit_zone.dart';
import '../core/sample.dart';
import 'pit_plan.dart';
import 'plan_room.dart';

/// Something that was noticed and can be undone for a few seconds.
enum PitNotice { entered, left }

/// Runs the pit stops of a drive by itself, on the phone in the kart. In an
/// endurance race whose clock runs, it logs them in the pit plan of the team.
/// Otherwise it only shows them.
class PitWatch extends ChangeNotifier {
  PitWatch(PitZone zone, {this.room, this.onDriver})
    : _detector = PitDetector(zone) {
    room?.addListener(_planChanged);
    _planChanged();
  }

  /// The plan of the event. Null outside an endurance race.
  final PlanRoom? room;

  /// Somebody else gets into the kart.
  final void Function(PitDriver driver)? onDriver;

  final PitDetector _detector;

  /// How long the driver can undo.
  static const undoTime = Duration(seconds: 5);

  /// From the phone's clock to that of GPS, which the phone in the kart may be
  /// far off without internet.
  int _offsetMs = 0;

  /// Now, in milliseconds since 1970.
  int get now => DateTime.now().millisecondsSinceEpoch + _offsetMs;

  bool _atPit = false;

  /// The kart is in the pit, as far as the driver sees.
  bool get atPit => _atPit;

  int _since = 0;

  /// When it came in.
  int get since => _since;

  int _lastMs = 0;

  /// How long the last stop took.
  int get lastMs => _lastMs;

  bool _approximate = false;

  /// GPS was gone at the edge of the zone, so that the time is a guess.
  bool get approximate => _approximate;

  PitNotice? _notice;
  Timer? _timer;
  final _shown = Stopwatch();

  /// What the driver can undo now.
  PitNotice? get notice => _notice;
  Duration get noticeLeft => undoTime - _shown.elapsed;

  /// The race, while its clock runs. Stops before the start and after the flag
  /// are not logged.
  PitView? get race {
    final view = room?.plan.at(now);
    return view != null && view.running && room!.canChange ? view : null;
  }

  /// The driver of the next stint that somebody said yes to.
  String? _accepted;

  /// Who should get in, while nobody has said yes or no.
  PitDriver? get asking {
    final next = _next;
    return _notice == null && next != null && next.id != _accepted
        ? next
        : null;
  }

  PitDriver? get _next {
    final view = _atPit ? race : null;
    return view == null || !view.inPit || view.next == null
        ? null
        : room!.plan.driver(view.next!.driver);
  }

  void add(Sample sample) {
    if (!sample.usable) return;
    _offsetMs = sample.timeUs ~/ 1000 - DateTime.now().millisecondsSinceEpoch;
    final event = _detector.add(sample);
    if (event != null) return _happened(event);
    // The team pressed the button before the kart was there.
    if (_detector.inPit && _detector.inside && !_atPit) {
      _atPit = true;
      notifyListeners();
    }
  }

  void _happened(PitEvent event) {
    final at = event.atUs ~/ 1000, view = race;
    // After the flag everyone comes in.
    if (room?.plan.at(now).over ?? false) {
      _atPit = false;
      return notifyListeners();
    }
    _approximate = event.approximate;
    switch (event.move) {
      case PitMove.entered:
        _atPit = true;
        _since = at;
        _accepted = null;
        _show(PitNotice.entered);
        if (view != null) {
          final stint = view.index;
          room!.change((p) => p.pitIn(stint, at));
        }
      case PitMove.left:
        // Nobody said no, so it is who the plan says.
        final driver = _next;
        if (driver != null && driver.id != _accepted) _swap(driver);
        _atPit = false;
        _lastMs = at - _since;
        _show(PitNotice.left);
        if (view != null) {
          final stint = view.index;
          room!.change((p) => p.pitOut(stint, at));
        }
    }
    notifyListeners();
  }

  void _show(PitNotice notice) {
    _notice = notice;
    _shown
      ..reset()
      ..start();
    _timer?.cancel();
    _timer = Timer(undoTime, () {
      _notice = null;
      notifyListeners();
    });
  }

  void _hide() {
    _timer?.cancel();
    _notice = null;
  }

  /// What was noticed did not happen.
  void undo() {
    switch (_notice) {
      case PitNotice.entered:
        notAStop();
      case PitNotice.left:
        _hide();
        _atPit = true;
        _detector.follow(inPit: true);
        _takeBack(inPit: false);
        notifyListeners();
      case null:
    }
  }

  /// The kart is not in the pit, also when somebody notices that late.
  void notAStop() {
    _hide();
    _atPit = false;
    _detector.follow(inPit: false);
    _takeBack(inPit: true);
    notifyListeners();
  }

  void _takeBack({required bool inPit}) {
    final view = race;
    if (view == null) return;
    final stops = view.stops;
    room!.change((p) => p.undoLast(stops, inPit: inPit));
  }

  /// The kart went out, and that was not noticed.
  void wentOut() {
    if (!_atPit) return;
    _detector.follow(inPit: false);
    _happened(PitEvent(PitMove.left, now * 1000));
  }

  /// [driver] gets in, whoever the plan had.
  void accept(PitDriver driver) {
    final view = race, next = view?.next;
    if (view == null || !view.inPit || next == null) return;
    _accepted = driver.id;
    if (next.driver != driver.id) {
      room!.change((p) => p.setDriver(next.index, driver.id));
    }
    _swap(driver);
    notifyListeners();
  }

  void _swap(PitDriver driver) {
    _accepted = driver.id;
    onDriver?.call(driver);
  }

  /// Someone in the team may press the buttons too, or undo what this phone
  /// noticed.
  void _planChanged() {
    final view = race;
    if (view != null) {
      if (view.inPit) _since = view.plan.clock.stops.last.from;
      if (view.inPit != _detector.inPit) {
        _detector.follow(inPit: view.inPit);
        _hide();
        _atPit = view.inPit && _detector.inside;
        if (!view.inPit) _accepted = null;
      }
    }
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    room?.removeListener(_planChanged);
    room?.dispose();
    super.dispose();
  }
}
