/// The devices, by codename (ro.product.device), without the storage for an
/// uploaded APK. The upload is kept while the installer copies it into its
/// session, so it needs about twice the APK's size free. The 5th generation
/// Echo Dot (`cannoli`) has 206 MB for all of its data, so every upload
/// failed there. A release it downloads by itself still installs, since its
/// image keeps downloads in RAM.
const _tooSmall = {'cannoli'};

/// Whether [codename] takes an APK through POST /api/update/upload. Both
/// UIs leave Install from file out where it does not.
bool takesUploadedApk(String? codename) => !_tooSmall.contains(codename);
