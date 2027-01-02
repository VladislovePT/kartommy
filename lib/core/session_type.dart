/// What a session was driven for. The names are only shown, so they can change;
/// the saved ones are those of the values.
enum SessionType {
  practice('Practice'),
  qualifying('Qualifying'),
  sprint('Sprint race'),
  stint('Endurance stint');

  const SessionType(this.label);

  final String label;

  /// Null when nobody said, or when a newer app knows more kinds.
  static SessionType? parse(Object? name) => values.asNameMap()[name];
}
