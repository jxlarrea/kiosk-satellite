import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../app_container.dart';
import '../l10n/generated/message_lookup.dart';
import '../l10n/messages.dart';
import '../managers/calendar/calendar_model.dart' show parseRgb;
import '../managers/users/user_model.dart';
import 'kit.dart';
import 'theme.dart';
import 'toast.dart';

String usersMsg(BuildContext context, String id, String fallback) =>
    messageById(l10n(context), id, fallback);

String localizedUserName(BuildContext context, KioskUser user) =>
    user.isGuest && user.name == 'Guest' ? l10n(context).usersGuestName : user.name;

String localizedRoleName(BuildContext context, KioskRole role) =>
    switch (role.id) {
      adminRoleId when role.name == 'Admin' => l10n(context).usersRoleAdmin,
      householdRoleId when role.name == 'Household' =>
        l10n(context).usersRoleHousehold,
      restrictedRoleId when role.name == 'Restricted' =>
        l10n(context).usersRoleRestricted,
      guestRoleId when role.name == 'Guest' => l10n(context).usersRoleGuest,
      _ => role.name,
    };

/// Circular user avatar showing their Home Assistant person picture when
/// available, falling back to an initial on their accent color (or a person
/// glyph for Guest).
class UserAvatar extends StatelessWidget {
  const UserAvatar({
    super.key,
    required this.user,
    this.picture,
    this.size = 36,
  });

  final KioskUser user;
  final ({String url, Map<String, String> headers})? picture;
  final double size;

  @override
  Widget build(BuildContext context) {
    final (r, g, b) = parseRgb(user.color) ?? (107, 114, 128);
    final bg = Color.fromARGB(
      255,
      (r * 0.82).round(),
      (g * 0.82).round(),
      (b * 0.82).round(),
    );
    final trimmed = user.name.trim();
    final initial = trimmed.isEmpty
        ? '?'
        : String.fromCharCode(trimmed.runes.first).toUpperCase();

    Widget fallback() => Center(
      child: user.isGuest
          ? Icon(
              Icons.person_outline,
              size: size * 0.52,
              color: Colors.white,
            )
          : Text(
              initial,
              style: TextStyle(
                color: Colors.white,
                fontSize: size * 0.42,
                fontWeight: FontWeight.w600,
                height: 1,
              ),
            ),
    );

    final req = picture;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(color: bg, shape: BoxShape.circle),
      clipBehavior: Clip.antiAlias,
      child: req == null
          ? fallback()
          : Image.network(
              req.url,
              headers: req.headers,
              width: size,
              height: size,
              fit: BoxFit.cover,
              errorBuilder: (_, _, _) => fallback(),
            ),
    );
  }
}

/// Opens the full-screen Netflix-style Profile Switcher, or switches directly
/// to [targetUserId] behind an opaque transition curtain (prompting on the
/// inline full-screen PIN pad if that user requires a PIN).
Future<bool> showProfileSwitcherDialog(
  BuildContext context,
  AppContainer c, {
  String? targetUserId,
  VoidCallback? onSwitched,
  bool allowLockedRole = false,
}) async {
  if (!allowLockedRole && !c.users.activeCanSwitchProfiles) {
    return false;
  }
  KioskUser? directTarget;
  if (targetUserId != null && targetUserId.trim().isNotEmpty) {
    final target = c.users.userById(targetUserId.trim());
    if (target == null ||
        !c.users.selectableUsers.any((u) => u.id == target.id)) {
      if (context.mounted) {
        showToast(
          context,
          title: l10n(context).usersSwitchUser,
          message: l10n(context).usersNotFound,
          kind: ToastKind.warning,
        );
      }
      return false;
    }
    if (target.id == c.users.activeUser.value.id) return true;
    directTarget = target;
  } else if (c.users.selectableUsers.length <= 1) {
    return false;
  }

  final route = PageRouteBuilder<bool>(
    opaque: false,
    barrierDismissible: false,
    transitionDuration: const Duration(milliseconds: 180),
    reverseTransitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (routeContext, _, _) => _ProfileSwitcherScreen(
      container: c,
      directTarget: directTarget,
      onSwitched: onSwitched,
    ),
    transitionsBuilder: (_, animation, _, child) => FadeTransition(
      opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
      child: child,
    ),
  );
  final switched = await Navigator.of(context, rootNavigator: true).push(route);
  return switched ?? false;
}

enum _SwitchStage { grid, pin, switching }

class _ProfileSwitcherScreen extends StatefulWidget {
  const _ProfileSwitcherScreen({
    required this.container,
    this.directTarget,
    this.onSwitched,
  });

  final AppContainer container;
  final KioskUser? directTarget;
  final VoidCallback? onSwitched;

  @override
  State<_ProfileSwitcherScreen> createState() => _ProfileSwitcherScreenState();
}

class _ProfileSwitcherScreenState extends State<_ProfileSwitcherScreen> {
  AppContainer get c => widget.container;

  late _SwitchStage _stage;
  KioskUser? _pinTarget;
  KioskUser? _switchingTarget;
  String _digits = '';
  bool _pinError = false;
  Timer? _curtainTimer;
  final FocusNode _keyFocus = FocusNode(debugLabel: 'profile switcher keys');
  final TextEditingController _textPin = TextEditingController();

  @override
  void initState() {
    super.initState();
    final direct = widget.directTarget;
    if (direct != null) {
      if (c.users.requiresPinForManualSwitch(direct)) {
        _stage = _SwitchStage.pin;
        _pinTarget = direct;
      } else {
        _stage = _SwitchStage.switching;
        _switchingTarget = direct;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _commitSwitch(direct);
        });
      }
    } else {
      _stage = _SwitchStage.grid;
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _stage == _SwitchStage.pin && _isNumericPin(_pinTarget)) {
        _keyFocus.requestFocus();
      }
    });
  }

  @override
  void dispose() {
    _curtainTimer?.cancel();
    _keyFocus.dispose();
    _textPin.dispose();
    super.dispose();
  }

  bool _isNumericPin(KioskUser? user) =>
      user != null && c.users.numericPinLength(user.id) != null;

  void _close([bool switched = false]) {
    if (!mounted) return;
    Navigator.of(context).pop(switched);
  }

  void _backFromPin() {
    if (widget.directTarget != null) {
      _close(false);
      return;
    }
    setState(() {
      _stage = _SwitchStage.grid;
      _pinTarget = null;
      _digits = '';
      _textPin.clear();
      _pinError = false;
    });
  }

  void _selectUser(KioskUser user) {
    if (user.id == c.users.activeUser.value.id) {
      _close(false);
      return;
    }
    if (c.users.requiresPinForManualSwitch(user)) {
      setState(() {
        _stage = _SwitchStage.pin;
        _pinTarget = user;
        _digits = '';
        _textPin.clear();
        _pinError = false;
      });
      if (_isNumericPin(user)) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) _keyFocus.requestFocus();
        });
      }
      return;
    }
    setState(() {
      _stage = _SwitchStage.switching;
      _switchingTarget = user;
    });
    _commitSwitch(user);
  }

  void _pressDigit(String digit) {
    final target = _pinTarget;
    if (target == null) return;
    final expectedLen = c.users.numericPinLength(target.id) ?? 4;
    if (_digits.length >= expectedLen) return;
    final next = '$_digits$digit';
    setState(() {
      _digits = next;
      _pinError = false;
    });
    if (next.length == expectedLen) {
      _submitPin(target, next);
    }
  }

  void _backspaceDigit() {
    if (_digits.isEmpty) return;
    setState(() {
      _digits = _digits.substring(0, _digits.length - 1);
      _pinError = false;
    });
  }

  void _submitPin(KioskUser target, String pin) {
    final err = c.users.switchActiveUser(target.id, pin: pin);
    if (err != null) {
      setState(() {
        _digits = '';
        _pinError = true;
      });
      return;
    }
    setState(() {
      _stage = _SwitchStage.switching;
      _switchingTarget = target;
    });
    widget.onSwitched?.call();
    _holdCurtainAndPop();
  }

  void _commitSwitch(KioskUser target) {
    final err = c.users.switchActiveUser(target.id);
    if (err != null) {
      if (mounted) {
        showToast(
          context,
          title: l10n(context).usersSwitchFailed,
          message: err,
          kind: ToastKind.error,
        );
      }
      _close(false);
      return;
    }
    widget.onSwitched?.call();
    _holdCurtainAndPop();
  }

  void _holdCurtainAndPop() {
    _curtainTimer?.cancel();
    _curtainTimer = Timer(const Duration(milliseconds: 380), () {
      _close(true);
    });
  }

  KeyEventResult _onKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape) {
      if (_stage == _SwitchStage.pin) {
        _backFromPin();
      } else if (_stage == _SwitchStage.grid) {
        _close(false);
      }
      return KeyEventResult.handled;
    }
    if (_stage == _SwitchStage.pin && _isNumericPin(_pinTarget)) {
      if (key == LogicalKeyboardKey.backspace) {
        _backspaceDigit();
        return KeyEventResult.handled;
      }
      final ch = event.character;
      if (ch != null && ch.length == 1 && RegExp(r'^\d$').hasMatch(ch)) {
        _pressDigit(ch);
        return KeyEventResult.handled;
      }
    }
    return KeyEventResult.ignored;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = l10n(context);
    final size = MediaQuery.sizeOf(context);
    final compact = size.shortestSide < 540;
    final shortHeight = size.height < 480;
    final sideBySidePin = size.height < 520 && size.width >= 520;

    return Focus(
      focusNode: _keyFocus,
      onKeyEvent: _onKeyEvent,
      child: Material(
        type: MaterialType.transparency,
        child: DecoratedBox(
          decoration: BoxDecoration(
            gradient: ksGroundGradient(scheme.surface, theme.brightness),
          ),
          child: SafeArea(
            child: ListenableBuilder(
              listenable: Listenable.merge([
                c.users.activeUser,
                c.users.revision,
                c.users.pictures,
              ]),
              builder: (context, _) => Stack(
                children: [
                  Positioned.fill(
                    child: LayoutBuilder(
                      builder: (context, constraints) => SingleChildScrollView(
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            minHeight: constraints.maxHeight,
                          ),
                          child: Center(
                            child: Padding(
                              padding: EdgeInsets.fromLTRB(
                                compact ? 20 : 48,
                                shortHeight ? 42 : (compact ? 56 : 76),
                                compact ? 20 : 48,
                                shortHeight ? 14 : (compact ? 24 : 48),
                              ),
                              child: AnimatedSwitcher(
                                duration: const Duration(milliseconds: 180),
                                child: switch (_stage) {
                                  _SwitchStage.grid => _buildGrid(
                                    context,
                                    compact: compact,
                                    shortHeight: shortHeight,
                                  ),
                                  _SwitchStage.pin => _buildPinPad(
                                    context,
                                    compact: compact,
                                    shortHeight: shortHeight,
                                    sideBySide: sideBySidePin,
                                  ),
                                  _SwitchStage.switching => _buildSwitching(
                                    context,
                                    compact: compact,
                                    shortHeight: shortHeight,
                                  ),
                                },
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  Positioned(
                    top: shortHeight ? 8 : (compact ? 12 : 20),
                    left: compact ? 16 : 28,
                    child: KsEyebrow(
                      label: s.usersSwitchUser,
                      compact: compact || shortHeight,
                    ),
                  ),
                  if (_stage != _SwitchStage.switching)
                    Positioned(
                      top: shortHeight ? 4 : 8,
                      right: 8,
                      child: IconButton(
                        icon: const Icon(Icons.close),
                        tooltip: s.commonClose,
                        iconSize: shortHeight ? 24 : 28,
                        color: scheme.onSurfaceVariant,
                        onPressed: () => _close(false),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildGrid(
    BuildContext context, {
    required bool compact,
    required bool shortHeight,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = l10n(context);
    final users = c.users.selectableUsers;
    final activeId = c.users.activeUser.value.id;
    final avatarSize = shortHeight ? 72.0 : (compact ? 84.0 : 112.0);
    final tileWidth = shortHeight ? 96.0 : (compact ? 104.0 : 132.0);

    return Column(
      key: const ValueKey('grid'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          s.usersWhoIsUsing,
          textAlign: TextAlign.center,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontSize: shortHeight ? 20 : (compact ? 22 : 27),
            fontWeight: FontWeight.w600,
            letterSpacing: -0.3,
          ),
        ),
        SizedBox(height: shortHeight ? 3 : 6),
        Text(
          s.usersWhoIsUsingHint,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontSize: shortHeight ? 13 : null,
            color: scheme.onSurfaceVariant,
          ),
        ),
        SizedBox(height: shortHeight ? 14 : (compact ? 26 : 40)),
        Wrap(
          alignment: WrapAlignment.center,
          runAlignment: WrapAlignment.center,
          spacing: shortHeight ? 18 : (compact ? 20 : 36),
          runSpacing: shortHeight ? 14 : (compact ? 22 : 32),
          children: [
            for (final user in users)
              _ProfileCircleTile(
                user: user,
                role: c.users.roleOf(user),
                picture: user.personEntity.isEmpty
                    ? null
                    : c.users.pictureRequest(user.personEntity),
                active: user.id == activeId,
                locked:
                    user.id != activeId &&
                    c.users.requiresPinForManualSwitch(user),
                avatarSize: avatarSize,
                tileWidth: tileWidth,
                shortHeight: shortHeight,
                onTap: () => _selectUser(user),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildPinPad(
    BuildContext context, {
    required bool compact,
    required bool shortHeight,
    required bool sideBySide,
  }) {
    final target = _pinTarget;
    if (target == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = l10n(context);
    final pic = target.personEntity.isEmpty
        ? null
        : c.users.pictureRequest(target.personEntity);
    final pinLen = c.users.numericPinLength(target.id);
    final avatarSize = sideBySide ? 66.0 : (compact ? 72.0 : 90.0);
    final keyHeight = shortHeight ? 44.0 : (compact ? 48.0 : 52.0);
    final keyGap = shortHeight ? 8.0 : 10.0;

    final identityAndDots = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: scheme.primary, width: 2.5),
          ),
          child: UserAvatar(user: target, picture: pic, size: avatarSize),
        ),
        SizedBox(height: shortHeight ? 8 : 12),
        Text(
          localizedUserName(context, target),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(
            fontSize: shortHeight ? 18 : null,
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          _pinError ? s.kioskWrongPin : s.usersEnterPinPrompt,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodySmall?.copyWith(
            fontSize: 13,
            color: _pinError ? scheme.error : scheme.onSurfaceVariant,
            fontWeight: _pinError ? FontWeight.w600 : FontWeight.w400,
          ),
        ),
        if (pinLen != null) ...[
          SizedBox(height: shortHeight ? 14 : 18),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 14,
            children: [
              for (var i = 0; i < pinLen; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 120),
                  width: 14,
                  height: 14,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: i < _digits.length
                        ? scheme.primary
                        : Colors.transparent,
                    border: Border.all(
                      color: i < _digits.length
                          ? scheme.primary
                          : scheme.outline,
                      width: 2,
                    ),
                  ),
                ),
            ],
          ),
        ],
      ],
    );

    final Widget keypadOrInput;
    if (pinLen != null) {
      keypadOrInput = SizedBox(
        width: sideBySide ? 236 : 252,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: keyGap,
          children: [
            for (final row in const [
              ['1', '2', '3'],
              ['4', '5', '6'],
              ['7', '8', '9'],
            ])
              Row(
                spacing: keyGap,
                children: [
                  for (final d in row)
                    Expanded(
                      child: _KeypadButton(
                        label: d,
                        height: keyHeight,
                        onTap: () => _pressDigit(d),
                      ),
                    ),
                ],
              ),
            Row(
              spacing: keyGap,
              children: [
                Expanded(
                  child: _KeypadButton(
                    label: s.commonBack,
                    height: keyHeight,
                    subtle: true,
                    onTap: _backFromPin,
                  ),
                ),
                Expanded(
                  child: _KeypadButton(
                    label: '0',
                    height: keyHeight,
                    onTap: () => _pressDigit('0'),
                  ),
                ),
                Expanded(
                  child: _KeypadButton(
                    icon: Icons.backspace_outlined,
                    tooltip: s.commonClear,
                    height: keyHeight,
                    subtle: true,
                    onTap: _backspaceDigit,
                  ),
                ),
              ],
            ),
          ],
        ),
      );
    } else {
      keypadOrInput = SizedBox(
        width: 280,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 14,
          children: [
            TextField(
              controller: _textPin,
              autofocus: true,
              obscureText: true,
              textAlign: TextAlign.center,
              decoration: InputDecoration(hintText: s.usersFieldPin),
              onSubmitted: (v) => _submitPin(target, v.trim()),
            ),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              spacing: 12,
              children: [
                TextButton(
                  onPressed: _backFromPin,
                  child: Text(s.commonBack),
                ),
                FilledButton(
                  onPressed: () => _submitPin(target, _textPin.text.trim()),
                  child: Text(s.kioskUnlock),
                ),
              ],
            ),
          ],
        ),
      );
    }

    if (sideBySide) {
      return Row(
        key: ValueKey('pin_${target.id}'),
        mainAxisSize: MainAxisSize.min,
        children: [
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 220),
            child: identityAndDots,
          ),
          const SizedBox(width: 32),
          keypadOrInput,
        ],
      );
    }

    return Column(
      key: ValueKey('pin_${target.id}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        identityAndDots,
        SizedBox(height: shortHeight ? 16 : 22),
        keypadOrInput,
      ],
    );
  }

  Widget _buildSwitching(
    BuildContext context, {
    required bool compact,
    required bool shortHeight,
  }) {
    final target = _switchingTarget ?? c.users.activeUser.value;
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final s = l10n(context);
    final pic = target.personEntity.isEmpty
        ? null
        : c.users.pictureRequest(target.personEntity);
    final displayName = localizedUserName(context, target);

    return Column(
      key: ValueKey('switching_${target.id}'),
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            border: Border.all(color: scheme.primary, width: 3.5),
          ),
          child: UserAvatar(
            user: target,
            picture: pic,
            size: shortHeight ? 76 : (compact ? 96 : 118),
          ),
        ),
        SizedBox(height: shortHeight ? 10 : 16),
        Text(
          displayName,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontSize: shortHeight ? 18 : (compact ? 20 : 23),
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          s.usersSwitchingTo(displayName),
          style: theme.textTheme.bodyMedium?.copyWith(
            color: scheme.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _ProfileCircleTile extends StatelessWidget {
  const _ProfileCircleTile({
    required this.user,
    required this.role,
    required this.picture,
    required this.active,
    required this.locked,
    required this.avatarSize,
    required this.tileWidth,
    required this.shortHeight,
    required this.onTap,
  });

  final KioskUser user;
  final KioskRole role;
  final ({String url, Map<String, String> headers})? picture;
  final bool active;
  final bool locked;
  final double avatarSize;
  final double tileWidth;
  final bool shortHeight;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final badgeSize = shortHeight ? 24.0 : 28.0;

    return Semantics(
      button: true,
      selected: active,
      label: localizedUserName(context, user),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Ks.radiusCard),
        child: Padding(
          padding: EdgeInsets.symmetric(
            horizontal: 6,
            vertical: shortHeight ? 4 : 8,
          ),
          child: SizedBox(
            width: tileWidth,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Stack(
                  clipBehavior: Clip.none,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: active
                              ? scheme.primary
                              : scheme.outlineVariant,
                          width: active ? 3 : 1.5,
                        ),
                      ),
                      child: UserAvatar(
                        user: user,
                        picture: picture,
                        size: avatarSize,
                      ),
                    ),
                    if (active)
                      Positioned(
                        right: 2,
                        bottom: 2,
                        child: Container(
                          width: badgeSize,
                          height: badgeSize,
                          decoration: BoxDecoration(
                            color: scheme.primary,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: scheme.surface,
                              width: 2,
                            ),
                          ),
                          child: Icon(
                            Icons.check,
                            size: shortHeight ? 14 : 16,
                            color: scheme.onPrimary,
                          ),
                        ),
                      )
                    else if (locked)
                      Positioned(
                        right: 2,
                        bottom: 2,
                        child: Container(
                          width: badgeSize,
                          height: badgeSize,
                          decoration: BoxDecoration(
                            color: scheme.surfaceContainerHigh,
                            shape: BoxShape.circle,
                            border: Border.all(color: scheme.outlineVariant),
                          ),
                          child: Icon(
                            Icons.lock_outline,
                            size: shortHeight ? 13 : 15,
                            color: scheme.onSurface,
                          ),
                        ),
                      ),
                  ],
                ),
                SizedBox(height: shortHeight ? 8 : 12),
                Text(
                  localizedUserName(context, user),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontSize: shortHeight ? 14.5 : null,
                    fontWeight: FontWeight.w600,
                    color: active ? scheme.primary : scheme.onSurface,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  localizedRoleName(context, role),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontSize: shortHeight ? 11.5 : 12.5,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _KeypadButton extends StatelessWidget {
  const _KeypadButton({
    this.label,
    this.icon,
    this.tooltip,
    this.height = 52,
    this.subtle = false,
    required this.onTap,
  });

  final String? label;
  final IconData? icon;
  final String? tooltip;
  final double height;
  final bool subtle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(Ks.radiusControl);

    final child = Material(
      color: subtle ? Colors.transparent : scheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: radius,
        side: subtle
            ? BorderSide.none
            : BorderSide(color: scheme.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        borderRadius: radius,
        child: SizedBox(
          height: height,
          child: Center(
            child: icon != null
                ? Icon(icon, size: 22, color: scheme.onSurfaceVariant)
                : Text(
                    label ?? '',
                    style: subtle
                        ? theme.textTheme.labelLarge?.copyWith(
                            color: scheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          )
                        : theme.textTheme.titleMedium?.copyWith(
                            fontSize: height < 48 ? 17.5 : 19,
                            fontWeight: FontWeight.w600,
                          ),
                  ),
          ),
        ),
      ),
    );

    return tooltip == null ? child : Tooltip(message: tooltip!, child: child);
  }
}

/// Active profile bar placed under the Kiosk Drawer header when users are
/// configured.
class DrawerProfileSwitcherBar extends StatelessWidget {
  const DrawerProfileSwitcherBar({
    super.key,
    required this.container,
    required this.onBeforeSwitch,
  });

  final AppContainer container;
  final VoidCallback onBeforeSwitch;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      container.users.activeUser,
      container.users.revision,
      container.users.pictures,
    ]),
    builder: (context, _) {
      if (!container.users.showSwitcherInMenus) {
        return const SizedBox.shrink();
      }
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final user = container.users.activeUser.value;
      final role = container.users.roleOf(user);
      final pic = user.personEntity.isEmpty
          ? null
          : container.users.pictureRequest(user.personEntity);
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
        child: Material(
          color: scheme.surfaceContainerHigh,
          borderRadius: BorderRadius.circular(Ks.radiusRow),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              onBeforeSwitch();
              unawaited(showProfileSwitcherDialog(context, container));
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              child: Row(
                children: [
                  UserAvatar(user: user, picture: pic, size: 36),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          localizedUserName(context, user),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          localizedRoleName(context, role),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  Icon(
                    Icons.unfold_more_rounded,
                    size: 20,
                    color: scheme.onSurfaceVariant,
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

/// Compact profile switcher chip for Compass Quick Controls header.
class CompassProfileSwitcherPill extends StatelessWidget {
  const CompassProfileSwitcherPill({super.key, required this.container});

  final AppContainer container;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: Listenable.merge([
      container.users.activeUser,
      container.users.revision,
      container.users.pictures,
    ]),
    builder: (context, _) {
      if (!container.users.showSwitcherInMenus) {
        return const SizedBox.shrink();
      }
      final theme = Theme.of(context);
      final scheme = theme.colorScheme;
      final screenWidth = MediaQuery.sizeOf(context).width;
      final iconOnly = screenWidth < 480;
      final labelMaxWidth = screenWidth < 640 ? 92.0 : 140.0;
      final user = container.users.activeUser.value;
      final role = container.users.roleOf(user);
      final pic = user.personEntity.isEmpty
          ? null
          : container.users.pictureRequest(user.personEntity);
      return Material(
        color: scheme.surfaceContainer,
        borderRadius: BorderRadius.circular(22),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => unawaited(showProfileSwitcherDialog(context, container)),
          child: Padding(
            padding: EdgeInsets.fromLTRB(5, 5, iconOnly ? 8 : 12, 5),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                UserAvatar(user: user, picture: pic, size: iconOnly ? 30 : 32),
                if (!iconOnly) ...[
                  const SizedBox(width: 8),
                  ConstrainedBox(
                    constraints: BoxConstraints(maxWidth: labelMaxWidth),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          localizedUserName(context, user),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          localizedRoleName(context, role),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                const SizedBox(width: 4),
                Icon(
                  Icons.unfold_more_rounded,
                  size: iconOnly ? 16 : 18,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      );
    },
  );
}
