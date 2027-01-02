package me.jxl.kiosk_satellite

import java.io.ByteArrayOutputStream
import java.io.StringWriter
import java.math.BigInteger
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.security.spec.ECGenParameterSpec
import java.util.Date
import java.util.concurrent.Executors
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLServerSocket
import javax.net.ssl.SSLSocket
import javax.net.ssl.TrustManagerFactory
import org.bouncycastle.asn1.x500.X500Name
import org.bouncycastle.asn1.x509.BasicConstraints
import org.bouncycastle.asn1.x509.ExtendedKeyUsage
import org.bouncycastle.asn1.x509.Extension
import org.bouncycastle.asn1.x509.KeyPurposeId
import org.bouncycastle.asn1.x509.KeyUsage
import org.bouncycastle.cert.jcajce.JcaX509CertificateConverter
import org.bouncycastle.cert.jcajce.JcaX509v3CertificateBuilder
import org.bouncycastle.jce.provider.BouncyCastleProvider
import org.bouncycastle.openssl.PKCS8Generator
import org.bouncycastle.openssl.jcajce.JcaPEMWriter
import org.bouncycastle.openssl.jcajce.JcaPKCS8Generator
import org.bouncycastle.openssl.jcajce.JceOpenSSLPKCS8EncryptorBuilder
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder
import org.bouncycastle.util.io.pem.PemObject
import org.junit.Assert.*
import org.junit.Test

class ClientTlsMaterialTest {
    private val bc = BouncyCastleProvider()

    private fun ecKeyPair(): KeyPair =
        KeyPairGenerator.getInstance("EC").apply {
            initialize(ECGenParameterSpec("secp256r1"))
        }.generateKeyPair()

    private fun rsaKeyPair(): KeyPair =
        KeyPairGenerator.getInstance("RSA").apply {
            initialize(2048)
        }.generateKeyPair()

    private fun issueCert(
        subject: String,
        keyPair: KeyPair,
        issuerName: String = subject,
        issuerKey: PrivateKey = keyPair.private,
        isCa: Boolean = false,
        eku: KeyPurposeId? = KeyPurposeId.id_kp_clientAuth,
        notBeforeOffsetMs: Long = -60_000L,
        notAfterOffsetMs: Long = 365L * 86_400_000L,
    ): X509Certificate {
        val now = System.currentTimeMillis()
        val sigAlg = if (issuerKey.algorithm == "RSA") "SHA256withRSA" else "SHA256withECDSA"
        val builder = JcaX509v3CertificateBuilder(
            X500Name(issuerName),
            BigInteger(159, SecureRandom()),
            Date(now + notBeforeOffsetMs),
            Date(now + notAfterOffsetMs),
            X500Name(subject),
            keyPair.public,
        )
        builder.addExtension(Extension.basicConstraints, true, BasicConstraints(isCa))
        builder.addExtension(
            Extension.keyUsage,
            true,
            KeyUsage(if (isCa) KeyUsage.keyCertSign or KeyUsage.cRLSign else KeyUsage.digitalSignature),
        )
        if (!isCa && eku != null) {
            builder.addExtension(Extension.extendedKeyUsage, false, ExtendedKeyUsage(eku))
        }
        val signer = JcaContentSignerBuilder(sigAlg).build(issuerKey)
        return JcaX509CertificateConverter().getCertificate(builder.build(signer))
    }

    private fun toPem(value: Any): String = StringWriter().also { out ->
        JcaPEMWriter(out).use { it.writeObject(value) }
    }.toString()

    private fun keyPem(key: PrivateKey): String =
        toPem(PemObject("PRIVATE KEY", key.encoded))

    private fun buildPkcs12(
        key: PrivateKey,
        chain: List<X509Certificate>,
        password: String?,
        useBcProvider: Boolean = true,
    ): ByteArray {
        val store = if (useBcProvider) {
            KeyStore.getInstance("PKCS12", bc)
        } else {
            KeyStore.getInstance("PKCS12")
        }
        store.load(null, null)
        val pwd = password?.toCharArray()
        store.setKeyEntry("kiosk", key, pwd ?: CharArray(0), chain.toTypedArray())
        return ByteArrayOutputStream().also { out ->
            store.store(out, pwd ?: CharArray(0))
        }.toByteArray()
    }

    @Test
    fun parsesPkcs12WithIntermediateChainAndCompletesRealMtlsHandshake() {
        val rootKeys = ecKeyPair()
        val rootCert = issueCert("CN=Homelab Root CA", rootKeys, isCa = true)
        val interKeys = ecKeyPair()
        val interCert = issueCert(
            "CN=Homelab Intermediate CA",
            interKeys,
            issuerName = "CN=Homelab Root CA",
            issuerKey = rootKeys.private,
            isCa = true,
        )
        val clientKeys = ecKeyPair()
        val clientCert = issueCert(
            "CN=Living Room Tablet,O=Home",
            clientKeys,
            issuerName = "CN=Homelab Intermediate CA",
            issuerKey = interKeys.private,
        )

        val p12 = buildPkcs12(clientKeys.private, listOf(clientCert, interCert, rootCert), "s3cret!")
        val parsed = ClientTlsMaterial.parseFile(p12, "s3cret!")
        parsed.validate()

        assertEquals("Living Room Tablet", parsed.subject)
        assertEquals("Homelab Intermediate CA", parsed.issuer)
        // Leaf + intermediate kept, self-signed root omitted from wire chain.
        assertEquals(2, parsed.certificates.size)
        assertEquals(clientCert.serialNumber, parsed.certificates[0].serialNumber)
        assertEquals(interCert.serialNumber, parsed.certificates[1].serialNumber)

        // Real TLS server requiring client auth that knows ONLY rootCert (not interCert):
        // handshake only succeeds if client sends full [clientCert, interCert] chain.
        val serverKeys = rsaKeyPair()
        val serverCert = issueCert(
            "CN=home.jxl.me",
            serverKeys,
            isCa = false,
            eku = KeyPurposeId.id_kp_serverAuth,
        )
        val serverKeyStore = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null)
            setKeyEntry("server", serverKeys.private, "pw".toCharArray(), arrayOf(serverCert))
        }
        val kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()).apply {
            init(serverKeyStore, "pw".toCharArray())
        }
        val trustStore = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null)
            setCertificateEntry("root", rootCert)
        }
        val tmf = TrustManagerFactory.getInstance(TrustManagerFactory.getDefaultAlgorithm()).apply {
            init(trustStore)
        }
        val serverCtx = SSLContext.getInstance("TLS").apply {
            init(kmf.keyManagers, tmf.trustManagers, null)
        }

        val serverSocket = (serverCtx.serverSocketFactory.createServerSocket(0) as SSLServerSocket).apply {
            needClientAuth = true
        }
        val pool = Executors.newSingleThreadExecutor()
        try {
            val serverFuture = pool.submit<String> {
                (serverSocket.accept() as SSLSocket).use { accepted ->
                    accepted.soTimeout = 3000
                    accepted.startHandshake()
                    val peer = accepted.session.peerCertificates.first() as X509Certificate
                    accepted.outputStream.write("OK\n".toByteArray())
                    ClientTlsMaterial.displayName(peer.subjectX500Principal.name)
                }
            }
            (parsed.sslContext(trustAllServerCerts = true).socketFactory
                .createSocket("127.0.0.1", serverSocket.localPort) as SSLSocket).use { client ->
                client.soTimeout = 3000
                client.startHandshake()
                assertEquals("OK", client.inputStream.bufferedReader().readLine())
            }
            assertEquals("Living Room Tablet", serverFuture.get())
        } finally {
            serverSocket.close()
            pool.shutdownNow()
        }
    }

    @Test
    fun parsesPasswordlessAndJdkPkcs12AndRsaKeys() {
        val rsa = rsaKeyPair()
        val cert = issueCert("CN=Kitchen Show 5", rsa, eku = null)
        val p12 = buildPkcs12(rsa.private, listOf(cert), null, useBcProvider = false)
        val parsed = ClientTlsMaterial.parseFile(p12, "")
        parsed.validate()
        assertEquals("Kitchen Show 5", parsed.subject)
    }

    @Test
    fun ordersOutOfOrderPemChainAndSupportsEncryptedPemKey() {
        val rootKeys = ecKeyPair()
        val rootCert = issueCert("CN=Root CA", rootKeys, isCa = true)
        val interKeys = ecKeyPair()
        val interCert = issueCert(
            "CN=Intermediate CA",
            interKeys,
            issuerName = "CN=Root CA",
            issuerKey = rootKeys.private,
            isCa = true,
        )
        val leafKeys = ecKeyPair()
        val leafCert = issueCert(
            "CN=Echo Dot Bedroom",
            leafKeys,
            issuerName = "CN=Intermediate CA",
            issuerKey = interKeys.private,
        )

        // Deliberately reversed order: root, intermediate, leaf.
        val reversedChainPem = toPem(rootCert) + toPem(interCert) + toPem(leafCert)
        val encryptor = JceOpenSSLPKCS8EncryptorBuilder(PKCS8Generator.AES_256_CBC)
            .setProvider(bc)
            .setPassword("pem-pass".toCharArray())
            .build()
        val encryptedKeyPem = toPem(JcaPKCS8Generator(leafKeys.private, encryptor).generate())

        assertThrows(IllegalArgumentException::class.java) {
            ClientTlsMaterial.parsePem(reversedChainPem, encryptedKeyPem, "")
        }
        assertThrows(IllegalArgumentException::class.java) {
            ClientTlsMaterial.parsePem(reversedChainPem, encryptedKeyPem, "wrong")
        }

        val parsed = ClientTlsMaterial.parsePem(reversedChainPem, encryptedKeyPem, "pem-pass")
        parsed.validate()
        assertEquals("Echo Dot Bedroom", parsed.subject)
        assertEquals(2, parsed.certificates.size)
        assertEquals(leafCert.serialNumber, parsed.certificates[0].serialNumber)
        assertEquals(interCert.serialNumber, parsed.certificates[1].serialNumber)

        // Combined PEM file passed through parseFile also works.
        val combined = (reversedChainPem + "\n" + keyPem(leafKeys.private)).toByteArray()
        val fromCombined = ClientTlsMaterial.parseFile(combined, null)
        fromCombined.validate()
        assertEquals("Echo Dot Bedroom", fromCombined.subject)
    }

    @Test
    fun rejectsWrongPasswordCaCertServerOnlyCertMismatchAndExpiredCert() {
        val keys = ecKeyPair()
        val clientCert = issueCert("CN=Valid Client", keys)
        val p12 = buildPkcs12(keys.private, listOf(clientCert), "correct-pw")
        val wrongPw = assertThrows(IllegalArgumentException::class.java) {
            ClientTlsMaterial.parseFile(p12, "wrong-pw")
        }
        assertTrue(wrongPw.message!!.contains("password", ignoreCase = true))

        val caCert = issueCert("CN=My CA", keys, isCa = true)
        val caErr = assertThrows(IllegalArgumentException::class.java) {
            ClientTlsMaterial.parsePem(toPem(caCert), keyPem(keys.private)).validate()
        }
        assertEquals("Use a client certificate, not a CA certificate.", caErr.message)

        val serverOnlyCert = issueCert("CN=Server Only", keys, eku = KeyPurposeId.id_kp_serverAuth)
        val ekuErr = assertThrows(IllegalArgumentException::class.java) {
            ClientTlsMaterial.parsePem(toPem(serverOnlyCert), keyPem(keys.private)).validate()
        }
        assertEquals("Certificate does not allow client authentication.", ekuErr.message)

        val otherKeys = ecKeyPair()
        val mismatchErr = assertThrows(IllegalArgumentException::class.java) {
            ClientTlsMaterial.parsePem(toPem(clientCert), keyPem(otherKeys.private))
        }
        assertEquals("Certificate and private key do not match.", mismatchErr.message)

        val expiredCert = issueCert(
            "CN=Expired Client",
            keys,
            notBeforeOffsetMs = -10L * 86_400_000L,
            notAfterOffsetMs = -60_000L,
        )
        val expiredMaterial = ClientTlsMaterial.parsePem(toPem(expiredCert), keyPem(keys.private))
        val expErr = assertThrows(IllegalArgumentException::class.java) {
            expiredMaterial.validate(requireUnexpired = true)
        }
        assertEquals("The client certificate has expired.", expErr.message)
        // Reloading an already-stored expired certificate succeeds so UI can show expiration warning.
        expiredMaterial.validate(requireUnexpired = false)
    }

    @Test
    fun hlsPlaylistGuardHostMatchingSupportsExactAndWildcardDomains() {
        val keys = ecKeyPair()
        val cert = issueCert("CN=Tablet", keys)
        val material = ClientTlsMaterial.parsePem(toPem(cert), keyPem(keys.private))
        try {
            HlsPlaylistGuard.setClientMaterial(material)
            HlsPlaylistGuard.setClientHosts("home.jxl.me", listOf("*.corp.jxl.me", "ma.jxl.me"), true)

            assertTrue(HlsPlaylistGuard.allowsClientCert("home.jxl.me"))
            assertTrue(HlsPlaylistGuard.allowsClientCert("HOME.JXL.ME"))
            assertTrue(HlsPlaylistGuard.allowsClientCert("ma.jxl.me"))
            assertTrue(HlsPlaylistGuard.allowsClientCert("cam1.corp.jxl.me"))
            assertFalse(HlsPlaylistGuard.allowsClientCert("corp.jxl.me"))
            assertFalse(HlsPlaylistGuard.allowsClientCert("evil.com"))
        } finally {
            HlsPlaylistGuard.setClientMaterial(null)
            HlsPlaylistGuard.setClientHosts("", emptyList(), false)
        }
    }

    @Test
    fun defaultHttpsUrlConnectionPresentsClientCertOnlyToAllowedHosts() {
        val caKeys = ecKeyPair()
        val caCert = issueCert("CN=Media3 mTLS CA", caKeys, isCa = true)
        val srvKeys = ecKeyPair()
        val srvCert = issueCert(
            "CN=localhost",
            srvKeys,
            issuerName = "CN=Media3 mTLS CA",
            issuerKey = caKeys.private,
            eku = KeyPurposeId.id_kp_serverAuth,
        )
        val clientKeys = ecKeyPair()
        val clientCert = issueCert(
            "CN=Media3 Tablet",
            clientKeys,
            issuerName = "CN=Media3 mTLS CA",
            issuerKey = caKeys.private,
        )
        val material = ClientTlsMaterial.parsePem(
            toPem(clientCert) + toPem(caCert),
            keyPem(clientKeys.private),
        )

        val ks = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null, null)
            setKeyEntry("server", srvKeys.private, charArrayOf(), arrayOf(srvCert))
        }
        val kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()).apply {
            init(ks, charArrayOf())
        }
        val ts = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
            load(null, null)
            setCertificateEntry("ca", caCert)
        }
        val tmf = javax.net.ssl.TrustManagerFactory.getInstance(
            javax.net.ssl.TrustManagerFactory.getDefaultAlgorithm(),
        ).apply { init(ts) }
        val serverCtx = SSLContext.getInstance("TLS").apply {
            init(kmf.keyManagers, tmf.trustManagers, SecureRandom())
        }

        val server = (serverCtx.serverSocketFactory.createServerSocket(0) as javax.net.ssl.SSLServerSocket).apply {
            needClientAuth = true
        }
        val acceptThread = Thread {
            while (!server.isClosed) {
                val s = runCatching { server.accept() as javax.net.ssl.SSLSocket }.getOrNull() ?: break
                try {
                    s.startHandshake()
                    val reader = s.inputStream.bufferedReader()
                    while (true) {
                        val line = reader.readLine() ?: break
                        if (line.isEmpty()) break
                    }
                    s.outputStream.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nok".toByteArray())
                    s.outputStream.flush()
                } catch (_: Throwable) {
                } finally {
                    runCatching { s.close() }
                }
            }
        }.apply { isDaemon = true; start() }
        val port = server.localPort

        try {
            HlsPlaylistGuard.setClientMaterial(material)
            // 1. Not allowed for 127.0.0.1 yet -> HttpsURLConnection must NOT present client cert and handshake fails
            HlsPlaylistGuard.setClientHosts("home.jxl.me", emptyList(), true)
            val rejected = runCatching {
                val conn = java.net.URL("https://127.0.0.1:$port/api/hls/test")
                    .openConnection() as javax.net.ssl.HttpsURLConnection
                conn.responseCode
            }
            assertTrue("Expected handshake failure when host is not allowed", rejected.isFailure)

            // 2. Allow 127.0.0.1 -> plain URL.openConnection() (the path Media3 / ExoPlayer uses) succeeds with mTLS!
            HlsPlaylistGuard.setClientHosts("127.0.0.1", emptyList(), true)
            val conn = java.net.URL("https://127.0.0.1:$port/api/hls/test")
                .openConnection() as javax.net.ssl.HttpsURLConnection
            assertEquals(200, conn.responseCode)
            assertEquals("ok", conn.inputStream.bufferedReader().readText())
        } finally {
            runCatching { server.close() }
            acceptThread.join(1000)
            HlsPlaylistGuard.setClientMaterial(null)
            HlsPlaylistGuard.setClientHosts("", emptyList(), false)
        }
    }

    @Test
    fun probeServerClientAuthDetectsTlsClientCertificateRequirementWithoutFalsePositives() {
        val caKeys = ecKeyPair()
        val caCert = issueCert("CN=Server mTLS CA", caKeys, isCa = true)
        val srvKeys = ecKeyPair()
        val srvCert = issueCert(
            "CN=localhost",
            srvKeys,
            issuerName = "CN=Server mTLS CA",
            issuerKey = caKeys.private,
            eku = KeyPurposeId.id_kp_serverAuth,
        )
        val validClientKeys = ecKeyPair()
        val validClientCert = issueCert(
            "CN=Valid Tablet",
            validClientKeys,
            issuerName = "CN=Server mTLS CA",
            issuerKey = caKeys.private,
        )
        val validMaterial = ClientTlsMaterial.parsePem(toPem(validClientCert), keyPem(validClientKeys.private))

        val wrongClientKeys = ecKeyPair()
        val wrongClientCert = issueCert("CN=Wrong CA Tablet", wrongClientKeys)
        val wrongMaterial = ClientTlsMaterial.parsePem(toPem(wrongClientCert), keyPem(wrongClientKeys.private))

        fun runServer(needClientAuth: Boolean, block: (Int) -> Unit) {
            val ks = KeyStore.getInstance(KeyStore.getDefaultType()).apply {
                load(null)
                setKeyEntry("srv", srvKeys.private, "pw".toCharArray(), arrayOf(srvCert))
                setCertificateEntry("ca", caCert)
            }
            val kmf = javax.net.ssl.KeyManagerFactory.getInstance(javax.net.ssl.KeyManagerFactory.getDefaultAlgorithm())
                .apply { init(ks, "pw".toCharArray()) }
            val tmf = javax.net.ssl.TrustManagerFactory.getInstance(javax.net.ssl.TrustManagerFactory.getDefaultAlgorithm())
                .apply { init(ks) }
            val ctx = javax.net.ssl.SSLContext.getInstance("TLS").apply {
                init(kmf.keyManagers, tmf.trustManagers, null)
            }
            val server = (ctx.serverSocketFactory.createServerSocket(0) as javax.net.ssl.SSLServerSocket).apply {
                this.needClientAuth = needClientAuth
            }
            val acceptThread = Thread {
                while (!server.isClosed) {
                    val s = runCatching { server.accept() as javax.net.ssl.SSLSocket }.getOrNull() ?: break
                    try {
                        s.startHandshake()
                        if (needClientAuth) {
                            s.outputStream.write("HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nok".toByteArray())
                            s.outputStream.flush()
                        }
                        // When needClientAuth is false, close immediately with 0 HTTP bytes to simulate server crash!
                    } catch (_: Throwable) {
                    } finally {
                        runCatching { s.close() }
                    }
                }
            }.apply { isDaemon = true; start() }
            try {
                block(server.localPort)
            } finally {
                runCatching { server.close() }
                acceptThread.join(1000)
            }
        }

        // 1. mTLS server rejects missing client cert and wrong-CA client cert, accepts valid client cert.
        runServer(needClientAuth = true) { port ->
            val noCert = ClientTlsMaterial.probeServerClientAuth("127.0.0.1", port, null)
            assertEquals(true, noCert["clientCertRequested"])
            assertEquals(true, noCert["rejected"])

            val wrongCert = ClientTlsMaterial.probeServerClientAuth("127.0.0.1", port, wrongMaterial)
            assertEquals(true, wrongCert["clientCertRequested"])
            assertEquals(true, wrongCert["rejected"])

            val okCert = ClientTlsMaterial.probeServerClientAuth("127.0.0.1", port, validMaterial)
            assertEquals(true, okCert["clientCertRequested"])
            assertEquals(false, okCert["rejected"])
        }

        // 2. Non-mTLS server closing immediately with 0 HTTP bytes does NOT false-positive as mTLS.
        runServer(needClientAuth = false) { port ->
            val crashProbe = ClientTlsMaterial.probeServerClientAuth("127.0.0.1", port, null)
            assertEquals(false, crashProbe["clientCertRequested"])
            assertEquals(false, crashProbe["rejected"])
        }
    }
}
