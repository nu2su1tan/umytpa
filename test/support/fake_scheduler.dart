import 'package:umytpa/core/error/result.dart';
import 'package:umytpa/features/reminders/domain/reminder_permission_status.dart';
import 'package:umytpa/features/reminders/domain/reminder_scheduler.dart';
import 'package:umytpa/features/tasks/domain/entities/task.dart';

/// A scheduler that grants every permission and records what it was asked.
class FakeScheduler implements ReminderScheduler {
  final Set<int> scheduled = <int>{};

  @override
  Future<Result<void>> schedule(Task task) async {
    scheduled.add(task.id);
    return const Success<void>(null);
  }

  @override
  Future<Result<void>> cancel(int taskId) async {
    scheduled.remove(taskId);
    return const Success<void>(null);
  }

  @override
  Future<Result<void>> rescheduleAll(List<Task> tasks) async =>
      const Success<void>(null);

  @override
  Future<ReminderPermissionStatus> checkPermission() async =>
      ReminderPermissionStatus.granted;

  @override
  Future<ReminderPermissionStatus> checkNotificationsPermission() async =>
      ReminderPermissionStatus.granted;

  @override
  Future<ReminderPermissionStatus> requestNotificationsPermission() async =>
      ReminderPermissionStatus.granted;

  @override
  Future<ReminderPermissionStatus> checkExactAlarmsPermission() async =>
      ReminderPermissionStatus.granted;

  @override
  Future<ReminderPermissionStatus> requestExactAlarmsPermission() async =>
      ReminderPermissionStatus.granted;

  @override
  Future<ReminderPermissionStatus> checkFullScreenIntentPermission() async =>
      ReminderPermissionStatus.granted;

  @override
  Future<ReminderPermissionStatus> requestFullScreenIntentPermission() async =>
      ReminderPermissionStatus.granted;

  @override
  Future<void> scheduleFocusEnd({
    required DateTime at,
    required String title,
    required String body,
  }) async {}

  @override
  Future<void> cancelFocusEnd() async {}

  @override
  Future<void> openSystemSettings() async {}
}
