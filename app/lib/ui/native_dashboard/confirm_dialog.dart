import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/intl.dart' show NumberFormat;

import '../../l10n/generated/ui_strings.dart';
import '../../l10n/messages.dart';
import '../../managers/native_dashboards/native_dashboard_manager.dart';
import '../build_failure.dart';
import '../mdi_icon.dart';
import 'dashboard_cards.dart';
import 'dashboard_theme.dart';
import 'glass_material.dart';
import 'wood_material.dart';

/// The question in [NativeDashboardManager.confirmation], over the native
/// dashboard, its popup and its more info dialog: an action with
/// `confirmation` asks it before it runs. Confirm runs the action. Cancel,
/// a tap outside the dialog and back leave it. An action with `input` asks
/// for a text, a date or a time in the same dialog.
class NativeConfirmLayer extends StatelessWidget {
  const NativeConfirmLayer({super.key, required this.manager});

  final NativeDashboardManager manager;

  @override
  Widget build(BuildContext context) =>
      ValueListenableBuilder<ActionConfirmation?>(
        valueListenable: manager.confirmation,
        builder: (context, question, _) => question == null
            ? const SizedBox.shrink()
            // It fills the room it is given, as the more info dialog does.
            : SizedBox.expand(
                child: BuildFailureScope(
                  note: l10n(context).nativeDashboardMoreInfoFailed,
                  onTap: () => manager.answerConfirmation(false, question),
                  child: _ConfirmDialog(
                    key: ObjectKey(question),
                    manager: manager,
                    question: question,
                  ),
                ),
              ),
      );
}

class _ConfirmDialog extends StatelessWidget {
  const _ConfirmDialog({
    super.key,
    required this.manager,
    required this.question,
  });

  final NativeDashboardManager manager;
  final ActionConfirmation question;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final size = MediaQuery.sizeOf(context);
    final metrics = DashboardMetrics.of(
      screenClassOf(size),
    ).withTextScale(manager.textScaleOf(manager.viewOnScreen));
    final t = DashboardTheme.of(context, id: manager.skinOnScreen);
    final scope = CardScope(manager, t, metrics);
    // The dialog is a card of the theme, as the more info dialog is.
    final panelColor = t.dialog ?? t.card;
    final radius = BorderRadius.circular(
      t.sketch
          ? 6
          : t.wood
          ? 20
          : 28,
    );
    void answer(bool yes) => manager.answerConfirmation(yes, question);
    final input = question.input;
    // A date and a time stand side by side where the screen is wide and
    // too short for one over the other, as on an Echo Show.
    final wide =
        input != null &&
        input.hasDate &&
        input.hasTime &&
        size.width >= 640 &&
        size.height < 680;
    Widget panel = Material(
      // On glass the pane under it carries the color and the rim.
      // On wood the panel under it is the surface.
      color: t.glass || t.wood ? Colors.transparent : panelColor,
      shape: RoundedRectangleBorder(borderRadius: radius),
      textStyle: Theme.of(context).textTheme.bodyMedium?.copyWith(
        color: t.text,
        shadows: t.textShadows,
        fontFamily: t.fontFamily,
      ),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: size.height - 32),
        child: SingleChildScrollView(
          // Closer on a screen as short as an Echo Show 5, where the
          // keyboard leaves about 230 px.
          padding: input != null && input.entity && size.height < 560
              ? const EdgeInsets.fromLTRB(20, 14, 20, 12)
              : const EdgeInsets.fromLTRB(28, 24, 28, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: input != null && input.entity
                // A new value for a text or a number entity.
                ? [
                    _ValueEntry(
                      scope: scope,
                      title: question.text ?? '',
                      input: input,
                      onTouched: () => manager.confirmationTouched(question),
                      onCancel: () => answer(false),
                      onDone: (value) =>
                          manager.answerConfirmation(true, question, value),
                    ),
                  ]
                : input != null
                // What an action's `input` asks for: a text, a date, a
                // time or a date and a time.
                ? [
                    _InputEntry(
                      scope: scope,
                      title: question.text,
                      input: input,
                      wide: wide,
                      room: size.height,
                      onTouched: () => manager.confirmationTouched(question),
                      onCancel: () => answer(false),
                      onDone: (value) =>
                          manager.answerConfirmation(true, question, value),
                    ),
                  ]
                : question.code != null
                // A code an alarm or a lock asks for, typed on a keypad.
                ? [
                    _CodeEntry(
                      scope: scope,
                      title: question.text ?? l.nativeDashboardsEnterCode,
                      digits: question.code == 'number',
                      onCancel: () => answer(false),
                      onDone: (code) =>
                          manager.answerConfirmation(true, question, code),
                    ),
                  ]
                : [
                    Text(
                      question.text ?? l.nativeDashboardsConfirmDefault,
                      style: scope.titleText.copyWith(fontSize: metrics.title),
                    ),
                    const SizedBox(height: 24),
                    Wrap(
                      alignment: WrapAlignment.end,
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        TextButton(
                          style: TextButton.styleFrom(
                            foregroundColor: t.text,
                            textStyle: scope.titleText,
                            minimumSize: const Size(96, 48),
                          ),
                          onPressed: scope.tapped(() => answer(false)),
                          child: Text(l.commonCancel),
                        ),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: t.primary,
                            foregroundColor: t.primary.computeLuminance() > .5
                                ? Colors.black
                                : Colors.white,
                            textStyle: scope.titleText,
                            minimumSize: const Size(96, 48),
                          ),
                          onPressed: scope.tapped(() => answer(true)),
                          child: Text(l.tlsConfirm),
                        ),
                      ],
                    ),
                  ],
          ),
        ),
      ),
    );
    if (t.glass) {
      panel = GlassBody(
        radius: radius,
        tint: panelColor,
        fallback: BoxDecoration(
          color: panelColor,
          borderRadius: radius,
          border: Border.all(color: Colors.white.withValues(alpha: .22)),
        ),
        child: panel,
      );
    }
    // Notebook draws its frame by hand, like its cards.
    if (t.sketch) {
      panel = CustomPaint(
        foregroundPainter: SketchBoxPainter(color: t.cardBorder, width: 1.8),
        child: panel,
      );
    }
    // On Wood it is a panel of the cards' wood.
    if (t.wood) {
      panel = WoodBody(
        dark: !t.daylight,
        radius: radius,
        raised: 2,
        child: panel,
      );
    }
    return Stack(
      children: [
        Positioned.fill(
          child: Semantics(
            button: true,
            label: MaterialLocalizations.of(context).modalBarrierDismissLabel,
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => answer(false),
              // A lighter scrim on glass, so its colors still show.
              child: ColoredBox(
                color: t.glass
                    ? const Color(0x4D000000)
                    : const Color(0x8A000000),
              ),
            ),
          ),
        ),
        Center(
          child: SizedBox(
            width: math.min(
              wide
                  ? 620.0
                  // A calendar is as wide as Clear, Cancel and Confirm
                  // need to stand in one row.
                  : input != null && input.hasDate
                  ? 380.0
                  : question.code == 'number'
                  ? 340.0
                  : 420.0,
              size.width - 32,
            ),
            child: panel,
          ),
        ),
      ],
    );
  }
}

/// The code a question asks for: dots for what was typed over a keypad
/// for a code of digits, or a text field for any other code, with Cancel
/// and Confirm under it. Confirm sends what was typed, which may be
/// nothing.
class _CodeEntry extends StatefulWidget {
  const _CodeEntry({
    required this.scope,
    required this.title,
    required this.digits,
    required this.onCancel,
    required this.onDone,
  });

  final CardScope scope;
  final String title;
  final bool digits;
  final VoidCallback onCancel;
  final ValueChanged<String> onDone;

  @override
  State<_CodeEntry> createState() => _CodeEntryState();
}

class _CodeEntryState extends State<_CodeEntry> {
  var _code = '';

  /// The longest code the keypad takes.
  static const _longest = 12;

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scope = widget.scope, t = scope.theme, ctl = t.controls;
    final m = scope.metrics;
    final keyHeight = (m.featureHeight * 1.3).roundToDouble();
    final fill = ctl.fill == const Color(0x00000000) ? t.box : ctl.fill;
    Widget key(String k, {String? glyph, String? label}) => Expanded(
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: Semantics(
          button: true,
          label: label ?? k,
          child: SizedBox(
            height: keyHeight,
            child: Material(
              color: fill,
              shape: ctl.shape(Size(keyHeight * 2, keyHeight)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                key: ValueKey('code-key-${glyph == null ? k : 'delete'}'),
                onTap: scope.tapped(
                  () => setState(() {
                    if (glyph != null) {
                      if (_code.isNotEmpty) {
                        _code = _code.substring(0, _code.length - 1);
                      }
                    } else if (_code.length < _longest) {
                      _code += k;
                    }
                  }),
                ),
                child: ExcludeSemantics(
                  child: Center(
                    child: glyph != null
                        ? MdiIcon(
                            name: glyph,
                            size: keyHeight * .46,
                            color: ctl.icon,
                            fallback: Icons.backspace_outlined,
                          )
                        : Text(
                            k,
                            style: scope.titleText.copyWith(
                              fontSize: keyHeight * .42,
                              color: ctl.icon,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          textAlign: widget.digits ? TextAlign.center : TextAlign.start,
          style: scope.titleText.copyWith(fontSize: m.title),
        ),
        const SizedBox(height: 16),
        if (widget.digits) ...[
          // A dot for each digit typed, never the digits.
          Semantics(
            label: widget.title,
            value: '${_code.length}',
            child: SizedBox(
              height: keyHeight * .8,
              child: Center(
                child: Text(
                  _code.isEmpty ? ' ' : '\u2022' * _code.length,
                  key: const ValueKey('code-dots'),
                  maxLines: 1,
                  style: scope.titleText.copyWith(
                    fontSize: keyHeight * .5,
                    letterSpacing: 6,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          for (final keys in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ])
            Row(children: [for (final k in keys) key(k)]),
          Row(
            children: [
              const Expanded(child: SizedBox.shrink()),
              key('0'),
              key('', glyph: 'mdi:backspace-outline', label: l.commonDelete),
            ],
          ),
        ] else
          TextField(
            key: const ValueKey('code-text'),
            autofocus: true,
            obscureText: true,
            enableSuggestions: false,
            autocorrect: false,
            style: scope.titleText,
            cursorColor: t.primary,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: fill,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (v) => _code = v,
            onSubmitted: widget.onDone,
          ),
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: t.text,
                textStyle: scope.titleText,
                minimumSize: const Size(96, 48),
              ),
              onPressed: scope.tapped(widget.onCancel),
              child: Text(l.commonCancel),
            ),
            FilledButton(
              key: const ValueKey('code-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: t.primary,
                foregroundColor: t.primary.computeLuminance() > .5
                    ? Colors.black
                    : Colors.white,
                textStyle: scope.titleText,
                minimumSize: const Size(96, 48),
              ),
              onPressed: scope.tapped(() => widget.onDone(_code)),
              child: Text(l.tlsConfirm),
            ),
          ],
        ),
      ],
    );
  }
}

/// What an action's `input` asks for, with Cancel and Confirm under it: a
/// text field, a month calendar, the hour and the minute or the calendar
/// and the time. Confirm sends what was typed or picked: the text, a day
/// as `2026-12-14`, a time as `14:30` or both as `2026-12-14T14:30:00`.
/// Clear, on a date that offers it, sends null.
class _InputEntry extends StatefulWidget {
  const _InputEntry({
    required this.scope,
    required this.title,
    required this.input,
    required this.wide,
    required this.room,
    required this.onTouched,
    required this.onCancel,
    required this.onDone,
  });

  final CardScope scope;
  final String? title;
  final ActionInput input;

  /// The calendar and the time side by side.
  final bool wide;

  /// The height of the screen, which the calendar fits into.
  final double room;

  /// Someone typed or picked.
  final VoidCallback onTouched;
  final VoidCallback onCancel;
  final ValueChanged<String?> onDone;

  @override
  State<_InputEntry> createState() => _InputEntryState();
}

class _InputEntryState extends State<_InputEntry> {
  late final TextEditingController _text;
  late final TextEditingController _hour;
  late final TextEditingController _minute;
  late DateTime _first, _last, _day;

  @override
  void initState() {
    super.initState();
    final input = widget.input;
    final typed = input.isText
        ? switch (input.value) {
            null => '',
            final Object v => '$v',
          }
        : '';
    _text = TextEditingController(
      text: typed.length > input.maxLength
          ? typed.substring(0, input.maxLength)
          : typed,
    );
    final at = (input.isText ? null : inputTime(input.value)) ?? DateTime.now();
    _hour = TextEditingController(text: _two(at.hour));
    _minute = TextEditingController(text: _two(at.minute));
    // The days the calendar offers. A last day before the first is no
    // limit, and the day it opens on is one it can go to.
    _first = input.min ?? DateTime(1900);
    final last = input.max ?? DateTime(2200, 12, 31);
    _last = last.isBefore(_first) ? DateTime(2200, 12, 31) : last;
    final day = DateTime(at.year, at.month, at.day);
    _day = day.isBefore(_first)
        ? _first
        : day.isAfter(_last)
        ? _last
        : day;
  }

  @override
  void dispose() {
    _text.dispose();
    _hour.dispose();
    _minute.dispose();
    super.dispose();
  }

  static String _two(int v) => '$v'.padLeft(2, '0');

  int? _read(TextEditingController c, int max) {
    final v = int.tryParse(c.text.trim());
    return v == null || v < 0 || v > max ? null : v;
  }

  /// Steps a box by [delta] from its value, around the clock. The minutes
  /// go by fives: a minute between two of them goes to the five over it
  /// or to the one under it.
  void _step(TextEditingController c, int max, int delta) {
    final current = _read(c, max) ?? 0;
    final under = (current ~/ 5) * 5;
    final next = delta.abs() == 5 && under != current
        ? (delta > 0 ? under + 5 : under) % (max + 1)
        : (current + delta) % (max + 1);
    setState(() => c.text = _two(next < 0 ? next + max + 1 : next));
    widget.onTouched();
  }

  /// What Confirm sends, or null while there is nothing to send: a text
  /// field that needs text and has none, or a time that is no time.
  ({String? value})? get _answer {
    final input = widget.input;
    if (input.isText) {
      final text = _text.text.trim();
      return text.isEmpty && input.required ? null : (value: text);
    }
    final date = ActionInput.dateText(_day);
    if (!input.hasTime) return (value: date);
    final h = _read(_hour, 23), m = _read(_minute, 59);
    if (h == null || m == null) return null;
    final time = ActionInput.timeText(h, m);
    return (value: input.hasDate ? '${date}T$time:00' : time);
  }

  void _confirm() {
    final answer = _answer;
    if (answer != null) widget.onDone(answer.value);
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scope = widget.scope, t = scope.theme, m = scope.metrics;
    final input = widget.input;
    final ctl = t.controls;
    final fill = ctl.fill == const Color(0x00000000) ? t.box : ctl.fill;
    final onPrimary = t.primary.computeLuminance() > .5
        ? Colors.black
        : Colors.white;

    Widget calendar() {
      // Material's calendar in the skin's colors. It scrolls its weeks in
      // the height it gets, so a short screen loses rows, not the buttons.
      final base = Theme.of(context);
      final brightness = t.text.computeLuminance() > .5
          ? Brightness.dark
          : Brightness.light;
      final scheme =
          ColorScheme.fromSeed(
            seedColor: t.primary,
            brightness: brightness,
          ).copyWith(
            primary: t.primary,
            onPrimary: onPrimary,
            onSurface: t.text,
            onSurfaceVariant: t.muted,
            surface: Colors.transparent,
          );
      return SizedBox(
        height: math.min(336, math.max(200, widget.room - 180)),
        child: Theme(
          // The app's own text styles, in the skin's font where it has one.
          data: base.copyWith(
            colorScheme: scheme,
            textTheme: t.fontFamily == null
                ? null
                : base.textTheme.apply(fontFamily: t.fontFamily),
            datePickerTheme: const DatePickerThemeData(),
            splashFactory: NoSplash.splashFactory,
          ),
          child: CalendarDatePicker(
            key: const ValueKey('input-date'),
            initialDate: _day,
            firstDate: _first,
            lastDate: _last,
            onDateChanged: (day) {
              scope.feedback(TouchFeedback.tap);
              setState(() => _day = day);
              widget.onTouched();
            },
          ),
        ),
      );
    }

    Widget box(String name, String label, TextEditingController c, int max) {
      final delta = max == 59 ? 5 : 1;
      final wrong = _read(c, max) == null;
      Widget step(String which, IconData icon, String tip, int by) =>
          IconButton(
            key: ValueKey('input-$name-$which'),
            tooltip: tip,
            color: ctl.icon,
            icon: Icon(icon),
            onPressed: scope.tapped(() => _step(c, max, by)),
          );
      return Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          step('up', Icons.keyboard_arrow_up, l.commonUp, delta),
          SizedBox(
            width: 88,
            child: TextField(
              key: ValueKey('input-$name'),
              controller: c,
              textAlign: TextAlign.center,
              keyboardType: TextInputType.number,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(2),
              ],
              style: scope.titleText.copyWith(
                fontSize: 36,
                height: 1.1,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
              cursorColor: t.primary,
              onChanged: (_) {
                setState(() {});
                widget.onTouched();
              },
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: fill,
                contentPadding: const EdgeInsets.symmetric(vertical: 12),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: wrong
                      ? BorderSide(
                          color: Theme.of(context).colorScheme.error,
                          width: 1.5,
                        )
                      : BorderSide.none,
                ),
              ),
            ),
          ),
          step('down', Icons.keyboard_arrow_down, l.commonDown, -delta),
          Text(label, style: scope.secondaryText),
        ],
      );
    }

    Widget clock() => Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        box('hour', l.commonHour, _hour, 23),
        Padding(
          // Level with the boxes, over the down arrows and the labels.
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 20),
          child: Text(':', style: scope.titleText.copyWith(fontSize: 36)),
        ),
        box('minute', l.commonMinute, _minute, 59),
      ],
    );

    final title = widget.title;
    final answer = _answer;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (title != null) ...[
          Text(title, style: scope.titleText.copyWith(fontSize: m.title)),
          SizedBox(height: input.isText ? 16 : 8),
        ],
        if (input.isText)
          TextField(
            key: const ValueKey('input-text'),
            controller: _text,
            autofocus: true,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [
              LengthLimitingTextInputFormatter(input.maxLength),
            ],
            style: scope.titleText,
            cursorColor: t.primary,
            decoration: InputDecoration(
              isDense: true,
              filled: true,
              fillColor: fill,
              hintText: input.placeholder,
              hintStyle: scope.titleText.copyWith(color: t.muted),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide.none,
              ),
            ),
            onChanged: (_) {
              setState(() {});
              widget.onTouched();
            },
            onSubmitted: (_) => _confirm(),
          )
        else if (widget.wide)
          Row(
            children: [
              Expanded(child: calendar()),
              const SizedBox(width: 16),
              clock(),
            ],
          )
        else ...[
          if (input.hasDate) calendar(),
          if (input.hasDate && input.hasTime) const SizedBox(height: 8),
          if (input.hasTime) clock(),
        ],
        const SizedBox(height: 20),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            if (input.clear && input.hasDate)
              TextButton(
                key: const ValueKey('input-clear'),
                style: TextButton.styleFrom(
                  foregroundColor: t.text,
                  textStyle: scope.titleText,
                  minimumSize: const Size(96, 48),
                ),
                onPressed: scope.tapped(() => widget.onDone(null)),
                child: Text(l.commonClear),
              ),
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: t.text,
                textStyle: scope.titleText,
                minimumSize: const Size(96, 48),
              ),
              onPressed: scope.tapped(widget.onCancel),
              child: Text(l.commonCancel),
            ),
            FilledButton(
              key: const ValueKey('input-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: t.primary,
                foregroundColor: onPrimary,
                disabledBackgroundColor: fill,
                disabledForegroundColor: t.muted,
                textStyle: scope.titleText,
                minimumSize: const Size(96, 48),
              ),
              onPressed: answer == null ? null : scope.tapped(_confirm),
              child: Text(l.tlsConfirm),
            ),
          ],
        ),
      ],
    );
  }
}

/// The value of a text or a number entity, with Cancel and Confirm under
/// it: a text field, or a number between a step down and a step up. A line
/// under the field says what the entity takes, and Confirm waits for a
/// value that fits. It sends the text as it was typed or the number with a
/// decimal point.
class _ValueEntry extends StatefulWidget {
  const _ValueEntry({
    required this.scope,
    required this.title,
    required this.input,
    required this.onTouched,
    required this.onCancel,
    required this.onDone,
  });

  final CardScope scope;
  final String title;
  final ActionInput input;
  final VoidCallback onTouched;
  final VoidCallback onCancel;
  final ValueChanged<String?> onDone;

  @override
  State<_ValueEntry> createState() => _ValueEntryState();
}

class _ValueEntryState extends State<_ValueEntry> {
  late final TextEditingController _text;
  final _focus = FocusNode();
  var _shown = false;

  /// Whether someone typed or stepped. Until then nothing is wrong, and a
  /// password that starts empty is not sent as an empty one.
  var _touched = false;

  /// The decimal sign of the app's language.
  final _point = NumberFormat.decimalPattern().symbols.DECIMAL_SEP;

  NumberRange? get _range => widget.input.number;

  @override
  void initState() {
    super.initState();
    final value = widget.input.value;
    _text = TextEditingController(
      text: switch (value) {
        final double v => _plain(v),
        null => '',
        _ => '$value',
      },
    );
    // A number is mostly replaced, a text mostly changed.
    if (_range != null) {
      _text.selection = TextSelection(
        baseOffset: 0,
        extentOffset: _text.text.length,
      );
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  /// [v] as it is typed: no zeros at its end and no thousands signs.
  String _plain(double v) {
    var text = v.toStringAsFixed(6);
    text = text.replaceFirst(RegExp(r'\.?0+$'), '');
    return (text == '-0' ? '0' : text).replaceFirst('.', _point);
  }

  double? get _number =>
      double.tryParse(_text.text.trim().replaceFirst(',', '.'));

  /// The text Confirm sends. A space the keyboard put behind a word goes,
  /// but not in a password.
  String get _typed => widget.input.password ? _text.text : _text.text.trim();

  bool get _fits {
    final range = _range;
    if (range != null) {
      final v = _number;
      return v != null && range.takes(v);
    }
    if (widget.input.password && !_touched) return false;
    return widget.input.fits(_typed) && widget.input.matches(_typed);
  }

  /// The line under the field.
  String _help(UiStrings l) {
    final range = _range, input = widget.input;
    if (range != null) {
      final low = _plain(range.min), high = _plain(range.max);
      return range.step > 0
          ? l.nativeDashboardsValueRangeSteps(low, high, _plain(range.step))
          : l.nativeDashboardsValueRange(low, high);
    }
    final n = _typed.runes.length;
    if (n < input.minLength) {
      return l.nativeDashboardsValueTooShort('${input.minLength}');
    }
    if (_touched && !input.matches(_typed)) {
      return l.nativeDashboardsValueWrongFormat;
    }
    return n >= input.maxLength
        ? l.nativeDashboardsValueLength('$n', '${input.maxLength}')
        : '';
  }

  void _changed() {
    setState(() => _touched = true);
    widget.onTouched();
  }

  void _move(int by) {
    final range = _range!;
    final v = _number;
    _text.text = _plain(v == null ? range.min : range.moved(v, by));
    _text.selection = TextSelection.collapsed(offset: _text.text.length);
    _changed();
  }

  void _confirm() {
    if (!_fits) {
      // The keyboard's own Done would leave the field.
      _focus.requestFocus();
      return;
    }
    widget.onDone(
      _range == null ? _typed : '${num.parse(_number!.toStringAsFixed(6))}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = l10n(context);
    final scope = widget.scope, t = scope.theme, m = scope.metrics;
    final input = widget.input, range = _range, ctl = t.controls;
    final short = MediaQuery.sizeOf(context).height < 560;
    final fill = ctl.fill == const Color(0x00000000) ? t.box : ctl.fill;
    final onPrimary = t.primary.computeLuminance() > .5
        ? Colors.black
        : Colors.white;
    // A red that reads on the dialog, light or dark, whatever the app's
    // theme is.
    final red = t.text.computeLuminance() > .5
        ? const Color(0xFFF2B8B5)
        : const Color(0xFFB3261E);
    final fits = _fits, wrong = _touched && !fits;
    const height = 48.0;
    final border = OutlineInputBorder(
      borderRadius: BorderRadius.circular(12),
      borderSide: wrong ? BorderSide(color: red, width: 1.5) : BorderSide.none,
    );

    final style = scope.titleText.copyWith(
      fontSize: range == null ? 16 : 20,
      fontWeight: range == null ? FontWeight.w500 : null,
      fontFeatures: range == null ? null : const [FontFeature.tabularFigures()],
    );
    Widget? end;
    if (input.password) {
      end = IconButton(
        key: const ValueKey('value-reveal'),
        tooltip: _shown ? l.pluginHidePassword : l.pluginShowPassword,
        color: t.muted,
        icon: Icon(
          _shown ? Icons.visibility_off_outlined : Icons.visibility_outlined,
        ),
        onPressed: scope.tapped(() => setState(() => _shown = !_shown)),
      );
    } else if (range == null && _text.text.isNotEmpty) {
      end = IconButton(
        key: const ValueKey('value-clear'),
        tooltip: l.commonClear,
        color: t.muted,
        icon: const Icon(Icons.close),
        onPressed: scope.tapped(() {
          _text.clear();
          _focus.requestFocus();
          _changed();
        }),
      );
    }
    final field = TextField(
      key: const ValueKey('value-text'),
      controller: _text,
      focusNode: _focus,
      autofocus: true,
      obscureText: input.password && !_shown,
      enableSuggestions: !input.password && range == null,
      autocorrect: false,
      textAlign: range == null ? TextAlign.start : TextAlign.center,
      textAlignVertical: TextAlignVertical.center,
      keyboardType: range == null
          ? (input.password ? TextInputType.visiblePassword : null)
          : TextInputType.numberWithOptions(
              signed: range.min < 0,
              decimal: range.decimals > 0,
            ),
      textInputAction: TextInputAction.done,
      inputFormatters: [
        if (range == null)
          _CodePointLimit(input.maxLength)
        else
          _NumberText(range),
      ],
      style: style,
      cursorColor: t.primary,
      decoration: InputDecoration(
        filled: true,
        fillColor: fill,
        constraints: const BoxConstraints(minHeight: height),
        contentPadding: EdgeInsets.symmetric(
          // The unit stands at the end of a number, so both sides keep
          // room for it and the number stays in the middle.
          horizontal: range?.unit == null ? 14 : 48,
        ),
        border: border,
        enabledBorder: border,
        focusedBorder: wrong
            ? border
            : border.copyWith(
                borderSide: BorderSide(color: t.primary, width: 1.5),
              ),
        suffixIcon: end,
      ),
      onChanged: (_) => _changed(),
      onEditingComplete: _confirm,
    );
    Widget step(String name, String glyph, String label, int by) {
      final v = _number;
      final on = v == null || (by < 0 ? v > range!.min : v < range!.max);
      return Semantics(
        button: true,
        label: label,
        child: Material(
          color: fill,
          borderRadius: BorderRadius.circular(12),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            key: ValueKey('value-$name'),
            onTap: on ? scope.tapped(() => _move(by)) : null,
            child: SizedBox(
              width: 56,
              height: height,
              child: Center(
                child: MdiIcon(
                  name: glyph,
                  size: 22,
                  color: on ? ctl.icon : ctl.mutedIcon.withValues(alpha: .4),
                  fallback: by < 0 ? Icons.remove : Icons.add,
                ),
              ),
            ),
          ),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          widget.title,
          maxLines: short ? 1 : 2,
          overflow: TextOverflow.ellipsis,
          style: scope.titleText.copyWith(fontSize: m.title),
        ),
        SizedBox(height: short ? 8 : 16),
        if (range == null)
          field
        else
          Row(
            spacing: 8,
            children: [
              step('down', 'mdi:minus', '-', -1),
              Expanded(
                child: Stack(
                  alignment: Alignment.centerRight,
                  children: [
                    field,
                    if (range.unit case final unit?)
                      IgnorePointer(
                        child: Padding(
                          padding: const EdgeInsets.only(right: 14),
                          child: Text(unit, style: scope.secondaryText),
                        ),
                      ),
                  ],
                ),
              ),
              step('up', 'mdi:plus', '+', 1),
            ],
          ),
        // It keeps its room while it says nothing, so the buttons stay
        // where they are.
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(
            _help(l),
            key: const ValueKey('value-help'),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: scope.secondaryText.copyWith(
              height: 1.4,
              color: wrong ? red : null,
            ),
          ),
        ),
        SizedBox(height: short ? 4 : 14),
        Wrap(
          alignment: WrapAlignment.end,
          spacing: 8,
          runSpacing: 8,
          children: [
            TextButton(
              style: TextButton.styleFrom(
                foregroundColor: t.text,
                textStyle: scope.titleText,
                minimumSize: Size(96, short ? 44 : 48),
              ),
              onPressed: scope.tapped(widget.onCancel),
              child: Text(l.commonCancel),
            ),
            FilledButton(
              key: const ValueKey('value-confirm'),
              style: FilledButton.styleFrom(
                backgroundColor: t.primary,
                foregroundColor: onPrimary,
                disabledBackgroundColor: fill,
                disabledForegroundColor: t.muted,
                textStyle: scope.titleText,
                minimumSize: Size(96, short ? 44 : 48),
              ),
              onPressed: fits ? scope.tapped(_confirm) : null,
              child: Text(l.tlsConfirm),
            ),
          ],
        ),
      ],
    );
  }
}

/// Stops a text at [max] code points, which is how Home Assistant counts
/// them.
class _CodePointLimit extends TextInputFormatter {
  _CodePointLimit(this.max);
  final int max;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final runes = newValue.text.runes;
    if (runes.length <= max) return newValue;
    if (oldValue.text.runes.length >= max) return oldValue;
    final text = String.fromCharCodes(runes.take(max));
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// Takes what reads as a number of [range]: a minus only where the range
/// goes under zero and no more decimals than its steps have, after a point
/// or a comma. Taking letters away always works, also from a value with
/// more decimals than that.
class _NumberText extends TextInputFormatter {
  _NumberText(NumberRange range)
    : _shape = RegExp(
        '^${range.min < 0 ? '-?' : ''}[0-9]*'
        '${range.decimals > 0 ? '([.,][0-9]{0,${range.decimals}})?' : ''}\$',
      );
  final RegExp _shape;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) =>
      _shape.hasMatch(newValue.text) ||
          (newValue.text.length < oldValue.text.length &&
              oldValue.text.contains(newValue.text))
      ? newValue
      : oldValue;
}
