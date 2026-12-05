import 'dart:async';

import 'package:drift/drift.dart' show DatabaseConnection;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:umytpa/core/copy/profile_controller.dart';
import 'package:umytpa/core/di/injection.dart';
import 'package:umytpa/core/error/result.dart';
import 'package:umytpa/core/l10n/locale_controller.dart';
import 'package:umytpa/core/theme/app_theme.dart';
import 'package:umytpa/core/ui/language_sheet.dart';
import 'package:umytpa/core/ui/profile_sheet.dart';
import 'package:umytpa/features/reminders/domain/reminder_scheduler.dart';
import 'package:umytpa/features/reminders/domain/usecases/reschedule_all_reminders.dart';
import 'package:umytpa/features/tasks/data/datasources/app_database.dart';
import 'package:umytpa/features/tasks/data/repositories/task_repository_impl.dart';
import 'package:umytpa/features/tasks/domain/entities/task.dart';
import 'package:umytpa/features/tasks/domain/repositories/task_repository.dart';
import 'package:umytpa/features/tasks/domain/usecases/create_task.dart';
import 'package:umytpa/features/tasks/domain/usecases/delete_task.dart';
import 'package:umytpa/features/tasks/domain/usecases/group_tasks_by_date.dart';
import 'package:umytpa/features/tasks/domain/usecases/toggle_task_done.dart';
import 'package:umytpa/features/tasks/domain/usecases/update_task.dart';
import 'package:umytpa/features/tasks/domain/usecases/watch_tasks.dart';
import 'package:umytpa/features/tasks/presentation/pages/tasks_page.dart';
import 'package:umytpa/features/week_counter/services/holiday_api.dart';
import 'package:umytpa/features/week_counter/services/holiday_repository.dart';
import 'package:umytpa/features/week_counter/services/local_store.dart';
import 'package:umytpa/features/week_counter/services/settings_repository.dart';
import 'package:umytpa/features/week_counter/services/widget_sync.dart';
import 'package:umytpa/features/week_counter/state/app_controller.dart';
import 'package:umytpa/features/week_counter/ui/kit/buttons.dart';
import 'package:umytpa/features/week_counter/ui/kit/controls.dart';
import 'package:umytpa/features/week_counter/ui/screens/home_screen.dart';
import 'package:umytpa/features/week_counter/ui/screens/onboarding_screen.dart';
import 'package:umytpa/l10n/app_localizations.dart';

import 'support/fake_scheduler.dart';

/// Walks through the whole app pressing its buttons, on a phone-sized screen
/// with a real (in-memory) database. Any exception or layout overflow fails.
void main() {
  setUpAll(() async {
    // A tap that misses its button is a failure, not a warning.
    WidgetController.hitTestWarningShouldBeFatal = true;
    await initializeDateFormatting('en');
    await initializeDateFormatting('ru');
    await initializeDateFormatting('kk');
  });

  final AppLocalizations en = AppLocalizationsEn();
  late AppDatabase database;
  late TaskRepository repository;

  /// Wires the app inside the test's own zone: a future completed outside it
  /// would never wake its listeners during pump().
  Future<void> boot() async {
    await getIt.reset();
    SharedPreferences.setMockInitialValues(<String, Object>{
      'profile_asked': true,
      'app_language': 'en',
    });
    database = AppDatabase(
      DatabaseConnection(
        NativeDatabase.memory(),
        closeStreamsSynchronously: true,
      ),
    );
    repository = TaskRepositoryImpl(database.tasksDao);
    final FakeScheduler scheduler = FakeScheduler();
    getIt
      ..registerSingleton<LocaleController>(await LocaleController.load())
      ..registerSingleton<ProfileController>(await ProfileController.load())
      ..registerSingleton<AppDatabase>(database)
      ..registerSingleton<TaskRepository>(repository)
      ..registerSingleton<ReminderScheduler>(scheduler)
      ..registerSingleton<WatchTasks>(WatchTasks(repository))
      ..registerSingleton<GroupTasksByDate>(const GroupTasksByDate())
      ..registerSingleton<CreateTask>(
        CreateTask(repository: repository, reminderScheduler: scheduler),
      )
      ..registerSingleton<UpdateTask>(
        UpdateTask(repository: repository, reminderScheduler: scheduler),
      )
      ..registerSingleton<DeleteTask>(
        DeleteTask(repository: repository, reminderScheduler: scheduler),
      )
      ..registerSingleton<ToggleTaskDone>(
        ToggleTaskDone(repository: repository, reminderScheduler: scheduler),
      )
      ..registerSingleton<RescheduleAllReminders>(
        RescheduleAllReminders(
          repository: repository,
          reminderScheduler: scheduler,
        ),
      );
  }

  // After a failed test the tree is still listening and close() never ends.
  tearDown(
    () =>
        database.close().timeout(const Duration(seconds: 2), onTimeout: () {}),
  );

  void phone(WidgetTester tester, [Size size = const Size(390, 844)]) {
    tester.view.devicePixelRatio = 3;
    tester.view.physicalSize = size * 3;
    addTearDown(tester.view.reset);
  }

  // The orb animates for ever, so pumpAndSettle would never return.
  Future<void> settle(WidgetTester tester) async {
    for (int i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  Widget app(Widget home) {
    final LocaleController locale = getIt<LocaleController>();
    return ListenableBuilder(
      listenable: locale,
      builder: (BuildContext context, Widget? _) => MaterialApp(
        theme: AppTheme.light,
        locale: locale.locale,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        builder: (BuildContext context, Widget? child) =>
            ProfileScope(controller: getIt<ProfileController>(), child: child!),
        home: home,
      ),
    );
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 5));
  }

  /// Lists build only what is near the screen: scrolls until [finder] exists.
  Future<void> findByScrolling(WidgetTester tester, Finder finder) async {
    final Finder lists = find.byWidgetPredicate(
      (Widget w) => w is Scrollable && w.axisDirection == AxisDirection.down,
    );
    for (final double dy in <double>[250, -250]) {
      for (int i = 0; i < 12 && finder.evaluate().isEmpty; i++) {
        if (lists.evaluate().isEmpty) {
          return;
        }
        await tester.drag(lists.last, Offset(0, dy), warnIfMissed: false);
        await settle(tester);
      }
    }
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    if (finder.evaluate().isEmpty) {
      await findByScrolling(tester, finder);
    }
    expect(finder, findsWidgets, reason: 'nothing to tap: $finder');
    // Scroll only when needed, and to the middle: headers cover the top.
    if (finder.first.hitTestable().evaluate().isEmpty) {
      await Scrollable.ensureVisible(finder.evaluate().first, alignment: 0.5);
      await settle(tester);
    }
    await tester.tap(finder.first);
    await settle(tester);
  }

  /// Chip rows build only what is on screen: swipes them until [label] is.
  Future<void> reveal(WidgetTester tester, String label) async {
    final Finder rows = find.byWidgetPredicate(
      (Widget w) => w is ListView && w.scrollDirection == Axis.horizontal,
    );
    for (final double dx in <double>[-200, 200]) {
      for (int i = 0; i < 5 && find.text(label).evaluate().isEmpty; i++) {
        for (int r = 0; r < rows.evaluate().length; r++) {
          if (rows.at(r).hitTestable().evaluate().isNotEmpty) {
            await tester.drag(rows.at(r), Offset(dx, 0));
            await settle(tester);
          }
        }
      }
    }
    expect(find.text(label), findsWidgets, reason: 'no chip "$label"');
  }

  Future<List<Task>> saved(WidgetTester tester) async {
    List<Task>? tasks;
    unawaited(
      repository.getAll().then(
        (Result<List<Task>> r) => tasks = (r as Success<List<Task>>).value,
      ),
    );
    await settle(tester);
    return tasks!;
  }

  Finder check(String label) => find.byWidgetPredicate(
    (Widget w) => w is Semantics && w.properties.label == label,
  );

  Future<void> quickAdd(WidgetTester tester, String text) async {
    await tester.enterText(find.byType(TextField).first, text);
    await settle(tester);
    await tap(tester, find.byIcon(Icons.arrow_upward_rounded));
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(tester);
  }

  testWidgets('tracker: add, repeat, tick, delete, undo, duplicate, filter', (
    WidgetTester tester,
  ) async {
    phone(tester);
    await boot();
    await tester.pumpWidget(app(const TasksPage()));
    await settle(tester);

    await quickAdd(tester, 'Gym daily today 23:59 #personal');
    expect(await saved(tester), hasLength(1));

    await tap(tester, check(en.markDone));
    expect(find.textContaining('Next repeat'), findsOneWidget);
    expect(await saved(tester), hasLength(2));

    // The reported bug: ticking the copy must not make another copy.
    await tap(tester, check(en.markDone));
    expect(find.textContaining('scheduled for'), findsOneWidget);
    expect(await saved(tester), hasLength(2));

    await tap(tester, check(en.markNotDone));
    expect(await saved(tester), hasLength(1));

    await tester.drag(find.byType(Dismissible).first, const Offset(-350, 0));
    await settle(tester);
    expect(await saved(tester), isEmpty);
    await tap(tester, find.text(en.undo));
    expect(await saved(tester), hasLength(1));

    await tester.drag(find.byType(Dismissible).first, const Offset(350, 0));
    await settle(tester);
    expect(await saved(tester), hasLength(2));

    for (final String filter in <String>[
      en.categoryStudy,
      en.categoryWork,
      en.categoryPersonal,
      en.categoryOther,
      en.filterAll,
    ]) {
      await reveal(tester, filter);
      await tap(tester, find.text(filter));
    }
    await close(tester);
  });

  testWidgets('tracker: the form, with every control', (
    WidgetTester tester,
  ) async {
    phone(tester);
    await boot();
    await tester.pumpWidget(app(const TasksPage()));
    await settle(tester);

    await tap(tester, find.bySemanticsLabel(en.addTask));
    final Finder title = find.widgetWithText(TextField, en.smartHint);
    await tester.enterText(title, 'Report tomorrow 18:00');
    await settle(tester);
    await tap(tester, find.textContaining(en.smartApply('')));
    await tester.enterText(
      find.widgetWithText(TextField, en.subtaskHint),
      'Draft',
    );
    // Saved without pressing Enter on the step.
    await tap(tester, find.widgetWithText(FilledButton, en.save));
    List<Task> tasks = await saved(tester);
    expect(tasks.single.subtasks.single.title, 'Draft');

    await tap(tester, find.text(tasks.single.title));
    for (final String label in <String>[
      en.categoryWork,
      en.reminderPreset5m,
      en.reminderPreset30m,
      en.repeatDaily,
      en.repeatWeekly,
    ]) {
      await reveal(tester, label);
      await tap(tester, find.text(label).last);
    }
    await reveal(tester, en.reminderCustom);
    await tap(tester, find.text(en.reminderCustom).last);
    await tester.enterText(find.byType(TextField).last, '45');
    await tap(tester, find.text(en.customReminderApply));
    await tap(tester, find.byIcon(Icons.calendar_today_outlined));
    await tap(tester, find.text('OK'));
    await tap(tester, find.byIcon(Icons.schedule));
    await tap(tester, find.text('OK'));
    await tap(tester, find.byIcon(Icons.radio_button_unchecked_rounded));
    await tap(tester, find.widgetWithText(FilledButton, en.saveChanges));
    tasks = await saved(tester);
    expect(tasks.single.remindBefore, const Duration(minutes: 45));
    expect(tasks.single.subtasksDone, 1);

    // Swiping away unsaved changes asks first.
    await tap(tester, find.text(tasks.single.title));
    await reveal(tester, en.categoryOther);
    await tap(tester, find.text(en.categoryOther).last);
    final Rect sheet = tester.getRect(find.byType(BottomSheet));
    await tester.flingFrom(
      Offset(sheet.center.dx, sheet.top + 8),
      const Offset(0, 500),
      1500,
    );
    await settle(tester);
    expect(find.text(en.discardTitle), findsOneWidget);
    await tap(tester, find.text(en.keepEditing));
    expect(find.byType(BottomSheet), findsOneWidget);
    await tap(tester, find.text(en.delete));
    expect(await saved(tester), isEmpty);
    await close(tester);
  });

  testWidgets('tracker: focus, statistics, profile and language', (
    WidgetTester tester,
  ) async {
    phone(tester);
    await boot();
    await tester.pumpWidget(app(const TasksPage()));
    await settle(tester);
    await quickAdd(tester, 'Read today 23:59');

    await tap(tester, find.byIcon(Icons.timer_outlined));
    for (final int m in <int>[15, 45, 60, 25]) {
      await tap(tester, find.text(en.focusMinutesOption(m)));
    }
    await tap(tester, find.text(en.focusStart));
    await tap(tester, find.text(en.focusStop));
    await tap(tester, find.widgetWithText(TextButton, en.focusClose));

    await tap(tester, find.text(en.statsOpen));
    await tester.drag(
      find.byType(CustomScrollView).last,
      const Offset(0, -900),
    );
    await settle(tester);
    await tap(tester, find.bySemanticsLabel(en.back));

    await tap(tester, find.byType(ProfileButton));
    await tester.enterText(
      find.widgetWithText(TextField, en.profileNameLabel),
      'Aru',
    );
    await tap(tester, find.text(en.toneCoach));
    await tap(tester, find.text(en.toneCalm));
    await tap(tester, find.bySemanticsLabel('Close'));
    // Closed with the cross: the name is kept all the same.
    expect(getIt<ProfileController>().name, 'Aru');

    for (final String language in <String>[
      en.languageRussian,
      en.languageKazakh,
    ]) {
      await tap(tester, find.byType(LanguageButton));
      await tap(
        tester,
        find
            .byIcon(Icons.language_rounded)
            .at(language == en.languageRussian ? 1 : 2),
      );
      expect(find.byType(BottomSheet), findsNothing);
    }
    await tap(tester, find.byType(LanguageButton));
    await tap(tester, find.byIcon(Icons.language_rounded).first);
    await close(tester);
  });

  Future<AppController> week() async {
    final InMemoryLocalStore store = InMemoryLocalStore();
    final MockClient client = MockClient((http.Request request) async {
      if (request.url.path.endsWith('AvailableCountries')) {
        return http.Response(
          '[{"countryCode":"KZ","name":"Kazakhstan"},'
          '{"countryCode":"US","name":"United States"}]',
          200,
        );
      }
      return http.Response('[]', 200);
    });
    final AppController controller = AppController(
      settingsRepository: SettingsRepository(store),
      holidayRepository: HolidayRepository(store, NagerDateApi(client: client)),
      widgetSync: NoopWidgetSync(),
      deviceLocales: () => const <Locale>[Locale('en', 'US')],
    );
    await controller.init();
    return controller;
  }

  testWidgets('week: countdown, settings, country and vacation', (
    WidgetTester tester,
  ) async {
    phone(tester);
    await boot();
    final AppController controller = await week();
    await tester.pumpWidget(app(HomeScreen(controller: controller)));
    await settle(tester);

    await tap(tester, find.bySemanticsLabel(en.scheduleTitle));
    for (int day = 0; day < 2; day++) {
      final String name = <String>['Saturday', 'Sunday'][day];
      await tap(tester, find.bySemanticsLabel(name));
      await tap(tester, find.bySemanticsLabel(name));
    }
    await tap(
      tester,
      find.byWidgetPredicate(
        (Widget w) => w is ValuePill && w.semanticLabel == en.weekStarts,
      ),
    );
    await tap(tester, find.text(en.done));
    await tap(
      tester,
      find.byWidgetPredicate(
        (Widget w) => w is AppToggle && w.label == en.perDayHours,
      ),
    );
    await tap(
      tester,
      find.byWidgetPredicate(
        (Widget w) => w is ValuePill && w.semanticLabel == 'Monday',
      ),
    );
    await tap(tester, find.text(en.done));
    await tap(
      tester,
      find.byWidgetPredicate(
        (Widget w) => w is AppToggle && w.label == en.perDayHours,
      ),
    );

    await tap(tester, find.text(en.holidaysShort));
    await tap(tester, find.text('Kazakhstan'));
    expect(controller.settings.countryCode, 'KZ');

    await tap(tester, find.text(en.vacationTitle));
    await tap(tester, find.text(en.vacationWeeks(1)));
    await tap(tester, find.text(en.vacationFromTomorrow));
    await tap(tester, find.text(en.vacationGo(en.durationDays(7))));
    expect(controller.vacation, isNotNull);
    await tap(tester, find.text(en.vacationTitle));
    await tap(tester, find.text(en.vacationCancel));
    expect(controller.vacation, isNull);

    await tap(
      tester,
      find.byWidgetPredicate(
        (Widget w) => w is AppToggle && w.label == en.confetti,
      ),
    );
    // Back up to the header.
    await findByScrolling(tester, find.bySemanticsLabel(en.back));
    await tap(tester, find.bySemanticsLabel(en.back));
    await close(tester);
    controller.dispose();
  });

  testWidgets('week: onboarding to the end', (WidgetTester tester) async {
    phone(tester);
    await boot();
    final AppController controller = await week();
    await tester.pumpWidget(app(OnboardingFlow(controller: controller)));
    await settle(tester);

    await tap(tester, find.text(en.onbStart));
    await tap(tester, find.text(en.onbCustom));
    await tap(tester, find.text(en.onbFiveDay));
    await tap(tester, find.text(en.onbNext).last);
    await tap(tester, find.text(en.onbNext).last);
    await tap(tester, find.text(en.onbNotNow).last);

    expect(controller.prefs.onboarded, isTrue);
    await close(tester);
    controller.dispose();
  });

  for (final String language in <String>['en', 'ru', 'kk']) {
    testWidgets('small phone, $language: main screens lay out', (
      WidgetTester tester,
    ) async {
      phone(tester, const Size(360, 640));
      await boot();
      await getIt<LocaleController>().setLocale(Locale(language));
      await tester.pumpWidget(app(const TasksPage()));
      await settle(tester);
      await quickAdd(
        tester,
        'A rather long task title that has to wrap onto several lines daily today 23:59',
      );
      await tap(
        tester,
        find.bySemanticsLabel(lookupAppLocalizations(Locale(language)).addTask),
      );
      expect(find.byType(BottomSheet), findsOneWidget);
      await close(tester);
    });
  }

  for (final String language in <String>['en', 'ru', 'kk']) {
    final AppLocalizations l = lookupAppLocalizations(Locale(language));

    testWidgets('small phone, $language: every tracker screen', (
      WidgetTester tester,
    ) async {
      phone(tester, const Size(360, 640));
      await boot();
      await getIt<LocaleController>().setLocale(Locale(language));
      await tester.pumpWidget(app(const TasksPage()));
      await settle(tester);
      await quickAdd(tester, 'Read today 23:59');

      await tap(tester, find.byIcon(Icons.timer_outlined));
      await tap(tester, find.text(l.focusStart));
      await tap(tester, find.text(l.focusStop));
      await tap(tester, find.widgetWithText(TextButton, l.focusClose));

      await tap(tester, find.text(l.statsOpen));
      await findByScrolling(tester, find.text('never'));
      await findByScrolling(tester, find.bySemanticsLabel(l.back));
      await tap(tester, find.bySemanticsLabel(l.back));

      await tap(tester, find.byType(ProfileButton));
      await tap(tester, find.text(l.toneCoach));
      Navigator.of(tester.element(find.byType(BottomSheet))).pop();
      await settle(tester);

      await tap(tester, find.text('Read'));
      await tap(tester, find.byIcon(Icons.calendar_today_outlined));
      Navigator.of(tester.element(find.byType(DatePickerDialog))).pop();
      await settle(tester);
      await tester.enterText(
        find.widgetWithText(TextField, 'Read').last,
        'Changed',
      );
      await settle(tester);
      unawaited(
        Navigator.of(tester.element(find.byType(BottomSheet))).maybePop(),
      );
      await settle(tester);
      await tap(tester, find.text(l.discard));
      await close(tester);
    });

    testWidgets('small phone, $language: every week screen', (
      WidgetTester tester,
    ) async {
      phone(tester, const Size(360, 640));
      await boot();
      await getIt<LocaleController>().setLocale(Locale(language));
      final AppController controller = await week();
      await tester.pumpWidget(app(OnboardingFlow(controller: controller)));
      await settle(tester);
      await tap(tester, find.text(l.onbStart));
      await tap(tester, find.text(l.onbFiveDay));
      await tap(tester, find.text(l.onbNext).last);
      await tap(tester, find.text(l.onbNext).last);
      await tap(tester, find.text(l.onbNotNow).last);

      await tester.pumpWidget(app(HomeScreen(controller: controller)));
      await settle(tester);
      await tap(tester, find.bySemanticsLabel(l.scheduleTitle));
      await tap(tester, find.text(l.vacationTitle));
      await tap(tester, find.text(l.vacationWeeks(2)));
      await tap(tester, find.text(l.vacationFromTomorrow));
      await tap(tester, find.text(l.vacationGo(l.durationDays(14))));
      await findByScrolling(tester, find.text('never'));
      await close(tester);
      controller.dispose();
    });
  }
}
