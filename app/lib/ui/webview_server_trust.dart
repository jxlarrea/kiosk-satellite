import 'package:flutter_inappwebview/flutter_inappwebview.dart';

import '../core/certificate_log.dart';
import '../managers/settings/definitions.dart' as defs;
import '../managers/settings/settings_manager.dart';

/// The WebViews' answer to a certificate Android does not trust, which
/// already counts the system CAs and the ones the user installed: proceed
/// only when the user opted in with Ignore SSL errors (e.g. a local HA
/// without proper SSL), otherwise refuse. Either way it goes to the app log.
ServerTrustAuthResponse webViewServerTrust(
  String client,
  SettingsManager settings,
  ServerTrustChallenge challenge,
) {
  final space = challenge.protectionSpace;
  final proceed = settings.get(defs.ignoreSslErrors);
  CertificateLog.untrusted(
    client: client,
    host: space.host,
    reason: proceed ? 'Ignore SSL errors is on' : null,
    subject: space.sslCertificate?.issuedTo?.CName,
    issuer: space.sslCertificate?.issuedBy?.CName,
    error: space.sslError?.message ?? space.sslError?.code?.toString(),
  );
  return ServerTrustAuthResponse(
    action: proceed
        ? ServerTrustAuthResponseAction.PROCEED
        : ServerTrustAuthResponseAction.CANCEL,
  );
}

/// The WebViews' answer to a TLS client-certificate request (mTLS): present
/// the stored client certificate chain only when the host matches the
/// configured Home Assistant host or an explicit entry in `ha.mtls_hosts`.
/// Unrelated hosts receive IGNORE so optional-mTLS external pages continue
/// loading without leaking the certificate or poisoning Chromium's cache.
ClientCertResponse webViewClientCert(
  String client,
  SettingsManager settings,
  ClientCertChallenge challenge,
) {
  final host = challenge.protectionSpace.host;
  final present = settings.clientTls.allowsHost(host);
  CertificateLog.clientCertificate(
    client: client,
    host: host,
    presented: present,
    subject: settings.clientTls.subject,
  );
  if (present) {
    return ClientCertResponse(
      action: ClientCertResponseAction.PROCEED,
      certificatePath: '',
      keyStoreType: 'KS_MEMORY',
    );
  }
  return ClientCertResponse(action: ClientCertResponseAction.IGNORE);
}
