import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:kiosk_satellite/core/locale_dates.dart';
import 'package:kiosk_satellite/ui/native_dashboard/clock_card.dart';
import 'package:kiosk_satellite/ui/native_dashboard/settings_schema.dart';

/// The Time format and Date format of a Digital clock card (#2116).
void main() {
  setUpAll(initializeDateFormatting);

  final at = DateTime(2026, 12, 23, 16, 5, 9);

  (String, String?) time(Map<String, Object?> config, {bool h24 = false}) =>
      clockCardTime(config, at, h24: h24);
  String date(Map<String, Object?> config) => clockCardDate(config, at);
  String inLocale(String locale, String Function() read) =>
      Intl.withLocale(locale, read) as String;

  test('a card with no format keeps the time and date it had', () {
    expect(time({}), ('4:05', 'PM'));
    expect(time({}, h24: true), ('16:05', null));
    expect(time({'show_seconds': true}), ('4:05:09', 'PM'));
    expect(time({'time_format': '24'}), ('16:05', null));
    expect(time({'time_format': 24}), ('16:05', null));
    expect(time({'time_format': '12'}, h24: true), ('4:05', 'PM'));
    expect(date({}), 'Wednesday, December 23');
    expect(date({'date_format': 'from a newer app'}), fullDate(at));
    // Home Assistant's own date_format is a list.
    expect(
      date({
        'date_format': ['weekday-short'],
      }),
      fullDate(at),
    );
  });

  test('12 hours can leave out AM and PM', () {
    expect(time({'time_format': '12', 'hide_am_pm': true}), ('4:05', null));
  });

  test('the date formats follow the locale', () {
    expect(date({'date_format': 'short'}), 'Wed, Dec 23');
    expect(date({'date_format': 'numeric'}), '12/23');
    expect(date({'date_format': 'numeric_year'}), '12/23/2026');
    expect(inLocale('en_GB', () => date({'date_format': 'numeric'})), '23/12');
    expect(
      inLocale('en_GB', () => date({'date_format': 'numeric_year'})),
      '23/12/2026',
    );
    expect(inLocale('de', () => date({'date_format': 'numeric'})), '23.12.');
  });

  test('a custom date takes a pattern, with names in the locale', () {
    String custom(String? pattern) =>
        date({'date_format': 'custom', 'date_pattern': ?pattern});
    expect(custom('EEE d MMM'), 'Wed 23 Dec');
    expect(custom("EEEE 'the' d"), 'Wednesday the 23');
    expect(custom('dd/MM/yy'), '23/12/26');
    expect(inLocale('nl', () => custom('EEE d MMM')), 'wo 23 dec');
    // The placeholder's pattern until one is typed.
    expect(custom(null), 'Wed, 23 Dec');
    expect(custom('  '), 'Wed, 23 Dec');
    // The whole date for what cannot be written.
    expect(custom('zzz'), fullDate(at));
    expect(custom("'"), isNotEmpty);
    expect(custom("''''d 'x"), isNotEmpty);
  });

  test('a custom time takes a pattern, with AM and PM small at its end', () {
    (String, String?) custom(String? pattern, {bool h24 = false}) =>
        time({'time_format': 'custom', 'time_pattern': ?pattern}, h24: h24);
    expect(custom('H:mm', h24: true), ('16:05', null));
    expect(custom('HH.mm.ss'), ('16.05.09', null));
    expect(custom('hh:mm a'), ('04:05', 'PM'));
    expect(custom('a h:mm'), ('PM 4:05', null));
    expect(custom('a'), ('PM', null));
    expect(custom(null), ('4:05', 'PM'));
    expect(custom(null, h24: true), ('16:05', null));
    expect(custom('z', h24: true), ('16:05', null));
    // Show seconds is not for a custom time, which has its own.
    expect(
      time({
        'time_format': 'custom',
        'time_pattern': 'H:mm',
        'show_seconds': true,
      }),
      ('16:05', null),
    );
  });

  test('the card ticks on the second only while it shows seconds', () {
    expect(clockCardSeconds({}), isFalse);
    expect(clockCardSeconds({'show_seconds': true}), isTrue);
    Map<String, Object?> custom(String pattern) => {
      'time_format': 'custom',
      'time_pattern': pattern,
    };
    expect(clockCardSeconds(custom('H:mm')), isFalse);
    expect(clockCardSeconds(custom('H:mm:ss')), isTrue);
    expect(clockCardSeconds(custom("H 'hours'")), isFalse);
    expect(
      clockCardSeconds({...custom('H:mm'), 'show_seconds': true}),
      isFalse,
    );
    final dated = {'date_format': 'custom', 'date_pattern': 'd MMM ss'};
    expect(clockCardSeconds(dated), isFalse);
    expect(clockCardSeconds({...dated, 'show_date': true}), isTrue);
  });

  testWidgets('the settings pick a format and take a custom one', (
    tester,
  ) async {
    late BuildContext context;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) {
            context = c;
            return const SizedBox();
          },
        ),
      ),
    );
    List<SettingRow> rows(Map<String, Object?> card, {bool h24 = false}) =>
        cardSettings(context, card, h24: h24).expand((g) => g.rows).toList();
    SettingRow row(Map<String, Object?> card, String id) =>
        rows(card).singleWhere((r) => r.id == id);
    bool has(Map<String, Object?> card, String id) =>
        rows(card).any((r) => r.id == id);

    const clock = <String, Object?>{'type': 'clock'};
    final format = row(clock, 'time_format');
    expect(format.title, 'Time format');
    expect(format.kind, 'select');
    expect(format.options, [
      ('24', '16:05'),
      ('12', '4:05 PM'),
      ('12_plain', '4:05'),
      ('custom', 'Custom'),
    ]);
    // The device's format until one is picked.
    expect(format.value, '12');
    expect(
      rows(clock, h24: true).singleWhere((r) => r.id == 'time_format').value,
      '24',
    );
    final plain = format.apply!('12_plain');
    expect(plain, {...clock, 'time_format': '12', 'hide_am_pm': true});
    expect(row(plain, 'time_format').value, '12_plain');
    expect(row(plain, 'time_format').apply!('24'), {
      ...clock,
      'time_format': '24',
    });

    // Custom swaps Show seconds for the format's own field.
    expect(has(clock, 'show_seconds'), isTrue);
    expect(has(clock, 'time_pattern'), isFalse);
    final custom = format.apply!('custom');
    expect(has(custom, 'show_seconds'), isFalse);
    final pattern = row(custom, 'time_pattern');
    expect(pattern.title, 'Custom time format');
    expect(pattern.parent, 'time_format');
    expect(pattern.placeholder, 'h:mm a');
    expect(
      row(custom, 'time_pattern_note').title,
      'HH = 16 · h = 4 · mm = 05 · ss = 09 · a = PM',
    );
    final typed = pattern.apply!(' H.mm ');
    expect(typed['time_pattern'], 'H.mm');
    expect(row(typed, 'time_pattern').apply!(''), custom);
    // Another format takes the typed one with it.
    expect(row(typed, 'time_format').apply!('24'), {
      ...clock,
      'time_format': '24',
    });

    // Date format is under Show date.
    expect(has(clock, 'date_format'), isFalse);
    final dated = row(clock, 'show_date').apply!(true);
    final dates = row(dated, 'date_format');
    final now = DateTime.now();
    expect(dates.title, 'Date format');
    expect(dates.parent, 'show_date');
    expect(dates.value, 'full');
    expect(dates.options, [
      ('full', fullDate(now)),
      ('short', shortDate(now)),
      ('numeric', numericDate(now)),
      ('numeric_year', numericFullDate(now)),
      ('custom', 'Custom'),
    ]);
    final short = dates.apply!('short');
    expect(short['date_format'], 'short');
    expect(row(short, 'date_format').apply!('full'), dated);
    final own = row(dates.apply!('custom'), 'date_pattern');
    expect(own.title, 'Custom date format');
    expect(own.placeholder, 'EEE, d MMM');
    final wrote = own.apply!('d/M');
    expect(wrote['date_pattern'], 'd/M');
    expect(
      row(wrote, 'date_pattern_note').title,
      allOf(startsWith('EEE = '), endsWith('yyyy = ${now.year}')),
    );
    expect(row(wrote, 'date_format').apply!('full'), dated);
  });
}
