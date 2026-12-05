import 'package:flutter_test/flutter_test.dart';
import 'package:umytpa/features/tasks/domain/entities/repeat_rule.dart';
import 'package:umytpa/features/tasks/domain/entities/task_category.dart';
import 'package:umytpa/features/tasks/domain/usecases/parse_smart_input.dart';

void main() {
  // Saturday.
  final DateTime now = DateTime(2026, 12, 5, 11);
  SmartInput parse(String text) => SmartInputParser.parse(text, now: now);

  group('Kazakh', () {
    test('the example from the hint', () {
      final SmartInput r = parse('Зертханалық жұмыс ертең 18:00 #оқу');
      expect(r.title, 'Зертханалық жұмыс');
      expect(r.date, DateTime(2026, 12, 6));
      expect(r.hour, 18);
      expect(r.category, TaskCategory.study);
    });

    test('"in 20 minutes" from the quick-add hint', () {
      final SmartInput r = parse('Анаға 20 минуттан кейін қоңырау шал');
      expect(r.title, 'Анаға қоңырау шал');
      expect(r.hour, 11);
      expect(r.minute, 20);
    });

    test('weekday, repeat and reminder', () {
      final SmartInput r = parse('Спорт әр жұма сағат 19:00-де 15 минут бұрын');
      expect(r.title, 'Спорт');
      expect(r.repeat, RepeatRule.weekly);
      expect(r.date, DateTime(2026, 12, 11));
      expect(r.hour, 19);
      expect(r.remindBefore, const Duration(minutes: 15));
    });
  });

  group('time of day', () {
    for (final (String text, int hour) in <(String, int)>[
      ('Ужин в 7 вечера', 19),
      ('Звонок в 2 дня', 14),
      ('Бег в 7 утра', 7),
      ('Поезд в 11 ночи', 23),
      ('Ужин вечером в 7', 19),
      ('Ужин 8 вечера', 20),
      ('Встреча в 15:30', 15),
    ]) {
      test(text, () => expect(parse(text).hour, hour));
    }
  });

  test('"каждую пятницу" repeats weekly from the coming Friday', () {
    final SmartInput r = parse('Отчёт каждую пятницу');
    expect(r.title, 'Отчёт');
    expect(r.repeat, RepeatRule.weekly);
    expect(r.date, DateTime(2026, 12, 11));
  });

  test('"sun" and "sat" are words unless they follow "on"', () {
    expect(parse('Buy sun cream').date, isNull);
    expect(parse('I sat there').date, isNull);
    expect(parse('Hike on sun').date, DateTime(2026, 12, 6));
  });
}
