/// Reads every entity out of the dashboard page's `hass` for the entity
/// picker: id, name, the state as Home Assistant formats it, icon, device
/// class, unit, area and whether it is hidden, with Home Assistant's
/// language. Answers the string `null` when the page has no `hass`.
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
    var out = [];
    Object.keys(hass.states).forEach(function (id) {
      var s = hass.states[id], e = ents[id] || {};
      var live = shadow[id];
      if (live && typeof live.s === 'string') {
        s = Object.assign({}, s, { state: live.s, attributes: live.a || {} });
      }
      var a = s.attributes || {};
      var areaId = e.area_id || (e.device_id && devs[e.device_id] && devs[e.device_id].area_id);
      var state = s.state;
      try { if (hass.formatEntityState) state = hass.formatEntityState(s); } catch (_) {}
      out.push({
        entity_id: id,
        name: a.friendly_name || id,
        state: String(state),
        icon: a.icon || e.icon || null,
        device_class: a.device_class || null,
        unit: a.unit_of_measurement || null,
        area: areaId && areas[areaId] ? areas[areaId].name : null,
        hidden: !!e.hidden
      });
    });
    return JSON.stringify({ language: hass.language || 'en', entities: out });
  } catch (e) {
    return 'null';
  }
})()
''';
