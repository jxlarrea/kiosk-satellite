package me.jxl.kiosk_satellite

import android.app.admin.DevicePolicyManager
import android.content.ComponentName
import android.content.Context
import android.net.http.SslCertificate
import android.net.http.SslError
import android.os.Handler
import android.os.Looper
import com.pichillilorenzo.flutter_inappwebview_android.Util
import java.io.ByteArrayInputStream
import java.io.File
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.Socket
import java.net.URI
import java.security.KeyStore
import java.security.MessageDigest
import java.security.cert.CertificateException
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.text.SimpleDateFormat
import java.util.Collections
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.Callable
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicInteger
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLEngine
import javax.net.ssl.SSLSocket
import javax.net.ssl.SSLSocketFactory
import javax.net.ssl.TrustManager
import javax.net.ssl.TrustManagerFactory
import javax.net.ssl.X509ExtendedTrustManager
import javax.net.ssl.X509TrustManager
import org.bouncycastle.asn1.x500.X500Name
import org.bouncycastle.asn1.x500.style.BCStyle
import org.bouncycastle.asn1.x500.style.IETFUtils
import org.bouncycastle.util.encoders.Base64 as BcBase64

/**
 * Manages user-trusted CA certificates across all Kiosk Satellite transport
 * stacks (Dart HTTP/WebSockets, Android WebViews and Media3/ExoPlayer).
 *
 * When Kiosk Satellite is the Android Device Owner (including all headless
 * LineageOS Echo Dot and Echo Show images), CA certificates are installed
 * directly into Android's system user CA store via [DevicePolicyManager].
 * On non-Device-Owner devices, imported CA certificates are persisted in
 * [noBackupFilesDir] and enforced across Conscrypt, HttpsURLConnection,
 * Dart SecurityContext and WebView server-trust verification.
 */
object UserCaStore {
    private const val MAX_CA_BYTES = 262_144
    private val probePool = Executors.newCachedThreadPool { r ->
        Thread(r, "ks-ca-probe").apply { isDaemon = true }
    }
    private val generation = AtomicInteger(1)
    private val webViewVerifyCache = ConcurrentHashMap<String, Boolean>()

    @Volatile
    private var storageFile: File? = null

    @Volatile
    private var appCaCerts: List<X509Certificate> = emptyList()

    @Volatile
    private var appOnlyTrustManager: X509TrustManager? = null

    @Volatile
    private var compositeTrustManager: X509TrustManager? = null

    @Volatile
    private var compositeSslFactory: SSLSocketFactory? = null

    @Synchronized
    fun init(context: Context) {
        val appCtx = context.applicationContext
        if (storageFile == null) {
            storageFile = File(appCtx.noBackupFilesDir, "ks-ca-certificates.pem")
            reloadAppStoreLocked()
        }
        HlsPlaylistGuard.installDefaultHttps()
        Util.serverCertTrustVerifier = Util.ServerCertTrustVerifier { _, sslError ->
            verifyWebViewSslError(sslError)
        }
    }

    @Synchronized
    internal fun setAppAuthoritiesForTesting(storePath: File, certs: List<X509Certificate>) {
        storageFile = storePath
        saveAppStoreLocked(certs)
        rebuildTrustStateLocked()
    }

    fun isDeviceOwner(context: Context): Boolean {
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
            ?: return false
        return runCatching { dpm.isDeviceOwnerApp(context.packageName) }.getOrDefault(false)
    }

    fun trustManagersOrNull(): Array<TrustManager>? =
        compositeTrustManager?.let { arrayOf(it) }

    fun sslSocketFactoryOrDefault(defaultFactory: SSLSocketFactory): SSLSocketFactory =
        compositeSslFactory ?: defaultFactory

    fun parseCertificates(
        pemText: String?,
        base64Bytes: String?,
        requireUnexpired: Boolean = true,
    ): List<X509Certificate> {
        val rawBytes: ByteArray = when {
            !base64Bytes.isNullOrBlank() -> try {
                BcBase64.decode(base64Bytes.trim())
            } catch (_: Exception) {
                throw IllegalArgumentException("Invalid certificate file encoding.")
            }
            !pemText.isNullOrBlank() -> pemText.trim().toByteArray(Charsets.UTF_8)
            else -> throw IllegalArgumentException("No certificate found.")
        }
        require(rawBytes.isNotEmpty()) { "No certificate found." }
        require(rawBytes.size <= MAX_CA_BYTES) { "Certificate or key is too large." }

        val cf = CertificateFactory.getInstance("X.509")
        val parsed = try {
            cf.generateCertificates(ByteArrayInputStream(rawBytes))
                .mapNotNull { it as? X509Certificate }
        } catch (_: Exception) {
            emptyList()
        }
        require(parsed.isNotEmpty()) { "No certificate found." }

        val now = System.currentTimeMillis()
        for (cert in parsed) {
            require(cert.basicConstraints >= 0) {
                "Use a CA certificate, not a server or client certificate."
            }
            if (requireUnexpired) {
                require(!Date(now).after(cert.notAfter)) {
                    "The CA certificate has expired."
                }
                require(!Date(now + 300_000L).before(cert.notBefore)) {
                    "The CA certificate is not valid yet."
                }
            }
        }
        return parsed.distinctBy { sha256Hex(it.encoded) }
    }

    @Synchronized
    fun importCertificates(
        context: Context,
        certs: List<X509Certificate>,
    ): Map<String, Any> {
        init(context)
        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
        val admin = ComponentName(context, KioskAdminReceiver::class.java)
        val deviceOwner = isDeviceOwner(context)

        val currentAppByFp = LinkedHashMap<String, X509Certificate>()
        for (existing in appCaCerts) {
            currentAppByFp[sha256Hex(existing.encoded)] = existing
        }

        for (cert in certs) {
            val fp = sha256Hex(cert.encoded)
            val installedToSystem = if (deviceOwner && dpm != null) {
                runCatching { dpm.installCaCert(admin, cert.encoded) }.getOrDefault(false)
            } else {
                false
            }
            if (installedToSystem) {
                currentAppByFp.remove(fp)
            } else {
                currentAppByFp[fp] = cert
            }
        }

        saveAppStoreLocked(currentAppByFp.values.toList())
        rebuildTrustStateLocked()
        clearWebViewSslOnMain()
        return statusPayload(context)
    }

    @Synchronized
    fun removeCertificate(
        context: Context,
        fingerprint: String,
    ): Map<String, Any> {
        init(context)
        val targetFp = fingerprint.trim().lowercase(Locale.US)
        require(targetFp.isNotEmpty()) { "No certificate found." }

        val dpm = context.getSystemService(Context.DEVICE_POLICY_SERVICE) as? DevicePolicyManager
        val admin = ComponentName(context, KioskAdminReceiver::class.java)
        val deviceOwner = isDeviceOwner(context)

        var removedAny = false
        val systemCerts = loadSystemUserAuthorities()
        val matchingSystem = systemCerts.filter { sha256Hex(it.encoded) == targetFp }
        if (matchingSystem.isNotEmpty()) {
            if (!deviceOwner || dpm == null) {
                // Only fail if it is not simply an app-stored cert.
                val alsoInApp = appCaCerts.any { sha256Hex(it.encoded) == targetFp }
                if (!alsoInApp) {
                    throw IllegalArgumentException(
                        "Remove this CA certificate in Android security settings."
                    )
                }
            } else {
                for (cert in matchingSystem) {
                    runCatching { dpm.uninstallCaCert(admin, cert.encoded) }
                    removedAny = true
                }
            }
        }

        val remainingApp = appCaCerts.filterNot { sha256Hex(it.encoded) == targetFp }
        if (remainingApp.size != appCaCerts.size) {
            saveAppStoreLocked(remainingApp)
            removedAny = true
        }

        if (removedAny) {
            rebuildTrustStateLocked()
            clearWebViewSslOnMain()
        }
        return statusPayload(context)
    }

    @Synchronized
    fun statusPayload(context: Context): Map<String, Any> {
        init(context)
        return mapOf(
            "deviceOwner" to isDeviceOwner(context),
            "authorities" to listAuthoritiesLocked(isDeviceOwner(context)),
        )
    }

    @Synchronized
    internal fun listAuthoritiesForTesting(): List<Map<String, Any>> =
        listAuthoritiesLocked(deviceOwner = false)

    private fun listAuthoritiesLocked(deviceOwner: Boolean): List<Map<String, Any>> {
        val byFp = LinkedHashMap<String, Map<String, Any>>()
        val now = System.currentTimeMillis()
        for (cert in loadSystemUserAuthorities()) {
            val fp = sha256Hex(cert.encoded)
            byFp[fp] = certToMap(cert, fp, now, source = "system", removable = deviceOwner)
        }
        for (cert in appCaCerts) {
            val fp = sha256Hex(cert.encoded)
            if (!byFp.containsKey(fp)) {
                byFp[fp] = certToMap(cert, fp, now, source = "app", removable = true)
            }
        }
        return byFp.values.sortedWith(
            compareBy<Map<String, Any>> { (it["displayName"] as? String)?.lowercase(Locale.US).orEmpty() }
                .thenBy { (it["fingerprint"] as? String).orEmpty() }
        )
    }

    private fun loadSystemUserAuthorities(): List<X509Certificate> = runCatching {
        val store = KeyStore.getInstance("AndroidCAStore").apply { load(null) }
        Collections.list(store.aliases())
            .filter { it.startsWith("user:") }
            .mapNotNull { store.getCertificate(it) as? X509Certificate }
    }.getOrDefault(emptyList())

    private fun reloadAppStoreLocked() {
        val file = storageFile
        if (file == null || !file.exists()) {
            appCaCerts = emptyList()
            rebuildTrustStateLocked()
            return
        }
        val loaded = runCatching {
            val bytes = file.readBytes()
            if (bytes.isEmpty()) emptyList()
            else CertificateFactory.getInstance("X.509")
                .generateCertificates(ByteArrayInputStream(bytes))
                .mapNotNull { it as? X509Certificate }
                .distinctBy { sha256Hex(it.encoded) }
        }.getOrDefault(emptyList())
        appCaCerts = loaded
        rebuildTrustStateLocked()
    }

    private fun saveAppStoreLocked(certs: List<X509Certificate>) {
        val file = storageFile ?: return
        file.parentFile?.mkdirs()
        if (certs.isEmpty()) {
            file.delete()
            appCaCerts = emptyList()
            return
        }
        val tmp = File(file.parentFile, "${file.name}.tmp")
        val content = certs.joinToString("\n") { toPem(it).trimEnd() } + "\n"
        tmp.writeBytes(content.toByteArray(Charsets.UTF_8))
        if (!tmp.renameTo(file)) {
            file.writeBytes(content.toByteArray(Charsets.UTF_8))
            tmp.delete()
        }
        appCaCerts = certs
    }

    private fun rebuildTrustStateLocked() {
        generation.incrementAndGet()
        webViewVerifyCache.clear()
        val certs = appCaCerts
        if (certs.isEmpty()) {
            appOnlyTrustManager = null
            compositeTrustManager = null
            compositeSslFactory = null
            HlsPlaylistGuard.onTrustStoreChanged()
            return
        }

        val defaultTm = defaultPlatformTrustManager()
        val appKeyStore = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null, null)
            certs.forEachIndexed { idx, cert ->
                setCertificateEntry("ks-ca-$idx", cert)
            }
        }
        val appTm = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
            .apply { init(appKeyStore) }
            .trustManagers
            .filterIsInstance<X509TrustManager>()
            .first()

        val composite = object : X509ExtendedTrustManager() {
            override fun getAcceptedIssuers(): Array<X509Certificate> =
                defaultTm.acceptedIssuers + appTm.acceptedIssuers

            override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {
                defaultTm.checkClientTrusted(chain, authType)
            }

            override fun checkClientTrusted(
                chain: Array<X509Certificate>,
                authType: String,
                socket: Socket,
            ) {
                if (defaultTm is X509ExtendedTrustManager) {
                    defaultTm.checkClientTrusted(chain, authType, socket)
                } else {
                    defaultTm.checkClientTrusted(chain, authType)
                }
            }

            override fun checkClientTrusted(
                chain: Array<X509Certificate>,
                authType: String,
                engine: SSLEngine,
            ) {
                if (defaultTm is X509ExtendedTrustManager) {
                    defaultTm.checkClientTrusted(chain, authType, engine)
                } else {
                    defaultTm.checkClientTrusted(chain, authType)
                }
            }

            override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {
                try {
                    defaultTm.checkServerTrusted(chain, authType)
                } catch (_: CertificateException) {
                    appTm.checkServerTrusted(chain, authType)
                }
            }

            override fun checkServerTrusted(
                chain: Array<X509Certificate>,
                authType: String,
                socket: Socket,
            ) {
                try {
                    if (defaultTm is X509ExtendedTrustManager) {
                        defaultTm.checkServerTrusted(chain, authType, socket)
                    } else {
                        defaultTm.checkServerTrusted(chain, authType)
                    }
                } catch (_: CertificateException) {
                    appTm.checkServerTrusted(chain, authType)
                    verifyEndpointHostname(chain, (socket as? SSLSocket)?.sslParameters?.endpointIdentificationAlgorithm, (socket as? SSLSocket)?.handshakeSession?.peerHost)
                }
            }

            override fun checkServerTrusted(
                chain: Array<X509Certificate>,
                authType: String,
                engine: SSLEngine,
            ) {
                try {
                    if (defaultTm is X509ExtendedTrustManager) {
                        defaultTm.checkServerTrusted(chain, authType, engine)
                    } else {
                        defaultTm.checkServerTrusted(chain, authType)
                    }
                } catch (_: CertificateException) {
                    appTm.checkServerTrusted(chain, authType)
                    verifyEndpointHostname(chain, engine.sslParameters?.endpointIdentificationAlgorithm, engine.peerHost)
                }
            }
        }

        val sslCtx = SSLContext.getInstance("TLS").apply {
            init(null, arrayOf<TrustManager>(composite), null)
        }
        appOnlyTrustManager = appTm
        compositeTrustManager = composite
        compositeSslFactory = sslCtx.socketFactory
        HlsPlaylistGuard.onTrustStoreChanged()
    }

    private fun verifyEndpointHostname(
        chain: Array<X509Certificate>,
        algorithm: String?,
        peerHost: String?,
    ) {
        if (algorithm.equals("HTTPS", ignoreCase = true) && !peerHost.isNullOrBlank() && chain.isNotEmpty()) {
            if (!matchesHostname(peerHost, chain[0])) {
                throw CertificateException("Hostname $peerHost does not match certificate.")
            }
        }
    }

    private fun defaultPlatformTrustManager(): X509TrustManager =
        TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm())
            .apply { init(null as KeyStore?) }
            .trustManagers
            .filterIsInstance<X509TrustManager>()
            .first()

    private fun clearWebViewSslOnMain() {
        runCatching {
            val looper = Looper.getMainLooper()
            if (looper != null) {
                Handler(looper).post {
                    Util.clearTrackedWebViewSslPreferences()
                }
            }
        }
    }

    fun verifyWebViewSslError(sslError: SslError): Boolean {
        val appTm = appOnlyTrustManager ?: return false
        if (sslError.primaryError != SslError.SSL_UNTRUSTED) return false
        val leaf = extractX509(sslError.certificate) ?: return false
        try {
            leaf.checkValidity()
        } catch (_: Exception) {
            return false
        }
        val uri = runCatching { URI(sslError.url) }.getOrNull() ?: return false
        val host = uri.host?.trim()?.removePrefix("[")?.removeSuffix("]") ?: return false
        if (host.isEmpty() || !matchesHostname(host, leaf)) return false
        val port = if (uri.port > 0) uri.port else 443

        val gen = generation.get()
        val leafFp = sha256Hex(leaf.encoded)
        val cacheKey = "$gen|${host.lowercase(Locale.US)}|$port|$leafFp"
        webViewVerifyCache[cacheKey]?.let { return it }

        // Fast in-memory check when the server leaf is signed directly by an
        // imported root or intermediate CA.
        val directOk = runCatching {
            val authType = when (leaf.publicKey.algorithm.uppercase(Locale.US)) {
                "EC", "ECDSA" -> "ECDHE_ECDSA"
                else -> "RSA"
            }
            appTm.checkServerTrusted(arrayOf(leaf), authType)
            true
        }.getOrDefault(false)
        if (directOk) {
            webViewVerifyCache[cacheKey] = true
            return true
        }

        // Fallback when the server presents an unimported intermediate CA over
        // the wire: perform a short full-chain handshake with our composite
        // SSLSocketFactory and confirm the peer leaf matches.
        val factory = compositeSslFactory ?: return false
        val wireOk = runCatching {
            probePool.submit(Callable {
                (factory.createSocket() as SSLSocket).use { sock ->
                    sock.soTimeout = 2500
                    sock.connect(InetSocketAddress(host, port), 2500)
                    sock.startHandshake()
                    val peerLeaf = sock.session.peerCertificates.firstOrNull() as? X509Certificate
                        ?: return@Callable false
                    sha256Hex(peerLeaf.encoded) == leafFp &&
                        HttpsURLConnection.getDefaultHostnameVerifier().verify(host, sock.session)
                }
            }).get(2800, TimeUnit.MILLISECONDS)
        }.getOrDefault(false)
        webViewVerifyCache[cacheKey] = wireOk
        return wireOk
    }

    private fun extractX509(sslCert: SslCertificate?): X509Certificate? {
        if (sslCert == null) return null
        return runCatching {
            val bundle = SslCertificate.saveState(sslCert)
            val bytes = bundle.getByteArray("x509-certificate") ?: return null
            CertificateFactory.getInstance("X.509")
                .generateCertificate(ByteArrayInputStream(bytes)) as? X509Certificate
        }.getOrNull()
    }

    internal fun matchesHostname(host: String, cert: X509Certificate): Boolean {
        val cleanHost = host.trim().removePrefix("[")?.removeSuffix("]")?.lowercase(Locale.US).orEmpty()
        if (cleanHost.isEmpty()) return false
        val isIp = looksLikeIpLiteral(cleanHost)
        val sans = runCatching { cert.subjectAlternativeNames }.getOrNull().orEmpty()
        var sawDnsOrIpSan = false
        val targetIpBytes = if (isIp) runCatching { InetAddress.getByName(cleanHost).address }.getOrNull() else null

        for (entry in sans) {
            if (entry == null || entry.size < 2) continue
            val type = entry[0] as? Int ?: continue
            val value = entry[1]?.toString()?.trim() ?: continue
            if (type == 7) { // iPAddress
                sawDnsOrIpSan = true
                if (isIp && targetIpBytes != null) {
                    val certIpBytes = runCatching { InetAddress.getByName(value).address }.getOrNull()
                    if (certIpBytes != null && certIpBytes.contentEquals(targetIpBytes)) return true
                }
            } else if (type == 2) { // dNSName
                sawDnsOrIpSan = true
                if (!isIp && matchesDnsPattern(cleanHost, value.lowercase(Locale.US))) return true
            }
        }
        if (sawDnsOrIpSan) return false

        val cn = extractCn(cert.subjectX500Principal.name)?.trim()?.lowercase(Locale.US) ?: return false
        return if (isIp) cleanHost == cn else matchesDnsPattern(cleanHost, cn)
    }

    private fun looksLikeIpLiteral(host: String): Boolean =
        host.contains(':') || host.matches(Regex("^\\d+\\.\\d+\\.\\d+\\.\\d+$"))

    private fun matchesDnsPattern(host: String, pattern: String): Boolean {
        if (pattern.isEmpty()) return false
        if (pattern == host) return true
        if (pattern.startsWith("*.") && pattern.indexOf('.', 2) > 2) {
            val suffix = pattern.substring(1) // ".example.com"
            if (!host.endsWith(suffix) || host.length <= suffix.length) return false
            val leftLabel = host.substring(0, host.length - suffix.length)
            return !leftLabel.contains('.')
        }
        return false
    }

    private fun certToMap(
        cert: X509Certificate,
        fingerprint: String,
        nowMs: Long,
        source: String,
        removable: Boolean,
    ): Map<String, Any> {
        val subjectDn = cert.subjectX500Principal.name
        val issuerDn = cert.issuerX500Principal.name
        val displaySubject = displayName(subjectDn)
        val displayIssuer = displayName(issuerDn)
        val isoFmt = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }
        return mapOf(
            "fingerprint" to fingerprint,
            "subject" to subjectDn,
            "displayName" to displaySubject,
            "issuer" to displayIssuer,
            "notAfter" to cert.notAfter.time,
            "expires" to isoFmt.format(cert.notAfter),
            "expired" to (nowMs > cert.notAfter.time),
            "pem" to toPem(cert),
            "source" to source,
            "removable" to removable,
        )
    }

    private fun extractCn(dn: String): String? = runCatching {
        X500Name(dn).getRDNs(BCStyle.CN).firstOrNull()?.first?.value?.let {
            IETFUtils.valueToString(it)
        }
    }.getOrNull()

    private fun displayName(dn: String): String {
        extractCn(dn)?.takeIf { it.isNotBlank() }?.let { return it }
        return runCatching {
            X500Name(dn).getRDNs(BCStyle.O).firstOrNull()?.first?.value?.let {
                IETFUtils.valueToString(it)
            }
        }.getOrNull()?.takeIf { it.isNotBlank() } ?: dn
    }

    internal fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes)
            .joinToString("") { "%02x".format(it) }

    internal fun toPem(cert: X509Certificate): String {
        val body = BcBase64.toBase64String(cert.encoded)
            .chunked(64)
            .joinToString("\n")
        return "-----BEGIN CERTIFICATE-----\n$body\n-----END CERTIFICATE-----\n"
    }
}
