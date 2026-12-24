/// A kart is known by a short name, such as "390 cc". The same one may be typed
/// in several ways, so names are compared by this key.
String? kartKey(String? name) {
  final key = name?.toLowerCase().replaceAll(RegExp(r'[\s_-]+'), '') ?? '';
  return key.isEmpty ? null : key;
}

bool sameKart(String? a, String? b) => kartKey(a) == kartKey(b);

const maxKartName = 30;

/// Tidies a name, or gives null when there is none: "390CC " becomes "390 cc".
String? tidyKart(Object? name) {
  if (name is! String) return null;
  var text = name.trim().replaceAll(RegExp(r'\s+'), ' ');
  if (text.length > maxKartName) text = text.substring(0, maxKartName).trim();
  if (RegExp(r'^(\d{2,4}) ?(cc)?$', caseSensitive: false).firstMatch(text)
      case final match?) {
    return '${match[1]} cc';
  }
  return kartKey(text) == null ? null : text;
}
