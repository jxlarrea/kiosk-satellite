"""Remote UI test for ESPHome > iBeacon without ESPHome enabled, permissions and responsive layouts."""
import copy
import json
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import expect, sync_playwright

APP = Path(__file__).resolve().parents[1]
ROOT = APP / "remote-ui"
en = {
    k: v
    for p in (APP / "l10n/source").glob("*.arb")
    for k, v in json.loads(p.read_text()).items()
    if not k.startswith("@")
}
es = {
    k: v
    for p in (APP.parents[1] / "kiosk-satellite-localization/translations/es").glob("*.arb")
    for k, v in json.loads(p.read_text()).items()
    if not k.startswith("@")
}
settings_ids = json.loads((APP / "l10n/settings.json").read_text())
option_ids = json.loads((APP / "l10n/setting_options.json").read_text())
placeholder_ids = json.loads((APP / "l10n/setting_placeholders.json").read_text())


def setting_entry(key, value, **extra):
    ids = settings_ids[key]
    item = {
        "key": key,
        "value": value,
        "title": en[ids["title"]],
        "description": en[ids["description"]],
        "titleMessageId": ids["title"],
        "descriptionMessageId": ids["description"],
        **extra,
    }
    if key in placeholder_ids:
        item["placeholder"] = en[placeholder_ids[key]]
        item["placeholderMessageId"] = placeholder_ids[key]
    if key in option_ids:
        item["options"] = list(option_ids[key])
        item["optionLabels"] = {v: en[mid] for v, mid in option_ids[key].items()}
        item["optionMessageIds"] = option_ids[key]
    return item


settings_payload = [
    setting_entry("ui.language", "en", type="select", category="Device", section="User Interface", options=["en", "es"]),
    setting_entry("esphome.enabled", False, type="boolean", category="ESPHome"),
    setting_entry("btproxy.enabled", False, type="boolean", category="ESPHome", section="Bluetooth Proxy", subpage="Bluetooth Proxy", dependsOn="esphome.enabled"),
    setting_entry("ibeacon.enabled", True, type="boolean", category="ESPHome", section="iBeacon", subpage="iBeacon"),
    setting_entry("ibeacon.uuid", "e2c56db5-dffb-48d2-b060-d0f5a71096e0", type="string", category="ESPHome", section="iBeacon", subpage="iBeacon", dependsOn="ibeacon.enabled", perDevice=True),
    setting_entry("ibeacon.major", 1, type="number", category="ESPHome", section="iBeacon", subpage="iBeacon", dependsOn="ibeacon.enabled", perDevice=True),
    setting_entry("ibeacon.minor", 7, type="number", category="ESPHome", section="iBeacon", subpage="iBeacon", dependsOn="ibeacon.enabled", perDevice=True),
    setting_entry("ibeacon.interval", "250ms", type="select", category="ESPHome", section="iBeacon", subpage="iBeacon", dependsOn="ibeacon.enabled"),
    setting_entry("ibeacon.tx_power", "medium", type="select", category="ESPHome", section="iBeacon", subpage="iBeacon", dependsOn="ibeacon.enabled"),
    setting_entry("ibeacon.measured_power", -59, type="number", min=-100, max=0, step=1, unit="dBm", category="ESPHome", section="iBeacon", subpage="iBeacon", dependsOn="ibeacon.enabled", perDevice=True),
]

subpage_hints = {
    "Bluetooth Proxy": "Relay nearby Bluetooth devices to Home Assistant",
    "iBeacon": "Broadcast a Bluetooth LE iBeacon for room presence and proxy calibration",
}

perms = {
    "microphone": True,
    "batteryUnrestricted": True,
    "notification": True,
    "camera": True,
    "bluetooth": False,
    "bluetoothPair": False,
    "bluetoothAdvertise": False,
    "location": False,
    "locationServicesOn": False,
    "hasBluetooth": True,
}
adapter = {"on": True}
ibeacon_support = {"supported": True}
ibeacon_status = {"enabled": True, "advertising": False, "error": "Nearby devices permission not granted."}
commands = []
patches = []


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=str(ROOT)))
Thread(target=server.serve_forever, daemon=True).start()
base = f"http://127.0.0.1:{server.server_port}"
html = (ROOT / "index.html").read_text().replace('<script type="module" src="static/main.js?v=__KSV__"></script>', "")

try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=["--no-sandbox"])
        page = browser.new_page(viewport={"width": 1200, "height": 800})
        page.route(base + "/", lambda r: r.fulfill(body=html, content_type="text/html"))
        page.route(
            "**/static/catalogs.js",
            lambda r: r.fulfill(
                body="export const catalogs = " + json.dumps({"en": en, "es": es}) + ";",
                content_type="text/javascript",
            ),
        )
        errors = []
        page.on("pageerror", lambda e: errors.append(str(e)))

        def api(route):
            path = route.request.url.split("/api/", 1)[1]
            if path == "settings":
                if route.request.method == "PATCH":
                    body = json.loads(route.request.post_data or "{}")
                    patches.append(body)
                    if "ibeacon.major" in body and (body["ibeacon.major"] is None or body["ibeacon.major"] < 0):
                        return route.fulfill(
                            status=400,
                            json={
                                "ok": False,
                                "rejected": ["ibeacon.major"],
                                "errors": {"ibeacon.major": "Enter a whole number between 0 and 65535."},
                            },
                        )
                    for item in settings_payload:
                        if item["key"] in body:
                            item["value"] = body[item["key"]]
                    return route.fulfill(json={"ok": True})
                return route.fulfill(json={"settings": settings_payload, "subpageHints": subpage_hints})
            name = path.removeprefix("commands/")
            params = route.request.post_data_json or {}
            commands.append((name, params))
            if name == "requestOsPermissions":
                if "bluetoothAdvertise" in params.get("which", []):
                    perms["bluetoothAdvertise"] = True
                    ibeacon_status["advertising"] = True
                    ibeacon_status["error"] = None
                return route.fulfill(json={"ok": True, "data": {"bluetoothAdvertise": True}})
            data = {
                "getBleSupport": {"supported": True},
                "getIBeaconSupport": ibeacon_support,
                "ibeaconStatus": ibeacon_status,
                "bluetoothAdapterOn": adapter,
                "getSystemPermissions": perms,
                "esphomeStatus": {"running": False},
            }.get(name, {})
            return route.fulfill(json={"ok": True, "data": data})

        page.route("**/api/**", api)
        page.goto(base + "/")
        page.evaluate(
            """async () => {
                (await import('/static/core.js')).showView('app');
                await (await import('/static/settings.js')).loadSettings();
                (await import('/static/tabs.js')).showTab('esphome', {refresh: false});
            }"""
        )

        # With Enable ESPHome off, Bluetooth Proxy is hidden while iBeacon is reachable.
        esphome_tab = page.locator("#tab-esphome")
        expect(esphome_tab.locator('[data-subpage-entry="Bluetooth Proxy"]')).to_have_count(0)
        entry = esphome_tab.locator('[data-subpage-entry="iBeacon"]')
        expect(entry).to_be_visible()
        entry.click()

        beacon_panel = esphome_tab.locator('.subpage[data-subpage="iBeacon"]')
        expect(beacon_panel).to_be_visible()
        expect(beacon_panel).to_contain_text("Enable iBeacon")
        expect(beacon_panel).to_contain_text("Without this the iBeacon cannot broadcast.")
        # Location permission is NOT asked on the iBeacon page.
        expect(beacon_panel).not_to_contain_text("Location")

        # Device > Permissions Manager only asks for bluetoothAdvertise (not Location) when only iBeacon is on.
        page.evaluate("async () => (await import('/static/tabs.js')).showTab('device', {refresh: false})")
        dev_perms = page.locator("#device-permissions")
        expect(dev_perms).to_contain_text("iBeacon is switched on and cannot broadcast.")

        # Granting from the iBeacon subpage requests bluetoothAdvertise only.
        page.evaluate("async () => (await import('/static/tabs.js')).showTab('esphome/iBeacon', {refresh: false})")
        beacon_panel.get_by_role("button", name="Grant on device").click()
        expect(beacon_panel).to_contain_text("Allows Bluetooth LE iBeacon broadcasts.")
        assert ("requestOsPermissions", {"which": ["bluetoothAdvertise"]}) in commands

        # Clearing Major rejects empty input instead of silently saving 0.
        major_input = beacon_panel.locator('[data-key="ibeacon.major"] input')
        major_input.fill("")
        major_input.dispatch_event("change")
        expect(beacon_panel.locator('[data-key="ibeacon.major"] .row-error')).to_contain_text(
            "Enter a whole number between 0 and 65535."
        )

        # Bluetooth adapter off dims the iBeacon subpage with its own banner.
        adapter["on"] = False
        page.evaluate(
            "async (data) => (await import('/static/live.js')).receiveUpdate('bluetooth', {bluetoothAdapterOn: {ok: True, data}})".replace("True", "true"),
            adapter,
        )
        expect(beacon_panel.locator(".ibeacon-off-banner")).to_have_text(
            "Bluetooth is off. Turn it on to broadcast the iBeacon."
        )
        adapter["on"] = True
        page.evaluate(
            "async (data) => (await import('/static/live.js')).receiveUpdate('bluetooth', {bluetoothAdapterOn: {ok: true, data}})",
            adapter,
        )
        expect(beacon_panel.locator(".ibeacon-off-banner")).to_have_count(0)

        # Check all target screen resolutions (Samsung S8, Echo Show 8, Echo Show 5, Phone) in landscape & portrait.
        for width, height in [
            (1200, 800), (800, 1200),
            (960, 800), (800, 960),
            (787, 393), (393, 787),
            (740, 360), (360, 740),
        ]:
            page.set_viewport_size({"width": width, "height": height})
            overflow = page.evaluate("document.documentElement.scrollWidth > window.innerWidth")
            assert not overflow, f"Horizontal overflow at {width}x{height}"

        assert not errors, errors
        browser.close()
    print("iBeacon remote UI checks passed across all target viewports.")
finally:
    server.shutdown()
