package me.jxl.kiosk_satellite.btproxy;

interface IShizukuBtPairing {
    boolean confirmPairing(String address) = 0;
    void destroy() = 16777114;
}
