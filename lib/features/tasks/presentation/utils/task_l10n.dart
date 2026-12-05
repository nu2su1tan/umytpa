import 'package:intl/intl.dart';

import '../../../../core/utils/time_format.dart';

import '../../../../core/utils/date_time_utils.dart';
import '../../../../l10n/app_localizations.dart';
import '../../domain/entities/reminder_preset.dart';
import '../../domain/entities/repeat_rule.dart';
import '../../domain/entities/task_category.dart';
import '../../domain/entities/task_section.dart';
import '../../domain/usecases/parse_smart_input.dart';
import '../../domain/usecases/quick_times.dart';
import '../../domain/validation/task_input_validator.dart';

/// Translations of the tracker's domain values. The domain keeps its English
/// labels; the UI shows these.
// Building a DateFormat parses its pattern; the list asks for the same two
// formats once per row on every rebuild, so keep them.
final Map<String, DateFormat> _hmCache = <String, DateFormat>{};
final Map<String, DateFormat> _dayMonthCache = <String, DateFormat>{};

DateFormat _hm(String locale) =>
    _hmCache.putIfAbsent(locale, () => timeFormatFor(locale));

DateFormat _dayMonth(String locale) =>
    _dayMonthCache.putIfAbsent(locale, () => DateFormat('d MMM', locale));

extension TaskL10n on AppLocalizations {
  /// "tomorrow · 18:00 · Study · 15 min before": what the text was understood as.
  String smartSummary(SmartInput smart, {required DateTime now}) {
    final List<String> parts = <String>[];
    final DateTime? d = smart.date;
    if (d != null) {
      if (DateTimeUtils.isSameCalendarDay(d, now)) {
        parts.add(dateToday);
      } else if (DateTimeUtils.isSameCalendarDay(
        d,
        DateTimeUtils.startOfTomorrow(now),
      )) {
        parts.add(dateTomorrow);
      } else {
        parts.add(DateFormat('EEE, d MMM', localeName).format(d));
      }
    }
    if (smart.hasTime) {
      parts.add(
        _hm(
          localeName,
        ).format(DateTime(2000, 1, 1, smart.hour ?? 0, smart.minute ?? 0)),
      );
    }
    if (smart.category != null) {
      parts.add(categoryLabel(smart.category!));
    }
    if (smart.repeat != null) {
      parts.add(repeatName(smart.repeat!));
    }
    final Duration? before = smart.remindBefore;
    if (before != null) {
      final ReminderPreset preset = ReminderPreset.fromDuration(before);
      parts.add(
        '🔔 ${preset == ReminderPreset.custom ? (reminderBefore(before) ?? reminderCustom) : presetLabel(preset)}',
      );
    }
    return parts.join(' · ');
  }

  String quickTimeLabel(QuickTimeKind kind) => switch (kind) {
    QuickTimeKind.inOneHour => quickInHour,
    QuickTimeKind.tonight => quickTonight,
    QuickTimeKind.tomorrowMorning => quickTomorrowMorning,
  };

  String categoryLabel(TaskCategory category) => switch (category) {
    TaskCategory.study => categoryStudy,
    TaskCategory.work => categoryWork,
    TaskCategory.personal => categoryPersonal,
    TaskCategory.other => categoryOther,
  };

  String sectionTitle(TaskSectionKind kind) => switch (kind) {
    TaskSectionKind.overdue => sectionOverdue,
    TaskSectionKind.today => sectionToday,
    TaskSectionKind.tomorrow => sectionTomorrow,
    TaskSectionKind.later => sectionLater,
    TaskSectionKind.completed => sectionCompleted,
  };

  String presetLabel(ReminderPreset preset) => switch (preset) {
    ReminderPreset.none => reminderPresetNone,
    ReminderPreset.fiveMinutes => reminderPreset5m,
    ReminderPreset.thirtyMinutes => reminderPreset30m,
    ReminderPreset.oneHour => reminderPreset1h,
    ReminderPreset.oneDay => reminderPreset1d,
    ReminderPreset.custom => reminderCustom,
  };

  String repeatName(RepeatRule rule) => switch (rule) {
    RepeatRule.none => repeatNone,
    RepeatRule.daily => repeatDaily,
    RepeatRule.weekdays => repeatWeekdays,
    RepeatRule.weekly => repeatWeekly,
  };

  String greeting(DateTime now) {
    if (now.hour < 12) {
      return greetingMorning;
    }
    if (now.hour < 17) {
      return greetingAfternoon;
    }
    return greetingEvening;
  }

  /// "1h before", "за 30 мин"…; `null` when there is no reminder.
  String? reminderBefore(Duration? remindBefore) {
    if (remindBefore == null) {
      return null;
    }
    final int minutes = remindBefore.inMinutes;
    if (minutes > 0 && minutes % 1440 == 0) {
      return reminderBeforeDays(minutes ~/ 1440);
    }
    if (minutes > 0 && minutes % 60 == 0) {
      return reminderBeforeHours(minutes ~/ 60);
    }
    return reminderBeforeMinutes(minutes);
  }

  /// Like [dueLabel], but names today too: "Today, 19:00".
  String dayAndTime(DateTime at, {required DateTime now}) {
    return DateTimeUtils.isSameCalendarDay(at, now)
        ? dueOnDate(dateToday, _hm(localeName).format(at))
        : dueLabel(at, now: now);
  }

  String dueLabel(DateTime dueAt, {required DateTime now}) {
    final DateTime local = dueAt.toLocal();
    final String time = _hm(localeName).format(local);

    if (DateTimeUtils.isSameCalendarDay(local, now)) {
      return time;
    }
    final DateTime yesterday = DateTime(now.year, now.month, now.day - 1);
    if (DateTimeUtils.isSameCalendarDay(local, yesterday)) {
      return dueYesterday(time);
    }
    if (DateTimeUtils.isSameCalendarDay(
      local,
      DateTimeUtils.startOfTomorrow(now),
    )) {
      return dueTomorrow(time);
    }
    return dueOnDate(_dayMonth(localeName).format(local), time);
  }

  /// Translates a message produced by the domain (validation, use cases).
  /// Anything else is technical (database, missing row, a raw exception), so
  /// the user gets the generic localized error instead of English internals.
  String domainMessage(String message) {
    if (message == TaskInputValidator.titleRequiredMessage) {
      return errTitleRequired;
    }
    if (message ==
        TaskInputValidator.titleTooLongMessage(
          TaskInputValidator.maxTitleLength,
        )) {
      return errTitleTooLong(TaskInputValidator.maxTitleLength);
    }
    if (message == TaskInputValidator.deadlinePastMessage) {
      return errDeadlinePast;
    }
    if (message == TaskInputValidator.reminderPassedMessage) {
      return warnReminderPassed;
    }
    if (message == 'Invalid input') {
      return errInvalidInput;
    }
    return errorTitle;
  }
}
