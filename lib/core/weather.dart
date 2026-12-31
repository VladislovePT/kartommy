/// How the track was. Laps in the wet are slower, so they are told apart.
enum Weather {
  clear('Clear'),
  wet('Wet');

  const Weather(this.label);

  final String label;

  /// Null when nobody said, or when a newer app knows more kinds.
  static Weather? parse(Object? name) => values.asNameMap()[name];
}
