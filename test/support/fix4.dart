// Legacy actions used only to construct pre-Fix-5 states in the original fixtures.
import 'dart:io';
import 'package:orbit/data/catalog.dart';
import 'package:orbit/data/reset.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/engine/execution.dart' show digest;

extension HistoricalClear on Catalog {
  static const _eligible =
      'pending IS NULL AND rolled_back=0 AND counts=1 AND (sample=0 OR saved=1)';
  List<Json> clearable() => [
    for (final row in cat.select('''
      SELECT a.pid,coalesce(p.name,(SELECT db_name FROM attempt WHERE pid=a.pid ORDER BY rowid DESC LIMIT 1),'Removed Database') AS name,
        p.archived AS archived,count(*) AS total,max(a.rowid) AS last
      FROM attempt a LEFT JOIN project p ON p.id=a.pid WHERE $_eligible
      GROUP BY a.pid ORDER BY last DESC'''))
      <String, dynamic>{...row},
  ];
  void clearCompleted(String? id, {String? expected}) {
    transaction(cat, () {
      if (expected != null && expected != digest(clearable())) {
        throw const Problem(
          'History changed. Reopen Clear history to review the new counts.',
        );
      }
      cat.execute(
        'DELETE FROM attempt WHERE $_eligible AND (? IS NULL OR pid=?)',
        [id, id],
      );
      cat.execute(
        'DELETE FROM chat WHERE has_draft=0 AND NOT EXISTS(SELECT 1 FROM attempt WHERE chat_id=chat.id)',
      );
    });
  }
}

extension HistoricalReset on LocalReset {
  void confirm({void Function()? interrupted}) {
    // Never expose a partially written intent. A crash before publication
    // leaves all data intact and the next confirmation can safely retry.
    if (marker.existsSync()) throw const Problem('Reset already pending.');
    final staging = File('$root/orbit.reset.tmp');
    staging.writeAsStringSync('reset-v1', flush: true);
    staging.renameSync(marker.path);
    resume(interrupted: interrupted);
  }
}
