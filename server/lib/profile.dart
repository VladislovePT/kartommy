import 'dart:math';

/// What friends see of a person, besides the name.
class Profile {
  const Profile({this.links = const {}, this.photo});

  /// Addresses of their pages elsewhere, by site.
  final Map<String, String> links;

  /// Goes up with every other picture. Null without one.
  final int? photo;

  static const maxPhotoBytes = 400 * 1000, maxLink = 300;

  /// Where a link of each site may lead, so that nobody can send a friend to
  /// another place under a known name. The app has the same list, in
  /// lib/sync/driver_profile.dart.
  static const sites = {
    'sws': ['sodiwseries.com'],
    'racefacer': ['racefacer.com'],
    'instagram': ['instagram.com'],
    'facebook': ['facebook.com', 'fb.com'],
    'youtube': ['youtube.com'],
    'tiktok': ['tiktok.com'],
  };

  Map<String, Object> toJson() => {'links': links, 'photo': ?photo};

  static Profile fromJson(Map<dynamic, dynamic> j) {
    final links = j['links'], photo = j['photo'];
    return Profile(
      links: links is Map ? links.cast() : const {},
      photo: photo is int ? photo : null,
    );
  }

  /// Null when something is not right about them.
  static Map<String, String>? parseLinks(Object? json) {
    if (json is! Map) return null;
    final links = <String, String>{};
    for (final MapEntry(key: site, value: link) in json.entries) {
      if (site is! String || link is! String || !_leadsTo(site, link)) {
        return null;
      }
      links[site] = link;
    }
    return links;
  }

  static bool _leadsTo(String site, String link) {
    final uri = link.length > maxLink ? null : Uri.tryParse(link);
    return uri != null &&
        uri.isScheme('https') &&
        uri.userInfo.isEmpty &&
        uri.port == 443 &&
        (sites[site] ?? const []).any(
          (h) => uri.host == h || uri.host.endsWith('.$h'),
        );
  }

  static bool isJpeg(List<int> bytes) =>
      bytes.length > 3 &&
      bytes[0] == 0xff &&
      bytes[1] == 0xd8 &&
      bytes[2] == 0xff;

  /// Above any revision that a phone may already have.
  int get nextPhoto =>
      max((photo ?? 0) + 1, DateTime.now().millisecondsSinceEpoch);
}
