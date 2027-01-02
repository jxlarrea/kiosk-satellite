package me.jxl.kiosk_satellite

import java.io.File
import java.math.BigInteger
import java.net.URL
import java.nio.file.Files
import java.security.KeyPair
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.security.PrivateKey
import java.security.SecureRandom
import java.security.cert.X509Certificate
import java.security.spec.ECGenParameterSpec
import java.util.Date
import java.util.concurrent.Executors
import javax.net.ssl.HttpsURLConnection
import javax.net.ssl.KeyManagerFactory
import javax.net.ssl.SSLContext
import javax.net.ssl.SSLHandshakeException
import javax.net.ssl.SSLServerSocket
import org.bouncycastle.asn1.x500.X500Name
import org.bouncycastle.asn1.x509.BasicConstraints
import org.bouncycastle.asn1.x509.Extension
import org.bouncycastle.asn1.x509.GeneralName
import org.bouncycastle.asn1.x509.GeneralNames
import org.bouncycastle.asn1.x509.KeyUsage
import org.bouncycastle.cert.jcajce.JcaX509CertificateConverter
import org.bouncycastle.cert.jcajce.JcaX509v3CertificateBuilder
import org.bouncycastle.jce.provider.BouncyCastleProvider
import org.bouncycastle.operator.jcajce.JcaContentSignerBuilder
import org.bouncycastle.util.encoders.Base64
import org.junit.After
import org.junit.Assert.*
import org.junit.Test

class UserCaStoreTest {
    private val bc = BouncyCastleProvider()
    private val tempDir: File = Files.createTempDirectory("ks-user-ca-test").toFile()

    @After
    fun tearDown() {
        UserCaStore.setAppAuthoritiesForTesting(File(tempDir, "ks-ca-certificates.pem"), emptyList())
        tempDir.deleteRecursively()
    }

    private fun ecKeyPair(): KeyPair =
        KeyPairGenerator.getInstance("EC").apply {
            initialize(ECGenParameterSpec("secp256r1"))
        }.generateKeyPair()

    private fun issueCert(
        subject: String,
        keyPair: KeyPair,
        issuerName: String = subject,
        issuerKey: PrivateKey = keyPair.private,
        isCa: Boolean,
        dnsSans: List<String> = emptyList(),
        ipSans: List<String> = emptyList(),
        notBeforeOffsetMs: Long = -60_000L,
        notAfterOffsetMs: Long = 365L * 86_400_000L,
    ): X509Certificate {
        val now = System.currentTimeMillis()
        val builder = JcaX509v3CertificateBuilder(
            X500Name(issuerName),
            BigInteger(64, SecureRandom()),
            Date(now + notBeforeOffsetMs),
            Date(now + notAfterOffsetMs),
            X500Name(subject),
            keyPair.public,
        )
        builder.addExtension(Extension.basicConstraints, true, BasicConstraints(isCa))
        if (isCa) {
            builder.addExtension(
                Extension.keyUsage,
                true,
                KeyUsage(KeyUsage.keyCertSign or KeyUsage.cRLSign),
            )
        } else {
            builder.addExtension(
                Extension.keyUsage,
                true,
                KeyUsage(KeyUsage.digitalSignature or KeyUsage.keyEncipherment),
            )
        }
        val names = mutableListOf<GeneralName>()
        dnsSans.forEach { names.add(GeneralName(GeneralName.dNSName, it)) }
        ipSans.forEach { names.add(GeneralName(GeneralName.iPAddress, it)) }
        if (names.isNotEmpty()) {
            builder.addExtension(
                Extension.subjectAlternativeName,
                false,
                GeneralNames(names.toTypedArray()),
            )
        }
        val signer = JcaContentSignerBuilder("SHA256withECDSA").setProvider(bc).build(issuerKey)
        return JcaX509CertificateConverter().setProvider(bc).getCertificate(builder.build(signer))
    }

    @Test
    fun parseAcceptsPemAndDerCaAndRejectsLeafOrExpired() {
        val caKey = ecKeyPair()
        val caCert = issueCert("CN=Homelab Root CA", caKey, isCa = true)
        val pem = UserCaStore.toPem(caCert)
        val derB64 = Base64.toBase64String(caCert.encoded)

        assertEquals(1, UserCaStore.parseCertificates(pem, null).size)
        assertEquals(1, UserCaStore.parseCertificates(null, derB64).size)

        val leaf = issueCert(
            "CN=home.local",
            ecKeyPair(),
            issuerName = "CN=Homelab Root CA",
            issuerKey = caKey.private,
            isCa = false,
            dnsSans = listOf("home.local"),
        )
        val leafErr = assertThrows(IllegalArgumentException::class.java) {
            UserCaStore.parseCertificates(UserCaStore.toPem(leaf), null)
        }
        assertEquals("Use a CA certificate, not a server or client certificate.", leafErr.message)

        val expiredCa = issueCert(
            "CN=Old Root CA",
            ecKeyPair(),
            isCa = true,
            notBeforeOffsetMs = -10L * 86_400_000L,
            notAfterOffsetMs = -86_400_000L,
        )
        val expErr = assertThrows(IllegalArgumentException::class.java) {
            UserCaStore.parseCertificates(UserCaStore.toPem(expiredCa), null)
        }
        assertEquals("The CA certificate has expired.", expErr.message)
    }

    @Test
    fun matchesHostnameVerifiesDnsWildcardAndIpSan() {
        val caKey = ecKeyPair()
        val cert = issueCert(
            "CN=ignored.local",
            ecKeyPair(),
            issuerName = "CN=Homelab Root CA",
            issuerKey = caKey.private,
            isCa = false,
            dnsSans = listOf("home.lan", "*.svc.lan"),
            ipSans = listOf("127.0.0.1", "192.168.1.50"),
        )
        assertTrue(UserCaStore.matchesHostname("home.lan", cert))
        assertTrue(UserCaStore.matchesHostname("ma.svc.lan", cert))
        assertFalse(UserCaStore.matchesHostname("a.b.svc.lan", cert))
        assertFalse(UserCaStore.matchesHostname("ignored.local", cert))
        assertTrue(UserCaStore.matchesHostname("127.0.0.1", cert))
        assertTrue(UserCaStore.matchesHostname("192.168.1.50", cert))
        assertFalse(UserCaStore.matchesHostname("192.168.1.51", cert))
    }

    @Test
    fun defaultHttpsUrlConnectionHotTrustsAndHotDistrustsCustomCa() {
        HlsPlaylistGuard.installDefaultHttps()
        val storeFile = File(tempDir, "ks-ca-certificates.pem")
        UserCaStore.setAppAuthoritiesForTesting(storeFile, emptyList())

        val caKey = ecKeyPair()
        val caCert = issueCert("CN=Homelab Private CA", caKey, isCa = true)
        val srvKey = ecKeyPair()
        val srvCert = issueCert(
            "CN=localhost",
            srvKey,
            issuerName = "CN=Homelab Private CA",
            issuerKey = caKey.private,
            isCa = false,
            dnsSans = listOf("localhost"),
            ipSans = listOf("127.0.0.1"),
        )

        val srvStore = KeyStore.getInstance("PKCS12").apply {
            load(null, null)
            setKeyEntry("srv", srvKey.private, charArrayOf(), arrayOf(srvCert, caCert))
        }
        val kmf = KeyManagerFactory.getInstance(KeyManagerFactory.getDefaultAlgorithm()).apply {
            init(srvStore, charArrayOf())
        }
        val srvCtx = SSLContext.getInstance("TLS").apply {
            init(kmf.keyManagers, null, null)
        }

        val serverSocket = (srvCtx.serverSocketFactory.createServerSocket(0) as SSLServerSocket)
        val pool = Executors.newSingleThreadExecutor()
        val running = java.util.concurrent.atomic.AtomicBoolean(true)
        pool.execute {
            while (running.get()) {
                val client = try {
                    serverSocket.accept()
                } catch (_: Exception) {
                    break
                }
                try {
                    val buf = ByteArray(512)
                    client.getInputStream().read(buf)
                    val body = "CA_OK"
                    val resp = "HTTP/1.1 200 OK\r\nContent-Length: ${body.length}\r\nConnection: close\r\n\r\n$body"
                    client.getOutputStream().write(resp.toByteArray())
                    client.getOutputStream().flush()
                } catch (_: Exception) {
                } finally {
                    runCatching { client.close() }
                }
            }
        }

        try {
            val url = URL("https://localhost:${serverSocket.localPort}/playlist.m3u8")

            // 1. Before importing CA -> rejected with SSLHandshakeException
            assertThrows(SSLHandshakeException::class.java) {
                val conn = (url.openConnection() as HttpsURLConnection)
                conn.connectTimeout = 3000
                conn.readTimeout = 3000
                conn.inputStream.use { it.readBytes() }
            }

            // 2. Import CA into UserCaStore -> trusted immediately on HttpsURLConnection (ExoPlayer/Media3 path)!
            UserCaStore.setAppAuthoritiesForTesting(storeFile, listOf(caCert))
            val connOk = (url.openConnection() as HttpsURLConnection)
            connOk.connectTimeout = 3000
            connOk.readTimeout = 3000
            val body = String(connOk.inputStream.use { it.readBytes() })
            assertEquals("CA_OK", body)

            // 3. Remove CA from UserCaStore -> untrusted immediately again without restart!
            UserCaStore.setAppAuthoritiesForTesting(storeFile, emptyList())
            assertThrows(SSLHandshakeException::class.java) {
                val connAfterRemove = (url.openConnection() as HttpsURLConnection)
                connAfterRemove.connectTimeout = 3000
                connAfterRemove.readTimeout = 3000
                connAfterRemove.inputStream.use { it.readBytes() }
            }
        } finally {
            running.set(false)
            runCatching { serverSocket.close() }
            pool.shutdownNow()
        }
    }
}
