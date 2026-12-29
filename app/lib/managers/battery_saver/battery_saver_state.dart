/// Snapshot of Battery Saver Mode and the restrictions currently in force.
class BatterySaverState {
  const BatterySaverState({
    this.enabled = false,
    this.disableWhenPlugged = false,
    this.minPluggedLevel = 80,
    this.pausedWhilePlugged = false,
    this.charging = false,
    this.batteryLevel,
    this.screenOn = true,
    this.onScreen = true,
    this.multicastLock = false,
    this.wifiLock = false,
    this.cpuLock = false,
    this.audioLock = false,
    this.bluetoothScan = false,
    this.bluetoothBeacon = false,
    this.location = false,
    this.webview = false,
    this.camera = false,
    this.esphome = false,
  });

  static const inactive = BatterySaverState();

  final bool enabled;
  final bool disableWhenPlugged;
  final int minPluggedLevel;
  final bool pausedWhilePlugged;
  final bool charging;
  final int? batteryLevel;
  final bool screenOn;
  final bool onScreen;
  final bool multicastLock;
  final bool wifiLock;
  final bool cpuLock;
  final bool audioLock;
  final bool bluetoothScan;
  final bool bluetoothBeacon;
  final bool location;
  final bool webview;
  final bool camera;
  final bool esphome;

  /// Master switch on and not standing down for external power.
  bool get active => enabled && !pausedWhilePlugged;

  /// Release all Android WifiManager MulticastLocks.
  bool get releaseMulticastLock => active && multicastLock;

  /// Release process-wide Wi-Fi locks.
  bool get releaseWifiLock => active && wifiLock;

  /// Release the service's partial CPU wake lock and screen-off timers.
  bool get releaseCpuLock => active && cpuLock;

  /// Close background microphone capture (AudioIn wake lock) off screen.
  bool get pauseBackgroundAudio =>
      active && audioLock && (!screenOn || !onScreen);

  /// Pause Bluetooth LE proxy scanning while the screen is off.
  bool get pauseBluetoothScan => active && bluetoothScan && !screenOn;

  /// Pause Bluetooth LE iBeacon broadcasting while the screen is off.
  bool get pauseBluetoothBeacon => active && bluetoothBeacon && !screenOn;

  /// Pause GPS receiver updates while the screen is off.
  bool get pauseLocation => active && location && !screenOn;

  /// Pause dashboard WebView rendering and JS timers while the screen is off.
  bool get pauseWebView => active && webview && !screenOn;

  /// Pause camera motion, face and hand detection while the screen is off.
  bool get pauseCamera => active && camera && !screenOn;

  /// Stop the ESPHome API server while the screen is off.
  bool get pauseEsphome => active && esphome && !screenOn;

  Map<String, Object?> toJson() => {
    'enabled': enabled,
    'active': active,
    'disableWhenPlugged': disableWhenPlugged,
    'minPluggedLevel': minPluggedLevel,
    'pausedWhilePlugged': pausedWhilePlugged,
    'charging': charging,
    'batteryLevel': batteryLevel,
    'screenOn': screenOn,
    'onScreen': onScreen,
    'suppressed': {
      'multicastLock': releaseMulticastLock,
      'wifiLock': releaseWifiLock,
      'cpuLock': releaseCpuLock,
      'backgroundAudio': pauseBackgroundAudio,
      'bluetoothScan': pauseBluetoothScan,
      'bluetoothBeacon': pauseBluetoothBeacon,
      'location': pauseLocation,
      'webview': pauseWebView,
      'camera': pauseCamera,
      'esphome': pauseEsphome,
    },
  };

  @override
  bool operator ==(Object other) =>
      other is BatterySaverState &&
      other.enabled == enabled &&
      other.disableWhenPlugged == disableWhenPlugged &&
      other.minPluggedLevel == minPluggedLevel &&
      other.pausedWhilePlugged == pausedWhilePlugged &&
      other.charging == charging &&
      other.batteryLevel == batteryLevel &&
      other.screenOn == screenOn &&
      other.onScreen == onScreen &&
      other.multicastLock == multicastLock &&
      other.wifiLock == wifiLock &&
      other.cpuLock == cpuLock &&
      other.audioLock == audioLock &&
      other.bluetoothScan == bluetoothScan &&
      other.bluetoothBeacon == bluetoothBeacon &&
      other.location == location &&
      other.webview == webview &&
      other.camera == camera &&
      other.esphome == esphome;

  @override
  int get hashCode => Object.hash(
    enabled,
    disableWhenPlugged,
    minPluggedLevel,
    pausedWhilePlugged,
    charging,
    batteryLevel,
    screenOn,
    onScreen,
    multicastLock,
    wifiLock,
    cpuLock,
    audioLock,
    bluetoothScan,
    bluetoothBeacon,
    location,
    webview,
    camera,
    esphome,
  );
}
