package me.jxl.kiosk_satellite

import java.net.Inet4Address
import java.net.InetAddress
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class NetworkInterfaceOrderTest {
    private fun ipv4(host: String): Inet4Address =
        InetAddress.getByName(host) as Inet4Address

    @Test
    fun defaultRankingPrefersPhysicalLanAndTrailsVpnAndPointToPoint() {
        val ranked = DeviceDetails.rankAndroidInterfaces(
            links = listOf(
                DeviceDetails.AndroidNetworkLink(name = "tun0", active = true, rank = 0, vpn = true),
                DeviceDetails.AndroidNetworkLink(name = "wlan0", active = false, rank = 1),
                DeviceDetails.AndroidNetworkLink(name = "eth0", active = false, rank = 0),
            ),
            pointToPoint = listOf("tun0", "vgate0"),
            preferVpn = false,
        )
        assertEquals(listOf("eth0", "wlan0"), ranked.preferred)
        assertEquals(listOf("tun0", "vgate0"), ranked.last)
    }

    @Test
    fun preferVpnPromotesAndroidVpnAheadOfLanWhileKeepingVgate0Last() {
        val ranked = DeviceDetails.rankAndroidInterfaces(
            links = listOf(
                DeviceDetails.AndroidNetworkLink(name = "wlan0", active = true, rank = 1),
                DeviceDetails.AndroidNetworkLink(name = "tun0", active = false, rank = 0, vpn = true),
                DeviceDetails.AndroidNetworkLink(name = "rmnet_data0", active = false, rank = 3, cellular = true),
            ),
            pointToPoint = listOf("tun0", "vgate0", "rmnet_data0"),
            preferVpn = true,
        )
        assertEquals(listOf("tun0", "wlan0", "rmnet_data0"), ranked.preferred)
        assertEquals(listOf("vgate0"), ranked.last)
        assertEquals(listOf("tun0"), ranked.vpn)
        assertEquals(listOf("rmnet_data0"), ranked.cellular)
    }

    @Test
    fun privateOrCgnatIpv4AcceptsRfc1918AndTailscaleCgnatAndRejectsOthers() {
        assertTrue(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("192.168.1.30")))
        assertTrue(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("10.8.0.20")))
        assertTrue(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("172.16.5.4")))
        assertTrue(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("100.64.0.1")))
        assertTrue(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("100.100.42.9")))
        assertTrue(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("100.127.255.254")))

        assertFalse(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("100.63.255.255")))
        assertFalse(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("100.128.0.1")))
        assertFalse(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("8.8.8.8")))
        assertFalse(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("127.0.0.1")))
        assertFalse(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("169.254.1.2")))
        assertFalse(DeviceDetails.isPrivateOrCgnatIpv4(ipv4("0.0.0.0")))
    }
}
