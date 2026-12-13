#include <jni.h>

#include <cstdint>
#include <string>
#include <vector>

#include "Barcode.h"
#include "BarcodeFormat.h"
#include "ImageView.h"
#include "ReadBarcode.h"
#include "ReaderOptions.h"

namespace {

constexpr int kBitQrCode = 1 << 0;
constexpr int kBitAztec = 1 << 1;
constexpr int kBitDataMatrix = 1 << 2;
constexpr int kBitPdf417 = 1 << 3;
constexpr int kBitEan13 = 1 << 4;
constexpr int kBitEan8 = 1 << 5;
constexpr int kBitUpcA = 1 << 6;
constexpr int kBitUpcE = 1 << 7;
constexpr int kBitCode128 = 1 << 8;
constexpr int kBitCode39 = 1 << 9;
constexpr int kBitCode93 = 1 << 10;
constexpr int kBitCodabar = 1 << 11;
constexpr int kBitItf = 1 << 12;

ZXing::BarcodeFormats formatsFromMask(jint mask) {
    if (mask == 0) {
        return ZXing::BarcodeFormat::QRCode |
               ZXing::BarcodeFormat::MicroQRCode |
               ZXing::BarcodeFormat::RMQRCode |
               ZXing::BarcodeFormat::Aztec |
               ZXing::BarcodeFormat::DataMatrix |
               ZXing::BarcodeFormat::PDF417 |
               ZXing::BarcodeFormat::EAN13 |
               ZXing::BarcodeFormat::EAN8 |
               ZXing::BarcodeFormat::UPCA |
               ZXing::BarcodeFormat::UPCE |
               ZXing::BarcodeFormat::Code128 |
               ZXing::BarcodeFormat::Code39 |
               ZXing::BarcodeFormat::Code93 |
               ZXing::BarcodeFormat::Codabar |
               ZXing::BarcodeFormat::ITF;
    }
    ZXing::BarcodeFormats out = ZXing::BarcodeFormat::None;
    if (mask & kBitQrCode) {
        out |= ZXing::BarcodeFormat::QRCode |
               ZXing::BarcodeFormat::MicroQRCode |
               ZXing::BarcodeFormat::RMQRCode;
    }
    if (mask & kBitAztec) out |= ZXing::BarcodeFormat::Aztec;
    if (mask & kBitDataMatrix) out |= ZXing::BarcodeFormat::DataMatrix;
    if (mask & kBitPdf417) out |= ZXing::BarcodeFormat::PDF417;
    if (mask & kBitEan13) out |= ZXing::BarcodeFormat::EAN13;
    if (mask & kBitEan8) out |= ZXing::BarcodeFormat::EAN8;
    if (mask & kBitUpcA) out |= ZXing::BarcodeFormat::UPCA;
    if (mask & kBitUpcE) out |= ZXing::BarcodeFormat::UPCE;
    if (mask & kBitCode128) out |= ZXing::BarcodeFormat::Code128;
    if (mask & kBitCode39) out |= ZXing::BarcodeFormat::Code39;
    if (mask & kBitCode93) out |= ZXing::BarcodeFormat::Code93;
    if (mask & kBitCodabar) out |= ZXing::BarcodeFormat::Codabar;
    if (mask & kBitItf) out |= ZXing::BarcodeFormat::ITF;
    return out;
}

const char* formatName(ZXing::BarcodeFormat format) {
    switch (format) {
        case ZXing::BarcodeFormat::QRCode:
        case ZXing::BarcodeFormat::MicroQRCode:
        case ZXing::BarcodeFormat::RMQRCode:
            return "qr_code";
        case ZXing::BarcodeFormat::Aztec:
            return "aztec";
        case ZXing::BarcodeFormat::DataMatrix:
            return "data_matrix";
        case ZXing::BarcodeFormat::PDF417:
            return "pdf417";
        case ZXing::BarcodeFormat::EAN13:
            return "ean_13";
        case ZXing::BarcodeFormat::EAN8:
            return "ean_8";
        case ZXing::BarcodeFormat::UPCA:
            return "upc_a";
        case ZXing::BarcodeFormat::UPCE:
            return "upc_e";
        case ZXing::BarcodeFormat::Code128:
            return "code_128";
        case ZXing::BarcodeFormat::Code39:
            return "code_39";
        case ZXing::BarcodeFormat::Code93:
            return "code_93";
        case ZXing::BarcodeFormat::Codabar:
            return "codabar";
        case ZXing::BarcodeFormat::ITF:
            return "itf";
        default:
            return "unknown";
    }
}

jobjectArray decodeView(
    JNIEnv* env,
    const uint8_t* bytes,
    jlong capacity,
    jint width,
    jint height,
    jint rowStride,
    jint pixelStride,
    jint formatMask
) {
    if (!bytes || width <= 0 || height <= 0 || rowStride <= 0 || pixelStride <= 0) {
        return nullptr;
    }
    const jlong minBytes = static_cast<jlong>(height - 1) * rowStride +
                           static_cast<jlong>(width - 1) * pixelStride + 1;
    if (capacity < minBytes) {
        return nullptr;
    }
    ZXing::ReaderOptions options;
    options.setFormats(formatsFromMask(formatMask));
    options.setTryHarder(true);
    options.setTryRotate(true);
    options.setTryInvert(true);
    options.setTryDownscale(true);
    options.setTextMode(ZXing::TextMode::Plain);
    options.setMaxNumberOfSymbols(4);

    ZXing::Barcodes results;
    try {
        ZXing::ImageView view(
            bytes,
            static_cast<int>(capacity),
            width,
            height,
            ZXing::ImageFormat::Lum,
            rowStride,
            pixelStride
        );
        results = ZXing::ReadBarcodes(view, options);
    } catch (...) {
        return nullptr;
    }

    std::vector<std::pair<const char*, std::string>> hits;
    for (const auto& barcode : results) {
        if (!barcode.isValid()) continue;
        std::string text = barcode.text();
        if (text.empty()) continue;
        hits.emplace_back(formatName(barcode.format()), std::move(text));
    }
    if (hits.empty()) return nullptr;

    jclass stringClass = env->FindClass("java/lang/String");
    if (!stringClass) return nullptr;
    jobjectArray out = env->NewObjectArray(
        static_cast<jsize>(hits.size() * 2),
        stringClass,
        nullptr
    );
    if (!out) return nullptr;
    for (size_t i = 0; i < hits.size(); ++i) {
        jstring fmt = env->NewStringUTF(hits[i].first);
        jstring val = env->NewStringUTF(hits[i].second.c_str());
        env->SetObjectArrayElement(out, static_cast<jsize>(i * 2), fmt);
        env->SetObjectArrayElement(out, static_cast<jsize>(i * 2 + 1), val);
        env->DeleteLocalRef(fmt);
        env->DeleteLocalRef(val);
    }
    return out;
}

}  // namespace

extern "C" JNIEXPORT jobjectArray JNICALL
Java_me_jxl_kiosk_1satellite_BarcodeDecoder_nativeDecodeYPlane(
    JNIEnv* env,
    jclass,
    jobject yBuffer,
    jint width,
    jint height,
    jint rowStride,
    jint pixelStride,
    jint formatMask
) {
    if (!yBuffer) return nullptr;
    const auto* ptr = static_cast<const uint8_t*>(env->GetDirectBufferAddress(yBuffer));
    const jlong capacity = env->GetDirectBufferCapacity(yBuffer);
    if (!ptr || capacity <= 0) return nullptr;
    return decodeView(env, ptr, capacity, width, height, rowStride, pixelStride, formatMask);
}

extern "C" JNIEXPORT jobjectArray JNICALL
Java_me_jxl_kiosk_1satellite_BarcodeDecoder_nativeDecodeLuminance(
    JNIEnv* env,
    jclass,
    jbyteArray luma,
    jint width,
    jint height,
    jint formatMask
) {
    if (!luma) return nullptr;
    const jsize length = env->GetArrayLength(luma);
    if (length <= 0) return nullptr;
    jbyte* elems = env->GetByteArrayElements(luma, nullptr);
    if (!elems) return nullptr;
    jobjectArray result = decodeView(
        env,
        reinterpret_cast<const uint8_t*>(elems),
        length,
        width,
        height,
        width,
        1,
        formatMask
    );
    env->ReleaseByteArrayElements(luma, elems, JNI_ABORT);
    return result;
}
