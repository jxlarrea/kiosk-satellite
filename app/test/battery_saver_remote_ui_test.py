"""Remote UI test for Device > Battery Saver Mode ordering, live status and localization."""
import copy
import json
from functools import partial
from http.server import SimpleHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
from threading import Thread
from playwright.sync_api import expect, sync_playwright

app = Path(__file__).resolve().parents[1]
root = app / "remote-ui"
en = {
    k: v
    for p in (app / "l10n/source").glob("*.arb")
    for k, v in json.loads(p.read_text()).items()
    if not k.startswith("@")
}
es = {
    k: v
    for p in (app.parents[1] / "kiosk-satellite-localization/translations/es").glob("*.arb")
    for k, v in json.loads(p.read_text()).items()
    if not k.startswith("@")
}
mapping = json.loads((app / "l10n/settings.json").read_text())


def setting_entry(key, value, **extra):
    ids = mapping[key]
    return {
        "key": key,
        "value": value,
        "title": en[ids["title"]],
        "description": en[ids["description"]],
        "titleMessageId": ids["title"],
        "descriptionMessageId": ids["description"],
        **extra,
    }


settings_payload = [
    setting_entry("ui.language", "en", type="select", category="Device", section="User Interface", options=["en", "es"]),
    setting_entry("ui.drawer_items", "", type="string", category="Device", section="User Interface"),
    setting_entry("service.cpu_awake", True, type="boolean", category="Device", section="Options", subpage="Kiosk Satellite Service"),
    setting_entry("remote.enabled", True, type="boolean", category="Device", section="Remote Administration", subpage="Remote Administration"),
    setting_entry("battery_saver.enabled", True, type="boolean", category="Device", section="Battery Saver Mode", subpage="Battery Saver Mode"),
    setting_entry("battery_saver.menu", False, type="boolean", category="Device", section="Battery Saver Mode", subpage="Battery Saver Mode", linksTo="ui.drawer_items"),
    setting_entry("battery_saver.disable_when_plugged", True, type="boolean", category="Device", section="Battery Saver Mode", subpage="Battery Saver Mode", dependsOn="battery_saver.enabled"),
    setting_entry("battery_saver.plugged_min_level", 80, type="number", min=0, max=100, step=5, unit="%", category="Device", section="Battery Saver Mode", subpage="Battery Saver Mode", dependsOn="battery_saver.disable_when_plugged"),
    setting_entry("battery_saver.multicast_lock", True, type="boolean", category="Device", section="Settings", subpage="Battery Saver Mode"),
    setting_entry("battery_saver.wifi_lock", True, type="boolean", category="Device", section="Settings", subpage="Battery Saver Mode"),
    setting_entry("battery_saver.cpu_lock", True, type="boolean", category="Device", section="Settings", subpage="Battery Saver Mode"),
    setting_entry("battery_saver.audio_lock", True, type="boolean", category="Device", section="Settings", subpage="Battery Saver Mode"),
    setting_entry("battery_saver.bluetooth_scan", True, type="boolean", category="Device", section="Settings", subpage="Battery Saver Mode"),
    setting_entry("battery_saver.bluetooth_beacon", True, type="boolean", category="Device", section="Settings", subpage="Battery Saver Mode"),
    setting_entry("battery_saver.location", True, type="boolean", category="Device", section="Settings", subpage="Battery Saver Mode"),
    setting_entry("battery_saver.webview", True, type="boolean", category="Device", section="Settings", subpage="Battery Saver Mode"),
    setting_entry("battery_saver.camera", False, type="boolean", category="Device", section="Settings", subpage="Battery Saver Mode"),
    setting_entry("battery_saver.esphome", False, type="boolean", category="Device", section="Settings", subpage="Battery Saver Mode"),
    setting_entry("update.source", "github", type="select", category="Device", section="Kiosk Satellite Updates", subpage="Updates", options=["github", "custom"]),
    setting_entry("shizuku.install_updates", False, type="boolean", category="Device", section="Shizuku", subpage="Shizuku"),
    setting_entry("analytics.basic", True, type="boolean", category="Device", section="Kiosk Satellite Analytics", subpage="Kiosk Satellite Analytics"),
]

subpage_hints = {
    "Kiosk Satellite Service": "Status, what keeps it running, required permissions",
    "Remote Administration": "Manage this kiosk from a browser on your network",
    "Battery Saver Mode": "Release locks and pause background work to save battery",
    "TLS and mTLS": "Server and client certificates for encrypted connections",
    "Updates": "Where the app looks for new releases",
    "Shizuku": "Connection, Android permissions and setup",
    "Kiosk Satellite Analytics": "Share anonymized information to help improve Kiosk Satellite",
}


class Handler(SimpleHTTPRequestHandler):
    def log_message(self, *args):
        pass


server = ThreadingHTTPServer(("127.0.0.1", 0), partial(Handler, directory=str(root)))
Thread(target=server.serve_forever, daemon=True).start()
base = f"http://127.0.0.1:{server.server_port}"
html = (root / "index.html").read_text().replace('<script type="module" src="static/main.js?v=__KSV__"></script>', "")

try:
    with sync_playwright() as p:
        browser = p.chromium.launch(headless=True, args=["--no-sandbox"])
        page = browser.new_page(viewport={"width": 1280, "height": 1400})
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

        patches = []

        def api(route):
            path = route.request.url.split("/api/")[1]
            if path == "settings":
                if route.request.method == "PATCH":
                    body = json.loads(route.request.post_data or "{}")
                    patches.append(body)
                    for item in settings_payload:
                        if item["key"] in body:
                            item["value"] = body[item["key"]]
                    return route.fulfill(json={"ok": True})
                return route.fulfill(json={"settings": settings_payload, "subpageHints": subpage_hints})
            if path == "commands/getBatterySaverStatus":
                return route.fulfill(
                    json={
                        "ok": True,
                        "data": {
                            "enabled": True,
                            "active": False,
                            "pausedWhilePlugged": True,
                            "charging": True,
                            "batteryLevel": 85,
                            "minPluggedLevel": 80,
                        },
                    }
                )
            if path == "commands/getServiceStatus":
                return route.fulfill(
                    json={
                        "ok": True,
                        "data": {
                            "running": True,
                            "foreground": True,
                            "types": ["specialUse"],
                            "cpuAwake": True,
                            "cpuLockHeld": False,
                            "cpuLockSuppressed": True,
                            "wifiLockHeld": False,
                            "wifiLockSuppressed": True,
                            "screenInteractive": False,
                            "notificationsEnabled": True,
                            "reasons": [],
                            "grants": {},
                        },
                    }
                )
            return route.fulfill(json={"ok": True, "data": {}})

        page.route("**/api/**", api)
        page.goto(base + "/")
        page.evaluate(
            """async () => {
                (await import('/static/core.js')).showView('app');
                await (await import('/static/settings.js')).loadSettings();
                (await import('/static/tabs.js')).showTab('device', {refresh: false});
            }"""
        )

        order = page.evaluate(
            """() => [...document.querySelectorAll('#device-pages [data-subpage-entry]')]
                .map((el) => el.dataset.subpageEntry)"""
        )
        assert order[:4] == [
            "Kiosk Satellite Service",
            "Remote Administration",
            "Battery Saver Mode",
            "TLS and mTLS",
        ], f"Unexpected subpage order: {order}"

        page.locator('#device-pages [data-subpage-entry="Battery Saver Mode"]').click()
        panel = page.locator('#tab-device .subpage[data-subpage="Battery Saver Mode"]')
        expect(panel).to_be_visible()
        expect(panel).to_contain_text("Enable Battery Saver Mode")
        expect(panel).to_contain_text("Show in Quick Controls")
        expect(panel).to_contain_text("Battery Saver status (85%)")
        expect(panel).to_contain_text("Paused while plugged in at or above the minimum battery level.")
        expect(panel).to_contain_text("Settings")
        expect(panel).to_contain_text("Multicast lock")
        expect(panel).to_contain_text("Bluetooth beacon")
        expect(panel).to_contain_text("ESPHome connection")
        expect(panel).to_contain_text("Battery Saver Mode guide")

        # Overview Quick Controls tile: turning OFF needs no confirmation modal.
        page.evaluate(
            """async () => {
                await (await import('/static/overview.js')).initOverview();
                (await import('/static/tabs.js')).showTab('dashboard', {refresh: false});
            }"""
        )
        tile = page.locator("#tileBatterySaver")
        expect(tile).to_be_visible()
        expect(tile).to_have_class("action tile no-headless active")
        expect(tile).to_contain_text("Battery Saver on")
        tile.click()
        expect(tile).not_to_have_class("action tile no-headless active")
        expect(tile).to_contain_text("Battery Saver")
        assert patches[-1] == {"battery_saver.enabled": False}

        # Turning ON with Wi-Fi lock + CPU wake lock enabled opens confirmation modal.
        tile.click()
        modal = page.locator(".modal-card")
        expect(modal).to_be_visible()
        expect(modal).to_contain_text("Enable Battery Saver Mode")
        expect(modal).to_contain_text("Wi-Fi lock and CPU wake lock are enabled in Battery Saver Mode.")
        modal.get_by_role("button", name="Cancel").click()
        expect(modal).to_have_count(0)
        expect(tile).to_contain_text("Battery Saver")

        # Confirming in modal enables Battery Saver Mode.
        tile.click()
        expect(modal).to_be_visible()
        modal.get_by_role("button", name="Enable").click()
        expect(modal).to_have_count(0)
        expect(tile).to_contain_text("Battery Saver on")
        assert patches[-1] == {"battery_saver.enabled": True}

        # Turning OFF, then disabling both Wi-Fi lock and CPU wake lock skips the modal on enable.
        tile.click()
        expect(tile).to_contain_text("Battery Saver")
        updated_locks = []
        for item in settings_payload:
            if item["key"] in ("battery_saver.wifi_lock", "battery_saver.cpu_lock"):
                item["value"] = False
                updated_locks.append(copy.deepcopy(item))
        page.evaluate(
            "async (items) => (await import('/static/settings.js')).applySettingsUpdate({settings: items})",
            updated_locks,
        )
        page.wait_for_timeout(50)
        tile.click()
        expect(page.locator(".modal-card")).to_have_count(0)
        expect(tile).to_contain_text("Battery Saver on")

        # Also check Kiosk Satellite Service shows Battery Saver lock suppression.
        page.evaluate("async () => (await import('/static/tabs.js')).showTab('device/Kiosk Satellite Service', {refresh: false})")
        service_panel = page.locator('#tab-device .subpage[data-subpage="Kiosk Satellite Service"]')
        page.evaluate("async (el) => (await import('/static/service.js')).renderServicePage(el)", service_panel.element_handle())
        expect(service_panel).to_contain_text("Off: released by Battery Saver Mode.")

        # Switch back to Battery Saver Mode and switch language to Spanish.
        page.evaluate("async () => (await import('/static/tabs.js')).showTab('device/Battery Saver Mode', {refresh: false})")
        settings_payload[0]["value"] = "es"
        page.evaluate(
            "async (s) => (await import('/static/settings.js')).applySettingsUpdate({settings: [s]})",
            copy.deepcopy(settings_payload[0]),
        )
        expect(panel).to_contain_text(es["settingBatterySaverEnabledTitle"])
        expect(panel).to_contain_text(es["settingBatterySaverBluetoothBeaconTitle"])
        expect(panel).to_contain_text(es["deviceBatterySaverPausedHelp"])
        expect(panel).to_contain_text(es["deviceBatterySaverGuide"])
        assert not errors, errors
        print("Battery Saver Mode remote UI order, live status, service page and Spanish localization verified.")
        browser.close()
finally:
    server.shutdown()
