import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_builder.dart';
import 'package:kiosk_satellite/managers/native_dashboards/dashboard_model.dart';

/// How native dashboards are made: new and blank, and copied.
void main() {
  test('a path comes from the name and stays free', () {
    expect(dashboardSlug('Living Room!'), 'living-room');
    expect(dashboardSlug('  Café 2 '), 'caf-2');
    expect(dashboardSlug('***'), '');
    expect(uniqueDashboardPath('home', {'office'}), 'home');
    expect(uniqueDashboardPath('home', {'home', 'home-2'}), 'home-3');
    expect(uniqueDashboardPath('Not ok', {}), 'dashboard');
  });

  test('a new dashboard starts with its name as a Heading card', () {
    final d = NativeDashboard.fromJson(
      blankDashboard(title: 'Hall', path: 'hall'),
    );
    final card = d.views.single.sections.single.cards.single;
    expect((card.type, card.config['heading']), ('heading', 'Hall'));
    expect(d.title, 'Hall');
  });

  test('a copy keeps the views under a new path and name', () {
    final copy = duplicateDashboard(
      blankDashboard(title: 'Hall', path: 'hall'),
      path: 'hall-2',
      title: 'Hall copy',
    );
    final d = NativeDashboard.fromJson(copy);
    expect((d.id, d.path, d.title), ('hall-2', 'hall-2', 'Hall copy'));
  });
}
