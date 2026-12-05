import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:umytpa/core/error/result.dart';
import 'package:umytpa/features/tasks/data/datasources/app_database.dart';
import 'package:umytpa/features/tasks/data/repositories/task_repository_impl.dart';
import 'package:umytpa/features/tasks/domain/entities/repeat_rule.dart';
import 'package:umytpa/features/tasks/domain/entities/subtask.dart';
import 'package:umytpa/features/tasks/domain/entities/task.dart';
import 'package:umytpa/features/tasks/domain/entities/task_category.dart';
import 'package:umytpa/features/tasks/domain/usecases/create_task.dart';
import 'package:umytpa/features/tasks/domain/usecases/delete_task.dart';
import 'package:umytpa/features/tasks/domain/usecases/group_tasks_by_date.dart';
import 'package:umytpa/features/tasks/domain/usecases/toggle_task_done.dart';
import 'package:umytpa/features/tasks/domain/usecases/watch_tasks.dart';
import 'package:umytpa/features/tasks/presentation/cubit/tasks_cubit.dart';

import '../../../support/fake_scheduler.dart';

/// Ticking repeating tasks against a real database.
void main() {
  late AppDatabase database;
  late TaskRepositoryImpl repository;
  late ToggleTaskDone toggle;
  late FakeScheduler scheduler;

  // Saturday afternoon.
  final DateTime now = DateTime(2026, 12, 5, 11);

  setUp(() {
    database = AppDatabase(NativeDatabase.memory());
    repository = TaskRepositoryImpl(database.tasksDao);
    scheduler = FakeScheduler();
    toggle = ToggleTaskDone(
      repository: repository,
      reminderScheduler: scheduler,
    );
  });

  tearDown(() => database.close());

  Future<Task> add({
    DateTime? due,
    RepeatRule repeat = RepeatRule.daily,
    int? spawnedFrom,
    DateTime? completedAt,
  }) async {
    final Result<Task> r = await repository.create(
      NewTask(
        title: 'Gym',
        dueAt: due ?? DateTime(2026, 12, 5, 19),
        category: TaskCategory.personal,
        remindBefore: null,
        repeat: repeat,
        subtasks: const <Subtask>[Subtask(title: 'Back')],
        spawnedFrom: spawnedFrom,
        completedAt: completedAt,
      ),
    );
    return (r as Success<Task>).value;
  }

  Future<List<Task>> all() async =>
      ((await repository.getAll()) as Success<List<Task>>).value;

  Future<List<Task>> open() async =>
      (await all()).where((Task t) => !t.isDone).toList();

  Future<Result<Task>> set(Task t, {required bool done, DateTime? at}) =>
      toggle(id: t.id, isDone: done, now: at ?? now);

  test('ticking the new copy again and again makes no more copies', () async {
    await set(await add(), done: true);

    for (int i = 0; i < 10; i++) {
      final Result<Task> r = await set((await open()).single, done: true);
      expect(r, isA<Err<Task>>());
    }

    expect(await all(), hasLength(2));
    expect((await open()).single.dueAt, DateTime(2026, 12, 6, 19));
  });

  test('the next repeat can be ticked when its day comes', () async {
    await set(await add(), done: true);

    final Result<Task> r = await set(
      (await open()).single,
      done: true,
      at: DateTime(2026, 12, 6, 20),
    );

    expect(r, isA<Success<Task>>());
    expect((await open()).single.dueAt, DateTime(2026, 12, 7, 19));
  });

  test('an overdue repeat catches up to today, which can be ticked', () async {
    await set(await add(due: DateTime(2026, 12, 2, 19)), done: true);
    expect((await open()).single.dueAt, DateTime(2026, 12, 5, 19));

    await set((await open()).single, done: true);

    expect((await open()).single.dueAt, DateTime(2026, 12, 6, 19));
  });

  test('a weekly task can be done early, but only once', () async {
    await set(
      await add(due: DateTime(2026, 12, 8, 19), repeat: RepeatRule.weekly),
      done: true,
    );

    final Result<Task> again = await set((await open()).single, done: true);

    expect(again, isA<Err<Task>>());
    expect(await all(), hasLength(2));
  });

  test('doing an already done thing changes nothing', () async {
    final Task task = await add();
    await set(task, done: true);
    await set(task, done: true);

    expect(await all(), hasLength(2));
  });

  test('tick, un-tick, tick leaves exactly one next repeat', () async {
    final Task task = await add();
    await set(task, done: true);
    await set(task, done: false);
    expect(await all(), hasLength(1));
    await set(task, done: true);

    expect(await all(), hasLength(2));
  });

  test('an edited next repeat survives un-ticking, without a twin', () async {
    final Task task = await add();
    await set(task, done: true);
    final Task next = (await open()).single;
    await repository.update(next.copyWith(title: 'Gym: legs'));

    await set(task, done: false);
    await set(task, done: true);

    expect((await all()).map((Task t) => t.title), <String>[
      'Gym',
      'Gym: legs',
    ]);
  });

  test(
    'copies saved by the old version are limited and can be undone',
    () async {
      // What the old version left behind: done future repeats, no links.
      Task? last;
      for (int day = 7; day <= 9; day++) {
        last = await add(due: DateTime(2026, 12, day, 19), completedAt: now);
      }
      final Task waiting = await add(due: DateTime(2026, 12, 10, 19));

      expect(await set(waiting, done: true), isA<Err<Task>>());

      await set(last!, done: false);
      expect(await all(), hasLength(3));
    },
  );

  test('undo of a deleted finished repeat adds no extra copy', () async {
    final TasksCubit cubit = TasksCubit(
      watchTasks: WatchTasks(repository),
      toggleTaskDone: toggle,
      deleteTaskUseCase: DeleteTask(
        repository: repository,
        reminderScheduler: scheduler,
      ),
      createTask: CreateTask(
        repository: repository,
        reminderScheduler: scheduler,
      ),
      groupTasksByDate: const GroupTasksByDate(),
      now: () => now,
    );
    final Task task = await add();
    await set(task, done: true);
    final Task done = (await all()).firstWhere((Task t) => t.isDone);

    await cubit.deleteTask(done);
    await cubit.undoDelete(done);

    final List<Task> after = await all();
    expect(after, hasLength(2));
    expect(
      after.singleWhere((Task t) => t.isDone).completedAt,
      done.completedAt,
    );
    await cubit.close();
  });

  test('two taps in a row count once', () async {
    final TasksCubit cubit = TasksCubit(
      watchTasks: WatchTasks(repository),
      toggleTaskDone: toggle,
      deleteTaskUseCase: DeleteTask(
        repository: repository,
        reminderScheduler: scheduler,
      ),
      createTask: CreateTask(
        repository: repository,
        reminderScheduler: scheduler,
      ),
      groupTasksByDate: const GroupTasksByDate(),
      now: () => now,
    );
    final Task task = await add();

    final List<ToggleOutcome> outcomes = await Future.wait(
      <Future<ToggleOutcome>>[cubit.toggleDone(task), cubit.toggleDone(task)],
    );

    expect(outcomes, <ToggleOutcome>[
      ToggleOutcome.completed,
      ToggleOutcome.ignored,
    ]);
    expect(await all(), hasLength(2));
    await cubit.close();
  });

  test('quick add keeps the lines it could not save', () async {
    final TasksCubit cubit = TasksCubit(
      watchTasks: WatchTasks(repository),
      toggleTaskDone: toggle,
      deleteTaskUseCase: DeleteTask(
        repository: repository,
        reminderScheduler: scheduler,
      ),
      createTask: CreateTask(
        repository: repository,
        reminderScheduler: scheduler,
      ),
      groupTasksByDate: const GroupTasksByDate(),
      now: () => now,
    );

    final QuickAddResult r = await cubit.quickAdd('Milk\nBread today 08:00');

    expect(r.created, 1);
    expect(r.rest, 'Bread today 08:00');
    await cubit.close();
  });
}
