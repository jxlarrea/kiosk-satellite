/// Reads every entity out of the dashboard page's `hass` for the entity
/// picker: id, name, device, the state as Home Assistant formats it, icon,
/// device class, unit, area and whether it is hidden, with Home
/// Assistant's language. Answers the string `null` when the page has no
/// `hass`.
///
/// The name is the entity's own, as Home Assistant's entity picker shows
/// it, and the device is there to tell two entities with the same name
/// apart. An entity with no name of its own goes by its `friendly_name`,
/// which is then its device's name. The same rule as `entityListName` in
/// entity_list.dart, which names the rows read without the page.
///
/// On a Home Assistant from before 2026.6 an entity may carry its
/// device's name in its own, which the page's frontend takes off as it
/// draws. `strip` does the same here, as `withoutDevicePrefix` does in
/// entity_list.dart, so the name is the same on every version.
///
/// Filter dashboard updates (ws_filter_script.dart) keeps changes away
/// from the page for every entity off the current view, so `hass.states`
/// holds those as they were when the page loaded. A kiosk's own battery
/// sensor read Unavailable in the picker for as long as the page stayed
/// up, because the page loaded before Home Assistant had reached the
/// kiosk again (issue #1793). The filter's shadow follows every entity,
/// so the state and the attributes come from it where it has them.
const entityListScript = r'''
(function () {
  try {
    var el = document.querySelector('home-assistant');
    var hass = el && el.hass;
    if (!hass || !hass.states) return 'null';
    var ents = hass.entities || {}, devs = hass.devices || {}, areas = hass.areas || {};
    var shadow = (window.__ksWs && window.__ksWs.shadow) || {};
    var version = String((hass.config && hass.config.version) || '').split('.');
    var year = parseInt(version[0], 10), month = parseInt(version[1], 10);
    var stripsItself = !(year < 2026 || (year === 2026 && month < 6));
    function strip(name, device) {
      if (!name || !device || name.length < device.length) return null;
      if (name.slice(0, device.length).toLowerCase() !== device.toLowerCase()) return null;
      var rest = name.slice(device.length), left = rest.replace(/^[ \-:]+/, '');
      if (!left) return '';
      if (left.length === rest.length) return null;
      var first = left.split(' ')[0];
      return first === first.toLowerCase() && first !== first.toUpperCase()
        ? left.charAt(0).toUpperCase() + left.slice(1) : left;
    }
    function str(v) { return typeof v === 'string' && v ? v : null; }
    var out = [];
    Object.keys(hass.states).forEach(function (id) {
      var s = hass.states[id], e = ents[id] || {};
      var live = shadow[id];
      if (live && typeof live.s === 'string') {
        s = Object.assign({}, s, { state: live.s, attributes: live.a || {} });
      }
      var a = (s && typeof s.attributes === 'object' && s.attributes) || {};
      var dev = (e.device_id && devs[e.device_id]) || null;
      var areaId = e.area_id || (dev && dev.area_id);
      var own = e.name == null ? '' : String(e.name).trim();
      var devName = dev ? String(dev.name_by_user || dev.name || '').trim() : '';
      if (!stripsItself && !e.has_entity_name) {
        var stripped = strip(own, devName);
        if (stripped !== null) own = stripped;
      }
      var state = s.state;
      try { if (hass.formatEntityState) state = hass.formatEntityState(s); } catch (_) {}
      var friendly = typeof a.friendly_name === 'string' ? a.friendly_name.trim() : '';
      out.push({
        entity_id: id,
        name: own || friendly || devName || id,
        device: own && devName && own.toLowerCase() !== devName.toLowerCase() ? devName : null,
        state: String(state),
        icon: str(a.icon) || str(e.icon),
        device_class: str(a.device_class),
        unit: str(a.unit_of_measurement),
        area: areaId && areas[areaId] ? str(areas[areaId].name) : null,
        hidden: !!e.hidden
      });
    });
    return JSON.stringify({ language: hass.language || 'en', entities: out });
  } catch (e) {
    return 'null';
  }
})()
''';
