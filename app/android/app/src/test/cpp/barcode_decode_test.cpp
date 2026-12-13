#include <cassert>
#include <cstdint>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#include "Barcode.h"
#include "BarcodeFormat.h"
#include "BitMatrix.h"
#include "ImageView.h"
#include "MultiFormatWriter.h"
#include "ReadBarcode.h"
#include "ReaderOptions.h"

int main() {
    struct Case {
        ZXing::BarcodeFormat format;
        const char* payload;
    };
    const Case cases[] = {
        {ZXing::BarcodeFormat::QRCode, "  Raw.Token+KeepCase/12345==  "},
        {ZXing::BarcodeFormat::Code128, "KS-CODE128-99"},
        {ZXing::BarcodeFormat::Code39, "KS39TEST"},
        {ZXing::BarcodeFormat::EAN13, "4006381333931"},
        {ZXing::BarcodeFormat::EAN8, "96385074"},
        {ZXing::BarcodeFormat::UPCA, "036000291452"},
        {ZXing::BarcodeFormat::ITF, "123456789012"},
        {ZXing::BarcodeFormat::DataMatrix, "ks-datamatrix-payload"},
        {ZXing::BarcodeFormat::Aztec, "ks-aztec-payload"},
        {ZXing::BarcodeFormat::PDF417, "ks-pdf417-payload"},
    };

    for (const auto& tc : cases) {
        ZXing::MultiFormatWriter writer(tc.format);
        writer.setMargin(10);
        ZXing::BitMatrix matrix = writer.encode(tc.payload, 240, 240);
        const int w = matrix.width();
        const int h = matrix.height();
        const int rowStride = w + 17;
        std::vector<uint8_t> padded(static_cast<size_t>(rowStride * h), 255);
        for (int y = 0; y < h; ++y) {
            for (int x = 0; x < w; ++x) {
                padded[static_cast<size_t>(y * rowStride + x)] = matrix.get(x, y) ? 0 : 255;
            }
        }
        ZXing::ImageView view(
            padded.data(),
            static_cast<int>(padded.size()),
            w,
            h,
            ZXing::ImageFormat::Lum,
            rowStride,
            1
        );
        ZXing::ReaderOptions opts;
        opts.setFormats(tc.format);
        opts.setTryHarder(true);
        opts.setTryRotate(true);
        opts.setTextMode(ZXing::TextMode::Plain);
        const auto results = ZXing::ReadBarcodes(view, opts);
        assert(!results.empty());
        assert(results[0].isValid());
        assert(results[0].format() == tc.format);
        assert(results[0].text() == std::string(tc.payload));
    }
    std::printf("kiosk_barcode_test: all %zu format cases passed\n", sizeof(cases) / sizeof(cases[0]));
    return 0;
}
