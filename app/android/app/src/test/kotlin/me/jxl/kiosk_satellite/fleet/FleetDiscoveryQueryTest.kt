package me.jxl.kiosk_satellite.fleet

import android.app.Application
import android.os.Looper
import java.io.ByteArrayOutputStream
import java.io.DataOutputStream
import java.net.DatagramPacket
import java.net.InetAddress
import java.net.MulticastSocket
import java.util.concurrent.CopyOnWriteArrayList
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.RuntimeEnvironment
import org.robolectric.Shadows.shadowOf
import org.robolectric.annotation.Config
import org.robolectric.annotation.LooperMode

@RunWith(RobolectricTestRunner::class)
@Config(manifest = Config.NONE, application = Application::class, sdk = [28])
@LooperMode(LooperMode.Mode.PAUSED)
class FleetDiscoveryQueryTest {
    private class CapturingSocket : MulticastSocket(0) {
        val sent = CopyOnWriteArrayList<DatagramPacket>()
        private val closed = CountDownLatch(1)

        override fun send(p: DatagramPacket) {
            sent.add(DatagramPacket(p.data.copyOfRange(p.offset, p.offset + p.length), p.length, p.address, p.port))
        }

        override fun receive(p: DatagramPacket) {
            closed.await(5, TimeUnit.SECONDS)
            throw java.net.SocketException("closed")
        }

        override fun close() {
            super.close()
            closed.countDown()
        }
    }

    private fun queryPacket(
        qname: String,
        qtype: Int = 1,
        qclass: Int = 1,
        port: Int = 5353,
        trailingGarbageTruncatedLabel: Boolean = false,
    ): DatagramPacket {
        val bytes = ByteArrayOutputStream().apply {
            val out = DataOutputStream(this)
            out.writeShort(0x1234)
            out.writeShort(0) // standard query
            out.writeShort(if (trailingGarbageTruncatedLabel) 2 else 1)
            out.writeShort(0)
            out.writeShort(0)
            out.writeShort(0)
            for (label in qname.split('.')) {
                val b = label.toByteArray(Charsets.UTF_8)
                out.writeByte(b.size)
                out.write(b)
            }
            out.writeByte(0)
            out.writeShort(qtype)
            out.writeShort(qclass)
            if (trailingGarbageTruncatedLabel) {
                // Claims a 60-byte label with only 2 bytes left, which would
                // throw IndexOutOfBoundsException if DnsReader walked it.
                out.writeByte(60)
                out.writeByte(0x41)
                out.writeByte(0x42)
            }
        }.toByteArray()
        val padded = ByteArray(5) + bytes + ByteArray(4)
        return DatagramPacket(padded, 5, bytes.size, InetAddress.getByName("192.168.1.99"), port)
    }

    @Test
    fun unrelatedQueriesSkipParsingAndSendNothing() {
        val socket = CapturingSocket()
        val discovery = FleetDiscovery(RuntimeEnvironment.getApplication(), { socket }) {}
        try {
            discovery.start(name = "Hallway", port = 2324, hostname = "hallway-panel", fleet = true, id = "abc123")
            val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3)
            while (System.nanoTime() < deadline) {
                shadowOf(Looper.getMainLooper()).idle()
                if (discovery.listening) break
                Thread.sleep(5)
            }
            assertTrue(discovery.listening)
            Thread.sleep(50)
            socket.sent.clear()

            // None of these mention _kiosk-satellite, ks-abc123 or hallway-panel.
            // Even a truncated second question does not throw or log because raw-byte
            // pre-filtering drops the packet before DnsReader runs.
            val unrelated = listOf(
                queryPacket("_googlecast._tcp.local", qtype = 12, trailingGarbageTruncatedLabel = true),
                queryPacket("_airplay._tcp.local", qtype = 12),
                queryPacket("_matter._tcp.local", qtype = 12),
                queryPacket("printer.local", qtype = 1),
                queryPacket("sub-hallway-panel.local", qtype = 1),
            )
            for (pkt in unrelated) discovery.handle(pkt)
            shadowOf(Looper.getMainLooper()).idleFor(java.time.Duration.ofMillis(500))
            Thread.sleep(50)
            assertEquals(0, socket.sent.size)
        } finally {
            discovery.stop()
            shadowOf(Looper.getMainLooper()).idleFor(java.time.Duration.ofMillis(200))
            socket.close()
        }
    }

    @Test
    fun matchingServiceFleetHostAndUserHostQueriesAreParsed() {
        val socket = CapturingSocket()
        val discovery = FleetDiscovery(RuntimeEnvironment.getApplication(), { socket }) {}
        try {
            discovery.start(name = "Hallway", port = 2324, hostname = "hallway-panel", fleet = true, id = "abc123")
            val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(3)
            while (System.nanoTime() < deadline) {
                shadowOf(Looper.getMainLooper()).idle()
                if (discovery.listening) break
                Thread.sleep(5)
            }
            assertTrue(discovery.listening)

            // Verify the pre-filter lets matching queries reach DnsReader by attaching
            // a truncated second question: DnsReader throws IndexOutOfBoundsException
            // only when the pre-filter admits the packet.
            for (qname in listOf(
                "_KIOSK-SATELLITE._tcp.local",
                "KS-ABC123.local",
                "Hallway-Panel.local",
            )) {
                var reachedParser = false
                try {
                    discovery.handle(queryPacket(qname, qtype = 255, trailingGarbageTruncatedLabel = true))
                } catch (_: IndexOutOfBoundsException) {
                    reachedParser = true
                }
                assertTrue("expected parser to run for $qname", reachedParser)
            }

            // With fleet discovery turned off, service and ks-<id> queries skip
            // parsing while the user hostname still reaches handleQuery.
            discovery.start(name = "Hallway", port = 2324, hostname = "hallway-panel", fleet = false, id = "abc123")
            for (qname in listOf("_kiosk-satellite._tcp.local", "ks-abc123.local")) {
                discovery.handle(queryPacket(qname, qtype = 255, trailingGarbageTruncatedLabel = true))
            }
            var hostReached = false
            try {
                discovery.handle(queryPacket("hallway-panel.local", qtype = 1, trailingGarbageTruncatedLabel = true))
            } catch (_: IndexOutOfBoundsException) {
                hostReached = true
            }
            assertTrue(hostReached)
        } finally {
            discovery.stop()
            shadowOf(Looper.getMainLooper()).idleFor(java.time.Duration.ofMillis(200))
            socket.close()
        }
    }
}
