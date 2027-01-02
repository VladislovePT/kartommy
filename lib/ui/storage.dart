import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../sync/sync_controller.dart';
import '../sync/sync_server.dart';
import 'theme.dart';

/// "283 kB", "6.0 MB" or "120 MB".
String formatSize(int bytes) {
  if (bytes <= 999000) return '${(bytes / 1000).ceil()} kB';
  final mb = bytes / 1e6;
  return '${mb.toStringAsFixed(mb < 99.95 ? 1 : 0)} MB';
}

/// "1.4 of 100 MB used", or "1.4 MB used" without a limit.
String storageUsed(CloudStorage cloud) => switch (cloud.limit) {
  final limit? =>
    '${(cloud.used / 1e6).toStringAsFixed(1)} of '
        '${(limit / 1e6).round()} MB used',
  null => '${formatSize(cloud.used)} used',
};

/// How much room a session takes on the phone and in the cloud, in one small
/// line with icons.
class SessionSizes extends StatelessWidget {
  const SessionSizes({
    super.key,
    this.here,
    this.cloud,
    this.noRoom = false,
    this.keptOut = false,
  });

  /// Null when it is only in the cloud.
  final int? here;

  /// Null when it is not there, or nobody knows.
  final int? cloud;

  /// It is not there because the storage is full.
  final bool noRoom;

  /// The user took it out of the cloud.
  final bool keptOut;

  @override
  Widget build(BuildContext context) => Wrap(
    spacing: 12,
    children: [
      if (here case final here?)
        _size(Icons.smartphone, formatSize(here), 'On this phone'),
      if (keptOut)
        _size(Icons.cloud_off_outlined, null, 'Only on your phones')
      else if (cloud case final cloud?)
        _size(Icons.cloud_outlined, formatSize(cloud), 'In the cloud')
      else if (noRoom)
        _size(
          Icons.cloud_off_outlined,
          null,
          'Not in the cloud, which is full',
          color: Kt.slow,
        ),
    ],
  );

  Widget _size(
    IconData icon,
    String? size,
    String meaning, {
    Color color = Kt.muted,
  }) => Semantics(
    label: size == null ? meaning : '$meaning $size',
    excludeSemantics: true,
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        if (size != null) ...[
          const SizedBox(width: 3),
          Text(
            size,
            style: TextStyle(
              fontSize: 13,
              color: color,
              fontFeatures: Kt.digits,
            ),
          ),
        ],
      ],
    ),
  );
}

/// How full the user's storage on the server is.
class StorageCard extends StatelessWidget {
  const StorageCard(
    this.cloud, {
    super.key,
    this.waiting = 0,
    this.serverFull = false,
  });

  final CloudStorage cloud;

  /// How many sessions found no room.
  final int waiting;

  /// It is not the user's own storage that is full. [ServerNotice] says so.
  final bool serverFull;

  @override
  Widget build(BuildContext context) {
    final limit = cloud.limit, sessions = cloud.sizes.length;
    final part = limit == null || limit == 0
        ? null
        : (cloud.used / limit).clamp(0.0, 1.0);
    final color = waiting > 0 && !serverFull
        ? Kt.danger
        : part != null && part > 0.85
        ? Kt.slow
        : Kt.good;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(Icons.cloud_outlined, color: color),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    storageUsed(cloud),
                    style: Theme.of(context).textTheme.titleMedium,
                  ),
                ),
                Text(
                  sessions == 1 ? '1 session' : '$sessions sessions',
                  style: Kt.label,
                ),
              ],
            ),
            if (part != null) ...[
              const SizedBox(height: 12),
              LinearProgressIndicator(
                value: part,
                minHeight: 8,
                borderRadius: BorderRadius.circular(4),
                color: color,
                backgroundColor: Kt.cardLine,
                semanticsLabel: 'Cloud storage used',
              ),
            ],
            if (waiting > 0 && !serverFull) ...[
              const SizedBox(height: 12),
              Text(
                'New sessions stay on this phone until there is room again. '
                'Nothing is deleted by itself. To make room, '
                '${cloud.canRemove ? 'open a session, choose Delete in its menu and then "From the cloud". It stays on this phone.' : 'delete sessions that you no longer need. You can export them to a file first.'}',
                style: Kt.label,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Opens the page for those who want to help to pay for the server.
Future<void> openSupport(Uri page) =>
    launchUrl(page, mode: LaunchMode.externalApplication);

/// Says that the whole server is full or down, and how people can help. Empty
/// when all is well.
class ServerNotice extends StatelessWidget {
  const ServerNotice(this.sync, {super.key});

  final SyncController sync;

  @override
  Widget build(BuildContext context) {
    final full = !sync.serverDown && sync.serverFull;
    if (!full && !sync.serverDown) return const SizedBox.shrink();
    final support = sync.support;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    full ? Icons.storage : Icons.cloud_off_outlined,
                    color: Kt.slow,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      full
                          ? 'The server is full'
                          : 'The server is down or too busy',
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                full
                    ? 'New sessions stay on this phone for now. What is already '
                          'in the cloud stays there.'
                    : 'Your sessions are safe on this phone, and the app tries '
                          'again by itself.',
                style: const TextStyle(fontSize: 16, height: 1.45),
              ),
              if (support != null) ...[
                const SizedBox(height: 8),
                const Text(
                  'KarTommy runs on a small personal server. Your support '
                  'helps to move it to the cloud, with more room for everyone.',
                  style: Kt.label,
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: () => openSupport(support),
                  icon: const Icon(Icons.favorite_outline),
                  label: const Text('Support KarTommy'),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
