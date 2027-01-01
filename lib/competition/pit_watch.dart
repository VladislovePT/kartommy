import 'dart:async';

import 'package:flutter/foundation.dart';

import '../core/pit_zone.dart';
import '../core/race_start.dart';
import '../core/sample.dart';
import '../core/track.dart';
import 'pit_plan.dart';
import 'plan_room.dart';

/// Something that was noticed and can be undone for a few seconds.
enum PitNotice { started, entered, left }

/// The steps up to the race. The driver or the team goes from one to the next,
/// never the time of day.
enum RaceStage {
  /// The qualifying, or whatever else comes first.
  before,

  /// On the way to the grid, or standing there.
  ready,
}

/// Ties a drive to the plan of the team, on the phone in the kart. In an
/// endurance race it starts the clock, logs the stops and changes the driver, as
/// far as the team wants that by itself, and follows what they do by hand.
/// Without an event it only shows the stops.
class PitWatch extends ChangeNotifier {
  /// Nothing is noticed without a [zone].
  PitWatch(
    PitZone? zone, {
    Gate? finish,
    this.room,
    this.qualifies = false,
    this.notices = true,
    this.onDriver,
    this.onRace,
    this.onBack,
  }) : _detector = zone == null ? null : PitDetector(zone),
       _grid = zone == null || finish == null || room == null
           ? null
           : GridWatch(finish, zone) {
    room?.addListener(_planChanged);
    _planChanged();
  }

  /// The plan of the event. Null outside an endurance race.
  final PlanRoom? room;

  /// Without a [room]: the event has a qualifying, and the user has not raced in
  /// it yet.
  final bool qualifies;

  /// Whether stops are noticed while the team has not chosen that.
  final bool notices;

  /// Somebody else gets into the kart.
  final void Function(PitDriver driver)? onDriver;

  /// What was driven before was not the race, and what comes now is. The driver
  /// is who the plan has, if it may choose.
  final void Function(PitDriver? driver)? onRace;

  /// The race does not come next after all.
  final VoidCallback? onBack;

  final PitDetector? _detector;
  final GridWatch? _grid;

  /// What goes by itself now.
  Automation get auto => room?.plan.auto ?? Automation(stops: notices);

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
    final next = auto.swaps ? null : _next;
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
    _lookIfStill(sample);
    _lookAtGrid(sample);
    final detector = _detector;
    if (detector == null) return;
    final before = detector.inPit, event = detector.add(sample);
    if (event != null) {
      if (auto.stops && stage == null) return _happened(event);
      // Not a stop of the race, or the team presses the buttons.
      detector.follow(inPit: before);
    }
    // The team pressed the button before the kart was there.
    if (detector.inPit && detector.inside && !_atPit) {
      _atPit = true;
      _swapByItself();
      notifyListeners();
    }
  }

  // The start of the race.

  bool _raced = false;

  /// What comes before the race. Null once it goes on, and in a drive that has
  /// nothing to do with one.
  RaceStage? get stage {
    final room = this.room;
    if (room == null) {
      return qualifies && !_raced ? RaceStage.before : null;
    }
    final plan = room.plan;
    if (!room.canChange || plan.clock.started) return null;
    return plan.ready ? RaceStage.ready : RaceStage.before;
  }

  /// The kart stands, so that the driver can look at the screen.
  bool get still => _still;
  bool _still = true;
  int? _slowSince;

  void _lookIfStill(Sample s) {
    final was = _still;
    if (s.speed > 4) {
      _still = false;
      _slowSince = null;
    } else if (s.speed < 1.5) {
      if (s.timeUs - (_slowSince ??= s.timeUs) >= 2000000) _still = true;
    } else {
      _slowSince = null;
    }
    if (was != _still) notifyListeners();
  }

  /// The driver says that the race comes next, or that it does not yet.
  void getReady({bool on = true}) {
    final room = this.room;
    if (room == null) {
      _raced = on;
      on ? _show(PitNotice.started) : _hide();
      _checkStage();
      notifyListeners();
    } else {
      room.change((p) => p.clock.started ? p : p.copyWith(ready: on));
    }
  }

  /// The driver says that the race starts now.
  void startNow() {
    final room = this.room;
    if (room == null || stage == null) return;
    final at = now;
    room.change((p) => p.startRace(at));
    _startedAt = at;
    _startBefore = null;
    _startedFrom = (0, 0);
    _show(PitNotice.started);
    notifyListeners();
  }

  bool _prepared = false;

  /// What comes from here on is the race, or is not after all.
  void _checkStage() {
    final ready = stage != RaceStage.before;
    if (ready == _prepared) return;
    _prepared = ready;
    final room = this.room;
    if (!ready) return onBack?.call();
    final view = room?.plan.at(now);
    onRace?.call(
      view == null || !auto.swaps || view.inPit || view.over
          ? null
          : room!.plan.driver(view.current.driver),
    );
  }

  /// A second start from the same place on the grid, this soon after the first,
  /// means that the first was the formation lap.
  static const _formation = Duration(minutes: 5);
  static const _sameSpot = 30.0;

  /// The clock starts as soon as the kart leaves the grid.
  bool get waitsForStart =>
      _grid != null && auto.start && stage == RaceStage.ready;

  /// The start that this phone noticed, the one that it replaced, and where the
  /// kart stood.
  int? _startedAt, _startBefore;
  (double, double) _startedFrom = (0, 0);

  void _lookAtGrid(Sample sample) {
    final grid = _grid;
    if (grid == null) return;
    final move = grid.add(sample);
    if (move != GridMove.launched || !auto.start) return;
    final at = grid.lastStillUs ~/ 1000;
    if (waitsForStart) {
      _startBefore = null;
      room!.change((p) => p.startRace(at));
    } else {
      final old = _startedAt, clock = room!.plan.clock;
      final (lat, lon) = grid.spot;
      if (old == null ||
          clock.start != old ||
          clock.stops.isNotEmpty ||
          at - old > _formation.inMilliseconds ||
          toMetres(lat, lon, _startedFrom.$1, _startedFrom.$2).magnitude >
              _sameSpot) {
        return;
      }
      _startBefore = old;
      room!.change((p) => p.moveStart(old, at));
    }
    _startedAt = at;
    _startedFrom = grid.spot;
    _show(PitNotice.started);
    notifyListeners();
  }

  // The stops.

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
      _swapByItself();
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
      case PitNotice.started when room == null:
        getReady(on: false);
      case PitNotice.started:
        _hide();
        final at = _startedAt!, before = _startBefore;
        _startedAt = before;
        _startBefore = null;
        room!.change((p) => p.moveStart(at, before));
        notifyListeners();
      case PitNotice.entered:
        notAStop();
      case PitNotice.left:
        _hide();
        _atPit = true;
        _follow(inPit: true);
        _takeBack(inPit: false);
        notifyListeners();
      case null:
    }
  }

  /// The kart is not in the pit, also when somebody notices that late.
  void notAStop() {
    _hide();
    _atPit = false;
    _follow(inPit: false);
    _takeBack(inPit: true);
    _sameDriver();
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
    _follow(inPit: false);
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

  /// The stop did not happen after all, so nobody got in either.
  void _sameDriver() {
    final view = race;
    if (_accepted == null || view == null || view.inPit) return;
    _swapTo(view);
    _accepted = null;
  }

  void _swapTo(PitView view) {
    final driver = room!.plan.driver(view.current.driver);
    if (driver != null) _swap(driver);
  }

  /// Soon enough that the first lap is for the new driver, but not while the stop
  /// can still be undone.
  void _swapByItself() {
    final next = _next;
    if (!auto.swaps || _notice != null || next == null) return;
    if (next.id != _accepted) _swap(next);
  }

  /// Whether the kart is in the pit as far as the plan went, for when there is no
  /// zone.
  bool _followed = false;
  bool get _inPit => _detector?.inPit ?? _followed;

  void _follow({required bool inPit}) {
    _followed = inPit;
    _detector?.follow(inPit: inPit);
  }

  bool _racing = false;
  int _stops = 0;

  /// Someone in the team may press the buttons too, or undo what this phone
  /// noticed.
  void _planChanged() {
    _checkStage();
    final view = race;
    if (view != null) {
      if (view.inPit) _since = view.plan.clock.stops.last.from;
      if (view.inPit != _inPit) {
        _follow(inPit: view.inPit);
        _hide();
        _atPit = view.inPit && (_detector?.inside ?? true);
        if (view.inPit) {
          _accepted = null;
        } else if (view.stops < _stops) {
          _sameDriver();
        } else {
          // The team says that it went out, with whoever the plan has.
          _swapTo(view);
          _accepted = null;
        }
      } else if (!_racing && auto.swaps && !view.inPit) {
        _swapTo(view);
        _accepted = null;
      }
      _stops = view.stops;
    }
    _racing = view != null;
    _swapByItself();
    notifyListeners();
  }

  @override
  void dispose() {
    _timer?.cancel();
    room?.removeListener(_planChanged);
    room?.release();
    super.dispose();
  }
}
