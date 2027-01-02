# TLS and mTLS

Remote Administration, camera streaming and intercom can each be encrypted independently with a local server certificate. Outbound connections to Home Assistant or other servers can also present a client certificate for mutual TLS (mTLS). Both certificates are managed under **Settings > Device > TLS and mTLS** on the device and in Remote Administration.

| Feature | Setting | Location |
| --- | --- | --- |
| Remote admin, REST API and admin WebSocket | Use HTTPS | Device > Remote Administration |
| RTSP and ONVIF camera video and audio | Encrypt stream | Camera > RTSP & ONVIF Streaming |
| Intercom calls and announcements | Encrypt communications | Intercom > TLS |
| Outbound mutual TLS client authentication | Enable mTLS | Device > TLS and mTLS |

Server encryption switches are off by default and stay local to each device. Outbound mTLS settings can stay local or sync across a fleet.

## Remote Administration

**Use HTTPS** changes the existing admin port from HTTP to HTTPS. The API follows the same protocol and the admin WebSocket changes from WS to WSS.

Changing the switch opens a confirmation dialog before anything changes. The dialog explains that the current remote connection will close and shows the new address in a copyable box. **Cancel** keeps the current protocol. **Confirm** applies the change. In the browser, the page then reloads at the new address. The same confirmation appears when switching back to HTTP.

A browser may ask you to accept the self-signed certificate. You may also need to sign in again because HTTP and HTTPS use separate browser storage. Existing fleet connections discover the admin protocol automatically.

## Camera streaming

**Encrypt stream** in the **TLS** group works with both streaming protocols. In RTSP mode it changes the stream to `rtsps://DEVICE_IP:8554/camera`, using your configured streaming port. Commands, video and audio travel through TLS. Use a viewer that supports RTSPS with interleaved TCP media.

VLC 3.0.x, including 3.0.23, cannot open `rtsps://` URLs. VideoLAN lists RTSP over TLS under its [VLC 4.0 development changes](https://github.com/videolan/vlc/blob/master/NEWS). For encrypted playback, use an FFmpeg build with TLS support:

```sh
ffplay -rtsp_transport tcp "rtsps://DEVICE_IP:8554/camera"
```

To use VLC 3.0.x, turn off **Encrypt stream** and open the `rtsp://` address instead. That connection is unencrypted. Changing only the URL scheme while encryption is enabled will not work.

In ONVIF mode the service URL becomes `https://DEVICE_IP:8080/onvif/device_service` and the media profile returns `rtsps://DEVICE_IP:8080/camera`. Both use the configured ONVIF port. Discovery advertises the HTTPS address. WS-Discovery itself still uses unencrypted UDP multicast on port 3702 and carries device metadata, not video or audio.

The viewer must support HTTPS ONVIF services and RTSPS media and accept the device certificate. Clients that only support HTTP or plain RTSP cannot connect while encryption is enabled. RTSP tunneling over HTTP or HTTPS is not supported. Camera authentication remains a separate setting. Changing Remote Administration encryption does not change camera streaming.

## Intercom

**Encrypt communications** controls a separate listener for incoming intercom signaling and audio. It uses HTTPS and WSS when enabled and HTTP and WS when disabled. Enable it on each participating kiosk to encrypt signaling in both directions and the audio connection. It does not change the Remote Administration protocol.

Kiosks with different intercom encryption settings show **Encryption mismatch** and cannot call each other. Enable **Encrypt communications** on all participating kiosks for encrypted calls. **Announce to all** skips kiosks with incompatible encryption settings. The app never sends intercom credentials or audio over plaintext when encryption is enabled. Home Assistant announcements that play only on this kiosk keep their existing behavior.

The operating system assigns the listener a free TCP port. Other kiosks learn that port and its protocol from the public intercom identity endpoint on the admin port. Kiosks must be able to reach each other's intercom listener as well as the admin port. No extra port setting or manual address entry is needed on an unrestricted local network.

Remote Administration and **Find other kiosks** remain prerequisites for discovery. Older kiosks without a separate intercom listener continue to use their admin port. An encrypted kiosk refuses intercom calls and audio on a plaintext admin connection. Changing intercom encryption or its certificate closes active encrypted calls so they can reconnect using the new endpoint.

Fleet and intercom clients accept kiosk self-signed certificates automatically. There is no kiosk trust list or certificate pairing. TLS encrypts the traffic without verifying the peer certificate. Fleet tokens and the shared intercom key still control access. Home Assistant connections and external downloads keep their existing certificate checks.

## Server certificate

The **Server Certificate** section under **Device > TLS and mTLS** manages the local certificate used by Remote Administration, RTSPS/ONVIF camera streaming and encrypted intercom calls:

- **Copy public certificate** on the device or **Download public certificate** in Remote Administration exports the public certificate without its private key.
- **Renew certificate** keeps the generated private key and updates the certificate dates and current device addresses.
- **Import certificate** accepts a PEM certificate chain and matching unencrypted EC or RSA private key. Remote import of the server certificate requires HTTPS. Invalid material leaves the current certificate in place. Other kiosks open this kiosk from the kiosk switcher by the certificate's first DNS name that is neither a wildcard nor `.local`. The Access card shows that name as its address by name.
- **Replace certificate** creates a new private key and self-signed certificate. Browsers may ask you to accept the new certificate. Other kiosks reconnect without updating a trust list.

Generated server certificates last one year. While any server encryption switch is enabled, generated certificates are checked every six hours and renewed automatically within 30 days of expiration. Imported certificates must be renewed by their issuer and imported again. Renew manually after changing the hostname or when you need a new IP address included in the certificate.

Private keys are encrypted with an Android Keystore key and stored outside Android backup. Server private keys are never returned by the API, exported with configuration or copied through Fleet Management. Cloning a configuration keeps each device's own server identity.

Server certificate changes restart encrypted listeners. If certificate loading fails, the affected encrypted listener stays stopped rather than accepting plaintext. Local device settings remain available to renew or replace the certificate.

## Client certificate (mTLS)

If your reverse proxy (such as Nginx, Caddy, Traefik or Cloudflare Tunnel) or Home Assistant server requires a TLS client certificate, configure it under **Settings > Device > TLS and mTLS** in the **Client Certificate (mTLS)** section. You can also import a client certificate during initial setup on the **Connect to Home Assistant** step whenever you enter an `https://` URL or jump to **TLS and mTLS** from **Settings > Home Assistant**.

Mutual TLS authenticates the transport connection before HTTP traffic reaches Home Assistant. Home Assistant user accounts and long-lived access tokens still authenticate the Home Assistant API and dashboard session on top of mTLS, so both global and per-user Home Assistant tokens in **Users & Roles** continue to work normally.

### Controls and host scoping

- **Enable mTLS** (`ha.mtls_enabled`): Master switch that turns outbound client certificate presentation on or off across the device. Turning it off hides the rows below it and stops presenting the certificate without deleting it from secure storage. Importing a client certificate for the first time turns **Enable mTLS** on automatically.
- **Import client certificate** / **Replace client certificate**: Accepts either a **Certificate file** (PKCS#12 `.p12` or `.pfx` bundle with an optional password or a combined PEM file) or **Paste PEM** (PEM client certificate chain and matching PEM private key, unencrypted or passphrase-protected). Both modern OpenSSL 3 (PBES2/AES-256) and legacy OpenSSL 1.1 (3DES/RC2) PKCS#12 bundles are supported on Android 7.1 and newer. Import works on the device screen and in Remote Administration over authenticated HTTP or HTTPS.
- **Use for Home Assistant** (`ha.mtls_use_for_ha`, on by default): Presents the client certificate automatically to the hostname configured in your Home Assistant URL across every transport stack on the kiosk, including REST checks, WebSockets, Lovelace and Custom Pages WebViews, Native Dashboards, the Voice Satellite integration, TTS audio streams and Media3/ExoPlayer HLS camera streams.
- **Additional hosts** (`ha.mtls_hosts`): Optional comma-separated list of hostnames or wildcard domains (for example `*.example.com, ma.example.com`) that should also receive the client certificate, such as Music Assistant, Immich or Go2RTC behind the same proxy. Outbound connections to any host outside **Use for Home Assistant** and **Additional hosts** never receive the client certificate.
- **Remove client certificate**: Deletes the stored client certificate and private key from the device.

### Storage, expiration warnings and Fleet Management

Client private keys are encrypted at rest with an Android Keystore key and excluded from Android backups and standard configuration exports.

While **Enable mTLS** is on, a warning appears in Remote Administration under **Overview > Needs attention** and on **Device > TLS and mTLS** when the client certificate will expire within 3 days. A separate warning appears once it has expired. Each warning includes an **Open TLS and mTLS** button to jump straight to replacement.

In [Fleet Management](fleet.md), the **mTLS client certificate** switch under a profile's **Credentials** is off by default so each kiosk can keep its own per-device certificate. Turn that credential switch on if your kiosks share a single fleet client certificate and you want the leader to distribute it to followers automatically.

### Automating client certificate renewal

If you issue short-lived client certificates from an internal CA (such as step-ca, HashiCorp Vault, OpenSSL or an ACME workflow), you can push renewed certificates directly to each kiosk through the [Remote API](remote-api.md) without restarting the app or touching the screen.

1. Create a long-lived Bearer token once for your renewal script:

```sh
curl -sS -X POST http://DEVICE_IP:2324/api/login \
  -H 'Content-Type: application/json' \
  -d '{"password": "ADMIN_PASSWORD", "ttl_days": 3650}'
```

Save the returned `token` value in `KS_TOKEN`. If **Use HTTPS** is enabled for Remote Administration, use `https://DEVICE_IP:2324` (and `--cacert` with the kiosk's server certificate or your CA).

2. Push a renewed **PEM** certificate chain and private key with `importHaClientCertificate`:

```sh
jq -n \
  --rawfile cert client-fullchain.pem \
  --rawfile key client.key \
  '{certificate: $cert, privateKey: $key}' | \
curl -sS -X POST http://DEVICE_IP:2324/api/commands/importHaClientCertificate \
  -H "Authorization: Bearer $KS_TOKEN" \
  -H 'Content-Type: application/json' \
  -d @-
```

If `client.key` is encrypted with a passphrase, include `"password": "KEY_PASSPHRASE"` in the JSON body.

3. Alternatively, push a renewed **PKCS#12** (`.p12` or `.pfx`) bundle encoded as base64 in `pkcs12`:

```sh
jq -n \
  --arg p12 "$(base64 < client.p12 | tr -d '\n')" \
  --arg pw "P12_PASSWORD" \
  '{pkcs12: $p12, password: $pw}' | \
curl -sS -X POST http://DEVICE_IP:2324/api/commands/importHaClientCertificate \
  -H "Authorization: Bearer $KS_TOKEN" \
  -H 'Content-Type: application/json' \
  -d @-
```

Before replacing the existing identity, the device verifies that the certificate is a valid, unexpired client certificate and matches the private key. Once verified, the new identity is saved to Keystore-backed storage, cached WebView TLS sessions are cleared and active Home Assistant connections reconnect with the new certificate immediately. If you run a fleet with **mTLS client certificate** enabled on the profile, pushing the renewed certificate to the fleet leader distributes it to followers on the next sync.

`importHaClientCertificate` and `haClientCertificate` both return the current public metadata (never the private key):

```json
{
  "ok": true,
  "data": {
    "configured": true,
    "subject": "Kitchen Tablet",
    "issuer": "Homelab mTLS CA",
    "fingerprint": "4366da4d0313d61a798c78b4824fde71bbc1d7299071bb3fbe0d2315a97e1f08",
    "expires": "2027-04-02T07:00:00.000Z",
    "expired": false,
    "expiringSoon": false,
    "enabled": true,
    "useForHa": true,
    "additionalHosts": "*.example.com"
  }
}
```

You can also inspect expiration status, adjust mTLS settings or remove the client certificate from scripts:

```sh
# Check current client certificate metadata and expiration
curl -sS -X POST http://DEVICE_IP:2324/api/commands/haClientCertificate \
  -H "Authorization: Bearer $KS_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{}'

# Update mTLS switches or additional hosts
curl -sS -X PATCH http://DEVICE_IP:2324/api/settings \
  -H "Authorization: Bearer $KS_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"ha.mtls_enabled": true, "ha.mtls_use_for_ha": true, "ha.mtls_hosts": "*.example.com, ma.example.com"}'

# Remove the stored client certificate
curl -sS -X POST http://DEVICE_IP:2324/api/commands/removeHaClientCertificate \
  -H "Authorization: Bearer $KS_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{}'
```

## Private certificate authorities

If Home Assistant or another server on your network uses a certificate signed by your own certificate authority, import that CA under **Settings > Device > TLS and mTLS** in the **Certificate Authorities** section. This works on the device screen and in Remote Administration over authenticated HTTP or HTTPS, including on headless Kiosk Satellite Edition images that have no Android security settings screen.

- **Import CA certificate**: Accepts a **Certificate file** in PEM or DER format (`.crt`, `.cer`, `.pem` or `.der`) or **Paste PEM** with one or more CA certificates. Imported CAs take effect immediately across the dashboard WebViews, Home Assistant API and WebSockets, media playback, camera streams and downloads without restarting the app. **Ignore SSL errors** can stay off.
- **Where CAs are stored**: When Kiosk Satellite is the Android Device Owner (including all Kiosk Satellite Edition images for Echo Dot, Echo and Echo Show), imported CAs are installed directly into Android's system user CA store. On devices without Device Owner, imported CAs are stored in Kiosk Satellite's protected certificate store and enforced across all app connections and WebViews. CAs installed manually in Android's security settings (**Settings > Security > Encryption & credentials > Install a certificate > CA certificate**) are also listed and trusted.
- **Remove**: Removes a CA certificate imported through Kiosk Satellite (or any user CA when Kiosk Satellite is Device Owner) and stops trusting servers signed by it immediately.

The app log lists each trusted CA under the `tls` tag along with any untrusted server certificate that was refused. GitHub downloads and analytics still verify against the system root CAs only.

You can also list, import or remove custom CA certificates through the [Remote API](remote-api.md) using the same Bearer token from [Automating client certificate renewal](#automating-client-certificate-renewal):

```sh
# Import a PEM CA certificate
jq -n --rawfile ca root-ca.crt '{certificate: $ca}' | \
curl -sS -X POST http://DEVICE_IP:2324/api/commands/importCaCertificate \
  -H "Authorization: Bearer $KS_TOKEN" \
  -H 'Content-Type: application/json' \
  -d @-

# Import a binary DER or PEM CA file as base64
jq -n --arg b64 "$(base64 < root-ca.cer | tr -d '\n')" '{certificateBase64: $b64}' | \
curl -sS -X POST http://DEVICE_IP:2324/api/commands/importCaCertificate \
  -H "Authorization: Bearer $KS_TOKEN" \
  -H 'Content-Type: application/json' \
  -d @-

# List trusted custom CA certificates and their SHA-256 fingerprints
curl -sS -X POST http://DEVICE_IP:2324/api/commands/caCertificates \
  -H "Authorization: Bearer $KS_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{}'

# Remove a custom CA certificate by fingerprint
curl -sS -X POST http://DEVICE_IP:2324/api/commands/removeCaCertificate \
  -H "Authorization: Bearer $KS_TOKEN" \
  -H 'Content-Type: application/json' \
  -d '{"fingerprint": "CA_SHA256_FINGERPRINT"}'
```
