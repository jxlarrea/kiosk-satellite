import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/todo/todo_model.dart';

void main() {
  final now = DateTime(2026, 12, 15, 13);

  TodoItem item(
    String name, {
    String? due,
    String status = 'needs_action',
    String? uid,
  }) => parseHaTodoItem({
    'uid': uid ?? name,
    'summary': name,
    'status': status,
    'due': ?due,
  })!;

  test('an item reads its day and its time in the kiosk\'s own time', () {
    final day = item('Water the plants', due: '2026-12-15');
    expect(day.due, DateTime(2026, 12, 15));
    expect(day.at, isNull);
    final timed = item('Feed Biscuit', due: '2026-12-15T23:00:00+00:00');
    final local = DateTime.utc(2026, 12, 15, 23).toLocal();
    expect(timed.at, local);
    expect(timed.due, DateTime(local.year, local.month, local.day));
    expect(parseHaTodoItem({'summary': '', 'uid': ''}), isNull);
    expect(parseHaTodoItem({'summary': '', 'uid': 'a1'})!.summary, 'a1');
    expect(item('Done', status: 'completed').done, isTrue);
  });

  test('due dates stand against now by the calendar', () {
    expect(todoDue(item('a'), now), TodoDue.none);
    expect(todoDue(item('a', due: '2026-12-14'), now), TodoDue.overdue);
    expect(todoDue(item('a', due: '2026-12-15'), now), TodoDue.today);
    expect(todoDue(item('a', due: '2026-12-16'), now), TodoDue.tomorrow);
    expect(todoDue(item('a', due: '2026-12-19'), now), TodoDue.thisWeek);
    expect(todoDue(item('a', due: '2026-12-22'), now), TodoDue.later);
    // Due at a time today that has passed is overdue, one still ahead is
    // not.
    TodoItem at(int hour) => TodoItem(
      uid: 'x',
      summary: 'x',
      due: DateTime(2026, 12, 15),
      at: DateTime(2026, 12, 15, hour),
    );
    expect(todoDue(at(9), now), TodoDue.overdue);
    expect(todoDue(at(18), now), TodoDue.today);
    // Every day of a year against the days around it, whatever the zone.
    for (var day = 1; day <= 365; day++) {
      final from = DateTime(2027, 1, day, 9);
      for (final span in [-2, -1, 0, 1, 2, 7]) {
        expect(todoDaysBetween(from, DateTime(2027, 1, day + span, 18)), span);
      }
    }
  });

  test('open items keep Home Assistant\'s order, or go by date or name', () {
    final items = [
      item('Wash the car'),
      item('Vacuum', due: '2026-12-16'),
      item('Feed Biscuit', due: '2026-12-15T18:00:00'),
      item('Water the plants', due: '2026-12-15'),
      item('Fold the laundry', status: 'completed'),
      item('apples'),
    ];
    List<String> names(TodoSort sort) => [
      for (final i in openItems(items, sort)) i.summary,
    ];
    expect(names(TodoSort.manual), [
      'Wash the car',
      'Vacuum',
      'Feed Biscuit',
      'Water the plants',
      'apples',
    ]);
    // A time comes before the same day with none, and no date comes last
    // in the order it had.
    expect(names(TodoSort.due), [
      'Feed Biscuit',
      'Water the plants',
      'Vacuum',
      'Wash the car',
      'apples',
    ]);
    expect(names(TodoSort.name).first, 'apples');
    expect(doneItems(items).single.summary, 'Fold the laundry');
    expect(todoCounts(items, now), (open: 5, overdue: 0));
  });

  test('Today collects the overdue and the due today of every list', () {
    final items = {
      'todo.chores': [
        item('Recycling', due: '2026-12-14'),
        item('Plants', due: '2026-12-15'),
        item('Vacuum', due: '2026-12-16'),
        item('Old', due: '2026-12-01', status: 'completed'),
      ],
      'todo.leo': [
        item('Piano', due: '2026-12-15'),
        item('Tidy', due: '2026-12-19'),
      ],
    };
    final today = todayEntries(['todo.chores', 'todo.leo'], items, now);
    expect([for (final e in today.overdue) e.item.summary], ['Recycling']);
    expect([for (final e in today.today) e.item.summary], ['Plants', 'Piano']);
    expect(today.today.last.entity, 'todo.leo');
    final coming = upcomingEntries(['todo.chores', 'todo.leo'], items, now);
    expect(
      [for (final d in coming) d.day],
      [DateTime(2026, 12, 16), DateTime(2026, 12, 19)],
    );
    expect(coming.first.entries.single.item.summary, 'Vacuum');
  });

  test('Add again offers completed names that are not open again', () {
    final items = [
      item('Milk'),
      item('Butter', status: 'completed'),
      item('butter', status: 'completed', uid: 'b2'),
      item('Milk', status: 'completed', uid: 'm2'),
      item('Peanut butter', status: 'completed'),
      item('Apples', status: 'completed'),
    ];
    expect(
      [for (final i in addAgainItems(items)) i.summary],
      ['Butter', 'Peanut butter', 'Apples'],
    );
    expect(
      [for (final i in addAgainItems(items, typed: 'bu')) i.summary],
      ['Butter', 'Peanut butter'],
    );
  });

  test('lists take Settings\' choices over Home Assistant\'s', () {
    final saved = decodeTodoSources(
      '[{"entity":"todo.leo","name":"Leo","person":"person.leo","color":"1,2,3"},'
      '{"entity":"todo.gone","on":false},{"entity":"light.x"},'
      '{"entity":"todo.leo"}]',
    );
    expect([for (final s in saved) s.entity], ['todo.leo', 'todo.gone']);
    const directory = [
      TodoDirectoryEntry(entity: 'todo.groceries', name: 'Groceries', open: 9),
      TodoDirectoryEntry(
        entity: 'todo.leo',
        name: 'Leo\'s tasks',
        open: 3,
        features: 127,
      ),
      TodoDirectoryEntry(entity: 'todo.home_projects', name: ''),
    ];
    final lists = resolveTodoLists(saved, directory, {'todo.groceries'});
    expect(
      [for (final l in lists) l.entity],
      ['todo.leo', 'todo.gone', 'todo.groceries', 'todo.home_projects'],
    );
    final leo = lists.first;
    expect(leo.name, 'Leo');
    expect(leo.color, '1,2,3');
    expect(leo.person, 'person.leo');
    expect(leo.open, 3);
    expect(leo.allows(TodoFeature.move), isTrue);
    expect(leo.shown, isTrue);
    // Saved, switched off and no longer in Home Assistant.
    expect(lists[1].known, isFalse);
    expect(lists[1].shown, isFalse);
    // Hidden on this kiosk, with the palette's color for its place.
    expect(lists[2].hiddenHere, isTrue);
    expect(lists[2].shown, isFalse);
    expect(lists[2].color, isNotEmpty);
    expect(lists[3].name, 'Home projects');
    // Before Home Assistant answers the saved lists stand alone.
    final alone = resolveTodoLists(saved, null, const {});
    expect([for (final l in alone) l.entity], ['todo.leo', 'todo.gone']);
    expect(alone.first.known, isTrue);
    expect(validateTodoSources('[{"entity":"todo.a"}]'), isNull);
    expect(validateTodoSources('[{"entity":"light.a"}]'), isNotNull);
    expect(validateTodoSources('{}'), isNotNull);
    expect(
      const TodoDirectoryEntry(entity: 'todo.a', name: 'A', open: 2),
      const TodoDirectoryEntry(entity: 'todo.a', name: 'A', open: 2),
    );
    expect(
      resolveTodoLists(saved, directory, {'todo.groceries'}),
      resolveTodoLists(saved, directory, {'todo.groceries'}),
    );
  });

  test(
    'smart counts, next open item and rollover intervals match due rules',
    () {
      final items = {
        'todo.chores': [
          item('Recycling', due: '2026-12-14'),
          item('Feed Biscuit', due: '2026-12-15T18:00:00'),
          item('Plants', due: '2026-12-15'),
          item('Vacuum', due: '2026-12-16'),
        ],
        'todo.groceries': [item('Milk'), item('Eggs')],
      };
      expect(smartTodoCounts(['todo.chores', 'todo.groceries'], items, now), (
        today: 3,
        late: true,
        upcoming: 1,
      ));
      expect(nextOpenItem(items['todo.chores']!)!.summary, 'Recycling');
      expect(nextOpenItem(items['todo.groceries']!)!.summary, 'Milk');
      // Timed item due at 18:00 wakes right after 18:00, undated items wait
      // until midnight.
      expect(
        nextTodoRollover(items['todo.chores']!, now),
        const Duration(hours: 5, milliseconds: 5),
      );
      expect(
        nextTodoRollover(items['todo.groceries']!, now),
        const Duration(hours: 11, milliseconds: 5),
      );
    },
  );
}
