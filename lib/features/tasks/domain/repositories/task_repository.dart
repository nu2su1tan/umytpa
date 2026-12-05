import '../../../../core/error/result.dart';
import '../entities/focus_session.dart';
import '../entities/task.dart';

abstract interface class TaskRepository {
  Stream<List<FocusSession>> watchFocusSessions();

  Future<Result<void>> addFocusSession(FocusSession session);

  Stream<List<Task>> watchAll();

  /// Every task, once. For decisions that need the list as it is now.
  Future<Result<List<Task>>> getAll();

  Future<Result<Task>> getById(int id);

  Future<Result<Task>> create(NewTask task);

  Future<Result<Task>> update(Task task);

  Future<Result<void>> delete(int id);

  Future<Result<Task>> setDone({
    required int id,
    required bool isDone,
    DateTime? now,
  });
}
