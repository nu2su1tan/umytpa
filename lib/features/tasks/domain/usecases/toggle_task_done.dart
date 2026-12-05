import '../../../../core/error/failure.dart';
import '../../../../core/error/result.dart';
import '../../../../core/utils/date_time_utils.dart';
import '../../../reminders/domain/reminder_scheduler.dart';
import '../entities/subtask.dart';
import '../entities/task.dart';
import '../repositories/task_repository.dart';
import 'should_schedule_reminder.dart';

class ToggleTaskDone {
  const ToggleTaskDone({
    required this.repository,
    required this.reminderScheduler,
  });

  /// Failure message for ticking a repeat that is not due yet.
  static const String repeatNotDueMessage = 'This repeat is not due yet';

  final TaskRepository repository;
  final ReminderScheduler reminderScheduler;

  Future<Result<Task>> call({
    required int id,
    required bool isDone,
    required DateTime now,
  }) async {
    final Result<Task> found = await repository.getById(id);
    if (found is! Success<Task>) {
      return found;
    }
    final Task before = found.value;
    // A double tap, a stale screen or an old notification asks for what is
    // already true. Doing it again would create the next repeat twice.
    if (before.isDone == isDone) {
      return found;
    }

    List<Task> all = const <Task>[];
    if (before.repeat.repeats) {
      final Result<List<Task>> listed = await repository.getAll();
      if (listed case Err<List<Task>>(:final failure)) {
        return Err<Task>(failure);
      }
      all = (listed as Success<List<Task>>).value;
      if (isDone && _isAhead(before, all, now: now)) {
        return const Err<Task>(ValidationFailure(repeatNotDueMessage));
      }
      if (!isDone) {
        await _dropSpawnedNext(before, all, now: now);
      }
    }

    final Result<Task> updated = await repository.setDone(
      id: id,
      isDone: isDone,
      now: now,
    );

    return updated.flatMap((Task task) async {
      if (task.isDone) {
        await reminderScheduler.cancel(task.id);
        if (task.repeat.repeats &&
            !all.any((Task t) => _follows(t, task, now: now))) {
          await _spawnNext(task, now: now);
        }
      } else if (shouldScheduleNotifications(task, now: now)) {
        await reminderScheduler.schedule(task);
      }
      return Success<Task>(task);
    });
  }

  /// Whether [task] is a future repeat while the one before it, itself due
  /// today or later, is already done. Without this limit every tick creates a
  /// new copy that can be ticked at once, endlessly.
  static bool _isAhead(Task task, List<Task> all, {required DateTime now}) {
    if (task.dueAt.isBefore(DateTimeUtils.startOfTomorrow(now))) {
      return false;
    }
    final DateTime today = DateTimeUtils.startOfDay(now);
    return all.any(
      (Task previous) =>
          previous.isDone &&
          !previous.dueAt.isBefore(today) &&
          _follows(task, previous, now: now),
    );
  }

  /// Whether [next] is the repeat created by completing [previous]. Tasks
  /// saved by older versions carry no link, so they are matched by content.
  static bool _follows(Task next, Task previous, {required DateTime now}) {
    if (next.id == previous.id) {
      return false;
    }
    if (next.spawnedFrom != null) {
      return next.spawnedFrom == previous.id;
    }
    return _looksLikeNext(next, previous, now: now);
  }

  static bool _looksLikeNext(
    Task next,
    Task previous, {
    required DateTime now,
  }) {
    return next.title == previous.title &&
        next.category == previous.category &&
        next.repeat == previous.repeat &&
        next.dueAt ==
            previous.repeat.nextAfter(
              previous.dueAt,
              now: previous.completedAt ?? now,
            );
  }

  /// A repeating task comes back with the next due date and a fresh checklist.
  Future<void> _spawnNext(Task done, {required DateTime now}) async {
    final Result<Task> created = await repository.create(
      NewTask(
        title: done.title,
        dueAt: done.repeat.nextAfter(done.dueAt, now: now),
        category: done.category,
        remindBefore: done.remindBefore,
        repeat: done.repeat,
        subtasks: done.subtasks
            .map((Subtask s) => s.copyWith(isDone: false))
            .toList(growable: false),
        spawnedFrom: done.id,
      ),
    );
    if (created case Success<Task>(:final value)) {
      if (shouldScheduleNotifications(value, now: now)) {
        await reminderScheduler.schedule(value);
      }
    }
  }

  /// Un-ticking a repeating task (a mis-tap) must not leave the next
  /// occurrence it created behind as a duplicate. A repeat the user has since
  /// changed or worked on is theirs and stays.
  Future<void> _dropSpawnedNext(
    Task task,
    List<Task> all, {
    required DateTime now,
  }) async {
    for (final Task other in all) {
      if (!other.isDone &&
          other.subtasksDone == 0 &&
          _follows(other, task, now: now) &&
          _looksLikeNext(other, task, now: now)) {
        await reminderScheduler.cancel(other.id);
        await repository.delete(other.id);
        return;
      }
    }
  }
}
