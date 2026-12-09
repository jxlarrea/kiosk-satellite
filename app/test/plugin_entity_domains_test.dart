import 'package:flutter_test/flutter_test.dart';
import 'package:kiosk_satellite/ui/plugin_list_setting.dart';

// The entity domains a plugin's entity setting or list field offers in its
// picker: `domains`, as a native dashboard card's entity setting names
// them, or the `domain` older manifests name.
void main() {
  test('an entity setting names the domains its picker offers', () {
    expect(pluginEntityDomains({'type': 'entity'}), isEmpty);
    expect(
      pluginEntityDomains({
        'type': 'entity',
        'domains': ['binary_sensor', 'lock'],
      }),
      ['binary_sensor', 'lock'],
    );
    expect(pluginEntityDomains({'domain': 'light'}), ['light']);
    expect(
      pluginEntityDomains({
        'domain': ['scene', 'script'],
      }),
      ['scene', 'script'],
    );
    // `domains` wins where a manifest carries both.
    expect(
      pluginEntityDomains({
        'domain': 'light',
        'domains': ['lock'],
      }),
      ['lock'],
    );
  });
}
