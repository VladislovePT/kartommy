/// What Tommy the cat makes of the lap.
enum TommyMood {
  asleep('Zzz'),
  ready('Ready'),
  cool('Too cool'),
  happy('Purring'),
  worried('Hurry up!'),
  angry('Hiss!'),
  starry('New best lap!');

  const TommyMood(this.words);

  final String words;

  /// The mood at [delta] seconds behind, after this one. It only changes when
  /// the delta is clearly past a limit, so that the face does not flicker.
  TommyMood next(double? delta) {
    if (delta == null) return ready;
    double limit(double at, bool below) => at + (below ? 0.03 : -0.03);
    if (delta < limit(-0.3, this == cool)) return cool;
    if (delta < limit(0, this != worried && this != angry)) return happy;
    if (delta < limit(0.5, this != angry)) return worried;
    return angry;
  }
}
