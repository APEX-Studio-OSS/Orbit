import 'dart:convert';
import 'package:orbit/data/store.dart';
import 'package:orbit/domain/models.dart';
import 'package:orbit/engine/execution.dart';

const leftLesson =
    'SELECT s.name, r.marks\nFROM students AS s\nLEFT JOIN scores AS r\n  ON s.id = r.student_id\nORDER BY s.name, r.marks;';
final innerLesson = leftLesson.replaceFirst('LEFT', 'INNER');

String androidSeed() =>
    utf8.decode(base64.decode(const String.fromEnvironment('ORBIT_SEED')));

String school(Store store, String seed, {String name = 'School'}) {
  final id = store.create(name, load: (db) => db.execute(seed));
  store.record(
    id,
    Attempt(
      uid(),
      leftLesson,
      result: store.withDb(id, (db) => read(db, Statement(leftLesson))),
      sample: true,
    ),
  );
  return id;
}
