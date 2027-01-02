package me.jxl.kiosk_satellite

import java.io.ByteArrayInputStream
import java.io.StringReader
import java.io.StringWriter
import java.net.InetSocketAddress
import java.net.Socket
import java.security.KeyFactory
import java.security.KeyStore
import java.security.Principal
import java.security.PrivateKey
import java.security.SecureRandom
import java.security.Signature
import java.security.cert.CertificateFactory
import java.security.cert.X509Certificate
import java.security.spec.PKCS8EncodedKeySpec
import java.util.Collections
import java.util.Date
import javax.net.ssl.KeyManager
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLEngine
import javax.net.ssl.SSLException
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManager
import javax.net.ssl.X509ExtendedKeyManager
import javax.net.ssl.X509TrustManager
import org.bouncycastle.asn1.pkcs.PrivateKeyInfo
import org.bouncycastle.asn1.x500.X500Name
import org.bouncycastle.asn1.x500.style.BCStyle
import org.bouncycastle.asn1.x500.style.IETFUtils
import org.bouncycastle.cert.X509CertificateHolder
import org.bouncycastle.jce.provider.BouncyCastleProvider
import org.bouncycastle.openssl.PEMEncryptedKeyPair
import org.bouncycastle.openssl.PEMKeyPair
import org.bouncycastle.openssl.PEMParser
import org.bouncycastle.openssl.jcajce.JcaPEMWriter
import org.bouncycastle.openssl.jcajce.JceOpenSSLPKCS8DecryptorProviderBuilder
import org.bouncycastle.openssl.jcajce.JcePEMDecryptorProviderBuilder
import org.bouncycastle.pkcs.PKCS8EncryptedPrivateKeyInfo
import org.bouncycastle.util.io.pem.PemObject

/**
 * Client certificate and private key material for outbound mTLS connections.
 *
 * Uses an explicit packaged [BouncyCastleProvider] instance for PKCS#12 and
 * encrypted PEM parsing so both modern OpenSSL 3 (PBES2/AES-256) and legacy
 * OpenSSL 1.1 (3DES/RC2) bundles work on Android 7.1 (API 24/25) without
 * hitting Android's stripped system BC provider, then materializes platform
 * JCA [X509Certificate] and [PrivateKey] instances for Conscrypt and WebView.
 */
class ClientTlsMaterial(
    val certificates: List<X509Certificate>,
    val key: PrivateKey,
) {
    init {
        require(certificates.isNotEmpty()) { "No certificate found." }
    }

    val certificate: X509Certificate get() = certificates.first()

    val subject: String get() = displayName(certificate.subjectX500Principal.name)
    val issuer: String get() = displayName(certificate.issuerX500Principal.name)

    private fun pem(value: Any): String = StringWriter().also { out ->
        JcaPEMWriter(out).use { it.writeObject(value) }
    }.toString()

    fun toMap(): Map<String, Any> = mapOf(
        "configured" to true,
        "certificate" to certificates.joinToString("") { pem(it) },
        "privateKey" to pem(PemObject("PRIVATE KEY", key.encoded)),
        "subject" to subject,
        "issuer" to issuer,
        "notBefore" to certificate.notBefore.time,
        "notAfter" to certificate.notAfter.time,
    )

    fun validate(requireUnexpired: Boolean = true) {
        require(certificate.basicConstraints < 0) {
            "Use a client certificate, not a CA certificate."
        }
        require(certificate.extendedKeyUsage?.contains(CLIENT_AUTH_OID) != false) {
            "Certificate does not allow client authentication."
        }
        if (requireUnexpired) {
            val now = System.currentTimeMillis()
            require(!Date(now).after(certificate.notAfter)) {
                "The client certificate has expired."
            }
            // Allow 5 minutes of clock skew for newly issued certificates.
            require(!Date(now + 300_000L).before(certificate.notBefore)) {
                "The client certificate is not valid yet."
            }
            for (cert in certificates.drop(1)) {
                require(!Date(now).after(cert.notAfter)) {
                    "An issuer certificate in the chain has expired."
                }
            }
        }
        require(matchesKey(certificate, key)) {
            "Certificate and private key do not match."
        }
    }

    fun keyManagers(): Array<KeyManager> {
        val password = CharArray(32) { SecureRandom().nextInt(94).plus(33).toChar() }
        val store = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null)
            setKeyEntry("client", key, password, certificates.toTypedArray())
        }
        return KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm())
            .apply { init(store, password) }
            .keyManagers
    }

    fun sslContext(trustAllServerCerts: Boolean = false): SSLContext {
        val trustManagers: Array<TrustManager>? = if (!trustAllServerCerts) {
            UserCaStore.trustManagersOrNull()
        } else {
            arrayOf(object : X509TrustManager {
                override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
                override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) = Unit
                override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) = Unit
            })
        }
        return SSLContext.getInstance("TLS").apply {
            init(keyManagers(), trustManagers, null)
        }
    }

    companion object {
        private const val CLIENT_AUTH_OID = "1.3.6.1.5.5.7.3.2"
        private const val MAX_FILE_BYTES = 262_144
        private val bcProvider = BouncyCastleProvider()

        /**
         * Parses either a binary PKCS#12 (.p12/.pfx) bundle or a combined PEM
         * file containing both the certificate chain and private key.
         */
        fun parseFile(bytes: ByteArray, password: String? = null): ClientTlsMaterial {
            require(bytes.isNotEmpty()) { "No certificate found." }
            require(bytes.size <= MAX_FILE_BYTES) { "Certificate or key is too large." }
            if (looksLikePem(bytes)) {
                val text = String(bytes, Charsets.UTF_8)
                return parsePem(text, text, password)
            }
            return parsePkcs12(bytes, password)
        }

        fun parsePkcs12(bytes: ByteArray, password: String? = null): ClientTlsMaterial {
            require(bytes.isNotEmpty()) { "No certificate found." }
            require(bytes.size <= MAX_FILE_BYTES) { "Certificate or key is too large." }
            val store = loadPkcs12Store(bytes, password)
            val aliases = Collections.list(store.aliases())
            val keyAliases = aliases.filter { runCatching { store.isKeyEntry(it) }.getOrDefault(false) }
            require(keyAliases.isNotEmpty()) { "No private key found in certificate file." }

            val allExtraCerts = aliases
                .mapNotNull { alias -> runCatching { store.getCertificate(alias) as? X509Certificate }.getOrNull() }
                .map { toPlatformCertificate(it.encoded) }

            var lastPasswordFailure: Throwable? = null
            for (alias in keyAliases) {
                val bcKey = try {
                    extractKey(store, alias, password)
                } catch (e: PasswordException) {
                    lastPasswordFailure = e
                    continue
                }
                if (bcKey == null) continue
                val key = toPlatformPrivateKey(bcKey)
                val entryChain = store.getCertificateChain(alias)
                    ?.mapNotNull { (it as? X509Certificate)?.encoded?.let(::toPlatformCertificate) }
                    .orEmpty()
                val candidates = (entryChain + allExtraCerts).distinctBy { it.encoded.contentHashCode() }
                return assembleChain(candidates, key)
            }
            if (lastPasswordFailure != null) {
                throw IllegalArgumentException(lastPasswordFailure.message ?: "Incorrect certificate password.")
            }
            throw IllegalArgumentException("No private key found in certificate file.")
        }

        fun parsePem(
            certificatePem: String,
            privateKeyPem: String,
            password: String? = null,
        ): ClientTlsMaterial {
            require(certificatePem.length <= MAX_FILE_BYTES && privateKeyPem.length <= MAX_FILE_BYTES) {
                "Certificate or key is too large."
            }
            val candidates = mutableListOf<X509Certificate>()
            PEMParser(StringReader(certificatePem)).use { reader ->
                while (true) {
                    val item = try {
                        reader.readObject() ?: break
                    } catch (_: Exception) {
                        throw IllegalArgumentException("Expected PEM certificates.")
                    }
                    if (item is X509CertificateHolder) {
                        candidates.add(toPlatformCertificate(item.encoded))
                    }
                }
            }
            require(candidates.isNotEmpty()) { "No certificate found." }

            var keyInfo: PrivateKeyInfo? = null
            PEMParser(StringReader(privateKeyPem)).use { reader ->
                while (keyInfo == null) {
                    val item = try {
                        reader.readObject() ?: break
                    } catch (_: Exception) {
                        throw IllegalArgumentException("Invalid PEM private key.")
                    }
                    keyInfo = when (item) {
                        is PrivateKeyInfo -> item
                        is PEMKeyPair -> item.privateKeyInfo
                        is PKCS8EncryptedPrivateKeyInfo -> decryptPkcs8(item, password)
                        is PEMEncryptedKeyPair -> decryptPemKeyPair(item, password)
                        else -> null
                    }
                }
            }
            val info = keyInfo ?: throw IllegalArgumentException("No private key found.")
            return assembleChain(candidates, toPlatformPrivateKey(info))
        }

        private fun assembleChain(
            candidates: List<X509Certificate>,
            key: PrivateKey,
        ): ClientTlsMaterial {
            require(candidates.isNotEmpty()) { "No certificate found." }
            val leaf = candidates.firstOrNull { matchesKey(it, key) }
                ?: throw IllegalArgumentException("Certificate and private key do not match.")
            val ordered = mutableListOf(leaf)
            val remaining = candidates.filter { !it.encoded.contentEquals(leaf.encoded) }.toMutableList()
            while (remaining.isNotEmpty()) {
                val current = ordered.last()
                if (current.subjectX500Principal == current.issuerX500Principal) break
                val issuer = remaining.firstOrNull { candidate ->
                    candidate.subjectX500Principal == current.issuerX500Principal &&
                        runCatching { current.verify(candidate.publicKey) }.isSuccess
                } ?: break
                remaining.remove(issuer)
                // Stop before appending a self-signed root CA when leaf is already signed by it or intermediates.
                if (issuer.subjectX500Principal == issuer.issuerX500Principal &&
                    runCatching { issuer.verify(issuer.publicKey) }.isSuccess
                ) {
                    break
                }
                ordered.add(issuer)
            }
            return ClientTlsMaterial(ordered, key)
        }

        private fun matchesKey(cert: X509Certificate, key: PrivateKey): Boolean {
            val algorithm = when (key.algorithm) {
                "EC", "ECDSA" -> "SHA256withECDSA"
                "RSA" -> "SHA256withRSA"
                else -> return false
            }
            return runCatching {
                val challenge = ByteArray(32).also { SecureRandom().nextBytes(it) }
                val sig = Signature.getInstance(algorithm).run {
                    initSign(key)
                    update(challenge)
                    sign()
                }
                Signature.getInstance(algorithm).run {
                    initVerify(cert.publicKey)
                    update(challenge)
                    verify(sig)
                }
            }.getOrDefault(false)
        }

        private fun toPlatformCertificate(der: ByteArray): X509Certificate =
            CertificateFactory.getInstance("X.509")
                .generateCertificate(ByteArrayInputStream(der)) as X509Certificate

        private fun toPlatformPrivateKey(bcKey: PrivateKey): PrivateKey {
            val encoded = bcKey.encoded ?: throw IllegalArgumentException("Private key cannot be exported.")
            return toPlatformPrivateKey(PrivateKeyInfo.getInstance(encoded))
        }

        private fun toPlatformPrivateKey(info: PrivateKeyInfo): PrivateKey {
            val algorithm = when (info.privateKeyAlgorithm.algorithm.id) {
                "1.2.840.10045.2.1" -> "EC"
                "1.2.840.113549.1.1.1" -> "RSA"
                else -> throw IllegalArgumentException("Use an EC or RSA private key.")
            }
            return KeyFactory.getInstance(algorithm).generatePrivate(PKCS8EncodedKeySpec(info.encoded))
        }

        private fun loadPkcs12Store(bytes: ByteArray, password: String?): KeyStore {
            val attempts: List<CharArray?> = if (password.isNullOrEmpty()) {
                listOf(CharArray(0), null)
            } else {
                listOf(password.toCharArray())
            }
            val factories = listOf<() -> KeyStore>(
                { KeyStore.getInstance("PKCS12", bcProvider) },
                { KeyStore.getInstance("PKCS12") },
            )
            var lastError: Exception? = null
            for (makeStore in factories) {
                for (chars in attempts) {
                    try {
                        return makeStore().apply {
                            load(ByteArrayInputStream(bytes), chars)
                        }
                    } catch (e: Exception) {
                        lastError = e
                    }
                }
            }
            if (isPasswordFailure(lastError)) {
                throw IllegalArgumentException(
                    if (password.isNullOrEmpty()) "Certificate file requires a password."
                    else "Incorrect certificate password."
                )
            }
            throw IllegalArgumentException("Could not read PKCS#12 certificate file.")
        }

        private class PasswordException(message: String) : Exception(message)

        private fun extractKey(store: KeyStore, alias: String, password: String?): PrivateKey? {
            val attempts: List<CharArray?> = if (password.isNullOrEmpty()) {
                listOf(CharArray(0), null)
            } else {
                listOf(password.toCharArray())
            }
            var lastError: Exception? = null
            for (chars in attempts) {
                try {
                    val k = store.getKey(alias, chars)
                    if (k is PrivateKey) return k
                } catch (e: Exception) {
                    lastError = e
                }
            }
            if (lastError != null && isPasswordFailure(lastError)) {
                throw PasswordException(
                    if (password.isNullOrEmpty()) "Certificate file requires a password."
                    else "Incorrect certificate password."
                )
            }
            return null
        }

        private fun decryptPkcs8(
            encrypted: PKCS8EncryptedPrivateKeyInfo,
            password: String?,
        ): PrivateKeyInfo {
            if (password.isNullOrEmpty()) {
                throw IllegalArgumentException("Private key requires a password.")
            }
            return try {
                val decryptor = JceOpenSSLPKCS8DecryptorProviderBuilder()
                    .setProvider(bcProvider)
                    .build(password.toCharArray())
                encrypted.decryptPrivateKeyInfo(decryptor)
            } catch (_: Exception) {
                throw IllegalArgumentException("Incorrect certificate password.")
            }
        }

        private fun decryptPemKeyPair(
            encrypted: PEMEncryptedKeyPair,
            password: String?,
        ): PrivateKeyInfo {
            if (password.isNullOrEmpty()) {
                throw IllegalArgumentException("Private key requires a password.")
            }
            return try {
                val decryptor = JcePEMDecryptorProviderBuilder()
                    .setProvider(bcProvider)
                    .build(password.toCharArray())
                encrypted.decryptKeyPair(decryptor).privateKeyInfo
            } catch (_: Exception) {
                throw IllegalArgumentException("Incorrect certificate password.")
            }
        }

        private fun isPasswordFailure(error: Throwable?): Boolean {
            var cur = error
            while (cur != null) {
                if (cur is java.security.NoSuchAlgorithmException ||
                    cur is java.security.NoSuchProviderException ||
                    cur is ClassNotFoundException
                ) {
                    return false
                }
                cur = cur.cause
            }
            cur = error
            while (cur != null) {
                if (cur is java.security.UnrecoverableKeyException) return true
                val msg = cur.message?.lowercase().orEmpty()
                if ("mac invalid" in msg ||
                    "wrong password" in msg ||
                    "password" in msg ||
                    "bad padding" in msg ||
                    "pad block corrupted" in msg ||
                    "unable to unwrap" in msg ||
                    "decrypt" in msg
                ) {
                    return true
                }
                cur = cur.cause
            }
            return false
        }

        private fun looksLikePem(bytes: ByteArray): Boolean {
            val preview = String(bytes, 0, minOf(bytes.size, 4096), Charsets.ISO_8859_1)
            return "-----BEGIN " in preview
        }

        fun displayName(dn: String): String {
            return runCatching {
                val name = X500Name(dn)
                for (attr in listOf(BCStyle.CN, BCStyle.O, BCStyle.OU)) {
                    val rdn = name.getRDNs(attr).firstOrNull()?.first ?: continue
                    val text = IETFUtils.valueToString(rdn.value).trim()
                    if (text.isNotEmpty()) return@runCatching text
                }
                dn
            }.getOrDefault(dn)
        }

        /**
         * Diagnostic TLS handshake probe used when an HTTPS Home Assistant
         * connection closes before returning HTTP headers (for example TLS 1.3
         * post-handshake `certificate_required` alerts that BoringSSL surfaces
         * to `dart:io` as an early EOF). Tracks via [X509ExtendedKeyManager]
         * whether the server actually sent a TLS `CertificateRequest` frame.
         */
        fun probeServerClientAuth(
            host: String,
            port: Int,
            material: ClientTlsMaterial?,
            timeoutMs: Int = 4000,
        ): Map<String, Any?> {
            val requested = java.util.concurrent.atomic.AtomicBoolean(false)
            val trackingKm = object : X509ExtendedKeyManager() {
                override fun chooseClientAlias(
                    keyType: Array<out String>?,
                    issuers: Array<out Principal>?,
                    socket: Socket?,
                ): String? {
                    requested.set(true)
                    return if (material != null) "client" else null
                }

                override fun chooseEngineClientAlias(
                    keyType: Array<out String>?,
                    issuers: Array<out Principal>?,
                    engine: SSLEngine?,
                ): String? {
                    requested.set(true)
                    return if (material != null) "client" else null
                }

                override fun getCertificateChain(alias: String?): Array<X509Certificate>? =
                    if (alias == "client") material?.certificates?.toTypedArray() else null

                override fun getPrivateKey(alias: String?): PrivateKey? =
                    if (alias == "client") material?.key else null

                override fun getClientAliases(
                    keyType: String?,
                    issuers: Array<out Principal>?,
                ): Array<String>? = if (material != null) arrayOf("client") else null

                override fun getServerAliases(
                    keyType: String?,
                    issuers: Array<out Principal>?,
                ): Array<String>? = null

                override fun chooseServerAlias(
                    keyType: String?,
                    issuers: Array<out Principal>?,
                    socket: Socket?,
                ): String? = null
            }
            val trustAll = arrayOf<TrustManager>(
                object : X509TrustManager {
                    override fun checkClientTrusted(chain: Array<X509Certificate>, authType: String) {}
                    override fun checkServerTrusted(chain: Array<X509Certificate>, authType: String) {}
                    override fun getAcceptedIssuers(): Array<X509Certificate> = emptyArray()
                }
            )
            val ctx = SSLContext.getInstance("TLS").apply {
                init(arrayOf<KeyManager>(trackingKm), trustAll, null)
            }
            return try {
                (ctx.socketFactory.createSocket() as SSLSocket).use { sock ->
                    sock.soTimeout = timeoutMs
                    sock.connect(InetSocketAddress(host, port), timeoutMs)
                    sock.startHandshake()
                    sock.outputStream.write(
                        "GET /api/ HTTP/1.1\r\nHost: $host\r\nConnection: close\r\n\r\n"
                            .toByteArray(Charsets.ISO_8859_1)
                    )
                    sock.outputStream.flush()
                    val firstByte = sock.inputStream.read()
                    val req = requested.get()
                    mapOf(
                        "clientCertRequested" to req,
                        "rejected" to (req && firstByte < 0),
                        "alert" to null,
                    )
                }
            } catch (e: SSLException) {
                val req = requested.get()
                mapOf(
                    "clientCertRequested" to req,
                    "rejected" to req,
                    "alert" to (e.message ?: e.javaClass.simpleName),
                )
            } catch (e: Exception) {
                mapOf(
                    "clientCertRequested" to requested.get(),
                    "rejected" to false,
                    "alert" to (e.message ?: e.javaClass.simpleName),
                )
            }
        }
    }
}
