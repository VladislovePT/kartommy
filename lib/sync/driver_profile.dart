/// A site where drivers have a page of their own.
enum LinkSite {
  sws('SWS', ['sodiwseries.com']),
  racefacer('Racefacer', ['racefacer.com']),
  instagram('Instagram', ['instagram.com'], handle: '/'),
  facebook('Facebook', ['facebook.com', 'fb.com'], handle: '/'),
  youtube('YouTube', ['youtube.com'], handle: '/@'),
  tiktok('TikTok', ['tiktok.com'], handle: '/@');

  const LinkSite(this.label, this.hosts, {this.handle});

  final String label;

  /// Links lead here and nowhere else. The server has the same list, in
  /// server/lib/profile.dart.
  final List<String> hosts;

  /// What comes before the name of a person in the address. Null where a name
  /// does not say which page it is.
  final String? handle;

  static final _name = RegExp(r'^@?([\p{L}\p{N}._-]{1,60})$', unicode: true);

  bool _owns(Uri uri) =>
      hosts.any((h) => uri.host == h || uri.host.endsWith('.$h'));

  /// The address for what someone typed or pasted: a link, or only their name.
  /// Null when it is neither.
  Uri? parse(String typed) {
    final text = typed.trim();
    if (handle case final handle?) {
      if (_name.firstMatch(text)?.group(1) case final name?
          when !hosts.any((h) => name.toLowerCase().endsWith(h))) {
        return Uri.https('www.${hosts.first}', '$handle$name');
      }
    }
    final uri = Uri.tryParse(text.contains('://') ? text : 'https://$text');
    if (uri == null ||
        !(uri.isScheme('https') || uri.isScheme('http')) ||
        !_owns(uri) ||
        uri.pathSegments.every((s) => s.isEmpty)) {
      return null;
    }
    final link = Uri(
      scheme: 'https',
      host: uri.host,
      path: uri.path,
      // Otherwise it only says who shared the link.
      query: uri.hasQuery && (handle == null || this == facebook)
          ? uri.query
          : null,
    );
    return '$link'.length > 300 ? null : link;
  }

  /// The name in an address, if that is all there is in it.
  String? nameIn(Uri link) {
    if (handle == null || link.hasQuery) return null;
    final parts = link.pathSegments.where((s) => s.isNotEmpty).toList();
    if (parts.length != 1) return null;
    final name = parts.single;
    if (handle == '/@' && !name.startsWith('@')) return null;
    final found = _name.firstMatch(name)?.group(1);
    // Short links, such as vm.tiktok.com/abc, have no name.
    return link.host == hosts.first || link.host == 'www.${hosts.first}'
        ? found
        : null;
  }
}

/// A track by name. Whoever sees it may not have it on their phone.
typedef FavouriteTrack = ({String id, String name});

/// What others see of a person, besides the name.
class DriverProfile {
  const DriverProfile({
    this.links = const {},
    this.photo,
    this.track,
    this.public = true,
  });

  final Map<LinkSite, Uri> links;

  /// Goes up with every other picture. Null without one.
  final int? photo;

  final FavouriteTrack? track;

  /// For everyone on the server, and not only for friends.
  final bool public;

  Map<String, dynamic> toJson() => {
    'links': {
      for (final MapEntry(:key, :value) in links.entries) key.name: '$value',
    },
    'photo': photo,
    'track': switch (track) {
      final t? => {'id': t.id, 'name': t.name},
      null => null,
    },
    'public': public,
  };

  /// Leaves out what this version of the app does not know.
  factory DriverProfile.fromJson(Map<String, dynamic> j) {
    final links = j['links'], photo = j['photo'];
    return DriverProfile(
      links: {
        if (links is Map)
          for (final site in LinkSite.values)
            if (links[site.name] case final String link)
              site: ?site.parse(link),
      },
      photo: photo is int ? photo : null,
      track: switch (j['track']) {
        {'id': final String id, 'name': final String name} => (
          id: id,
          name: name,
        ),
        _ => null,
      },
      public: j['public'] != false,
    );
  }
}

/// Somebody's page, as the server shows it to the user.
class Driver {
  const Driver(this.id, this.name, this.profile);

  final String id, name;
  final DriverProfile profile;

  factory Driver.fromJson(Map<String, dynamic> j) =>
      Driver(j['id'] as String, j['name'] as String, DriverProfile.fromJson(j));
}
