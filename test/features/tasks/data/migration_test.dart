import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:umytpa/features/tasks/data/datasources/app_database.dart';
import 'package:umytpa/features/tasks/data/repositories/task_repository_impl.dart';
import 'package:umytpa/features/tasks/domain/entities/repeat_rule.dart';
import 'package:umytpa/features/tasks/domain/entities/task.dart';

/// A user's existing data must survive the schema upgrade.
void main() {
  const String v1 = '''
    CREATE TABLE tasks (
      id INTEGER NOT NULL PRIMARY KEY AUTOINCREMENT,
      title TEXT NOT NULL,
      due_at INTEGER NOT NULL,
      category TEXT NOT NULL,
      remind_before_minutes INTEGER NULL,
      is_done INTEGER NOT NULL DEFAULT 0,
      created_at INTEGER NOT NULL
    )''';

  for (final int version in <int>[1, 2]) {
    test('upgrades from version $version and keeps the tasks', () async {
      final AppDatabase database = AppDatabase(
        NativeDatabase.memory(
          setup: (db) {
            db.execute(v1);
            if (version == 2) {
              db
                ..execute(
                  "ALTER TABLE tasks ADD COLUMN repeat TEXT NOT NULL DEFAULT 'none'",
                )
                ..execute(
                  "ALTER TABLE tasks ADD COLUMN subtasks_json TEXT NOT NULL DEFAULT '[]'",
                )
                ..execute(
                  'ALTER TABLE tasks ADD COLUMN completed_at INTEGER NULL',
                )
                ..execute(
                  'CREATE TABLE focus_sessions (id INTEGER NOT NULL PRIMARY KEY '
                  'AUTOINCREMENT, task_id INTEGER NULL, started_at INTEGER NOT '
                  'NULL, minutes INTEGER NOT NULL)',
                );
            }
            db
              ..execute(
                'INSERT INTO tasks (title, due_at, category, created_at) '
                "VALUES ('Old task', 1800000000, 'work', 1700000000)",
              )
              ..execute('PRAGMA user_version = $version');
          },
        ),
      );

      final List<Task> tasks = await TaskRepositoryImpl(
        database.tasksDao,
      ).watchAll().first;

      expect(tasks.single.title, 'Old task');
      expect(tasks.single.repeat, RepeatRule.none);
      expect(tasks.single.spawnedFrom, isNull);
      await database.close();
    });
  }
}
