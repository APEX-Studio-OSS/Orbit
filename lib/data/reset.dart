import 'dart:io';
import '../domain/models.dart';

// The app owns only these names in Android's noBackupFilesDir. Never follow
// symlinks or traverse an export directory. A marker blocks catalog creation
// until every private file has gone, then is retired before a new launch.
class LocalReset {
  final String root;
  LocalReset(this.root);
  File get marker => File('$root/orbit.reset');
  static final _owned = RegExp(
    r'^(?:catalog\.db|[0-9a-f-]{36}\.(?:sqlite(?:\.staging)?|checkpoint(?:\.[0-9a-f-]{36}\.tmp)?))(?:-wal|-shm|-journal)?$',
  );
  List<File> files() => Directory(root)
      .listSync(followLinks: false)
      .whereType<File>()
      .where((f) => _owned.hasMatch(f.uri.pathSegments.last))
      .toList();
  // Only a marker already published by a previous version authorizes cleanup.
  void resume({void Function()? interrupted}) {
    if (!marker.existsSync()) return;
    if (marker.readAsStringSync() != 'reset-v1') {
      throw const Problem('Reset incomplete. Private storage was preserved.');
    }
    for (final file in files()) {
      file.deleteSync();
      interrupted?.call();
    }
    if (files().isNotEmpty) throw const Problem('Could not verify reset.');
    marker.deleteSync();
  }
}
