// ignore: unused_import
import 'package:intl/intl.dart' as intl;
import 'ui_strings.dart';

// ignore_for_file: type=lint

/// The translations for Vietnamese (`vi`).
class UiStringsVi extends UiStrings {
  UiStringsVi([String locale = 'vi']) : super(locale);

  @override
  String get aboutApp => 'Ứng dụng';

  @override
  String get aboutVersion => 'Phiên bản ứng dụng';

  @override
  String get aboutBuild => 'Bản dựng';

  @override
  String get aboutPackage => 'Gói ứng dụng';

  @override
  String get aboutAttribution => 'Ghi công';

  @override
  String get aboutAuthor => 'Tác giả';

  @override
  String get aboutWebsite => 'Trang web';

  @override
  String get aboutSourceCode => 'Mã nguồn';

  @override
  String get aboutLicense => 'Giấy phép';

  @override
  String get aboutLicenseSummary =>
      'Kiosk Satellite miễn phí cho mục đích sử dụng cá nhân, phi thương mại. Ứng dụng được cấp phép theo CC BY-NC-ND 4.0: bạn có thể sử dụng và chia sẻ, nhưng không được phép sử dụng ứng dụng cho mục đích thương mại và phân phối lại các bản dựng đã chỉnh sửa. Các plugin độc lập có quyền bổ sung theo PLUGIN-EXCEPTION.md.';

  @override
  String get aboutLocalizationCredits => 'Ghi công bản địa hóa';

  @override
  String get aboutLocalizationCreditsHint => 'Người đóng góp theo ngôn ngữ';

  @override
  String get aboutCheckNow => 'Kiểm tra bản cập nhật ngay';

  @override
  String get aboutChecking => 'Đang kiểm tra…';

  @override
  String get aboutCheckFailed =>
      'Kiểm tra cập nhật thất bại. Thiết bị có thể kết nối tới GitHub không?';

  @override
  String get aboutOverlayMissing =>
      'Thiếu quyền \"Hiển thị trên các ứng dụng khác\"';

  @override
  String get aboutOverlayHelp =>
      'Nếu không có quyền này, ứng dụng không thể tự mở lại sau khi cập nhật. Màn hình cấp quyền sẽ xuất hiện trên máy tính bảng.';

  @override
  String aboutDownloadProgress(String percent) {
    return 'Đang tải xuống… $percent%';
  }

  @override
  String aboutDownloadFailed(String error) {
    return 'Cập nhật thất bại: $error';
  }

  @override
  String get aboutAlreadyCurrent => 'Đã ở phiên bản mới nhất';

  @override
  String get aboutInstallHelp =>
      'Quá trình tải xuống chạy trên máy tính bảng; việc cài đặt phải được xác nhận trên màn hình máy tính bảng.';

  @override
  String get aboutSystem => 'Hệ thống';

  @override
  String get aboutSystemVersion => 'Phiên bản ROM';

  @override
  String get aboutSystemVerifying => 'Đang xác minh…';

  @override
  String get aboutSystemInstalling => 'Đang cài đặt…';

  @override
  String get aboutSystemRestartHelp =>
      'Thiết bị sẽ khởi động lại hai lần để cài đặt bản cập nhật và sẽ ngoại tuyến trong vài phút.';

  @override
  String get aboutSystemManual => 'Có bản dựng hệ thống mới';

  @override
  String aboutSystemManualHelp(String version) {
    return 'Phiên bản $version của bản dựng hệ thống Echo Dot mới phải được cài đặt thủ công, không qua cập nhật tự động.';
  }

  @override
  String get alarmsTitle => 'Báo thức';

  @override
  String get alarmsSetAnAlarm => 'Đặt báo thức';

  @override
  String get alarmsNone => 'Không có báo thức';

  @override
  String get alarmsDone => 'Xong';

  @override
  String get alarmsRepeat => 'Lặp lại';

  @override
  String get alarmsLabel => 'Nhãn';

  @override
  String get alarmsAddLabel => 'Thêm nhãn';

  @override
  String get alarmsTone => 'Âm báo thức';

  @override
  String get alarmsSunrise => 'Bình minh';

  @override
  String get alarmsDefaultTone => 'Mặc định';

  @override
  String get alarmsBuiltInTone => 'Báo thức tích hợp';

  @override
  String get alarmsSoundsFolder => 'Thư mục âm thanh';

  @override
  String get alarmsToday => 'Hôm nay';

  @override
  String get alarmsTomorrow => 'Ngày mai';

  @override
  String get alarmsOnce => 'Một lần';

  @override
  String get alarmsEveryDay => 'Hằng ngày';

  @override
  String get alarmsWeekdays => 'Ngày trong tuần';

  @override
  String get alarmsWeekends => 'Cuối tuần';

  @override
  String alarmsSnoozedUntil(String time) {
    return 'Báo lại lúc $time';
  }

  @override
  String get alarmsSnooze => 'Báo lại';

  @override
  String get alarmsStop => 'Dừng';

  @override
  String get alarmsDefaultLabel => 'Báo thức';

  @override
  String get alarmsSetToast => 'Đã đặt báo thức';

  @override
  String alarmsRingsIn(String duration) {
    return 'Reo sau $duration';
  }

  @override
  String alarmsDurationHoursMinutes(String hours, String minutes) {
    return '$hours g $minutes p';
  }

  @override
  String alarmsDurationHours(String hours) {
    return '$hours g';
  }

  @override
  String alarmsDurationMinutes(String minutes) {
    return '$minutes p';
  }

  @override
  String alarmsAt(String time) {
    return 'Báo thức lúc $time';
  }

  @override
  String alarmsSkipAlarm(String time) {
    return 'Bỏ qua báo thức lúc $time';
  }

  @override
  String get alarmsNextWidget => 'Báo thức tiếp theo';

  @override
  String get alarmsManage => 'Quản lý báo thức';

  @override
  String alarmsNextAt(String day, String time) {
    return 'Tiếp theo: $day lúc $time';
  }

  @override
  String get alarmsNoneSet => 'Chưa đặt báo thức';

  @override
  String get alarmsDefaultsSection => 'Mặc định';

  @override
  String get alarmsTtsSection => 'Chuyển văn bản thành giọng nói';

  @override
  String get alarmsEditAlarm => 'Sửa báo thức';

  @override
  String get alarmsTime => 'Thời gian';

  @override
  String get alarmsRinging => 'Báo thức đang reo';

  @override
  String get alarmsSnoozed => 'Đã tạm hoãn báo thức';

  @override
  String get alarmsSunriseRunning => 'Bình minh trước khi báo thức';

  @override
  String alarmsSunriseHint(String minutes) {
    return 'Màn hình sáng dần trong $minutes phút trước khi reo.';
  }

  @override
  String get alarmsSunriseHintOneMinute =>
      'Màn hình sáng dần trong 1 phút trước khi reo.';

  @override
  String get alarmsDeleteFailed => 'Không thể xóa báo thức.';

  @override
  String alarmsDuplicate(String time) {
    return 'Bạn đã có báo thức lúc $time';
  }

  @override
  String get alarmsEaseIn => 'Tăng dần âm lượng';

  @override
  String alarmsEaseHint(String seconds) {
    return 'Tăng dần đến mức âm lượng báo thức trong $seconds giây.';
  }

  @override
  String get alarmsSpeak => 'Đọc thông báo khi reo';

  @override
  String get alarmsPhrase => 'Câu thoại';

  @override
  String alarmsPhraseVariables(String variables) {
    return 'Biến khả dụng: $variables';
  }

  @override
  String get alarmsVoiceSection => 'Báo thức bằng giọng nói';

  @override
  String get alarmsVoiceManage => 'Quản lý báo thức bằng Voice Satellite';

  @override
  String get alarmsVoiceHint =>
      'Cần bản thiết kế báo thức Kiosk Satellite và tác nhân hội thoại LLM trong Home Assistant.';

  @override
  String get alarmsMusic => 'Nhạc';

  @override
  String get alarmsMusicNone => 'Không có';

  @override
  String get alarmsMusicRemove => 'Xóa nhạc';

  @override
  String get alarmsMusicHint =>
      'Phát thay cho âm báo. Âm báo sẽ reo nếu không thể phát nhạc.';

  @override
  String get androidAccessibilityHelp =>
      'Đóng ngăn thông báo và màn hình ứng dụng gần đây bất cứ khi nào chúng mở ra trong lúc Chế độ kiosk hoặc Chế độ khóa chặt đang bảo vệ màn hình. Kiosk Satellite không đọc bất kỳ nội dung nào trên màn hình.';

  @override
  String get androidServiceChannelHelp =>
      'Hiển thị khi Dịch vụ Kiosk Satellite giữ cho ứng dụng chạy lúc tắt màn hình hoặc ở phía sau ứng dụng khác.';

  @override
  String get androidServiceListening => 'đang lắng nghe từ đánh thức';

  @override
  String get androidServiceRtspAudio => 'đã bật âm thanh micrô RTSP';

  @override
  String get androidServiceEsphome => 'đang chạy máy chủ ESPHome';

  @override
  String get androidServiceBluetooth => 'đang chuyển tiếp thiết bị Bluetooth';

  @override
  String get androidServiceCamera => 'đang theo dõi camera';

  @override
  String get androidServiceLocation => 'đang báo cáo vị trí';

  @override
  String get androidServiceRemote => 'đang chạy quản trị từ xa';

  @override
  String get androidServiceKiosk => 'đang bảo vệ chế độ kiosk';

  @override
  String get androidServiceSessions => 'đang duy trì kết nối Home Assistant';

  @override
  String get launcherErrorAndroidOnly =>
      'chỉ hỗ trợ liệt kê ứng dụng trên Android';

  @override
  String launcherErrorListDetail(String error) {
    return 'không thể liệt kê ứng dụng: $error';
  }

  @override
  String launcherOpenFailed(String name) {
    return 'Không thể mở $name';
  }

  @override
  String get launcherUninstalled => 'Ứng dụng có thể đã bị gỡ cài đặt.';

  @override
  String get launcherNoneHelp =>
      'Chưa có. Hãy chọn các ứng dụng mà trình khởi chạy cung cấp.';

  @override
  String get launcherNone => 'Chưa có';

  @override
  String get launcherListFailed => 'Không thể liệt kê ứng dụng';

  @override
  String launcherListError(String error) {
    return 'Không thể liệt kê ứng dụng: $error';
  }

  @override
  String get launcherListingFailed => 'liệt kê thất bại';

  @override
  String get launcherEmpty => 'Không tìm thấy ứng dụng nào có thể khởi chạy.';

  @override
  String get launcherSearchApps => 'Tìm kiếm ứng dụng';

  @override
  String get calendarTitle => 'Lịch';

  @override
  String get calendarViewDay => 'Ngày';

  @override
  String get calendarViewWeek => 'Tuần';

  @override
  String get calendarViewMonth => 'Tháng';

  @override
  String get calendarViewSchedule => 'Lịch trình';

  @override
  String get calendarToday => 'Hôm nay';

  @override
  String get calendarTomorrow => 'Ngày mai';

  @override
  String get calendarPrevious => 'Trước';

  @override
  String get calendarNext => 'Sau';

  @override
  String get calendarAllDay => 'Cả ngày';

  @override
  String calendarMore(String count) {
    return '+$count sự kiện';
  }

  @override
  String get calendarUpNext => 'Sắp diễn ra';

  @override
  String calendarStartsIn(String duration) {
    return 'sau $duration';
  }

  @override
  String get calendarHappeningNow => 'Đang diễn ra';

  @override
  String get calendarLaterToday => 'Cuối ngày hôm nay';

  @override
  String get calendarNothingElseToday => 'Không còn sự kiện nào hôm nay';

  @override
  String get calendarNothingPlanned => 'Không có kế hoạch nào';

  @override
  String get calendarNothingThisWeek => 'Không có kế hoạch nào trong tuần này';

  @override
  String get calendarEmptyTitle => 'Chưa có lịch nào';

  @override
  String get calendarEmptyHint =>
      'Thêm lịch Home Assistant để hiển thị trong Cài đặt > Lịch.';

  @override
  String calendarOffline(String time) {
    return 'Không thể kết nối tới Home Assistant. Đang hiển thị sự kiện từ lúc $time.';
  }

  @override
  String calendarTimeRange(String start, String end) {
    return '$start đến $end';
  }

  @override
  String calendarPeopleTwo(String first, String second) {
    return '$first và $second';
  }

  @override
  String get calendarRepeatsDaily => 'Hằng ngày';

  @override
  String get calendarRepeatsWeekly => 'Hằng tuần';

  @override
  String get calendarRepeatsMonthly => 'Hằng tháng';

  @override
  String get calendarRepeatsYearly => 'Hằng năm';

  @override
  String get calendarRepeats => 'Lặp lại';

  @override
  String get calendarDone => 'Xong';

  @override
  String get calendarCalendarsSection => 'Lịch';

  @override
  String get calendarAdd => 'Thêm lịch';

  @override
  String get calendarAlreadyAdded => 'Lịch đó đã có trong danh sách.';

  @override
  String get calendarOpen => 'Mở lịch';

  @override
  String get calendarOpenHint => 'Hiển thị lịch trên kiosk này.';

  @override
  String get calendarEditName => 'Tên';

  @override
  String get calendarEditColor => 'Màu sắc';

  @override
  String get calendarEditPerson => 'Người';

  @override
  String get calendarEditPersonHint => 'Hiển thị ảnh của họ trên thẻ lịch.';

  @override
  String get calendarEditPersonNone => 'Không có';

  @override
  String get calendarPickCalendar => 'Chọn lịch';

  @override
  String get calendarPickPerson => 'Chọn người';

  @override
  String get calendarColorTeal => 'Xanh mòng két';

  @override
  String get calendarColorRust => 'Đỏ gỉ sắt';

  @override
  String get calendarColorBlue => 'Xanh dương';

  @override
  String get calendarColorPlum => 'Tím mận';

  @override
  String get calendarColorOchre => 'Vàng đất';

  @override
  String get calendarColorSage => 'Xanh xô thơm';

  @override
  String get calendarColorRose => 'Hồng';

  @override
  String get calendarColorSlate => 'Xám đá';

  @override
  String get calendarColorCustom => 'Tùy chỉnh';

  @override
  String get calendarWidgetEvents => 'Sự kiện hiển thị';

  @override
  String get calendarWidgetDays => 'Số ngày hiển thị';

  @override
  String get calendarWidgetTomorrow => 'Hôm nay và ngày mai';

  @override
  String get calendarWidgetWeek => '7 ngày tới';

  @override
  String get calendarWidgetAllDay => 'Hiển thị sự kiện cả ngày';

  @override
  String get calendarWidgetDots => 'Chấm màu';

  @override
  String get calendarWidgetDotsHint =>
      'Đánh dấu sự kiện bằng màu của lịch thay vì ảnh của người dùng.';

  @override
  String get calendarVoiceSection => 'Lịch bằng giọng nói';

  @override
  String get calendarVoiceManage => 'Quản lý lịch bằng Voice Satellite';

  @override
  String get calendarVoiceHint =>
      'Cần bản thiết kế lịch Kiosk Satellite và tác nhân hội thoại LLM trong Home Assistant.';

  @override
  String get calendarNewEvent => 'Sự kiện mới';

  @override
  String get calendarEditEvent => 'Sửa sự kiện';

  @override
  String get calendarFieldTitle => 'Tiêu đề';

  @override
  String get calendarFieldTitleHint => 'Thêm tiêu đề';

  @override
  String get calendarFieldCalendars => 'Lịch';

  @override
  String get calendarFieldSharedHint =>
      'Hiển thị một lần, chia đôi giữa các màu của lịch.';

  @override
  String get calendarFieldStarts => 'Bắt đầu';

  @override
  String get calendarFieldEnds => 'Kết thúc';

  @override
  String get calendarFieldStartTime => 'Thời gian bắt đầu';

  @override
  String get calendarFieldEndTime => 'Thời gian kết thúc';

  @override
  String get calendarFieldEndsBeforeStart => 'Kết thúc trước khi bắt đầu.';

  @override
  String get calendarFieldRepeat => 'Lặp lại';

  @override
  String get calendarRepeatNever => 'Không lặp lại';

  @override
  String get calendarRepeatWeekdays => 'Mỗi ngày trong tuần';

  @override
  String calendarRepeatWeeklyOn(String weekday) {
    return 'Hằng tuần vào $weekday';
  }

  @override
  String calendarRepeatMonthlyOn(String day) {
    return 'Hằng tháng vào ngày $day';
  }

  @override
  String calendarRepeatYearlyOn(String date) {
    return 'Hằng năm vào $date';
  }

  @override
  String get calendarFieldLocation => 'Vị trí';

  @override
  String get calendarFieldLocationHint => 'Thêm địa điểm';

  @override
  String get calendarFieldNotes => 'Ghi chú';

  @override
  String get calendarFieldNotesHint => 'Thêm ghi chú';

  @override
  String get calendarEventAdded => 'Đã thêm sự kiện';

  @override
  String get calendarEventSaved => 'Đã lưu thay đổi';

  @override
  String get calendarEventDeleted => 'Đã xóa sự kiện';

  @override
  String get calendarSaveFailed => 'Không thể lưu sự kiện';

  @override
  String get calendarDeleteFailed => 'Không thể xóa sự kiện';

  @override
  String calendarEditReadOnly(String calendar) {
    return '$calendar ở chế độ chỉ đọc.';
  }

  @override
  String calendarEditGone(String calendar) {
    return 'Sự kiện không còn trên $calendar.';
  }

  @override
  String calendarEditNotAllowed(String calendar) {
    return 'Người dùng Home Assistant của kiosk không có quyền thay đổi $calendar.';
  }

  @override
  String calendarDeleteTitle(String title) {
    return 'Xóa $title?';
  }

  @override
  String calendarDeleteShared(String names) {
    return 'Sự kiện sẽ bị xóa khỏi mọi lịch có mặt: $names.';
  }

  @override
  String calendarSaveRepeatTitle(String title) {
    return 'Lưu thay đổi cho $title?';
  }

  @override
  String get calendarSaveRepeatFollowing =>
      'Lịch lặp lại mới bắt đầu từ ngày này.';

  @override
  String get calendarScopeThis => 'Sự kiện này';

  @override
  String get calendarScopeFollowing => 'Sự kiện này và các sự kiện tiếp theo';

  @override
  String get calendarScopeAll => 'Tất cả sự kiện';

  @override
  String get calendarEditingSection => 'Chỉnh sửa';

  @override
  String calendarUpNextFor(String name) {
    return 'Sắp diễn ra cho $name';
  }

  @override
  String get cameraViewerConnecting => 'Đang kết nối...';

  @override
  String get cameraViewerReconnecting => 'Đang kết nối lại...';

  @override
  String cameraViewerTrying(String transport) {
    return 'Đang thử $transport...';
  }

  @override
  String cameraViewerCannotDecode(String codec) {
    return 'Thiết bị này không thể giải mã $codec';
  }

  @override
  String get cameraViewerCannotDecodeStream =>
      'Thiết bị này không thể giải mã luồng này';

  @override
  String cameraViewerHaRetry(String seconds) {
    return 'Không thể kết nối tới Home Assistant. Thử lại sau $seconds giây';
  }

  @override
  String cameraViewerServerRetry(String seconds) {
    return 'Không thể kết nối tới máy chủ camera. Thử lại sau $seconds giây';
  }

  @override
  String cameraViewerConnectionRetry(String seconds) {
    return 'Kết nối thất bại. Thử lại sau $seconds giây';
  }

  @override
  String cameraViewerStartDelayedRetry(String seconds) {
    return 'Máy chủ camera không thể khởi động luồng này. Thử lại sau $seconds giây';
  }

  @override
  String cameraViewerMissingRetry(String seconds) {
    return 'Không tìm thấy luồng trên máy chủ camera. Thử lại sau $seconds giây';
  }

  @override
  String cameraViewerLoginRetry(String seconds) {
    return 'Máy chủ camera đã từ chối đăng nhập. Thử lại sau $seconds giây';
  }

  @override
  String get cameraViewerDoubleTapHint => 'Chạm hai lần để đóng';

  @override
  String get commonImport => 'Nhập';

  @override
  String get commonBack => 'Quay lại';

  @override
  String get commonNext => 'Tiếp theo';

  @override
  String get commonFinish => 'Hoàn tất';

  @override
  String get commonWorking => 'Đang xử lý…';

  @override
  String get commonSettings => 'Cài đặt';

  @override
  String get commonCancel => 'Hủy';

  @override
  String get commonOk => 'OK';

  @override
  String get commonGrant => 'Cấp quyền';

  @override
  String get commonEnable => 'Bật';

  @override
  String get commonRefresh => 'Làm mới';

  @override
  String get commonTest => 'Kiểm tra';

  @override
  String get commonInstall => 'Cài đặt';

  @override
  String get commonSave => 'Lưu';

  @override
  String get commonRetry => 'Thử lại';

  @override
  String get commonCopy => 'Sao chép';

  @override
  String get commonAdd => 'Thêm';

  @override
  String get commonRemove => 'Xóa';

  @override
  String get commonClose => 'Đóng';

  @override
  String get commonClear => 'Làm trống';

  @override
  String get commonBrowse => 'Duyệt';

  @override
  String get commonSet => 'Đặt';

  @override
  String get commonHour => 'Giờ';

  @override
  String get commonMinute => 'Phút';

  @override
  String get commonUp => 'Lên';

  @override
  String get commonDown => 'Xuống';

  @override
  String get commonDelete => 'Xóa';

  @override
  String get commonSaveFailed => 'Không thể lưu';

  @override
  String get commonColorWhite => 'Trắng';

  @override
  String get commonColorWarm => 'Ấm';

  @override
  String get commonColorRecent => 'Gần đây';

  @override
  String get commonColorOpacity => 'Độ mờ';

  @override
  String get commonColorAmber => 'Hổ phách';

  @override
  String get commonColorRed => 'Đỏ';

  @override
  String get commonColorGreen => 'Xanh lá';

  @override
  String get commonColorBlue => 'Xanh dương';

  @override
  String get commonColorCyan => 'Xanh lơ';

  @override
  String get commonColorDim => 'Tối';

  @override
  String get commonEdit => 'Sửa';

  @override
  String get commonMoveUp => 'Di chuyển lên';

  @override
  String get commonMoveDown => 'Di chuyển xuống';

  @override
  String get commonPreviousMonth => 'Tháng trước';

  @override
  String get commonNextMonth => 'Tháng sau';

  @override
  String get commonLoading => 'Đang tải…';

  @override
  String get commonChoose => 'Chọn';

  @override
  String get dlnaPortInvalid => 'Nhập cổng từ 1024 đến 65535, hoặc để trống';

  @override
  String get commonSelectAll => 'Chọn tất cả';

  @override
  String get dashboardPickerSearch => 'Tìm kiếm chế độ xem';

  @override
  String get dashboardPickerSearchAll =>
      'Tìm kiếm bảng điều khiển và chế độ xem';

  @override
  String get dashboardPickerCurrent => 'Hiện tại';

  @override
  String get dashboardPickerDashboards => 'Bảng điều khiển';

  @override
  String get dashboardPickerSubviews => 'Chế độ xem phụ';

  @override
  String get dashboardPickerSubview => 'Chế độ xem phụ';

  @override
  String get dashboardPickerWhole => 'Toàn bộ bảng điều khiển';

  @override
  String get dashboardPickerBuildsOwn => 'Tự tạo chế độ xem riêng';

  @override
  String get dashboardPickerIngressPage => 'Trang Ingress';

  @override
  String get dashboardPickerBuiltInPage => 'Trang Home Assistant';

  @override
  String get dashboardPickerNativeGroup => 'Bảng điều khiển gốc';

  @override
  String get dashboardPickerHaGroup => 'Bảng điều khiển HA';

  @override
  String get dashboardPickerIngressGroup => 'Trang Ingress';

  @override
  String get dashboardPickerBuiltInGroup => 'Trang HA';

  @override
  String get dashboardPickerWholeHelp =>
      'Bảng điều khiển này tự tạo chế độ xem riêng, vì vậy kiosk sẽ mở toàn bộ bảng điều khiển.';

  @override
  String dashboardPickerViewCount(String count) {
    return '$count chế độ xem';
  }

  @override
  String get dashboardPickerOneView => '1 chế độ xem';

  @override
  String get dashboardPickerOffline => 'Không thể kết nối tới Home Assistant';

  @override
  String get dashboardPickerOfflineHelp =>
      'Bảng điều khiển sẽ tải sau khi có kết nối trở lại.';

  @override
  String get dashboardPickerTryAgain => 'Thử lại';

  @override
  String get dashboardPickerEmpty => 'Chưa có bảng điều khiển nào';

  @override
  String get dashboardPickerEmptyHelp =>
      'Bảng điều khiển bạn thêm trong Home Assistant sẽ hiển thị tại đây.';

  @override
  String get dashboardPickerNoMatch => 'Không có chế độ xem nào khớp';

  @override
  String dashboardPickerSelected(String count) {
    return 'Đã chọn $count';
  }

  @override
  String get dashboardPickerDone => 'Xong';

  @override
  String get dashboardPickerShowing => 'Đang hiển thị';

  @override
  String get dashboardPickerMissing =>
      'Chế độ xem này không còn trên Home Assistant. Hãy chọn chế độ xem khác.';

  @override
  String get dashboardPickerAddViews => 'Thêm chế độ xem';

  @override
  String get dashboardPickerDefault => 'Bảng điều khiển mặc định';

  @override
  String get dashboardPickerDefaultHelp =>
      'Chế độ xem mà kiosk hiển thị khi khởi động.';

  @override
  String get dashboardPickerOnePage => '1 trang';

  @override
  String dashboardPickerPageCount(String count) {
    return '$count trang';
  }

  @override
  String get dlnaCannotDecode => 'Thiết bị này không thể giải mã video này.';

  @override
  String get dlnaCannotRead => 'Không thể đọc tập tin này.';

  @override
  String get dlnaCannotPlay => 'Không thể phát nội dung đa phương tiện này.';

  @override
  String get dlnaSeeLogs => 'Xem Nhật ký ứng dụng để biết chi tiết';

  @override
  String get dlnaLoading => 'Đang tải nội dung đa phương tiện';

  @override
  String get dlnaImageFailed => 'Không thể hiển thị hình ảnh này.';

  @override
  String get dlnaStop => 'Dừng phát';

  @override
  String drawerPluginAction(String pluginName, String actionTitle) {
    return '$pluginName: $actionTitle';
  }

  @override
  String get drawerPluginActionErrorTitle => 'Hành động plugin';

  @override
  String get drawerPluginActionError => 'Không thể chạy hành động này.';

  @override
  String get drawerDashboard => 'Bảng điều khiển';

  @override
  String get drawerHaKiosk => 'Chế độ HA Kiosk';

  @override
  String get drawerCameraView => 'Chế độ xem camera';

  @override
  String get drawerIntercom => 'Liên lạc nội bộ';

  @override
  String get drawerMusicAssistant => 'Music Assistant';

  @override
  String get drawerHidePlayer => 'Ẩn trình phát nổi';

  @override
  String get drawerShowPlayer => 'Hiện trình phát nổi';

  @override
  String get drawerNowPlaying => 'Đang phát';

  @override
  String get drawerScreensaver => 'Bắt đầu trình bảo vệ màn hình';

  @override
  String get drawerLockdown => 'Chế độ khóa chặt';

  @override
  String get drawerHoldOff => 'Tắt chế độ giữ';

  @override
  String get drawerHoldOn => 'Bật chế độ giữ';

  @override
  String get drawerApps => 'Ứng dụng';

  @override
  String get drawerClearCache => 'Xóa bộ nhớ đệm web';

  @override
  String get drawerRestartDevice => 'Khởi động lại thiết bị';

  @override
  String get drawerRestartConfirm =>
      'Khởi động lại thiết bị này? Kiosk Satellite sẽ tự mở lại sau khi khởi động.';

  @override
  String get drawerRestart => 'Khởi động lại';

  @override
  String get drawerExitApplication => 'Thoát ứng dụng';

  @override
  String get drawerExitConfirm => 'Đóng Kiosk Satellite?';

  @override
  String get drawerExit => 'Thoát';

  @override
  String get drawerHoldActive => 'Chế độ giữ đang bật';

  @override
  String get drawerHoldHelp =>
      'Trình bảo vệ màn hình và bộ hẹn giờ đang tạm dừng · chạm để tắt';

  @override
  String get drawerThemeDark => 'Tối';

  @override
  String get drawerThemeLight => 'Sáng';

  @override
  String get drawerThemeAndroid => 'Theo Android';

  @override
  String get drawerItemsSearch => 'Tìm kiếm mục menu';

  @override
  String get drawerItemsSettingsKept =>
      'Luôn hiển thị khi quản trị từ xa đang tắt.';

  @override
  String drawerVersion(String version) {
    return 'Phiên bản $version';
  }

  @override
  String get drawerUpdateAvailable => 'Có bản cập nhật mới';

  @override
  String drawerUpdateInstall(String version) {
    return 'Phiên bản $version · chạm để cài đặt';
  }

  @override
  String get drawerUpdateChecking => 'Đang kiểm tra bản cập nhật…';

  @override
  String get drawerUpdateCurrent => 'Đã ở phiên bản mới nhất';

  @override
  String get drawerUpdateCurrentHelp => 'Bạn đang dùng phiên bản mới nhất.';

  @override
  String get drawerUpdateCheckFailed => 'Kiểm tra cập nhật thất bại';

  @override
  String get drawerUpdateOffline => 'Thiết bị có đang trực tuyến không?';

  @override
  String drawerUpdateTo(String version) {
    return 'Cập nhật lên $version';
  }

  @override
  String get drawerUpdateInstructions =>
      'Quá trình tải xuống bắt đầu khi nhấn Cập nhật. Android sẽ yêu cầu bạn xác nhận cài đặt.';

  @override
  String get drawerUpdateRelaunch =>
      'Nếu không có quyền \"Hiển thị trên các ứng dụng khác\", ứng dụng không thể tự mở lại sau khi cập nhật.';

  @override
  String get drawerUpdate => 'Cập nhật';

  @override
  String get drawerUpdateDownloading => 'Đang tải xuống bản cập nhật';

  @override
  String get drawerUpdateStarting => 'Đang bắt đầu…';

  @override
  String get drawerUpdateFailed => 'Cập nhật thất bại';

  @override
  String get drawerUpdates => 'Cập nhật';

  @override
  String get drawerNoReleaseNotes => 'Không có ghi chú phát hành.';

  @override
  String get entityPickerNoArea => 'Không có khu vực';

  @override
  String get entityPickerAll => 'Tất cả';

  @override
  String get entityPickerChoose => 'Chọn thực thể';

  @override
  String get entityPickerNoMatch => 'Không có kết quả nào khớp';

  @override
  String get entityPickerOfflineHelp =>
      'Thực thể sẽ tải sau khi có kết nối trở lại.';

  @override
  String get entityPickerMissing =>
      'Thực thể này không còn trên Home Assistant. Hãy chọn thực thể khác.';

  @override
  String get entityPickerOrderHint =>
      'Kéo hoặc dùng mũi tên để thay đổi thứ tự.';

  @override
  String get entityPickerFull => 'Xóa bớt một thực thể để thêm thực thể khác.';

  @override
  String get entityPickerAdd => 'Thêm thực thể';

  @override
  String entityPickerShowing(String count, String max) {
    return 'Đang hiển thị $count trên $max';
  }

  @override
  String get esphomeAllExposed => 'Tất cả thực thể khả dụng đều được hiển thị';

  @override
  String esphomeExcludedCount(String count) {
    return 'Đã loại trừ $count';
  }

  @override
  String get esphomeEntitySearch => 'Tìm kiếm thực thể';

  @override
  String get esphomeEntityLoading => 'Đang tải thực thể…';

  @override
  String get esphomeEntityUnavailable => 'Hiện không khả dụng';

  @override
  String get esphomeEntityNoMatch => 'Không có thực thể nào khớp';

  @override
  String get esphomeEntityLoadFailed =>
      'Không thể tải thực thể. Hãy đóng bộ chọn và thử lại.';

  @override
  String get esphomeEntitySaveFailed =>
      'Không thể lưu danh sách loại trừ. Hãy thử lại.';

  @override
  String get esphomeTypeConfig => 'Cấu hình';

  @override
  String get esphomeTypeDiagnostics => 'Chẩn đoán';

  @override
  String get esphomeTypeSensorGroup => 'Cảm biến';

  @override
  String get esphomeTypeControl => 'Điều khiển';

  @override
  String get esphomeTypeSensor => 'cảm biến';

  @override
  String get esphomeTypeTextSensor => 'cảm biến văn bản';

  @override
  String get esphomeTypeBinarySensor => 'cảm biến nhị phân';

  @override
  String get esphomeTypeCamera => 'camera';

  @override
  String get esphomeTypeSwitch => 'công tắc';

  @override
  String get esphomeTypeButton => 'nút bấm';

  @override
  String get esphomeTypeNumber => 'số';

  @override
  String get esphomeTypeSelect => 'lựa chọn';

  @override
  String get esphomeTypeLight => 'đèn';

  @override
  String get esphomeTypeUpdate => 'cập nhật';

  @override
  String get esphomeTypeText => 'văn bản';

  @override
  String faceEnrollTitle(String name) {
    return 'Đang đăng ký khuôn mặt cho $name';
  }

  @override
  String faceEnrollStepOf(String step, String total) {
    return 'Bước $step / $total';
  }

  @override
  String get faceEnrollStepLook => 'Nhìn thẳng vào màn hình';

  @override
  String get faceEnrollStepSideA => 'Quay nhẹ đầu sang một bên';

  @override
  String get faceEnrollStepSideB => 'Bây giờ quay nhẹ sang bên kia';

  @override
  String get faceEnrollStepFar => 'Lùi lại một bước';

  @override
  String get faceEnrollHintNoFace => 'Không thấy khuôn mặt trong khung hình';

  @override
  String get faceEnrollHintSeveral => 'Chỉ nên có một người trong khung hình';

  @override
  String get faceEnrollHintCloser => 'Lại gần thêm một chút';

  @override
  String get faceEnrollHintFarther => 'Lùi lại thêm một chút';

  @override
  String get faceEnrollHintTurnMore => 'Quay thêm một chút';

  @override
  String get faceEnrollHintTurnLess => 'Quay lại một chút';

  @override
  String get faceEnrollHintOtherSide => 'Bây giờ sang bên kia';

  @override
  String get faceEnrollHintDark => 'Quá tối để nhìn rõ khuôn mặt của bạn';

  @override
  String get faceEnrollHintOtherFace => 'Đó là khuôn mặt khác';

  @override
  String faceEnrollSaved(String name) {
    return 'Đã đăng ký khuôn mặt cho $name';
  }

  @override
  String get faceEnrollSavedPartly =>
      'Đã đăng ký một phần khuôn mặt. Hãy đăng ký lại để hoàn tất.';

  @override
  String get faceEnrollTooShort =>
      'Không nhận diện khuôn mặt đủ lâu. Chưa lưu dữ liệu nào.';

  @override
  String get faceEnrollUnavailable =>
      'Nhận diện khuôn mặt cần Ground Control đã bật Vision Match và Nhận diện khuôn mặt.';

  @override
  String get faceEnrollLost =>
      'Đã mất kết nối tới Ground Control. Chưa lưu dữ liệu nào.';

  @override
  String get filesUpload => 'Tải tập tin lên';

  @override
  String get filesUploading => 'Đang tải lên…';

  @override
  String get filesUploadFailed => 'Tải lên thất bại';

  @override
  String get filesUploaded => 'Đã tải lên';

  @override
  String filesUploadingProgress(String current, String total) {
    return 'Đang tải lên $current / $total…';
  }

  @override
  String filesUploadedCount(String count) {
    return 'Đã tải lên $count tập tin';
  }

  @override
  String get filesPermissionMissing =>
      'Thiếu quyền \"Truy cập tất cả tập tin\"';

  @override
  String get filesPermissionHelp =>
      'Nếu không có quyền này, chỉ có thể duyệt thư mục ứng dụng. Màn hình cấp quyền sẽ mở trên máy tính bảng.';

  @override
  String get filesGrant => 'Cấp quyền trên thiết bị';

  @override
  String get filesUp => 'Lên một thư mục';

  @override
  String get filesShared => 'Bộ nhớ dùng chung';

  @override
  String get filesApp => 'Thư mục ứng dụng';

  @override
  String get filesReadFailed => 'Không thể đọc thư mục';

  @override
  String get filesEmpty => 'Thư mục trống';

  @override
  String get filesEmptyHelp => 'Chưa có gì ở đây.';

  @override
  String get filesFolder => 'Thư mục';

  @override
  String get filesDownload => 'Tải xuống';

  @override
  String get filesDownloadFailed => 'Tải xuống thất bại';

  @override
  String filesDeleteTitle(String name) {
    return 'Xóa $name?';
  }

  @override
  String get filesDeleteHelp => 'Tập tin sẽ bị xóa khỏi thiết bị.';

  @override
  String get filesInvalidPath => 'Đường dẫn không hợp lệ';

  @override
  String get filesNoFolder => 'Không có thư mục như vậy';

  @override
  String get filesNoFile => 'Không có tập tin như vậy';

  @override
  String filesReadError(String error) {
    return 'Không thể đọc thư mục: $error';
  }

  @override
  String filesWriteError(String error) {
    return 'Ghi thất bại: $error';
  }

  @override
  String get filesDeleteFailed => 'Không thể xóa tập tin';

  @override
  String get fleetFleetManagementNeedsTheRemoteAdmin =>
      'Quản lý đội thiết bị cần bật quản trị từ xa';

  @override
  String get fleetKiosksFindEachOtherThroughItTurnOnRemote =>
      'Các kiosk tìm thấy nhau thông qua tính năng này. Hãy bật Quản lý từ xa và Tìm kiosk khác trong mục Thiết bị, sau đó quay lại.';

  @override
  String get fleetLeadThisFleet => 'Dẫn đầu đội thiết bị này';

  @override
  String get fleetSyncThisKioskSSettingsToItsFollowersRequires =>
      'Đồng bộ hóa cài đặt của kiosk này tới các thiết bị theo dõi. Yêu cầu tất cả kiosk chạy cùng một phiên bản.';

  @override
  String get fleetAKioskThatFollowsALeaderCannotLead =>
      'Kiosk đang theo dõi thiết bị dẫn đầu thì không thể làm thiết bị dẫn đầu.';

  @override
  String get fleetFollowers => 'Thiết bị theo dõi';

  @override
  String get fleetProfiles => 'Hồ sơ';

  @override
  String get fleetLeader => 'Thiết bị dẫn đầu';

  @override
  String get fleetLearnWhichSettingsSyncAndWhichDoNotIn =>
      'Tìm hiểu cài đặt nào được đồng bộ và cài đặt nào không trong ';

  @override
  String get fleetFleetManagementDocumentation =>
      'Tài liệu Quản lý đội thiết bị';

  @override
  String get fleetMore => 'Thêm';

  @override
  String get fleetSearchFollowers =>
      'Các kiosk mà thiết bị này dẫn đầu, trạng thái của chúng và cách thêm thiết bị mới.';

  @override
  String get fleetAddAKiosk => 'Thêm kiosk';

  @override
  String get fleetAddAKioskFollowerAcceptsOnScreenOrRemoteAdmin =>
      'Thêm kiosk được tìm thấy hoặc nhập địa chỉ IP của thiết bị. Thiết bị theo dõi sẽ chấp nhận lời mời trên màn hình hoặc trong trang quản trị từ xa.';

  @override
  String get fleetSendInvitation => 'Gửi lời mời';

  @override
  String get fleetInviteAgain => 'Mời lại';

  @override
  String fleetRemoveName(String name) {
    return 'Xóa $name?';
  }

  @override
  String get fleetItStopsFollowingThisKioskAndKeepsItsSettings =>
      'Thiết bị sẽ ngừng theo dõi kiosk này và giữ nguyên cài đặt hiện có.';

  @override
  String fleetNameWantsToLeadThisKiosk(String name) {
    return '$name muốn dẫn đầu kiosk này';
  }

  @override
  String get fleetItsSettingsReplaceThisKioskSInTheCategories =>
      'Từ bây giờ, cài đặt của thiết bị đó sẽ thay thế cài đặt của kiosk này trong các danh mục được đồng bộ. Kiosk này vẫn giữ nguyên tên và danh tính.';

  @override
  String get fleetItsSettingsReplaceThisKioskSInTheCategoriesDetail =>
      'Từ bây giờ, cài đặt của thiết bị đó sẽ thay thế cài đặt của kiosk này trong các danh mục được đồng bộ. Kiosk này vẫn giữ nguyên tên, danh tính trên Home Assistant, Music Assistant, ESPHome cũng như các lựa chọn phần cứng. Bạn có thể rời khỏi đội thiết bị bất cứ lúc nào trong Cài đặt, Quản lý đội thiết bị.';

  @override
  String get fleetAccept => 'Chấp nhận';

  @override
  String get fleetLookingForOtherKiosks => 'Đang tìm các kiosk khác…';

  @override
  String get fleetNoOtherKioskFoundOnThisNetworkAKiosk =>
      'Không tìm thấy kiosk nào. Hãy dùng Thêm bằng IP để tìm thiết bị tại địa chỉ đã biết.';

  @override
  String fleetFollowsName(String name) {
    return 'Theo dõi $name';
  }

  @override
  String get fleetLeadsAFleet => 'Dẫn đầu đội thiết bị';

  @override
  String get fleetNoFleetManagement => 'Không có Quản lý đội thiết bị';

  @override
  String get fleetKiosksOnThisNetworkThatDoNotFollowThis =>
      'Các kiosk trên mạng này chưa theo dõi thiết bị này. Hãy chọn một thiết bị để chọn nội dung đồng bộ, sau đó lời mời sẽ được gửi đi. Kiosk đang chạy bản dựng chưa hỗ trợ Quản lý đội thiết bị sẽ tham gia sau khi cập nhật.';

  @override
  String get fleetJoinedTheFleet => 'Đã tham gia đội thiết bị';

  @override
  String get fleetSettingsFromTheLeaderArriveShortly =>
      'Cài đặt từ thiết bị dẫn đầu sẽ sớm được gửi tới.';

  @override
  String get fleetAddByIp => 'Thêm bằng IP';

  @override
  String get fleetFindKiosk => 'Tìm kiosk';

  @override
  String get fleetFindingKiosk => 'Đang tìm kiosk…';

  @override
  String get fleetIpAddress => 'Địa chỉ IP';

  @override
  String get fleetRemoteAdminPort => 'Cổng quản trị từ xa';

  @override
  String get fleetAddressHelp =>
      'Nhập địa chỉ IP của kiosk và cổng quản trị từ xa.';

  @override
  String get fleetAddAProfile => 'Thêm hồ sơ';

  @override
  String get fleetTheCollectionOfSettingsCredentialsAndExclusionsToSync =>
      'Tập hợp các cài đặt, thông tin đăng nhập và mục loại trừ cần đồng bộ.';

  @override
  String get fleetNewProfile => 'Hồ sơ mới';

  @override
  String get fleetProfile => 'Hồ sơ';

  @override
  String get fleetUpdatesOnly => 'Chỉ cập nhật';

  @override
  String get fleetNothingSyncsOnlyUpdatesArePushed =>
      'Không đồng bộ gì cả. Chỉ đẩy các bản cập nhật.';

  @override
  String
  fleetCategoriesSelectedOfTotalCredentialsCredentialsOfCredentialtotalExcluded(
    String selected,
    String total,
    String credentials,
    String credentialTotal,
    String excluded,
  ) {
    return 'Danh mục: $selected / $total. Thông tin đăng nhập: $credentials / $credentialTotal. Loại trừ: $excluded.';
  }

  @override
  String get fleetThisProfileIsGone => 'Hồ sơ này không còn tồn tại';

  @override
  String get fleetItWasDeletedFromAnotherPage =>
      'Hồ sơ đã bị xóa từ trang khác.';

  @override
  String get fleetName => 'Tên';

  @override
  String get fleetRename => 'Đổi tên';

  @override
  String get fleetRenameProfile => 'Đổi tên hồ sơ';

  @override
  String get fleetWhatItSyncs => 'Nội dung đồng bộ';

  @override
  String get fleetNothing => 'Không có gì';

  @override
  String get fleetKiosksOnThisProfileKeepEverySettingOfTheir =>
      'Các kiosk dùng hồ sơ này sẽ giữ nguyên mọi cài đặt riêng. Thiết bị dẫn đầu chỉ đẩy bản cập nhật tới chúng.';

  @override
  String get fleetCategories => 'Danh mục';

  @override
  String fleetSelectedOfTotalNames(
    String selected,
    String total,
    String names,
  ) {
    return '$selected / $total: $names';
  }

  @override
  String get fleetCredentials => 'Thông tin đăng nhập';

  @override
  String get fleetNoneTravel => 'Không chuyển tiếp';

  @override
  String get fleetIncludeTheDashboard => 'Bao gồm bảng điều khiển';

  @override
  String get fleetTheStartPageAndTheDefaultDashboard =>
      'Trang bắt đầu và bảng điều khiển mặc định.';

  @override
  String get fleetExcludedSettings => 'Cài đặt loại trừ';

  @override
  String get fleetOneSettingLeftOut => 'Đã loại trừ 1 cài đặt';

  @override
  String fleetCountSettingsLeftOut(String count) {
    return 'Đã loại trừ $count cài đặt';
  }

  @override
  String get fleetNoKiosksAssigned => 'Chưa gán kiosk nào';

  @override
  String get fleetAssignThisProfileToAKioskOnTheFleet =>
      'Gán hồ sơ này cho một kiosk trên trang Quản lý đội thiết bị.';

  @override
  String get fleetDuplicate => 'Nhân bản';

  @override
  String get fleetCloneThisProfileIntoANewOne =>
      'Sao chép hồ sơ này thành một hồ sơ mới.';

  @override
  String get fleetDuplicateProfile => 'Nhân bản hồ sơ';

  @override
  String fleetNameCopy(String name) {
    return 'Bản sao của $name';
  }

  @override
  String get fleetDeleteProfile => 'Xóa hồ sơ';

  @override
  String get fleetNoKioskIsOnIt => 'Không có kiosk nào đang dùng hồ sơ này.';

  @override
  String get fleetKiosksOnItGetTheDefaultProfile =>
      'Các kiosk đang dùng hồ sơ này sẽ chuyển sang hồ sơ Mặc định.';

  @override
  String fleetDeleteName(String name) {
    return 'Xóa $name?';
  }

  @override
  String get fleetBlackScreens => 'Màn hình đen';

  @override
  String fleetSyncToName(String name) {
    return 'Đồng bộ tới $name';
  }

  @override
  String get fleetDefault => 'Mặc định';

  @override
  String get fleetNone => 'Không có';

  @override
  String get fleetSearchProfiles =>
      'Các danh sách có tên mà thiết bị theo dõi có thể nhận: danh mục, thông tin đăng nhập, bảng điều khiển và các cài đặt loại trừ.';

  @override
  String get fleetIncludeNativeDashboards => 'Bao gồm bảng điều khiển gốc';

  @override
  String get fleetIncludeNativeDashboardsHint =>
      'Các kiosk thuộc hồ sơ này dùng chung mọi bảng điều khiển gốc. Thiết bị dẫn đầu giữ bản chính.';

  @override
  String get fleetSyncNow => 'Đồng bộ ngay';

  @override
  String get fleetChangedHereWaitingForTheLeader =>
      'Đã thay đổi tại đây, đang chờ thiết bị dẫn đầu';

  @override
  String fleetSyncedTime(String time) {
    return 'Đã đồng bộ $time';
  }

  @override
  String get fleetWaitingForTheFirstSync => 'Đang chờ lần đồng bộ đầu tiên';

  @override
  String get fleetNothingYet => 'Chưa có gì';

  @override
  String get fleetNoCredentials => 'Không có thông tin đăng nhập';

  @override
  String fleetWithTheNames(String names) {
    return 'Cùng với $names';
  }

  @override
  String get fleetTheDashboard => 'bảng điều khiển';

  @override
  String get fleetNoDashboard => 'không có bảng điều khiển';

  @override
  String get fleetTheDashboardDetail => 'Bảng điều khiển';

  @override
  String get fleetNoDashboardDetail => 'Không có bảng điều khiển';

  @override
  String get fleetSyncedFromTheLeader => 'Đã đồng bộ từ thiết bị dẫn đầu';

  @override
  String get fleetLeaveTheFleet => 'Rời khỏi đội thiết bị';

  @override
  String get fleetStopsTheSyncSettingsStayAsTheyAre =>
      'Dừng đồng bộ. Các cài đặt vẫn giữ nguyên như hiện tại.';

  @override
  String get fleetLeaveTheFleetDetail => 'Rời khỏi đội thiết bị?';

  @override
  String fleetNameStopsPushingSettingsHereEverythingStaysAsIt(String name) {
    return '$name sẽ ngừng đẩy cài đặt tới đây. Mọi thứ giữ nguyên như hiện tại.';
  }

  @override
  String get fleetLeave => 'Rời khỏi';

  @override
  String get fleetJustNow => 'vừa xong';

  @override
  String fleetCountMinAgo(String count) {
    return '$count phút trước';
  }

  @override
  String fleetCountHAgo(String count) {
    return '$count giờ trước';
  }

  @override
  String fleetCountDaysAgo(String count) {
    return '$count ngày trước';
  }

  @override
  String fleetNameLeadsTheseSettingsAChangeHereIsReplaced(String name) {
    return '$name quản lý các cài đặt này. Thay đổi tại đây sẽ bị ghi đè ở lần đồng bộ tiếp theo.';
  }

  @override
  String get fleetDeclinedOnTheKiosk => 'Đã từ chối trên kiosk';

  @override
  String get fleetWaitingForItsOk => 'Đang chờ xác nhận';

  @override
  String get fleetLeftTheFleet => 'Đã rời khỏi đội thiết bị';

  @override
  String fleetSendingPercent(String percent) {
    return 'Đang gửi $percent%';
  }

  @override
  String get fleetInstalling => 'Đang cài đặt';

  @override
  String fleetRunsVersionThisKioskNeedsAnUpdate(String version) {
    return 'Đang chạy $version, kiosk này cần cập nhật';
  }

  @override
  String fleetNeedsVersion(String version) {
    return 'Cần $version';
  }

  @override
  String fleetDownloadingPercent(String percent) {
    return 'Đang tải xuống $percent%';
  }

  @override
  String get fleetSyncing => 'Đang đồng bộ…';

  @override
  String get fleetErrorUnreachable => 'Không thể kết nối';

  @override
  String get fleetErrorBadAnswer => 'Phản hồi không hợp lệ';

  @override
  String get fleetErrorThePushFailed => 'Đẩy dữ liệu thất bại';

  @override
  String get fleetErrorLeadThisFleetIsOff =>
      'Tính năng Dẫn đầu đội thiết bị đang tắt';

  @override
  String get fleetErrorTheRemoteAdminAndFindOtherKiosksMustBeOn =>
      'Quản trị từ xa và Tìm kiosk khác phải được bật';

  @override
  String get fleetErrorPickAnotherKiosk => 'Chọn kiosk khác';

  @override
  String get fleetErrorThatKioskIsNotOnTheNetworkRightNow =>
      'Kiosk đó hiện không có trên mạng';

  @override
  String get fleetErrorThatKioskDidNotAnswer => 'Kiosk đó không phản hồi';

  @override
  String get fleetErrorThatKioskRefusedTheInvitation =>
      'Kiosk đó đã từ chối lời mời';

  @override
  String get fleetErrorTheDefaultProfileStays => 'Hồ sơ Mặc định được giữ lại';

  @override
  String get fleetErrorTheUpdatesOnlyProfileStays =>
      'Hồ sơ Chỉ cập nhật được giữ lại';

  @override
  String get fleetErrorNoSuchProfile => 'Không có hồ sơ như vậy';

  @override
  String get fleetErrorNoSuchFollower => 'Không có thiết bị theo dõi như vậy';

  @override
  String get fleetErrorNoInvitationIsWaiting => 'Không có lời mời nào đang chờ';

  @override
  String get fleetErrorMalformedInvitation => 'Lời mời sai định dạng';

  @override
  String get fleetErrorCouldNotMintAToken => 'Không thể tạo mã thông báo';

  @override
  String get fleetErrorNotAFollowerYet => 'chưa phải là thiết bị theo dõi';

  @override
  String get fleetErrorOffline => 'ngoại tuyến';

  @override
  String get fleetErrorUpToDate => 'đã cập nhật';

  @override
  String get fleetErrorAlreadyDownloading => 'đang tải xuống rồi';

  @override
  String get fleetErrorDidNotAnswer => 'không phản hồi';

  @override
  String get fleetErrorDidNotTakeTheUpload => 'không nhận bản tải lên';

  @override
  String fleetProfileNameExists(String name) {
    return 'Đã tồn tại hồ sơ có tên $name';
  }

  @override
  String fleetAlreadyOnVersion(String version) {
    return 'đã ở phiên bản $version';
  }

  @override
  String get fleetUnsupportedBuild =>
      'Kiosk đó đang chạy bản dựng chưa hỗ trợ Quản lý đội thiết bị. Thiết bị sẽ tham gia sau khi cập nhật.';

  @override
  String get fleetErrorAddressMismatch =>
      'Địa chỉ này thuộc về một kiosk hoặc đội thiết bị khác';

  @override
  String get fleetErrorInvalidIp => 'Nhập địa chỉ IP hợp lệ.';

  @override
  String get fleetErrorInvalidPort => 'Nhập cổng từ 1 đến 65535.';

  @override
  String get fleetErrorIdentityNotReady =>
      'Danh tính kiosk này chưa sẵn sàng. Hãy thử lại.';

  @override
  String get fleetErrorInvalidIdentity =>
      'Địa chỉ đó không trả về danh tính kiosk hợp lệ.';

  @override
  String get fleetErrorAlreadyMember =>
      'Kiosk này đã thuộc đội thiết bị này rồi.';

  @override
  String get fleetErrorIsLeader => 'Kiosk đó đang dẫn đầu một đội thiết bị.';

  @override
  String get fleetErrorOtherLeader =>
      'Kiosk đó đã theo dõi một thiết bị dẫn đầu khác rồi.';

  @override
  String fleetPluginsNames(String names) {
    return 'Plugin: $names';
  }

  @override
  String fleetCouldNotInstallNameReason(String name, String reason) {
    return 'Không thể cài đặt $name: $reason';
  }

  @override
  String fleetReinstallNameOnThisKioskToSyncIt(String name) {
    return 'Cài đặt lại $name trên kiosk này để đồng bộ';
  }

  @override
  String get fleetSwitchKiosk => 'Chuyển đổi kiosk';

  @override
  String get fleetKiosksOnThisNetworkWithTheRemoteAdminOn =>
      'Các kiosk được tìm thấy và thành viên đội thiết bị đã lưu. Chọn một thiết bị sẽ mở trang quản trị từ xa của nó ngay tại trang này.';

  @override
  String get fleetNoOtherKioskFoundOnThisNetworkAKioskDetail =>
      'Không tìm thấy kiosk nào khác. Các kiosk sẽ xuất hiện thông qua tìm kiếm trên mạng hoặc danh sách thành viên đội thiết bị đã lưu.';

  @override
  String get fleetSyncedCredentials => 'Thông tin đăng nhập được đồng bộ';

  @override
  String get fleetTheSettingsOnThisListWillNotBeSynced =>
      'Các cài đặt trong danh sách này sẽ không được đồng bộ tới thiết bị theo dõi.';

  @override
  String get fleetNothingLeftOut => 'Không loại trừ mục nào';

  @override
  String get fleetSyncItAgain => 'Đồng bộ lại';

  @override
  String get fleetAddASetting => 'Thêm cài đặt';

  @override
  String get fleetExcludeASetting => 'Loại trừ cài đặt';

  @override
  String get fleetSearchSettings => 'Tìm kiếm cài đặt';

  @override
  String fleetCountMoreTypeToNarrowTheList(String count) {
    return 'Còn $count mục nữa. Nhập để thu hẹp danh sách.';
  }

  @override
  String fleetNotSyncedNote(String note) {
    return 'Không đồng bộ: $note';
  }

  @override
  String get fleetTheAssignedSatellite => 'satellite được gán';

  @override
  String get fleetMicrophoneAndSpeakerDevicesMicGain =>
      'thiết bị micrô và loa, độ khuếch đại micrô';

  @override
  String get fleetTheDeviceCamera => 'camera của thiết bị';

  @override
  String get fleetTheFollowedPlayerTheSendspinPlayerId =>
      'trình phát đang theo dõi, ID trình phát Sendspin';

  @override
  String get fleetNodeNameMacEncryptionKey => 'tên nút, MAC, khóa mã hóa';

  @override
  String get fleetThePinIsAlsoSynced => 'mã PIN cũng được đồng bộ';

  @override
  String get fleetTheKeyUnlessSyncedAsACredential =>
      'khóa, trừ khi được đồng bộ dưới dạng thông tin đăng nhập';

  @override
  String get fleetTheAlarmsThemselves => 'bản thân các báo thức';

  @override
  String get fleetNameRemoteAdministrationRendererWorkaroundsScale =>
      'tên, quản trị từ xa, giải pháp thay thế trình kết xuất, tỷ lệ hiển thị';

  @override
  String get fleetHomeAssistantToken => 'Mã thông báo Home Assistant';

  @override
  String get fleetMusicAssistantToken => 'Mã thông báo Music Assistant';

  @override
  String get fleetImmichApiKey => 'Khóa API Immich';

  @override
  String get fleetOpenAiApiKey => 'Khóa API OpenAI';

  @override
  String get fleetXaiApiKey => 'Khóa API xAI';

  @override
  String get fleetGeminiApiKey => 'Khóa API Gemini';

  @override
  String get fleetVercelApiKey => 'Khóa API Vercel AI Gateway';

  @override
  String get fleetMcpServerToken => 'Mã thông báo máy chủ MCP';

  @override
  String get fleetPlugins => 'Plugin';

  @override
  String get fleetPluginSecrets => 'Khóa bí mật của plugin';

  @override
  String get fleetNoPluginsInstalledOnThisKiosk =>
      'Chưa cài đặt plugin nào trên kiosk này';

  @override
  String get fleetKiosksOnThisProfileInstallTheseAndTakeTheir =>
      'Các kiosk thuộc hồ sơ này sẽ cài đặt các mục này và lấy cài đặt từ kiosk này.';

  @override
  String get fleetUpdateTheFleet => 'Cập nhật đội thiết bị';

  @override
  String get fleetUpdateTheWholeFleetToTheKioskSatelliteVersion =>
      'Cập nhật toàn bộ đội thiết bị lên phiên bản Kiosk Satellite đang chạy trên thiết bị dẫn đầu.';

  @override
  String get fleetKeepFollowersOnThisVersion =>
      'Giữ thiết bị theo dõi ở phiên bản này';

  @override
  String get fleetAutomaticallyUpdateAllFollowersToTheKioskSatelliteVersion =>
      'Tự động cập nhật tất cả thiết bị theo dõi lên phiên bản Kiosk Satellite đang chạy trên thiết bị dẫn đầu.';

  @override
  String get fleetNothingToUpdate => 'Không có gì cần cập nhật';

  @override
  String get fleetUpdating => 'Đang cập nhật';

  @override
  String fleetNamesInstalling(String names) {
    return 'Đang cài đặt $names.';
  }

  @override
  String get fleetSearchUpdates =>
      'Cài đặt bản phát hành được cung cấp cho từng thiết bị theo dõi tại đây.';

  @override
  String get gestureAction => 'Hành động';

  @override
  String get gestureNavigate => 'Đi tới chế độ xem bảng điều khiển';

  @override
  String get gestureUrl => 'Mở trang web';

  @override
  String get gestureCameraView => 'Hiển thị chế độ xem camera';

  @override
  String get gestureLauncher => 'Mở trình khởi chạy ứng dụng';

  @override
  String get gestureIntercomOpen => 'Mở Gọi kiosk';

  @override
  String get gestureIntercomCall => 'Gọi kiosk';

  @override
  String get gestureIntercomHangup => 'Kết thúc cuộc gọi liên lạc nội bộ';

  @override
  String get gestureIntercomAnswer => 'Chấp nhận cuộc gọi liên lạc nội bộ';

  @override
  String get gestureIntercomDecline => 'Từ chối cuộc gọi liên lạc nội bộ';

  @override
  String get gestureAlarmStop => 'Dừng báo thức';

  @override
  String get gestureAlarmSnooze => 'Tạm hoãn báo thức';

  @override
  String get gestureScreensaver => 'Bắt đầu trình bảo vệ màn hình';

  @override
  String get gestureScreensaverStop => 'Dừng trình bảo vệ màn hình';

  @override
  String get gestureHoldMode => 'Bật/tắt chế độ giữ';

  @override
  String get gestureToggleEntity => 'Bật/tắt';

  @override
  String get gestureRefresh => 'Làm mới bảng điều khiển';

  @override
  String get gestureMediaPlayPause => 'Phát hoặc tạm dừng đa phương tiện';

  @override
  String get gestureHaKiosk => 'Bật/tắt chế độ HA kiosk';

  @override
  String get gesturePluginRun => 'Chạy hành động plugin';

  @override
  String get gestureLaunchApp => 'Mở ứng dụng khác';

  @override
  String get gestureDeepLink => 'Mở liên kết sâu';

  @override
  String get gestureAndroidSettings => 'Mở Cài đặt Android';

  @override
  String get gestureOpenCalendar => 'Mở lịch';

  @override
  String get gestureOpenMusicLibrary => 'Mở Thư viện nhạc';

  @override
  String get gestureService => 'Gọi dịch vụ';

  @override
  String get gestureScript => 'Chạy tập lệnh';

  @override
  String get gestureAutomation => 'Kích hoạt tự động hóa';

  @override
  String get gestureEvent => 'Phát sự kiện';

  @override
  String get gesturePluginAction => 'Hành động plugin';

  @override
  String get gesturePluginActions => 'Hành động plugin';

  @override
  String get gesturePluginHelp =>
      'Hãy bật một plugin có hành động trong Trình quản lý plugin trước.';

  @override
  String get gesturePluginFailed => 'Không thể tải hành động của plugin.';

  @override
  String get gestureUrlError => 'Nhập URL http(s) đầy đủ.';

  @override
  String get gesturePackage => 'Tên gói';

  @override
  String get gesturePackageError => 'Nhập tên gói.';

  @override
  String get gestureUriError => 'Nhập URI đầy đủ.';

  @override
  String get gestureCameraTitle => 'Chế độ xem camera';

  @override
  String gestureCameraShow(String name) {
    return 'Hiển thị $name';
  }

  @override
  String get gestureCameraClose => 'Đóng chế độ xem camera';

  @override
  String get gestureCameraEmpty => 'Chưa cấu hình chế độ xem camera nào.';

  @override
  String get gestureIntercomEmpty => 'Chưa tìm thấy kiosk nào trên mạng.';

  @override
  String get gestureVoiceWake => 'Bắt đầu lệnh thoại';

  @override
  String get gestureVoiceStop => 'Dừng trợ lý giọng nói';

  @override
  String get gestureVoiceMute => 'Tắt hoặc bật tiếng Voice Satellite';

  @override
  String get gestureOpenAlarmList => 'Mở danh sách báo thức';

  @override
  String get gestureOpenTimers => 'Mở bộ hẹn giờ';

  @override
  String get gestureOpenNextAlarm => 'Mở báo thức tiếp theo';

  @override
  String gestureDescribeCornerTaps(String count, String corner) {
    return 'Chạm $count lần vào góc $corner';
  }

  @override
  String gestureDescribeCornerHold(String corner, String seconds) {
    return 'Nhấn giữ góc $corner trong $seconds giây';
  }

  @override
  String gestureDescribeFingerDouble(String count) {
    return 'Chạm hai lần bằng $count ngón tay';
  }

  @override
  String gestureDescribeFingerTap(String count) {
    return 'Chạm bằng $count ngón tay';
  }

  @override
  String gestureDescribeFingerHold(String count, String seconds) {
    return 'Nhấn giữ bằng $count ngón tay trong $seconds giây';
  }

  @override
  String gestureDescribeSequence(String sequence) {
    return 'Chuỗi góc chạm: $sequence';
  }

  @override
  String gestureDescribeClaps(String count) {
    return '$count tiếng vỗ tay';
  }

  @override
  String get gestureDescribeOpenHand => 'Giơ bàn tay mở';

  @override
  String gestureDescribeOneFinger(String count) {
    return 'Giơ $count ngón tay';
  }

  @override
  String gestureDescribeFingers(String count) {
    return 'Giơ $count ngón tay';
  }

  @override
  String get gestureTopLeft => 'trên bên trái';

  @override
  String get gestureTopRight => 'trên bên phải';

  @override
  String get gestureBottomLeft => 'dưới bên trái';

  @override
  String get gestureBottomRight => 'dưới bên phải';

  @override
  String gestureGoTo(String value) {
    return 'Đi tới $value';
  }

  @override
  String gestureOpen(String value) {
    return 'Mở $value';
  }

  @override
  String get gestureCameraToggle => 'Bật/tắt chế độ xem camera';

  @override
  String gestureCameraToggleName(String name) {
    return 'Bật/tắt chế độ xem camera $name';
  }

  @override
  String gestureCall(String value) {
    return 'Gọi $value';
  }

  @override
  String gestureOpenApp(String package) {
    return 'Mở ứng dụng $package';
  }

  @override
  String gestureRun(String value) {
    return 'Chạy $value';
  }

  @override
  String gestureTriggerAction(String value) {
    return 'Kích hoạt $value';
  }

  @override
  String gestureFireEvent(String value) {
    return 'Phát sự kiện $value';
  }

  @override
  String gestureDescribeButtonPress(String button) {
    return 'Nhấn nút $button';
  }

  @override
  String gestureDescribeButtonDouble(String button) {
    return 'Nhấn đúp nút $button';
  }

  @override
  String gestureDescribeButtonHold(String button) {
    return 'Nhấn giữ nút $button';
  }

  @override
  String get gestureValid => 'Hợp lệ.';

  @override
  String get gestureValidationFailed => 'Không thể xác thực.';

  @override
  String gestureDomainMissing(String value) {
    return 'Không tìm thấy miền $value.';
  }

  @override
  String gestureServiceMissing(String value) {
    return 'Không tìm thấy dịch vụ $value.';
  }

  @override
  String gestureEntityMissing(String value) {
    return 'Không tìm thấy thực thể $value.';
  }

  @override
  String gestureEntityRequired(String domain) {
    return 'Nhập thực thể $domain.*.';
  }

  @override
  String get gestureScriptEntity => 'Thực thể tập lệnh';

  @override
  String get gestureAutomationEntity => 'Thực thể tự động hóa';

  @override
  String get gestureEntityOptional => 'Thực thể (tùy chọn)';

  @override
  String get gestureServiceData => 'Dữ liệu dịch vụ (tùy chọn)';

  @override
  String get gestureServiceTitle => 'Gọi dịch vụ Home Assistant';

  @override
  String get gestureServiceJson =>
      'Dữ liệu dịch vụ phải là một đối tượng JSON.';

  @override
  String get gestureEventType => 'Loại sự kiện';

  @override
  String get gestureEventData => 'Dữ liệu sự kiện (tùy chọn)';

  @override
  String get gestureEventTitle => 'Phát sự kiện Home Assistant';

  @override
  String get gestureEventRequired => 'Loại sự kiện là bắt buộc.';

  @override
  String get gestureEventJson => 'Dữ liệu sự kiện phải là một đối tượng JSON.';

  @override
  String get gestureServiceSearch => 'Tìm kiếm dịch vụ';

  @override
  String get gestureServiceChoose => 'Chọn dịch vụ';

  @override
  String get gestureServiceNoEntity => 'Không được dịch vụ này sử dụng';

  @override
  String get gestureTester => 'Trình kiểm tra cử chỉ tay';

  @override
  String get gestureOpenTester => 'Mở trình kiểm tra';

  @override
  String get gestureCameraFirst => 'Hãy bật camera trong cài đặt Camera trước.';

  @override
  String get gestureTesterHelp =>
      'Quan sát số ngón tay mà camera nhận diện để biết cách giơ tay cho đúng.';

  @override
  String get gestureHandHelp =>
      'Giơ tay ngang tầm vai, lòng bàn tay hướng về camera, các ngón tay xòe ra. Gập hẳn một ngón xuống để loại khỏi số đếm. Gập ngón cái vào lòng bàn tay để hiển thị số bốn: ngón cái chỉ được tính khi xòe cả bàn tay.';

  @override
  String get gestureTesterPaused =>
      'Các cử chỉ sẽ không kích hoạt khi trình kiểm tra đang mở.';

  @override
  String get gestureShowHand => 'Đưa bàn tay vào trước camera.';

  @override
  String gestureTesterTrigger(String action) {
    return 'Kích hoạt: $action';
  }

  @override
  String get gestureNoCount => 'Không có cử chỉ nào sử dụng số ngón này.';

  @override
  String get gestureNoHand => 'Không thấy bàn tay trong khung hình';

  @override
  String get gestureReadingHand => 'Đang nhận diện bàn tay';

  @override
  String get gestureNoFingers => 'Không giơ ngón tay nào';

  @override
  String gestureHandsCount(String count) {
    return 'Có $count bàn tay trong khung hình, đang nhận diện bàn tay lớn hơn.';
  }

  @override
  String get gestureTesterSearch =>
      'Xem trực tiếp số ngón tay mà camera nhận diện.';

  @override
  String get gestureHoldConfirmed => 'Đã xác nhận nhấn giữ';

  @override
  String gestureHoldProgress(String progress) {
    return 'Tiến trình nhấn giữ: $progress';
  }

  @override
  String gestureTesterHoldDuration(String duration) {
    return 'Thời lượng nhấn giữ: $duration';
  }

  @override
  String get gestureHaServiceKind => 'Dịch vụ Home Assistant';

  @override
  String get gestureHaScriptKind => 'Tập lệnh Home Assistant';

  @override
  String get gestureHaAutomationKind => 'Tự động hóa Home Assistant';

  @override
  String get gestureHaEventKind => 'Sự kiện Home Assistant';

  @override
  String gestureRan(String value) {
    return 'Đã chạy $value';
  }

  @override
  String gestureRunFailed(String value) {
    return 'Không thể chạy $value';
  }

  @override
  String gestureCalled(String value) {
    return 'Đã gọi $value';
  }

  @override
  String gestureCallFailed(String value) {
    return 'Không thể gọi $value';
  }

  @override
  String gestureTriggered(String value) {
    return 'Đã kích hoạt $value';
  }

  @override
  String gestureTriggerFailed(String value) {
    return 'Không thể kích hoạt $value';
  }

  @override
  String gestureFired(String value) {
    return 'Đã phát sự kiện $value';
  }

  @override
  String gestureFireFailed(String value) {
    return 'Không thể phát sự kiện $value';
  }

  @override
  String get gestureDone => 'Xong';

  @override
  String get gestureFailed => 'Thất bại';

  @override
  String get gestureEdit => 'Sửa cử chỉ';

  @override
  String get gestureTrigger => 'Cử chỉ';

  @override
  String get gestureCornerTaps => 'Chạm vào góc';

  @override
  String get gestureCornerHold => 'Nhấn giữ góc';

  @override
  String get gestureFingerTaps => 'Chạm nhiều ngón tay';

  @override
  String get gestureFingerHold => 'Nhấn giữ nhiều ngón tay';

  @override
  String get gestureSequence => 'Chuỗi góc chạm';

  @override
  String get gestureClaps => 'Vỗ tay';

  @override
  String get gestureShowFingers => 'Giơ ngón tay';

  @override
  String get gestureCorner => 'Góc';

  @override
  String get gestureCornerTl => 'Góc trên bên trái';

  @override
  String get gestureCornerTr => 'Góc trên bên phải';

  @override
  String get gestureCornerBl => 'Góc dưới bên trái';

  @override
  String get gestureCornerBr => 'Góc dưới bên phải';

  @override
  String get gestureTaps => 'Số lần chạm';

  @override
  String get gestureTaps2 => '2 lần chạm';

  @override
  String get gestureTaps3 => '3 lần chạm';

  @override
  String get gestureTaps4 => '4 lần chạm';

  @override
  String get gestureFingers => 'Ngón tay';

  @override
  String get gestureFinger1 => '1 ngón tay';

  @override
  String get gestureFinger2 => '2 ngón tay';

  @override
  String get gestureFinger3 => '3 ngón tay';

  @override
  String get gestureFinger4 => '4 ngón tay';

  @override
  String get gestureOpenHand5 => 'Bàn tay mở (5)';

  @override
  String get gestureSingleTap => 'Chạm một lần';

  @override
  String get gestureDoubleTap => 'Chạm hai lần';

  @override
  String gestureHoldDuration(String seconds) {
    return 'Nhấn giữ trong $seconds giây';
  }

  @override
  String get gestureCameraHelp =>
      'Yêu cầu bật camera và môi trường đủ ánh sáng.';

  @override
  String get gestureUnavailable => 'Không khả dụng trên thiết bị này.';

  @override
  String get gestureClaps2 => '2 tiếng vỗ tay';

  @override
  String get gestureClaps3 => '3 tiếng vỗ tay';

  @override
  String get gestureClaps4 => '4 tiếng vỗ tay';

  @override
  String get gestureClapHelp =>
      'Tiếng vỗ tay được thu qua micrô, bất kể có bật nhận diện từ đánh thức hay không.';

  @override
  String get gestureSequenceHelp =>
      'Chạm vào các góc theo thứ tự (từ 2 đến 8 bước).';

  @override
  String get gestureRemoveStep => 'Xóa bước cuối';

  @override
  String get gestureUndo => 'Hoàn tác';

  @override
  String get gestureChooseAction => 'Chọn hành động';

  @override
  String get gestureActionHelp => 'Hành động mà cử chỉ này kích hoạt.';

  @override
  String get gestureChangeHelp => 'Chạm để thay đổi.';

  @override
  String get gestureChooseError => 'Hãy chọn một hành động.';

  @override
  String get gestureSequenceError => 'Hãy thêm ít nhất hai góc.';

  @override
  String get gesturePluginTrigger => 'Trình kích hoạt plugin';

  @override
  String get gesturePluginTriggerField => 'Trình kích hoạt';

  @override
  String get gesturePluginTriggerHelp =>
      'Hãy bật một plugin có trình kích hoạt trong Trình quản lý plugin trước.';

  @override
  String get gestureButton => 'Nút bấm';

  @override
  String get gesturePress => 'Nhấn';

  @override
  String get gestureDoublePress => 'Nhấn đúp';

  @override
  String get gestureHoldPress => 'Nhấn giữ';

  @override
  String get gestureButtonDefaults =>
      'Thao tác nhấn nút không được gán cho cử chỉ nào sẽ giữ nguyên chức năng mặc định: nút Hành động dùng để trả lời, dừng hoặc tắt báo động đang reo và nếu không sẽ bắt đầu lệnh thoại; nút Micrô tắt tiếng Voice Satellite; và các nút âm lượng dùng để thay đổi âm lượng.';

  @override
  String get intercomCall => 'Gọi';

  @override
  String get intercomNoReady => 'Không có kiosk nào sẵn sàng.';

  @override
  String get intercomOneReady => 'Có 1 kiosk sẵn sàng.';

  @override
  String intercomManyReady(String count) {
    return 'Có $count kiosk sẵn sàng.';
  }

  @override
  String get intercomCallKiosk => 'Gọi kiosk';

  @override
  String get intercomAnnounceAll => 'Thông báo tới tất cả';

  @override
  String get intercomAnnounceHelp => 'Nói tới mọi kiosk. Chỉ truyền một chiều.';

  @override
  String intercomMissedFrom(String name) {
    return 'Cuộc gọi nhỡ từ $name';
  }

  @override
  String intercomRangFor(String seconds) {
    return 'Đã đổ chuông trong $seconds giây.';
  }

  @override
  String get intercomCallBack => 'Gọi lại';

  @override
  String get intercomDeclined => 'Đã từ chối';

  @override
  String get intercomBusy => 'Bận';

  @override
  String get intercomPeerOff => 'Liên lạc nội bộ của thiết bị đó đang tắt';

  @override
  String get intercomPeerKey => 'Khóa liên lạc nội bộ không khớp';

  @override
  String get intercomNoAnswer => 'Không trả lời';

  @override
  String get intercomDidNotAnswer => 'Không phản hồi';

  @override
  String get intercomConnectionLost => 'Đã mất kết nối';

  @override
  String get intercomVoiceFailed => 'Kết nối thoại thất bại';

  @override
  String get intercomCancelled => 'Đã hủy';

  @override
  String get intercomPageMic => 'Trang đang chiếm quyền dùng micrô';

  @override
  String get intercomNobody => 'Không ai có thể nhận cuộc gọi';

  @override
  String get intercomDone => 'Xong';

  @override
  String get intercomEnded => 'Cuộc gọi đã kết thúc';

  @override
  String get intercomMaxDurationReached => 'Đã đạt thời lượng cuộc gọi tối đa';

  @override
  String get intercomAnnouncement => 'Thông báo';

  @override
  String get intercomAnnouncingOne => 'Đang thông báo tới 1 kiosk';

  @override
  String intercomAnnouncingMany(String count) {
    return 'Đang thông báo tới $count kiosk';
  }

  @override
  String get intercomIsCalling => 'đang gọi';

  @override
  String get intercomIsAnnouncing => 'đang thông báo';

  @override
  String get intercomCalling => 'Đang gọi…';

  @override
  String intercomAnswersWithCameraIn(String seconds) {
    return 'Bật camera sau $seconds giây';
  }

  @override
  String intercomAnswersIn(String seconds) {
    return 'Tự động trả lời sau $seconds giây';
  }

  @override
  String get intercomRinging => 'Đang đổ chuông';

  @override
  String get intercomConnecting => 'Đang kết nối…';

  @override
  String intercomDoneDuration(String duration) {
    return 'Xong, $duration';
  }

  @override
  String intercomEndedDuration(String duration) {
    return 'Cuộc gọi đã kết thúc, $duration';
  }

  @override
  String get intercomDecline => 'Từ chối';

  @override
  String get intercomAnswer => 'Trả lời';

  @override
  String get intercomEveryKiosk => 'Mọi kiosk';

  @override
  String get intercomStop => 'Dừng';

  @override
  String intercomHearsYou(String name) {
    return '$name đang nghe bạn';
  }

  @override
  String get intercomAllHearYou => 'Mọi kiosk đang nghe bạn';

  @override
  String get intercomHoldHelp => 'Nhấn giữ để nói, thả ra để nghe';

  @override
  String get intercomMuted => 'Đã tắt tiếng';

  @override
  String get intercomMute => 'Tắt tiếng';

  @override
  String get intercomEnd => 'Kết thúc';

  @override
  String get intercomReply => 'Trả lời';

  @override
  String get intercomDismiss => 'Đóng';

  @override
  String get intercomCallAgain => 'Gọi lại';

  @override
  String get intercomDashboardMic =>
      'Bảng điều khiển đang giữ micrô, chỉ có thể nghe.';

  @override
  String get intercomMicDenied => 'Chưa cấp quyền micrô, chỉ có thể nghe.';

  @override
  String get intercomHoldTalk => 'Nhấn giữ để nói';

  @override
  String get intercomPlaying => 'Đang phát';

  @override
  String get intercomAKiosk => 'một kiosk';

  @override
  String intercomCallingName(String name) {
    return 'Đang gọi $name';
  }

  @override
  String intercomNameCalling(String name) {
    return '$name đang gọi';
  }

  @override
  String intercomInCallName(String name) {
    return 'Đang trong cuộc gọi với $name';
  }

  @override
  String intercomNameAnnouncing(String name) {
    return '$name đang thông báo';
  }

  @override
  String intercomHaMessage(String message) {
    return 'Home Assistant: $message';
  }

  @override
  String get intercomEndCall => 'Kết thúc cuộc gọi';

  @override
  String get intercomVoiceCall => 'Cuộc gọi thoại';

  @override
  String get intercomVideoCall => 'Cuộc gọi video';

  @override
  String get intercomVoiceOnly => 'Chỉ thoại';

  @override
  String get intercomVideoAnswer => 'Video';

  @override
  String get intercomSwitchCamera => 'Chuyển đổi camera';

  @override
  String get intercomCameraButton => 'Camera';

  @override
  String get intercomCameraOff => 'Camera đang tắt';

  @override
  String get intercomYourCameraOff => 'Camera của bạn đang tắt';

  @override
  String get intercomVideoReconnecting => 'Đang kết nối lại video…';

  @override
  String get intercomCameraOffNotice =>
      'Camera đang tắt. Kiosk này có thể hiển thị video nhưng không thể gửi đi.';

  @override
  String get intercomCallFailed => 'Không thể gọi';

  @override
  String get intercomKeyFailed => 'Không thể thay đổi khóa';

  @override
  String get intercomBroadcastFailed =>
      'Không thể phát thông báo tới mọi thiết bị';

  @override
  String get intercomDeviceNoAnswer => 'Thiết bị không phản hồi.';

  @override
  String get intercomUnknownKiosk => 'kiosk không xác định';

  @override
  String get intercomNothingRinging => 'không có cuộc gọi nào đang đổ chuông';

  @override
  String get intercomNoCall => 'không có cuộc gọi';

  @override
  String get intercomDisabled => 'liên lạc nội bộ đang tắt';

  @override
  String get intercomNeedsRemote => 'cần bật quản trị từ xa';

  @override
  String get intercomNeedsDiscovery =>
      'liên lạc nội bộ cần bật quản trị từ xa và Tìm kiosk khác';

  @override
  String get intercomAlreadyCalling => 'đang trong cuộc gọi';

  @override
  String get intercomNoReadyError => 'không có kiosk nào sẵn sàng';

  @override
  String get intercomKeyLength => 'khóa phải có ít nhất 16 ký tự';

  @override
  String get intercomMicHeld => 'trang web đang giữ micrô';

  @override
  String get intercomMicPermission => 'chưa cấp quyền micrô';

  @override
  String get intercomCallerNoAnswer => 'người gọi không trả lời';

  @override
  String get intercomMissedcall => 'Cuộc gọi nhỡ';

  @override
  String get intercomListening => 'Đang lắng nghe';

  @override
  String get intercomAnnouncementsoff => 'Thông báo đang tắt';

  @override
  String get intercomEncryptionMismatch => 'Cấu hình mã hóa không khớp';

  @override
  String get intercomEncryptionMismatchHelp =>
      'Cấu hình mã hóa không khớp. Hãy bật Mã hóa liên lạc trên tất cả kiosk tham gia cuộc gọi.';

  @override
  String get kioskBackClose => 'Nhấn quay lại lần nữa để đóng ứng dụng';

  @override
  String get kioskBackAgain => 'Nhấn quay lại lần nữa để quay lại';

  @override
  String get kioskHoldOn => 'Đã bật chế độ giữ';

  @override
  String get kioskHoldOff => 'Đã tắt chế độ giữ';

  @override
  String get kioskHoldNotice =>
      'Chế độ xem hiện tại được giữ nguyên cho đến khi bạn tắt tính năng này.';

  @override
  String get kioskDownloadComplete => 'Tải xuống hoàn tất';

  @override
  String get kioskDownloadFailed => 'Tải xuống thất bại';

  @override
  String get kioskDownload => 'Tải xuống';

  @override
  String get kioskDownloading => 'Đang tải xuống';

  @override
  String get kioskOpen => 'Mở';

  @override
  String get kioskTip => 'Mẹo';

  @override
  String get kioskMenuHint => 'Vuốt từ cạnh trái để mở menu.';

  @override
  String get kioskUnknownLink => 'Liên kết kiosk không xác định';

  @override
  String get kioskOpenAppFailed => 'Không thể mở ứng dụng';

  @override
  String get kioskWebViewMissing => 'Chưa cài đặt Android System WebView';

  @override
  String get kioskWebViewMissingHelp =>
      'Thiết bị này không có trình cung cấp WebView nên không thể hiển thị Home Assistant. Hãy cài đặt Android System WebView hoặc Chrome, sau đó khởi động lại Kiosk Satellite.';

  @override
  String get kioskDuraSpeedBlocking => 'DuraSpeed đang chặn bảng điều khiển';

  @override
  String get kioskDuraSpeedBlockingHelp =>
      'DuraSpeed trên máy tính bảng này đang ngăn trình kết xuất của bảng điều khiển khởi chạy và một số máy không có trang cài đặt cho tính năng này. Hãy tắt DuraSpeed một lần qua adb, sau đó khởi động lại Kiosk Satellite:';

  @override
  String get kioskPinTitle => 'Mã PIN kiosk';

  @override
  String get kioskPinHint => 'Mã PIN';

  @override
  String get kioskWrongPin => 'Sai mã PIN';

  @override
  String get kioskUnlock => 'Mở khóa';

  @override
  String get lockdownScreenLocked => 'Màn hình đã khóa';

  @override
  String get logsWebConsole => 'Bảng điều khiển web';

  @override
  String get logsDock => 'Ghim đè lên trang trực tiếp';

  @override
  String get logsNoOutput => 'Chưa có dữ liệu xuất ra từ bảng điều khiển';

  @override
  String get logsShareSubject => 'Nhật ký bảng điều khiển Kiosk Satellite';

  @override
  String get logsInput => 'Chạy JavaScript trên trang';

  @override
  String get logsInputHistory =>
      'Chạy JavaScript trên trang (nhấn Enter để chạy, Lên/Xuống để xem lịch sử)';

  @override
  String get logsRun => 'Chạy';

  @override
  String get logsEvaluationFailed => 'thực thi thất bại';

  @override
  String get logsDeviceUnreachable => 'không thể kết nối tới thiết bị';

  @override
  String logsEntries(String count) {
    return '$count mục';
  }

  @override
  String get logsCopyLog => 'Sao chép nhật ký';

  @override
  String get logsShareLog => 'Chia sẻ nhật ký';

  @override
  String get logsCopied => 'Đã sao chép';

  @override
  String get logsCopyFailed => 'Không thể sao chép';

  @override
  String get logsOnClipboard => 'Đã sao chép nhật ký vào khay nhớ tạm.';

  @override
  String get logsConsoleOnClipboard =>
      'Đã sao chép nhật ký bảng điều khiển vào khay nhớ tạm.';

  @override
  String get logsSystemLog =>
      'Nhật ký hệ thống Android cho ứng dụng này (thông tin sự cố lưu tại đây)';

  @override
  String get logsErrors => 'Lỗi & sự cố';

  @override
  String get logsWarnings => 'Cảnh báo';

  @override
  String get logsInfo => 'Thông tin & gỡ lỗi';

  @override
  String get logsNoMatches =>
      'Không có dòng nào khớp. Hãy bật thêm các loại nhật ký ở trên để xem toàn bộ.';

  @override
  String get logsUnavailable => 'logcat không khả dụng';

  @override
  String logsReadFailed(String error) {
    return 'Không thể đọc logcat: $error';
  }

  @override
  String get logsUnknown => 'không xác định';

  @override
  String get libraryTitle => 'Thư viện nhạc';

  @override
  String get librarySource => 'Nguồn';

  @override
  String get librarySourceMa => 'Music Assistant';

  @override
  String get librarySourceHa => 'Home Assistant';

  @override
  String get librarySourceSonos => 'Sonos';

  @override
  String get librarySourceMaHint => 'Thư viện, tìm kiếm và đài phát thanh';

  @override
  String get librarySourceHaHint => 'Nội dung đa phương tiện từ từng loa';

  @override
  String get librarySourceSonosHint => 'Mục yêu thích và danh sách phát';

  @override
  String get libraryDiscover => 'Khám phá';

  @override
  String get librarySearch => 'Tìm kiếm';

  @override
  String get libraryBrowse => 'Duyệt';

  @override
  String get libraryLibrary => 'Thư viện';

  @override
  String get libraryArtists => 'Nghệ sĩ';

  @override
  String get libraryAlbums => 'Album';

  @override
  String get libraryTracks => 'Bài hát';

  @override
  String get libraryGenres => 'Thể loại';

  @override
  String get libraryPlaylists => 'Danh sách phát';

  @override
  String get libraryRadio => 'Đài phát thanh';

  @override
  String get libraryPodcasts => 'Podcast';

  @override
  String get libraryAudiobooks => 'Sách nói';

  @override
  String get libraryFavorites => 'Yêu thích';

  @override
  String get librarySonosPlaylists => 'Danh sách phát Sonos';

  @override
  String get libraryRecentlyPlayed => 'Phát gần đây';

  @override
  String get libraryRecentlyAdded => 'Mới thêm gần đây';

  @override
  String get librarySort => 'Sắp xếp';

  @override
  String get librarySortAToZ => 'A đến Z';

  @override
  String get librarySortZToA => 'Z đến A';

  @override
  String get librarySortMostPlayed => 'Phát nhiều nhất';

  @override
  String get libraryAlbumArtistsOnly => 'Chỉ nghệ sĩ của album';

  @override
  String get libraryKindGenre => 'Thể loại';

  @override
  String get libraryBrowseByGenre => 'Duyệt theo thể loại';

  @override
  String get settingLibraryTextScaleDescription =>
      'Kích thước của tiêu đề, tên và nhãn trong thư viện.';

  @override
  String get settingLibrarySquareArtworkTitle => 'Ảnh bìa hình vuông';

  @override
  String get settingLibrarySquareArtworkDescription =>
      'Hiển thị nghệ sĩ trong ô vuông, giống như album và danh sách phát.';

  @override
  String get settingLibraryGridDensityTitle => 'Mật độ lưới';

  @override
  String get settingLibraryGridDensityDescription =>
      'Kích thước các ô trong thư viện. Chế độ Thu gọn hiển thị được nhiều ô hơn trên một hàng.';

  @override
  String get settingLibraryPlaylistOrderTitle =>
      'Thứ tự bài hát trong danh sách phát';

  @override
  String get settingLibraryPlaylistOrderDescription =>
      'Thứ tự các bài hát trong danh sách phát của Music Assistant, trong danh sách và khi phát.';

  @override
  String get libraryPlaylistOrderPlaylist => 'Thứ tự danh sách phát';

  @override
  String get libraryPlaylistOrderNewest => 'Mới nhất trước';

  @override
  String get settingLibrarySourcePickerTitle => 'Hiển thị lựa chọn nguồn';

  @override
  String get settingLibrarySourcePickerDescription =>
      'Hiển thị bộ chọn nguồn trong thư viện. Tắt để giữ thư viện ở nguồn đã đặt ở trên.';

  @override
  String get settingLibrarySpeakerPillDescription =>
      'Hiển thị bộ chọn loa ở đầu thư viện.';

  @override
  String get settingLibraryHiddenTitle => 'Hiển thị danh sách và thư mục';

  @override
  String get settingLibraryHiddenDescription =>
      'Chọn nội dung thư viện hiển thị trong Thư viện và Duyệt.';

  @override
  String libraryHiddenCount(String count) {
    return 'Đã ẩn: $count';
  }

  @override
  String get libraryDensityComfortable => 'Thoải mái';

  @override
  String get libraryDensityStandard => 'Tiêu chuẩn';

  @override
  String get libraryDensityCompact => 'Thu gọn';

  @override
  String get settingLibraryNavigationTitle => 'Điều hướng';

  @override
  String get settingLibraryNavigationDescription =>
      'Thanh bên hoặc thanh biểu tượng trên máy tính bảng. Tự động sẽ dùng thanh biểu tượng ở chế độ dọc.';

  @override
  String get libraryNavigationSidebar => 'Thanh bên';

  @override
  String get libraryNavigationRail => 'Thanh biểu tượng';

  @override
  String get libraryMoreResults => 'Kết quả khác';

  @override
  String get libraryTopTracks => 'Bài hát hàng đầu';

  @override
  String get libraryKindArtist => 'Nghệ sĩ';

  @override
  String get libraryKindAlbum => 'Album';

  @override
  String get libraryKindTrack => 'Bài hát';

  @override
  String get libraryKindPlaylist => 'Danh sách phát';

  @override
  String get libraryKindRadio => 'Đài phát thanh';

  @override
  String get libraryKindPodcast => 'Podcast';

  @override
  String get libraryKindEpisode => 'Tập';

  @override
  String get libraryKindAudiobook => 'Sách nói';

  @override
  String get libraryOneTrack => '1 bài hát';

  @override
  String libraryTrackCount(String count) {
    return '$count bài hát';
  }

  @override
  String libraryMinutes(String minutes) {
    return '$minutes phút';
  }

  @override
  String libraryHoursMinutes(String hours, String minutes) {
    return '$hours g $minutes p';
  }

  @override
  String get librarySearchHint => 'Nghệ sĩ, album, bài hát';

  @override
  String get librarySearchClear => 'Xóa tìm kiếm';

  @override
  String get librarySearchAll => 'Tất cả';

  @override
  String get librarySearchPrompt =>
      'Tìm kiếm nghệ sĩ, album, bài hát và nhiều nội dung khác.';

  @override
  String get libraryEmpty => 'Chưa có gì ở đây.';

  @override
  String get libraryLoadFailed => 'Không thể tải nội dung này.';

  @override
  String get libraryNoSource =>
      'Hãy thiết lập Music Assistant, Home Assistant hoặc loa Sonos để duyệt nhạc.';

  @override
  String get libraryHaPickSpeaker =>
      'Chọn một loa để xem nội dung đa phương tiện mà loa có thể phát.';

  @override
  String get libraryChooseSpeaker => 'Chọn loa';

  @override
  String get libraryPickSpeakerHint => 'Chọn loa để phát nhạc.';

  @override
  String get libraryPlay => 'Phát';

  @override
  String get libraryOpenNowPlaying => 'Mở Đang phát';

  @override
  String get libraryNothingPlaying => 'Không có gì đang phát';

  @override
  String get libraryMore => 'Tùy chọn khác';

  @override
  String get libraryPlayNow => 'Phát ngay';

  @override
  String get libraryPlayNext => 'Phát tiếp theo';

  @override
  String get libraryAddToQueue => 'Thêm vào hàng đợi';

  @override
  String get libraryStartRadio => 'Bắt đầu đài phát thanh';

  @override
  String get libraryGoToArtist => 'Đi tới nghệ sĩ';

  @override
  String get libraryAddFavorite => 'Thêm vào mục yêu thích';

  @override
  String get libraryRemoveFavorite => 'Xóa khỏi mục yêu thích';

  @override
  String get libraryAddedFavorite => 'Đã thêm vào mục yêu thích';

  @override
  String get libraryRemovedFavorite => 'Đã xóa khỏi mục yêu thích';

  @override
  String get libraryFavoriteFailed => 'Không thể thay đổi mục yêu thích';

  @override
  String get libraryPlaysNext => 'Sẽ phát tiếp theo';

  @override
  String get libraryAddedToQueue => 'Đã thêm vào hàng đợi';

  @override
  String get libraryView => 'Xem';

  @override
  String get libraryPlayFailed => 'Không thể phát nội dung này';

  @override
  String get librarySpeakers => 'Loa';

  @override
  String get libraryPlayingOn => 'Đang phát trên';

  @override
  String get libraryOtherSpeakers => 'Loa khác';

  @override
  String get libraryNoOtherSpeakers => 'Không có loa nào khác.';

  @override
  String get libraryThisDevice => 'Thiết bị này';

  @override
  String get libraryUnavailable => 'Không khả dụng';

  @override
  String get libraryGroup => 'Nhóm';

  @override
  String get libraryGroupAll => 'Nhóm';

  @override
  String libraryGroupWith(String speaker) {
    return 'Nhóm với $speaker';
  }

  @override
  String get libraryGroupHint =>
      'Các loa được nhóm sẽ phát cùng một bản nhạc đồng bộ với nhau.';

  @override
  String get libraryMove => 'Chuyển';

  @override
  String get libraryMoveTo => 'Chuyển nhạc đến';

  @override
  String get libraryMoveHint => 'Hàng đợi sẽ tiếp tục phát trên loa bạn chọn.';

  @override
  String get libraryMoveFailed => 'Nhạc chưa được chuyển.';

  @override
  String get libraryMoved => 'Đã chuyển nhạc';

  @override
  String libraryMovedTo(String speaker) {
    return 'Đang phát trên $speaker';
  }

  @override
  String libraryGroupName(String speaker, String count) {
    return '$speaker + $count';
  }

  @override
  String get settingKioskAllowMusicLibraryDescription =>
      'Duyệt nhạc và phát trên loa.';

  @override
  String get libraryPageHint => 'Duyệt nhạc và phát trên loa';

  @override
  String get settingLibrarySourceDescription =>
      'Nơi thư viện lấy danh sách nhạc. Tự động sẽ bắt đầu bằng nguồn của loa mà Đang phát đang theo dõi.';

  @override
  String get settingLibraryNowPlayingButtonTitle => 'Hiển thị trên Đang phát';

  @override
  String get settingLibraryNowPlayingButtonDescription =>
      'Thêm nút Thư viện nhạc bên cạnh nút đóng.';

  @override
  String get libraryQueueTitle => 'Hàng đợi';

  @override
  String get libraryCloseQueue => 'Đóng hàng đợi';

  @override
  String get libraryClear => 'Xóa';

  @override
  String get libraryClearQueueTitle => 'Xóa hàng đợi?';

  @override
  String get libraryClearQueueMessage =>
      'Nhạc sẽ dừng phát và mọi bài hát sẽ bị xóa khỏi hàng đợi.';

  @override
  String get libraryRemoveFromQueue => 'Xóa khỏi hàng đợi';

  @override
  String get libraryReorder => 'Kéo để sắp xếp lại';

  @override
  String get libraryQueueFailed => 'Không thể thay đổi hàng đợi';

  @override
  String get libraryVoiceSection => 'Điều khiển bằng giọng nói';

  @override
  String get libraryVoiceManage => 'Quản lý nhạc bằng Voice Satellite';

  @override
  String get libraryVoiceHint =>
      'Cần bản thiết kế nhạc Kiosk Satellite và tác nhân hội thoại LLM trong Home Assistant.';

  @override
  String get musicPickerTitle => 'Chọn nhạc';

  @override
  String get musicPickerSearchHint => 'Tìm kiếm nhạc';

  @override
  String get musicPickerMusicFrom => 'Nhạc từ';

  @override
  String get musicPickerPlaysOn => 'Phát trên';

  @override
  String musicPickerSourceLabel(String name) {
    return 'Nguồn: $name';
  }

  @override
  String musicPickerSpeakerLabel(String name) {
    return 'Phát trên: $name';
  }

  @override
  String get musicPickerRandom => 'Ngẫu nhiên';

  @override
  String get musicPickerRandomHint => 'Chọn một mục mới mỗi lần phát';

  @override
  String get musicPickerAnyTrack => 'Bài hát bất kỳ';

  @override
  String get musicPickerAnyFavorite => 'Mục yêu thích bất kỳ';

  @override
  String get musicPickerAnyPlaylist => 'Danh sách phát bất kỳ';

  @override
  String get musicPickerAnyAlbum => 'Album bất kỳ';

  @override
  String get musicPickerAnyStation => 'Đài phát thanh bất kỳ';

  @override
  String get musicPickerRandomEach => 'Mỗi lần một bài khác nhau';

  @override
  String get musicPickerWholeAlbum => 'Toàn bộ album';

  @override
  String get musicPickerWholePlaylist => 'Toàn bộ danh sách phát';

  @override
  String musicPickerWholeArtist(String name) {
    return 'Tất cả của $name';
  }

  @override
  String get musicPickerWholeFolder => 'Toàn bộ thư mục';

  @override
  String get musicPickerAllTracks => 'Tất cả bài hát';

  @override
  String get musicPickerShuffle => 'Phát ngẫu nhiên';

  @override
  String get musicPickerPreview => 'Nghe thử';

  @override
  String get musicPickerStopPreview => 'Dừng nghe thử';

  @override
  String get musicPickerPreviewFailed => 'Không thể phát nhạc';

  @override
  String get musicPickerNothing => 'Chưa chọn gì';

  @override
  String get musicPickerNothingHint =>
      'Chọn bài hát, album, danh sách phát, nghệ sĩ hoặc đài phát thanh';

  @override
  String get musicPickerFollowsNote =>
      'Đang phát sẽ chuyển sang loa này trong khi phát nhạc.';

  @override
  String get musicPickerSonosNote => 'Nhạc Sonos chỉ phát trên loa Sonos.';

  @override
  String get musicPickerNoSpeakers => 'Không có loa nào để phát';

  @override
  String musicPickerOpen(String title) {
    return 'Mở $title';
  }

  @override
  String get musicPickerKindFolder => 'Thư mục';

  @override
  String get offlineDashboard => 'Bảng điều khiển không khả dụng';

  @override
  String get offlineNetwork => 'Không có kết nối mạng';

  @override
  String get offlinePageHelp => 'Không thể tải trang.';

  @override
  String get offlineNetworkHelp =>
      'Bảng điều khiển sẽ quay lại khi có kết nối mạng.';

  @override
  String get offlineLost => 'Đã mất kết nối mạng';

  @override
  String get offlineRestored => 'Đã khôi phục kết nối mạng';

  @override
  String get mediaPlay => 'Phát';

  @override
  String get mediaPause => 'Tạm dừng';

  @override
  String get mediaPreviousTrack => 'Bài trước';

  @override
  String get mediaNextTrack => 'Bài tiếp theo';

  @override
  String get mediaPlaying => 'Đang phát';

  @override
  String get mediaPaused => 'Đã tạm dừng';

  @override
  String get mediaIdle => 'Nhàn rỗi';

  @override
  String get mediaStatusUnavailable => 'Trạng thái không khả dụng';

  @override
  String get mediaUnknownTrack => 'Bài hát không xác định';

  @override
  String mediaStatusSource(String status, String source) {
    return '$status - $source';
  }

  @override
  String get mediaShowVolume => 'Hiện âm lượng';

  @override
  String get mediaHideVolume => 'Ẩn âm lượng';

  @override
  String get mediaMute => 'Tắt tiếng';

  @override
  String get mediaUnmute => 'Bật tiếng';

  @override
  String get mediaFavoriteAdd => 'Thêm vào mục yêu thích';

  @override
  String get mediaFavoriteRemove => 'Xóa khỏi mục yêu thích';

  @override
  String get mediaShuffleOn => 'Bật phát ngẫu nhiên';

  @override
  String get mediaShuffleOff => 'Tắt phát ngẫu nhiên';

  @override
  String get mediaRepeatAll => 'Lặp lại tất cả';

  @override
  String get mediaRepeatOne => 'Lặp lại một bài';

  @override
  String get mediaRepeatOff => 'Tắt lặp lại';

  @override
  String get mediaShowLyrics => 'Hiện lời bài hát';

  @override
  String get mediaHideLyrics => 'Ẩn lời bài hát';

  @override
  String get mediaShowQueue => 'Hiện hàng đợi';

  @override
  String get mediaHideQueue => 'Ẩn hàng đợi';

  @override
  String get mediaVolume => 'Âm lượng';

  @override
  String get mediaPlaybackPosition => 'Vị trí phát';

  @override
  String get mediaShowNowPlaying => 'Hiển thị Đang phát';

  @override
  String get mediaShowFloatingPlayer => 'Hiển thị trình phát nổi';

  @override
  String get mediaOpenMusicAssistant => 'Mở Music Assistant';

  @override
  String get mediaCannotControl => 'lệnh không được hỗ trợ hoặc không gửi được';

  @override
  String get mediaAudioHiRes => 'Hi-Res';

  @override
  String get mediaAudioCdQuality => 'Chất lượng CD';

  @override
  String get mediaAudioLossy => 'Nén có suy hao';

  @override
  String mediaAudioBitDepth(String bits) {
    return '$bits-bit';
  }

  @override
  String mediaAudioSampleRate(String rate) {
    return '$rate kHz';
  }

  @override
  String mediaAudioBitRate(String rate) {
    return '$rate kbps';
  }

  @override
  String get mediaNothingQueued => 'Không có gì trong hàng đợi';

  @override
  String get mediaChapters => 'Chương';

  @override
  String get mediaNowPlaying => 'Đang phát';

  @override
  String get mediaUpNext => 'Tiếp theo';

  @override
  String mediaUnnamedChapter(String number) {
    return 'Chương $number';
  }

  @override
  String get mediaGroupLead => 'Dẫn đầu nhóm';

  @override
  String get mediaGroupReadFailed => 'Không thể đọc thông tin nhóm.';

  @override
  String get mediaGroupEmpty => 'Không có trình phát nào khác để nhóm cùng.';

  @override
  String get mediaSpeakerSelection => 'Chọn loa';

  @override
  String pluginCloseWindow(String name) {
    return 'Đóng $name';
  }

  @override
  String get pluginScanTitle => 'Quét mã';

  @override
  String get pluginScanHelp => 'Đưa mã vào bên trong khung.';

  @override
  String pluginScanSource(String name) {
    return 'Yêu cầu bởi $name';
  }

  @override
  String get pluginActions => 'Hành động';

  @override
  String get pluginKioskDrawer => 'Ngăn kéo kiosk';

  @override
  String get pluginToAssignAGestureOpenGesturesAndChooseRun =>
      'Để gán cử chỉ, hãy mở Cử chỉ và chọn Chạy hành động plugin.';

  @override
  String get pluginShowInKioskDrawer => 'Hiển thị trong ngăn kéo kiosk';

  @override
  String get pluginAlsoAvailableWhileLockedIfTheKioskDrawerIs =>
      'Cũng khả dụng khi đang khóa nếu ngăn kéo kiosk được cho phép.';

  @override
  String get pluginExposeToHomeAssistant => 'Hiển thị cho Home Assistant';

  @override
  String get pluginAddsAButtonToTheKioskEsphomeDeviceRequires =>
      'Thêm một nút bấm vào thiết bị ESPHome của kiosk. Yêu cầu bật ESPHome và các thực thể gốc.';

  @override
  String pluginConfigureName(String name) {
    return 'Cấu hình $name';
  }

  @override
  String get pluginThePluginDidNotAnswerInTime =>
      'Plugin không phản hồi kịp thời.';

  @override
  String get pluginNoChoicesYetRefreshToLookForThem =>
      'Chưa có lựa chọn nào. Hãy làm mới để tìm kiếm.';

  @override
  String get pluginThisChoiceIsNoLongerListed =>
      'Lựa chọn này không còn trong danh sách.';

  @override
  String get pluginDashboardLink => 'Liên kết bảng điều khiển';

  @override
  String get pluginDashboardLinkHint =>
      'Trỏ hành động chạm của nút trên bảng điều khiển tới liên kết này.';

  @override
  String get pluginPlugin => 'Plugin';

  @override
  String get pluginEnablePlugins => 'Bật plugin';

  @override
  String
  get pluginPluginsAddAdditionalCommunityDevelopedFeaturesToKioskSatellite =>
      'Plugin bổ sung các tính năng do cộng đồng phát triển cho Kiosk Satellite.';

  @override
  String get pluginInstalledPlugins => 'Plugin đã cài đặt';

  @override
  String get pluginNoPluginsInstalledAddARepositoryToGetStarted =>
      'Chưa cài đặt plugin nào. Hãy thêm kho lưu trữ để bắt đầu.';

  @override
  String get pluginDeveloperTools => 'Công cụ dành cho nhà phát triển';

  @override
  String get pluginCreateAPlugin => 'Tạo plugin';

  @override
  String get pluginLearnHowToCreatePluginsWithTheHelloWorld =>
      'Tìm hiểu cách tạo plugin bằng mẫu Hello World và tài liệu hướng dẫn.';

  @override
  String get pluginThisPluginIsNoLongerInstalled =>
      'Plugin này không còn được cài đặt.';

  @override
  String get pluginEnablePluginsToRunThisPlugin =>
      'Hãy bật Bật plugin để chạy plugin này.';

  @override
  String get pluginEnableThisPluginFromItsEntryRowToRun =>
      'Hãy bật plugin này từ hàng mục của nó để chạy.';

  @override
  String pluginUninstallName(String name) {
    return 'Gỡ cài đặt $name?';
  }

  @override
  String pluginUninstallNameDetail(String name) {
    return 'Gỡ cài đặt $name';
  }

  @override
  String pluginCheckForUpdatesForName(String name) {
    return 'Kiểm tra bản cập nhật cho $name';
  }

  @override
  String pluginAboutName(String name) {
    return 'Giới thiệu về $name';
  }

  @override
  String get pluginThisRemovesThePluginAndItsSettings =>
      'Thao tác này sẽ xóa plugin và các cài đặt của nó.';

  @override
  String get pluginUninstall => 'Gỡ cài đặt';

  @override
  String get pluginNoUpdatesAvailable => 'Không có bản cập nhật nào.';

  @override
  String get pluginThisPluginWasInstalledFromZipAndHasNo =>
      'Plugin này được cài đặt từ tập tin ZIP và không có tập tin README của kho lưu trữ.';

  @override
  String get pluginImageUnavailable => 'Hình ảnh không khả dụng';

  @override
  String get pluginCouldNotOpenThisLink => 'Không thể mở liên kết này.';

  @override
  String pluginEnableName(String name) {
    return 'Bật $name';
  }

  @override
  String get pluginShowPassword => 'Hiện mật khẩu';

  @override
  String get pluginHidePassword => 'Ẩn mật khẩu';

  @override
  String get pluginUntitled => 'Chưa đặt tên';

  @override
  String get pluginSearchIcons => 'Tìm kiếm biểu tượng';

  @override
  String get pluginChooseIcon => 'Chọn biểu tượng';

  @override
  String get pluginSearchCameraViews => 'Tìm kiếm chế độ xem camera';

  @override
  String get pluginChooseCameraView => 'Chọn chế độ xem camera';

  @override
  String get pluginCameraViewGone =>
      'Chế độ xem camera này không còn nữa. Hãy chọn chế độ xem khác.';

  @override
  String get pluginDragToReorder => 'Kéo để sắp xếp lại';

  @override
  String get pluginDuplicate => 'Nhân bản';

  @override
  String get pluginDone => 'Xong';

  @override
  String get pluginRequired => 'Bắt buộc';

  @override
  String get pluginStorage => 'Lưu trữ';

  @override
  String get pluginStorageFiles => 'Tập tin plugin';

  @override
  String get pluginStorageClearTitle => 'Xóa tập tin của plugin?';

  @override
  String get pluginStorageClearMessage =>
      'Thao tác này sẽ xóa các tập tin của plugin. Plugin đang chạy sẽ khởi động lại mà không có các tập tin đó.';

  @override
  String get pluginStorageReadError => 'Không thể đọc bộ nhớ.';

  @override
  String get pluginStorageClearError => 'Không thể xóa tập tin.';

  @override
  String get pluginStorageNote =>
      'Các tập tin mà plugin đã tải xuống hoặc lưu trên kiosk này. Gỡ cài đặt plugin sẽ xóa chúng.';

  @override
  String get pluginAddPlugin => 'Thêm plugin';

  @override
  String get pluginInstallFromAGithubRepository =>
      'Cài đặt từ kho lưu trữ GitHub';

  @override
  String get pluginMakeSureYouTrustThePluginSAuthorAnd =>
      'Hãy đảm bảo bạn tin tưởng tác giả của plugin và mã nguồn của nó trước khi cài đặt.';

  @override
  String get pluginPreview => 'Xem trước';

  @override
  String get pluginInstalledVersion => 'Phiên bản đã cài đặt';

  @override
  String get pluginAuthor => 'Tác giả';

  @override
  String get pluginLicense => 'Giấy phép';

  @override
  String get pluginPluginsRunCodeInsideKioskSatelliteAndCanAccess =>
      'Plugin chạy mã bên trong Kiosk Satellite và có thể truy cập dữ liệu ứng dụng cũng như các quyền Android đã cấp. Plugin bị lỗi hoặc độc hại có thể làm lộ thông tin cá nhân hoặc khiến ứng dụng ngừng hoạt động. Chỉ cài đặt plugin từ các tác giả bạn tin tưởng.';

  @override
  String get pluginThisPluginCanChangeAndroidSettingsThroughDeviceOwner =>
      'Plugin này có thể thay đổi cài đặt Android thông qua quyền chủ sở hữu thiết bị của Kiosk Satellite.';

  @override
  String get pluginNewPluginsStartDisabledUpdatesPreserveTheEnabledState =>
      'Plugin mới sẽ tắt theo mặc định. Khi cập nhật, trạng thái bật/tắt sẽ được giữ nguyên và các plugin đang chạy sẽ tự động khởi động lại.';

  @override
  String get pluginTrustAndUpdate => 'Tin tưởng và cập nhật';

  @override
  String get pluginTrustAndInstall => 'Tin tưởng và cài đặt';

  @override
  String get pluginInstallFromZip => 'Cài đặt từ ZIP';

  @override
  String get pluginForDevelopersOnlyTestALocalBuild =>
      'Chỉ dành cho nhà phát triển: thử nghiệm bản dựng cục bộ';

  @override
  String get pluginPluginZip => 'Tập tin ZIP của plugin';

  @override
  String get pluginPluginZipMustBeAtMost4Mb =>
      'Tập tin ZIP của plugin chỉ được có dung lượng tối đa 4 MB';

  @override
  String get pluginCouldNotReadTheSelectedZip =>
      'Không thể đọc tập tin ZIP đã chọn';

  @override
  String get pluginBrowsePlugins => 'Duyệt plugin';

  @override
  String get pluginFindPluginsMadeByTheCommunity =>
      'Tìm các plugin do cộng đồng tạo ra';

  @override
  String get pluginSearchPlugins => 'Tìm kiếm plugin';

  @override
  String get pluginUpdate => 'Cập nhật';

  @override
  String get pluginInstalled => 'Đã cài đặt';

  @override
  String pluginNeedsAppVersion(String version) {
    return 'Cần Kiosk Satellite $version trở lên';
  }

  @override
  String get pluginStars => 'Sao';

  @override
  String get pluginDownloads => 'Lượt tải xuống';

  @override
  String get pluginActiveInstalls => 'Lượt cài đặt đang hoạt động';

  @override
  String get pluginNoPluginsMatchYourSearch =>
      'Không có plugin nào khớp với tìm kiếm của bạn.';

  @override
  String get pluginCommunityPluginsHasNoPluginsYet =>
      'Plugin cộng đồng chưa có plugin nào.';

  @override
  String get pluginSubmitYourPlugin => 'Gửi plugin của bạn';

  @override
  String get pluginListYourPluginInCommunityPlugins =>
      'Đưa plugin của bạn vào danh sách Plugin cộng đồng.';

  @override
  String get pluginCouldNotReachCommunityPlugins =>
      'Không thể kết nối tới Plugin cộng đồng. Hãy kiểm tra kết nối internet.';

  @override
  String get pluginCouldNotLoadCommunityPlugins =>
      'Không thể tải Plugin cộng đồng. Hãy thử lại sau.';

  @override
  String get pluginTurnOn => 'Bật';

  @override
  String get pluginTurnOnEnablePluginsToInstall =>
      'Hãy bật Bật plugin để cài đặt plugin này.';

  @override
  String get pluginPreviousPage => 'Trang trước';

  @override
  String get pluginNextPage => 'Trang sau';

  @override
  String pluginPageOfPages(String page, String pages) {
    return 'Trang $page / $pages';
  }

  @override
  String get pluginSortBy => 'Sắp xếp theo';

  @override
  String get pluginSortMostStars => 'Nhiều sao nhất';

  @override
  String get pluginSortRecentlyUpdated => 'Cập nhật gần đây';

  @override
  String get pluginSortNewest => 'Mới nhất';

  @override
  String get pluginSortName => 'Tên';

  @override
  String get pluginSortMostDownloads => 'Nhiều lượt tải nhất';

  @override
  String get pluginPluginsPerPage => 'Số plugin mỗi trang';

  @override
  String pluginCountPerPage(String count) {
    return '$count mục mỗi trang';
  }

  @override
  String pluginByAuthor(String author) {
    return 'bởi $author';
  }

  @override
  String get pluginListedChip => 'Có trong danh sách Plugin cộng đồng';

  @override
  String get pluginNotListedChip => 'Không có trong danh sách Plugin cộng đồng';

  @override
  String get pluginReleaseNotes => 'Ghi chú phát hành';

  @override
  String get pluginNoCodeNotice =>
      'Plugin này không có mã thực thi và không tự chạy gì cả. Nó chỉ thêm tập tin vào Kiosk Satellite, chẳng hạn như giao diện và thẻ bảng điều khiển.';

  @override
  String get pluginCharts => 'Biểu đồ';

  @override
  String get pluginReadings => 'Chỉ số';

  @override
  String get pluginWaitingForSamples => 'Đang chờ mẫu dữ liệu';

  @override
  String get pluginLatest => 'Mới nhất';

  @override
  String get pluginSelected => 'Đã chọn';

  @override
  String get pluginNoDataYet => 'Chưa có dữ liệu';

  @override
  String get pluginTapOrDragToInspectSamplesDoubleTapTo =>
      'Chạm hoặc kéo để xem chi tiết mẫu dữ liệu. Chạm hai lần để theo dõi dữ liệu mới nhất.';

  @override
  String get pluginNoData => 'Không có dữ liệu';

  @override
  String get pluginOn => 'Bật';

  @override
  String get pluginEmpty => 'Trống';

  @override
  String get pluginChartKeyboardHelp =>
      'Dùng phím mũi tên để xem chi tiết mẫu dữ liệu và phím End để xem dữ liệu mới nhất.';

  @override
  String get pluginErrorAssetPath => 'Đường dẫn tài nguyên không hợp lệ';

  @override
  String get pluginErrorAssetMissing =>
      'Tài nguyên bị thiếu hoặc nằm ngoài gói';

  @override
  String get pluginErrorAssetSymlink =>
      'Thư mục tài nguyên không được là liên kết tượng trưng';

  @override
  String get pluginErrorAssetSymlinks =>
      'Thư mục tài nguyên không được là liên kết tượng trưng';

  @override
  String get pluginErrorAssetsIntegrity =>
      'Tài nguyên đã cài đặt không vượt qua kiểm tra tính toàn vẹn';

  @override
  String get pluginErrorAssetIntegrity =>
      'Tài nguyên đã cài đặt không vượt qua kiểm tra tính toàn vẹn';

  @override
  String get pluginErrorManifestMismatch =>
      'Tập tin kê khai của gói không khớp với tập tin kê khai bản phát hành đã duyệt';

  @override
  String get pluginErrorStagingExists => 'Thư mục tạm đã tồn tại';

  @override
  String get pluginErrorCreateDirectory => 'Không thể tạo thư mục plugin';

  @override
  String get pluginErrorFileCount => 'Chỉ hỗ trợ tối đa 512 tập tin trong gói';

  @override
  String get pluginErrorProtectFile => 'Không thể bảo vệ tập tin plugin';

  @override
  String get pluginErrorExpandedSize => 'Plugin sau khi giải nén vượt quá 4 MB';

  @override
  String get pluginErrorManifestSize => 'Tập tin kê khai vượt quá 32 KB';

  @override
  String get pluginErrorRequiredFiles =>
      'Gói cần có kiosk-satellite-plugin.json, plugin.jar và LICENSE';

  @override
  String get pluginErrorNativeCapability =>
      'Thư viện gốc yêu cầu quyền năng gốc (native capability)';

  @override
  String get pluginErrorNativeElf => 'Thư viện ELF gốc không hợp lệ';

  @override
  String get pluginErrorNativeAbi =>
      'ABI của thư viện gốc không khớp với thư mục chứa nó';

  @override
  String get pluginErrorDexOnly => 'plugin.jar chỉ được chứa tập tin DEX';

  @override
  String get pluginErrorDexHeader => 'Tiêu đề DEX không hợp lệ';

  @override
  String get pluginErrorDexSize => 'Tập tin DEX sau khi giải nén vượt quá 4 MB';

  @override
  String get pluginErrorDexEmpty => 'Tập tin DEX trống';

  @override
  String get pluginErrorDexMissing => 'plugin.jar không có classes.dex';

  @override
  String pluginErrorZipEntry(String name) {
    return 'Mục ZIP không mong muốn hoặc bị trùng lặp: $name';
  }

  @override
  String get pluginErrorRepositoryMismatch =>
      'Bản phát hành của kho lưu trữ thuộc về một plugin khác.';

  @override
  String get pluginErrorRepositoryUrl =>
      'Nhập URL công khai có dạng https://github.com/owner/repository';

  @override
  String get pluginErrorRepositoryPath =>
      'Dùng URL kho lưu trữ không kèm đường dẫn tập tin hoặc nhánh';

  @override
  String get pluginErrorDownloadOutsideGithub =>
      'Quá trình tải xuống plugin đã chuyển hướng ra ngoài GitHub';

  @override
  String get pluginErrorInvalidRedirect => 'Chuyển hướng GitHub không hợp lệ';

  @override
  String get pluginErrorRepositoryNotFound =>
      'Không tìm thấy kho lưu trữ công khai, bản phát hành ổn định, kiosk-satellite-plugin.json, README.md hoặc tài nguyên phát hành.';

  @override
  String get pluginErrorGithubLimited =>
      'GitHub đã từ chối yêu cầu hoặc đã đạt giới hạn yêu cầu. Hãy thử lại sau.';

  @override
  String get pluginErrorRepositorySize =>
      'Tập tin trong kho lưu trữ vượt quá giới hạn dung lượng';

  @override
  String get pluginErrorTooManyRedirects => 'Quá nhiều chuyển hướng GitHub';

  @override
  String get pluginErrorStableRelease =>
      'GitHub không trả về bản phát hành ổn định nào đã xuất bản';

  @override
  String get pluginErrorReleaseTag => 'Thẻ phát hành không hợp lệ';

  @override
  String get pluginErrorManifestFile =>
      'Tập tin kê khai kiosk-satellite-plugin.json không hợp lệ';

  @override
  String get pluginErrorIdVersion => 'ID hoặc phiên bản plugin không hợp lệ';

  @override
  String get pluginErrorChecksumFilename =>
      'Mã kiểm tra bản phát hành hoặc tên tập tin gói không hợp lệ';

  @override
  String get pluginErrorGithubDigest =>
      'Mã kiểm tra bản phát hành phải khớp với mã băm SHA-256 của tài nguyên trên GitHub';

  @override
  String get pluginErrorTrustAuthor =>
      'Xác nhận rằng bạn tin tưởng tác giả của plugin';

  @override
  String get pluginErrorPreviewExpired =>
      'Bản xem trước này đã hết hạn. Hãy xem trước lại kho lưu trữ trước khi cài đặt.';

  @override
  String get pluginErrorReviewedChecksum =>
      'Mã SHA-256 của gói không khớp với bản phát hành đã duyệt';

  @override
  String get pluginErrorNotInstalled => 'Plugin chưa được cài đặt';

  @override
  String get pluginErrorUpdateZip =>
      'Plugin này được cài đặt từ tập tin ZIP. Hãy dùng Cài đặt từ ZIP để cập nhật.';

  @override
  String get pluginErrorAndroidOnly => 'Plugin chỉ khả dụng trên Android.';

  @override
  String pluginErrorGithubRequest(String status) {
    return 'Yêu cầu GitHub thất bại ($status)';
  }

  @override
  String pluginErrorReleaseAsset(String name) {
    return 'Bản phát hành cần đúng một tài nguyên $name được tải lên';
  }

  @override
  String pluginErrorAssetPublisher(String name) {
    return 'Tài nguyên phát hành $name phải được xuất bản bởi GitHub Actions. Không hỗ trợ tập tin tải lên thủ công.';
  }

  @override
  String pluginErrorAssetSize(String name) {
    return 'Tài nguyên phát hành $name vượt quá giới hạn dung lượng hoặc bị trống';
  }

  @override
  String pluginErrorAssetUrl(String name) {
    return 'URL phát hành không hợp lệ cho $name';
  }

  @override
  String get pluginErrorNativeLibrary =>
      'Plugin không có thư viện gốc cho ABI của thiết bị này';

  @override
  String get pluginErrorCallbackTimeout =>
      'Hết thời gian chờ lệnh gọi lại của plugin. Hãy khởi động lại Kiosk nếu plugin vẫn còn tác vụ đang chạy.';

  @override
  String get pluginErrorEnableFirst => 'Hãy bật plugin trước';

  @override
  String get pluginErrorSaveState => 'Không thể lưu trạng thái plugin';

  @override
  String get pluginErrorPackageHash => 'Mã băm gói đã cài đặt không hợp lệ';

  @override
  String get pluginErrorChecksum => 'Mã SHA-256 của gói không khớp';

  @override
  String get pluginErrorDifferentRepository =>
      'ID plugin này thuộc về một kho lưu trữ khác. Hãy gỡ cài đặt trước khi đổi nguồn.';

  @override
  String get pluginErrorRestartReplace =>
      'Plugin này chưa dừng hoàn toàn. Hãy khởi động lại Kiosk Satellite trước khi thay thế.';

  @override
  String get pluginErrorAlreadyInstalled => 'Gói này đã được cài đặt rồi';

  @override
  String get pluginErrorLoadedIntegrity =>
      'Gói đã tải trước đó không vượt qua kiểm tra tính toàn vẹn. Hãy khởi động lại Kiosk Satellite trước khi cài đặt lại.';

  @override
  String get pluginErrorRemovePackage => 'Không thể xóa gói không sử dụng';

  @override
  String get pluginErrorInstallPackage => 'Không thể cài đặt gói plugin';

  @override
  String get pluginErrorUpdateCanceled =>
      'Đã hủy cập nhật vì plugin chưa dừng hoàn toàn. Hãy khởi động lại Kiosk Satellite trước khi thử lại.';

  @override
  String get pluginErrorVersionRetained => 'Phiên bản trước đã được giữ lại.';

  @override
  String get pluginErrorRetainedDisabled =>
      'Phiên bản trước đã được giữ lại nhưng đang bị tắt. Hãy khởi động lại Kiosk Satellite trước khi bật.';

  @override
  String get pluginErrorVersionRunning => 'Phiên bản trước đang chạy trở lại.';

  @override
  String get pluginErrorEnablePlugins => 'Hãy bật Bật plugin trước';

  @override
  String get pluginErrorRestartEnable =>
      'Plugin này chưa dừng hoàn toàn. Hãy khởi động lại Kiosk Satellite trước khi bật.';

  @override
  String get pluginErrorInstalledIntegrity =>
      'Plugin đã cài đặt không vượt qua kiểm tra tính toàn vẹn. Hãy cài đặt lại.';

  @override
  String get pluginErrorAndroidOld => 'Phiên bản Android quá cũ';

  @override
  String get pluginErrorNeedsScreen => 'Plugin này cần có màn hình';

  @override
  String get pluginErrorNativeIntegrity =>
      'Thư viện gốc đã cài đặt không vượt qua kiểm tra tính toàn vẹn';

  @override
  String get pluginErrorNativeFileIntegrity =>
      'Thư viện gốc đã cài đặt không vượt qua kiểm tra tính toàn vẹn';

  @override
  String pluginErrorReadInstalled(String error) {
    return 'Không thể đọc plugin đã cài đặt: $error';
  }

  @override
  String pluginErrorPreviousRestart(String error) {
    return 'Phiên bản trước không thể khởi động lại: $error';
  }

  @override
  String pluginErrorUpdateFailed(String error, String recovery) {
    return 'Cập nhật plugin thất bại: $error. $recovery';
  }

  @override
  String get pluginShizuku13OrLaterIsRequiredTapForSetup =>
      'Yêu cầu Shizuku 13 trở lên. Chạm để xem hướng dẫn thiết lập.';

  @override
  String get pluginStartShizukuOnThisDeviceTapForSetupInstructions =>
      'Khởi chạy Shizuku trên thiết bị này. Chạm để xem hướng dẫn thiết lập.';

  @override
  String get pluginShizukuGrantsKioskSatelliteShellOrRootAccessInstalled =>
      'Shizuku cấp cho Kiosk Satellite quyền truy cập shell hoặc root. Các plugin đã cài đặt chạy bên trong KS, vì vậy chỉ cấp quyền nếu bạn tin tưởng chúng.';

  @override
  String get pluginSetUp => 'Thiết lập';

  @override
  String get pluginGrantAccess => 'Cấp quyền truy cập';

  @override
  String get pluginApproveThePermissionRequestOnTheKiosk =>
      'Phê duyệt yêu cầu cấp quyền trên kiosk.';

  @override
  String get pluginErrorInvalidId => 'ID plugin không hợp lệ';

  @override
  String get pluginErrorInvalidVersion => 'Phiên bản không hợp lệ';

  @override
  String get pluginErrorEntryClass => 'Lớp khởi đầu không hợp lệ';

  @override
  String get pluginErrorManifestSchema =>
      'Lược đồ tập tin kê khai không được hỗ trợ';

  @override
  String get pluginErrorSdkVersion => 'Plugin này cần phiên bản SDK khác';

  @override
  String get pluginErrorMinimumSdk =>
      'SDK Android tối thiểu phải từ 24 trở lên';

  @override
  String get pluginErrorCapability => 'Quyền năng plugin không được hỗ trợ';

  @override
  String get pluginErrorTooManySettings => 'Quá nhiều cài đặt hoặc lệnh';

  @override
  String get pluginErrorSettingKey =>
      'Khóa cài đặt không hợp lệ hoặc bị trùng lặp';

  @override
  String get pluginErrorGroupsArray => 'Nhóm hiển thị phải là một mảng';

  @override
  String get pluginErrorTooManyGroups => 'Quá nhiều nhóm hiển thị';

  @override
  String get pluginErrorUniqueGroups =>
      'Nhóm hiển thị phải đặt tên cho các nhóm cài đặt duy nhất';

  @override
  String get pluginErrorGroupReferences => 'Quá nhiều tham chiếu nhóm';

  @override
  String get pluginErrorDuplicateReference =>
      'Tham chiếu nhóm không hợp lệ hoặc bị trùng lặp';

  @override
  String get pluginErrorCommandId => 'ID lệnh không hợp lệ hoặc bị trùng lặp';

  @override
  String get pluginErrorUnknownSetting => 'Cài đặt plugin không xác định';

  @override
  String get pluginErrorTextLength => 'Cài đặt văn bản tối đa 512 ký tự';

  @override
  String get pluginErrorEntityId => 'Yêu cầu ID thực thể Home Assistant';

  @override
  String get pluginErrorBoolean => 'Yêu cầu cài đặt kiểu boolean';

  @override
  String get pluginErrorColor => 'Yêu cầu mã màu hex RGB';

  @override
  String get pluginErrorNumber => 'Yêu cầu cài đặt kiểu số';

  @override
  String get pluginErrorRange => 'Cài đặt số nằm ngoài phạm vi cho phép';

  @override
  String get pluginErrorStep => 'Cài đặt số không khớp với bước nhảy';

  @override
  String get pluginErrorSelection => 'Cài đặt lựa chọn không hợp lệ';

  @override
  String get pluginErrorSelectionOption => 'Tùy chọn lựa chọn không xác định';

  @override
  String get pluginErrorSettingType => 'Loại cài đặt không được hỗ trợ';

  @override
  String get pluginErrorInvalidManifest =>
      'Tập tin kê khai plugin không hợp lệ';

  @override
  String pluginErrorAndroidApi(String version) {
    return 'Plugin cần Android API $version';
  }

  @override
  String pluginErrorAppVersion(String required, String current) {
    return 'Plugin cần Kiosk Satellite $required trở lên. Kiosk này đang chạy $current.';
  }

  @override
  String pluginErrorInvalidField(String field) {
    return '$field không hợp lệ';
  }

  @override
  String get pluginErrorTooManyTriggers => 'Quá nhiều trình kích hoạt';

  @override
  String get pluginErrorTriggerId =>
      'ID trình kích hoạt không hợp lệ hoặc bị trùng lặp';

  @override
  String get pluginErrorListSetting => 'Cài đặt danh sách không hợp lệ';

  @override
  String get pluginErrorSettingCondition => 'Điều kiện cài đặt không hợp lệ';

  @override
  String get pluginErrorIcon => 'Yêu cầu tên biểu tượng MDI';

  @override
  String get pluginErrorDashboard => 'Yêu cầu đường dẫn bảng điều khiển';

  @override
  String get pluginErrorCameraView => 'Yêu cầu ID chế độ xem camera';

  @override
  String get pluginErrorListValue => 'Yêu cầu cài đặt danh sách';

  @override
  String get pluginErrorListCount =>
      'Quá nhiều hoặc quá ít mục trong danh sách';

  @override
  String get pluginErrorRequiredField => 'Điền đầy đủ mọi trường bắt buộc';

  @override
  String get pluginErrorListSize => 'Cài đặt danh sách tối đa 32 KB';

  @override
  String get remoteDisableTitle => 'Tắt quản lý từ xa?';

  @override
  String get remoteDisableHelp =>
      'CẢNH BÁO: Bạn sẽ không thể truy cập trang này nữa. Để bật lại, hãy thao tác trên thiết bị hoặc dùng công tắc Quản lý từ xa trong Home Assistant.';

  @override
  String get remoteDisableConfirm => 'Tắt tính năng này';

  @override
  String get remoteCopyHelp => 'Chọn khóa và sao chép thủ công.';

  @override
  String get remoteSaveSettingFailed =>
      'Không thể lưu cài đặt này. Hãy thử lại.';

  @override
  String get remoteReconnecting => 'Đang kết nối lại…';

  @override
  String remoteConnectionLost(String name) {
    return 'Đã mất kết nối tới $name. Trang này sẽ tự động khôi phục khi có kết nối trở lại.';
  }

  @override
  String get remoteConnectionLostUnnamed =>
      'Đã mất kết nối tới kiosk. Trang này sẽ tự động khôi phục khi có kết nối trở lại.';

  @override
  String get remoteReloadPage => 'Tải lại trang';

  @override
  String get remoteUpdated => 'Kiosk Satellite đã được cập nhật';

  @override
  String remoteUpdatedHelp(String version, String build, String seconds) {
    return 'Thiết bị hiện đang chạy phiên bản $version$build. Trang này thuộc về phiên bản trước và sẽ tải lại sau $seconds giây.';
  }

  @override
  String remoteBuild(String build) {
    return ' (bản dựng $build)';
  }

  @override
  String get remoteReloadNow => 'Tải lại ngay';

  @override
  String get remoteLogin => 'Đăng nhập';

  @override
  String get remoteInvalidPassword => 'Mật khẩu không hợp lệ';

  @override
  String get remoteLoginThrottled =>
      'Quá nhiều lần thử. Hãy đợi 5 phút rồi thử lại.';

  @override
  String get deviceScreenOffPermission =>
      'Tắt màn hình cần cấp quyền một lần. Máy tính bảng hiện đang hiển thị màn hình cấp quyền \"quản trị viên thiết bị\". Hãy phê duyệt tại đó rồi thử lại.';

  @override
  String get deviceAdminInactive =>
      'Quyền quản trị viên thiết bị chưa được kích hoạt.';

  @override
  String get deviceRestartOverlay =>
      'Khởi động lại cần quyền \"Hiển thị trên các ứng dụng khác\", nếu không ứng dụng sẽ không thể tự mở lại. Màn hình cấp quyền đang mở trên thiết bị; hãy cho phép tại đó rồi thử lại.';

  @override
  String get deviceRebootPermission =>
      'Khởi động lại thiết bị cần Kiosk Satellite được cấp quyền chủ sở hữu thiết bị hoặc đã cấp kết nối Shizuku.';

  @override
  String get deviceRestartAndroidOnly =>
      'Khởi động lại chỉ khả dụng trên Android.';

  @override
  String get deviceRestartShizukuRefused =>
      'Shizuku đã từ chối yêu cầu khởi động lại';

  @override
  String deviceRestartFailed(String error) {
    return 'Khởi động lại thất bại: $error';
  }

  @override
  String get overviewAttention => 'Cần chú ý';

  @override
  String get overviewUpdate => 'Cập nhật';

  @override
  String overviewInvitation(String name) {
    return '$name muốn dẫn đầu kiosk này';
  }

  @override
  String get overviewOutdatedOne =>
      '1 thiết bị theo dõi đang chạy bản phát hành khác';

  @override
  String overviewOutdatedMany(String count) {
    return '$count thiết bị theo dõi đang chạy bản phát hành khác';
  }

  @override
  String overviewSyncWaiting(String names, String version) {
    return '$names. Đồng bộ đang chờ phiên bản $version.';
  }

  @override
  String get overviewThisRelease => 'bản phát hành này';

  @override
  String get overviewUpdateAvailable => 'Có bản cập nhật mới';

  @override
  String overviewInstallHelp(String version) {
    return 'Kiosk Satellite $version đã sẵn sàng cài đặt. Việc cài đặt được xác nhận trên màn hình máy tính bảng.';
  }

  @override
  String overviewInstallSilentHelp(String version) {
    return 'Kiosk Satellite $version đã sẵn sàng cài đặt. Ứng dụng sẽ cài đặt mà không cần xác nhận trên thiết bị.';
  }

  @override
  String overviewInstallHeadlessHelp(String version) {
    return 'Kiosk Satellite $version đã sẵn sàng cài đặt. Thiết bị này không có màn hình để xác nhận, vì vậy hãy đặt Kiosk Satellite làm chủ sở hữu thiết bị, dùng Shizuku hoặc cài đặt qua adb.';
  }

  @override
  String get overviewHaSetup => 'Chưa thiết lập Home Assistant';

  @override
  String get overviewHaSetupHelp =>
      'Kết nối kiosk với Home Assistant để tải bảng điều khiển.';

  @override
  String get overviewSetUp => 'Thiết lập';

  @override
  String get overviewHaNotValidated => 'Chưa xác thực Home Assistant';

  @override
  String get overviewHaNotValidatedHelp =>
      'URL và mã thông báo chưa vượt qua kiểm tra kết nối trong lần chạy này. Kiosk sẽ thử lại sau mỗi 30 giây.';

  @override
  String get overviewOpenSetup => 'Mở thiết lập';

  @override
  String get overviewWakeStopped => 'Nhận diện từ đánh thức đã dừng';

  @override
  String get overviewWakeReleased => 'Bộ máy đã được giải phóng.';

  @override
  String get overviewOpenVoice => 'Mở Voice Satellite';

  @override
  String get overviewOpenService => 'Mở dịch vụ';

  @override
  String overviewPermissionMissing(String permission) {
    return 'Thiếu quyền: $permission';
  }

  @override
  String get overviewSystemUpdate => 'Có bản cập nhật hệ thống mới';

  @override
  String overviewPluginUpdate(String name) {
    return 'Có bản cập nhật cho $name';
  }

  @override
  String overviewPluginUpdateHelp(String version) {
    return 'Phiên bản $version đã sẵn sàng để xem xét và cài đặt.';
  }

  @override
  String overviewSystemImageUpdateHelp(String version) {
    return 'Phiên bản $version của bản dựng hệ thống đã sẵn sàng cài đặt. Thiết bị sẽ khởi động lại hai lần để cài đặt.';
  }

  @override
  String get overviewQuick => 'Điều khiển nhanh';

  @override
  String get overviewReload => 'Tải lại trang';

  @override
  String get overviewScreenOn => 'Bật màn hình';

  @override
  String get overviewScreenOff => 'Tắt màn hình';

  @override
  String get overviewSaverStart => 'Bắt đầu trình bảo vệ màn hình';

  @override
  String get overviewSaverStop => 'Tắt trình bảo vệ màn hình';

  @override
  String get overviewCameraShow => 'Hiển thị chế độ xem camera';

  @override
  String get overviewCameraHide => 'Đóng chế độ xem camera';

  @override
  String get overviewSaverPostpone => 'Hoãn trình bảo vệ màn hình';

  @override
  String get overviewDnd => 'Không làm phiền';

  @override
  String get overviewDndOn => 'Đang bật Không làm phiền';

  @override
  String get overviewSnapshot => 'Chụp ảnh nhanh';

  @override
  String get overviewCheckUpdates => 'Kiểm tra bản cập nhật';

  @override
  String get overviewRestartApp => 'Khởi động lại ứng dụng';

  @override
  String get overviewRestartDevice => 'Khởi động lại thiết bị';

  @override
  String get overviewExit => 'Thoát ứng dụng';

  @override
  String get overviewBrightness => 'Độ sáng';

  @override
  String get overviewVolume => 'Âm lượng chính';

  @override
  String get overviewBrightnessGrant =>
      'Độ sáng đang dùng cơ chế dự phòng ở cấp ứng dụng. Hãy cấp quyền \"Sửa đổi cài đặt hệ thống\" để thanh trượt điều khiển độ sáng thực tế của màn hình.';

  @override
  String get overviewRestartQuestion =>
      'Khởi động lại thiết bị này? Kiosk Satellite sẽ tự mở lại sau khi khởi động.';

  @override
  String get overviewRestart => 'Khởi động lại';

  @override
  String get overviewNoSnapshot => 'Không nhận được ảnh chụp nhanh nào.';

  @override
  String get overviewSnapshotTitle => 'Ảnh chụp nhanh camera';

  @override
  String get overviewUpdateCheckFailed =>
      'Kiểm tra cập nhật thất bại. Thiết bị có thể kết nối tới GitHub không?';

  @override
  String get overviewLatest => 'Bạn đang dùng phiên bản mới nhất.';

  @override
  String overviewVersionAvailable(String version) {
    return 'Đã có phiên bản $version';
  }

  @override
  String get overviewInstallAttention => 'Cài đặt từ mục Cần chú ý.';

  @override
  String get overviewNoViewsWithCameras =>
      'Chưa có chế độ xem camera nào có camera. Hãy thêm camera vào một chế độ xem trong mục Camera trước.';

  @override
  String get overviewShowViewFailed => 'Không thể hiển thị chế độ xem';

  @override
  String get overviewAppVersion => 'Phiên bản ứng dụng';

  @override
  String get overviewNotSetup => 'Chưa thiết lập';

  @override
  String get overviewNotValidated => 'Chưa xác thực';

  @override
  String get overviewCheckingFilter => 'Đang kiểm tra bộ lọc...';

  @override
  String get overviewValidated => 'Đã xác thực';

  @override
  String get overviewFilterUnavailable => 'Trạng thái bộ lọc không khả dụng';

  @override
  String get overviewUnfiltered => 'Cập nhật không lọc';

  @override
  String get overviewWatchingOne => 'Đang theo dõi 1 thực thể';

  @override
  String overviewWatchingMany(String count) {
    return 'Đang theo dõi $count thực thể';
  }

  @override
  String overviewFilterDisabled(String count) {
    return 'Đã tắt bộ lọc, chế độ xem sử dụng $count thực thể';
  }

  @override
  String get overviewWakeOff => 'Nhận diện từ đánh thức đang tắt';

  @override
  String overviewListeningFor(String words) {
    return 'Đang lắng nghe $words';
  }

  @override
  String get overviewListening => 'Đang lắng nghe';

  @override
  String get overviewNotListening => 'Không lắng nghe';

  @override
  String get overviewEntitiesProxy => 'Thực thể và proxy BT';

  @override
  String get overviewEntitiesOnly => 'Chỉ thực thể';

  @override
  String get overviewProxyOnly => 'Chỉ proxy BT';

  @override
  String get overviewWaitingHA => 'Đang chờ Home Assistant';

  @override
  String get overviewNotRunning => 'Không chạy';

  @override
  String get overviewRunningOne => 'Đang chạy - 1 tính năng';

  @override
  String overviewRunningMany(String count) {
    return 'Đang chạy - $count tính năng';
  }

  @override
  String overviewDownloading(String version) {
    return 'Đang tải xuống: $version';
  }

  @override
  String overviewNewVersion(String version) {
    return 'Phiên bản mới: $version';
  }

  @override
  String overviewCurrentVersion(String version) {
    return 'Đã cập nhật: $version';
  }

  @override
  String get overviewCurrent => 'Đã cập nhật';

  @override
  String overviewPluginAttribution(String name) {
    return 'Plugin $name';
  }

  @override
  String get overviewMuted => 'đã tắt tiếng';

  @override
  String get overviewBrowser => 'trình duyệt';

  @override
  String get overviewWakeWaiting =>
      'Đang chờ Voice Satellite. Bộ máy và từ đánh thức sẽ được tích hợp cấu hình sau khi thiết bị này mở bảng điều khiển.';

  @override
  String get overviewWakeDisabled =>
      'Nhận diện từ đánh thức đang tắt. Hãy bật lên để kế thừa mô hình từ Voice Satellite.';

  @override
  String get overviewMicBlocked =>
      'Micrô bị chặn. Android sẽ không hỏi lại, vì vậy hãy cho phép trong cài đặt ứng dụng rồi thử lại.';

  @override
  String get overviewMicDeclined =>
      'Micrô bị từ chối. Nhận diện từ đánh thức cần quyền này; hãy thử lại để được hỏi lại.';

  @override
  String get overviewMicLost =>
      'Micrô ngừng hoạt động. Hãy thử lại hoặc tải lại trang.';

  @override
  String get overviewModelsUnavailable =>
      'Không thể tải xuống mô hình từ Home Assistant. Hãy thử lại sau khi kết nối được khôi phục.';

  @override
  String get overviewCrashed =>
      'Trình phát hiện liên tục gặp sự cố trên thiết bị này nên đã bị dừng. Voice Satellite đang lắng nghe trên trình duyệt thay thế. Hãy thử lại hoặc khởi động lại ứng dụng.';

  @override
  String get overviewWakeFailed =>
      'Bộ máy từ đánh thức không thể khởi động. Hãy thử lại hoặc tải lại trang.';

  @override
  String overviewNativeUnavailable(String engine) {
    return 'Không có trình chạy gốc cho $engine. Voice Satellite tiếp tục dùng nhận diện trên trình duyệt.';
  }

  @override
  String get overviewNativeListening => 'Đang lắng nghe gốc';

  @override
  String get overviewSuspended => 'Sẵn sàng (tạm dừng trong phiên thoại)';

  @override
  String get overviewCpu => 'CPU';

  @override
  String get overviewMemory => 'RAM';

  @override
  String get overviewTemperature => 'Nhiệt độ';

  @override
  String overviewMemoryFree(String amount) {
    return 'Còn trống $amount GB';
  }

  @override
  String overviewMetricPercent(String value) {
    return '$value%';
  }

  @override
  String overviewMetricDegrees(String value) {
    return '$value°C';
  }

  @override
  String get overviewShowingCustomPages => 'Đang hiển thị trang tùy chỉnh';

  @override
  String get overviewHeadlessMode => 'Chế độ không màn hình';

  @override
  String get overviewConnecting => 'Đang kết nối';

  @override
  String get overviewNoScreenshot => 'Không có ảnh chụp màn hình';

  @override
  String get overviewStill => 'Ảnh tĩnh';

  @override
  String get overviewLive => 'Trực tiếp';

  @override
  String get overviewFullSize => 'Kích thước đầy đủ';

  @override
  String get overviewLiveInterval => 'Trực tiếp, mỗi 5 giây';

  @override
  String overviewTaken(String age) {
    return 'Đã chụp $age';
  }

  @override
  String overviewCameraViewNamed(String name) {
    return 'Chế độ xem camera: $name';
  }

  @override
  String get overviewCameraView => 'Chế độ xem camera';

  @override
  String get overviewScreenOffState => 'Màn hình đang tắt';

  @override
  String get overviewGoView => 'Đi tới chế độ xem';

  @override
  String get screensaverNoPhotos =>
      'Chưa chọn ảnh nào. Hãy chọn trong Cài đặt.';

  @override
  String get screensaverNoFolder =>
      'Chưa chọn thư mục nào. Hãy chọn trong Cài đặt.';

  @override
  String screensaverFolderEmpty(String folder) {
    return 'Không có ảnh hoặc video nào trong $folder';
  }

  @override
  String screensaverFolderUnreadable(String folder) {
    return 'Không thể đọc $folder. Đã cấp quyền truy cập đa phương tiện chưa?';
  }

  @override
  String get screensaverReadPhotosFailed => 'Không thể đọc ảnh.';

  @override
  String get screensaverImmichNotReady =>
      'Chưa kết nối Immich. Hãy xác thực trong Cài đặt.';

  @override
  String get screensaverNoMediaMatch =>
      'Không có nội dung đa phương tiện nào khớp với nguồn và bộ lọc.';

  @override
  String get screensaverNoMediaSource =>
      'Không có nội dung đa phương tiện trong nguồn đã chọn.';

  @override
  String get screensaverImmichUnreachable =>
      'Không thể kết nối tới máy chủ Immich.';

  @override
  String screensaverRetryNotice(String error) {
    return '$error Đang tự động thử lại.';
  }

  @override
  String get screensaverVideosTooLarge =>
      'Mọi video trong danh sách phát này đều quá lớn để thiết bị này phát.';

  @override
  String get screensaverUrlNotSet =>
      'Chưa đặt URL hình ảnh. Hãy thêm một URL trong Cài đặt.';

  @override
  String get screensaverUrlLoadFailed => 'Không thể tải hình ảnh.';

  @override
  String get settingKioskAllowAlarmsTitle => 'Báo thức';

  @override
  String get settingKioskAllowAlarmsDescription =>
      'Đặt và quản lý báo thức từ menu kiosk.';

  @override
  String get settingScreensaverClockAlarmTakeoverTitle =>
      'Cho phép báo thức hiển thị đè';

  @override
  String get settingScreensaverClockAlarmTakeoverDescription =>
      'Báo thức đang reo sẽ hiển thị trên trình bảo vệ màn hình này, theo phong cách của nó, thay vì trên màn hình riêng.';

  @override
  String get settingScreensaverWeatherAlarmTakeoverTitle =>
      'Cho phép báo thức hiển thị đè';

  @override
  String get settingScreensaverWeatherAlarmTakeoverDescription =>
      'Báo thức đang reo sẽ hiển thị trên trình bảo vệ màn hình này, theo phong cách của nó, thay vì trên màn hình riêng.';

  @override
  String get settingAlarmsVolumeTitle => 'Âm lượng báo thức';

  @override
  String get settingAlarmsVolumeDescription =>
      'Mức âm lượng chuông báo thức, tách biệt với âm lượng đa phương tiện.';

  @override
  String get settingAlarmsToneTitle => 'Âm báo thức';

  @override
  String get settingAlarmsToneDescription => 'Phát ở mức âm lượng báo thức.';

  @override
  String get settingAlarmsMusicTitle => 'Nhạc báo thức';

  @override
  String get settingAlarmsMusicDescription =>
      'Phát thay cho âm báo. Âm báo sẽ reo nếu không thể phát nhạc.';

  @override
  String get settingAlarmsSnoozeMinutesTitle => 'Thời gian báo lại';

  @override
  String get settingAlarmsSnoozeMinutesDescription =>
      'Thời gian Báo lại tạm tắt báo thức.';

  @override
  String get settingAlarmsSilenceAfterMinutesTitle => 'Tắt tiếng sau';

  @override
  String get settingAlarmsSilenceAfterMinutesDescription =>
      'Báo thức không có ai tắt sẽ tự im lặng sau khoảng thời gian này.';

  @override
  String get settingAlarmsSunriseMinutesTitle => 'Thời lượng bình minh';

  @override
  String get settingAlarmsSunriseMinutesDescription =>
      'Thời gian màn hình sáng dần trước khi báo thức bình minh reo.';

  @override
  String get settingAlarmsSkipMinutesTitle => 'Nút bỏ qua';

  @override
  String get settingAlarmsSkipMinutesDescription =>
      'Khoảng thời gian trước khi báo thức reo mà trình bảo vệ màn hình Đồng hồ và Thời tiết hiển thị nút bỏ qua.';

  @override
  String get alarmsOption5Minutes => '5 phút';

  @override
  String get alarmsOption10Minutes => '10 phút';

  @override
  String get alarmsOption15Minutes => '15 phút';

  @override
  String get alarmsOption20Minutes => '20 phút';

  @override
  String get alarmsOption25Minutes => '25 phút';

  @override
  String get alarmsOption30Minutes => '30 phút';

  @override
  String get alarmsOption60Minutes => '60 phút';

  @override
  String get alarmsOptionOff => 'Tắt';

  @override
  String get settingsMenuAlarms => 'Báo thức';

  @override
  String get settingsMenuAlarmsSummary =>
      'Đặt báo thức, âm báo, báo lại, bình minh';

  @override
  String get settingAlarmsEaseInTitle => 'Tăng dần âm lượng';

  @override
  String get settingAlarmsEaseInDescription =>
      'Bắt đầu nhỏ nhẹ và tăng dần đến mức âm lượng báo thức.';

  @override
  String get settingAlarmsEaseInSecondsTitle => 'Tăng dần trong';

  @override
  String get settingAlarmsEaseInSecondsDescription =>
      'Thời gian để báo thức đạt đến mức âm lượng tối đa.';

  @override
  String get settingAlarmsTtsEngineTitle =>
      'Bộ máy chuyển văn bản thành giọng nói';

  @override
  String get settingAlarmsTtsEngineDescription =>
      'Thực thể chuyển văn bản thành giọng nói của Home Assistant dùng để đọc báo thức.';

  @override
  String get settingAlarmsTtsLanguageTitle => 'Ngôn ngữ';

  @override
  String get settingAlarmsTtsLanguageDescription =>
      'Ngôn ngữ dùng để đọc báo thức.';

  @override
  String get settingAlarmsTtsVoiceTitle => 'Giọng đọc';

  @override
  String get settingAlarmsTtsVoiceDescription =>
      'Giọng đọc dùng để đọc báo thức.';

  @override
  String get settingLauncherEnabledTitle => 'Bật Trình khởi chạy ứng dụng';

  @override
  String get settingLauncherEnabledDescription =>
      'Mở danh sách các ứng dụng đã cài đặt được chọn từ kiosk.';

  @override
  String get settingLauncherAppsDescription =>
      'Các ứng dụng mà trình khởi chạy cung cấp.';

  @override
  String get settingLauncherAutoReturnTitle => 'Tự động quay lại';

  @override
  String get settingLauncherAutoReturnDescription =>
      'Quay lại kiosk sau khi ứng dụng khác không có thao tác chạm trong một khoảng thời gian.';

  @override
  String get settingLauncherAutoReturnSecondsTitle => 'Quay lại sau (giây)';

  @override
  String get settingLauncherAutoReturnSecondsDescription =>
      'Thời gian không chạm vào ứng dụng khác trước khi kiosk quay lại.';

  @override
  String get settingLauncherAutoReturnHoldTitle =>
      'Chờ trong khi phát đa phương tiện và gọi điện';

  @override
  String get settingLauncherAutoReturnHoldDescription =>
      'Không tự quay lại khi đang phát video, nhạc hoặc đang gọi điện.';

  @override
  String get launcherOverlayHeld =>
      'Kiosk Satellite có thể tự đưa mình trở lại nền trước và nhận biết thao tác chạm trong ứng dụng khác.';

  @override
  String get launcherOverlayMissing =>
      'Nếu không có quyền này, kiosk không thể tự quay lại và các thao tác chạm trong ứng dụng khác sẽ không được nhận biết.';

  @override
  String get launcherOverlayRemote =>
      'Nếu không có quyền này, kiosk không thể tự quay lại và các thao tác chạm trong ứng dụng khác sẽ không được nhận biết. Màn hình cấp quyền sẽ xuất hiện trên máy tính bảng.';

  @override
  String get launcherBatteryMissing =>
      'Android có thể tạm dừng ứng dụng chạy phía sau ứng dụng khác, và bộ đếm thời gian bị tạm dừng sẽ không bao giờ đưa kiosk quay lại.';

  @override
  String get launcherBatteryRemote =>
      'Android có thể tạm dừng ứng dụng chạy phía sau ứng dụng khác, và bộ đếm thời gian bị tạm dừng sẽ không bao giờ đưa kiosk quay lại. Hộp thoại cấp quyền sẽ xuất hiện trên máy tính bảng.';

  @override
  String get launcherNotificationAccessHeld =>
      'Kiosk sẽ không tự quay lại khi video hoặc nhạc đang phát trong ứng dụng khác.';

  @override
  String get launcherNotificationAccessMissing =>
      'Nếu không có quyền này, kiosk không thể biết khi nào video hoặc nhạc đang phát và vẫn sẽ tự quay lại.';

  @override
  String get launcherNotificationAccessRemote =>
      'Nếu không có quyền này, kiosk không thể biết khi nào video hoặc nhạc đang phát và vẫn sẽ tự quay lại. Màn hình cấp quyền sẽ xuất hiện trên máy tính bảng.';

  @override
  String get launcherPermissionsSearch =>
      'Các quyền mà tính năng Tự động quay lại dựa vào.';

  @override
  String get settingCalendarDefaultViewTitle => 'Chế độ xem mặc định';

  @override
  String get settingCalendarDefaultViewDescription =>
      'Chế độ xem hiển thị khi mở Lịch.';

  @override
  String get settingCalendarWeekStartTitle => 'Tuần bắt đầu vào';

  @override
  String get settingCalendarWeekStartAppLanguageDescription =>
      'Theo ngôn ngữ ứng dụng trừ khi được đặt riêng.';

  @override
  String get settingCalendarWeatherEntityTitle => 'Thời tiết';

  @override
  String get settingCalendarWeatherEntityDescription =>
      'Thêm dự báo thời tiết vào mỗi ngày.';

  @override
  String get settingCalendarAllowEditTitle => 'Cho phép thêm và sửa sự kiện';

  @override
  String get settingCalendarAllowEditDescription =>
      'Thêm nút Sự kiện mới và Sửa vào lịch.';

  @override
  String get settingCalendarAllowDeleteTitle => 'Cho phép xóa sự kiện';

  @override
  String get settingCalendarAllowDeleteDescription =>
      'Thêm nút Xóa vào mỗi sự kiện.';

  @override
  String get settingCalendarIdleCloseMinutesTitle => 'Đóng khi nhàn rỗi';

  @override
  String get settingIdleCloseCompassDescription =>
      'Quay lại bảng điều khiển sau khi không chạm trong khoảng thời gian này. Trong bố cục La bàn, tính năng Quay về trung tâm sẽ được áp dụng thay thế.';

  @override
  String get settingKioskAllowCalendarTitle => 'Lịch';

  @override
  String get settingKioskAllowCalendarDescription =>
      'Mở lịch gia đình từ menu kiosk.';

  @override
  String get calendarWeekStartLocale => 'Mặc định theo ngôn ngữ';

  @override
  String get calendarWeekStartSunday => 'Chủ Nhật';

  @override
  String get calendarWeekStartMonday => 'Thứ Hai';

  @override
  String get calendarWeekStartSaturday => 'Thứ Bảy';

  @override
  String get calendarIdleNever => 'Không bao giờ';

  @override
  String get calendarIdle1Minute => '1 phút';

  @override
  String get calendarIdle2Minutes => '2 phút';

  @override
  String get settingsMenuCalendar => 'Lịch';

  @override
  String get settingsMenuCalendarSummary => 'Lịch gia đình từ Home Assistant';

  @override
  String get fleetTheCalendarsHiddenWithTheirChips =>
      'các lịch bị ẩn cùng với thẻ của chúng';

  @override
  String get settingCalendarFaceFocusTitle =>
      'Tập trung vào người đang đứng trước kiosk';

  @override
  String get settingCalendarFaceFocusDescription =>
      'Đánh dấu vòng tròn quanh thẻ của người đang đứng trước kiosk, đưa cột của họ lên đầu trong chế độ xem Ngày và chọn lịch của họ cho sự kiện mới.';

  @override
  String get settingCameraEnabledTitle => 'Bật camera';

  @override
  String get settingCameraEnabledDescription =>
      'Việc sử dụng camera làm tăng tải CPU và nhiệt độ, có thể làm giảm tuổi thọ pin và thiết bị.';

  @override
  String get settingCameraDeviceTitle => 'Camera';

  @override
  String get settingCameraDeviceDescription => 'Chọn camera để sử dụng.';

  @override
  String get settingCameraRotationTitle => 'Xoay camera';

  @override
  String get settingCameraRotationDescription =>
      'Xoay hình ảnh camera nếu bị hiển thị ngang hoặc lộn ngược.';

  @override
  String get cameraRotationAutomatic => 'Tự động';

  @override
  String get cameraRotationClockwise => '90° theo chiều kim đồng hồ';

  @override
  String get cameraRotationUpsideDown => '180°';

  @override
  String get cameraRotationCounterclockwise => '90° ngược chiều kim đồng hồ';

  @override
  String get settingCameraSnapshotResolutionTitle =>
      'Độ phân giải ảnh chụp nhanh';

  @override
  String get settingCameraSnapshotResolutionDescription =>
      'Mức cao hơn cho hình ảnh sắc nét hơn nhưng tốn nhiều CPU và băng thông hơn.';

  @override
  String get settingCameraDisableDetectionSnapshotsTitle =>
      'Tắt chụp ảnh nhanh khi phát hiện';

  @override
  String get settingCameraDisableDetectionSnapshotsDescription =>
      'Ngăn tự động chụp ảnh nhanh khi có phát hiện. Tính năng phát hiện chuyển động, khuôn mặt, hiện diện và cử chỉ vẫn hoạt động. Yêu cầu thủ công và Chụp ảnh nhanh liên tục vẫn có thể chụp ảnh.';

  @override
  String get settingCameraSnapshotsTitle => 'Chụp ảnh nhanh liên tục';

  @override
  String get settingCameraSnapshotsDescription =>
      'Xuất bản ảnh chụp nhanh mới từ camera tới Home Assistant theo khoảng thời gian cố định.';

  @override
  String get settingCameraSnapshotIntervalTitle =>
      'Khoảng thời gian chụp ảnh nhanh';

  @override
  String get settingCameraSnapshotIntervalDescription =>
      'Số giây giữa các lần chụp ảnh nhanh.';

  @override
  String get cameraFront => 'Trước';

  @override
  String get cameraBack => 'Sau';

  @override
  String get cameraExternal => 'Gắn ngoài';

  @override
  String get cameraOnlyCamera => 'Camera duy nhất mà thiết bị này có.';

  @override
  String get cameraFlashlightHeading => 'Đèn pin';

  @override
  String get settingCameraFlashlightTitle => 'Bật đèn pin';

  @override
  String get settingCameraFlashlightDescription =>
      'Dùng đèn flash camera làm đèn chiếu sáng liên tục.';

  @override
  String get settingMotionSensorTitle => 'Cảm biến chuyển động';

  @override
  String get settingMotionSensorDescription =>
      'Hiển thị chuyển động dưới dạng cảm biến trong Home Assistant. CẢNH BÁO: Giữ camera chạy liên tục, ngay cả khi tắt màn hình.';

  @override
  String get settingMotionSensorOffDelayTitle => 'Xóa trạng thái sau';

  @override
  String get settingMotionSensorOffDelayDescription =>
      'Số giây không có chuyển động trước khi cảm biến báo không có chuyển động.';

  @override
  String get settingMotionFpsTitle => 'Tốc độ khung hình phát hiện chuyển động';

  @override
  String get settingMotionFpsDescription =>
      'Số khung hình mỗi giây mà camera kiểm tra chuyển động. Mức thấp hơn sẽ nhẹ cho CPU hơn; mức 2 là đủ để nhận biết có người tiến lại gần.';

  @override
  String get settingMotionStartDelayTitle => 'Độ trễ khởi động';

  @override
  String get settingMotionStartDelayDescription =>
      'Bỏ qua chuyển động trong khoảng thời gian này sau khi camera khởi động, dành cho các thiết bị có camera di chuyển vật lý khi mở.';

  @override
  String get settingMotionSensitivityTitle => 'Độ nhạy chuyển động';

  @override
  String get settingMotionSensitivityDescription =>
      'Mức cao hơn sẽ kích hoạt với các chuyển động nhỏ hơn. Mức 1 cần thay đổi lớn trên khung hình; mức 100 phản ứng với chuyển động nhỏ nhất.';

  @override
  String get cameraMotionPage => 'Cảm biến chuyển động';

  @override
  String get cameraMotionHint =>
      'Cảm biến chuyển động Home Assistant và các cài đặt phát hiện dùng chung';

  @override
  String get cameraNoCamera => 'Không phát hiện thấy camera';

  @override
  String get cameraNoCameraHelp =>
      'Thiết bị này không báo cáo có camera nào khả dụng.';

  @override
  String get cameraCameraPermission => 'Thiếu quyền camera';

  @override
  String get cameraCameraPermissionHelp =>
      'Nếu không có quyền này, không thể sử dụng camera. Hộp thoại cấp quyền sẽ xuất hiện trên màn hình máy tính bảng.';

  @override
  String get cameraGrantOnDevice => 'Cấp quyền trên thiết bị';

  @override
  String get cameraCameraBlocked =>
      'Đã bị chặn. Android sẽ không hỏi lại, vì vậy hãy cho phép trong cài đặt ứng dụng.';

  @override
  String get cameraCameraNeeded =>
      'Nếu không có quyền này, không thể sử dụng camera.';

  @override
  String get cameraAppSettings => 'Cài đặt ứng dụng';

  @override
  String get settingPersonSensorTitle => 'Bật cảm biến người';

  @override
  String get settingPersonSensorDescription =>
      'Hiển thị cảm biến người của thiết bị cho Home Assistant dưới dạng cảm biến hiện diện. Cần cấp quyền truy cập nhật ký bên dưới.';

  @override
  String get cameraPersonPage => 'Cảm biến người';

  @override
  String get cameraPersonHint =>
      'Cảm biến hiện diện Home Assistant từ cảm biến người của thiết bị';

  @override
  String get cameraLatest => 'Ảnh chụp nhanh mới nhất';

  @override
  String get cameraNoSnapshot => 'Chưa có ảnh chụp nhanh.';

  @override
  String get cameraImageAlt => 'Ảnh chụp nhanh camera mới nhất';

  @override
  String get cameraTakeSnapshot => 'Chụp ảnh nhanh';

  @override
  String get cameraSnapshotFailed => 'Chụp ảnh nhanh thất bại.';

  @override
  String cameraSnapshotError(String error) {
    return 'Chụp ảnh nhanh thất bại: $error';
  }

  @override
  String get cameraCameraDisabled => 'Camera đang bị tắt trong cài đặt Camera.';

  @override
  String get cameraSnapshotBusy => 'Đang thực hiện chụp ảnh nhanh.';

  @override
  String get cameraPermissionDenied => 'Chưa cấp quyền camera.';

  @override
  String get cameraDetectionDisabled =>
      'Tính năng chụp ảnh nhanh khi phát hiện đang tắt.';

  @override
  String get cameraNoImage => 'Camera không trả về hình ảnh nào.';

  @override
  String get cameraTimedOut => 'Camera không phản hồi kịp thời.';

  @override
  String get cameraBackground =>
      'Camera không khả dụng khi ứng dụng đang chạy nền.';

  @override
  String get cameraJustNow => 'vừa xong';

  @override
  String cameraSecondsAgo(String count) {
    return '$count giây trước';
  }

  @override
  String get cameraMinuteAgo => '1 phút trước';

  @override
  String cameraMinutesAgo(String count) {
    return '$count phút trước';
  }

  @override
  String get cameraHourAgo => '1 giờ trước';

  @override
  String cameraHoursAgo(String count) {
    return '$count giờ trước';
  }

  @override
  String get cameraDayAgo => '1 ngày trước';

  @override
  String cameraDaysAgo(String count) {
    return '$count ngày trước';
  }

  @override
  String get cameraStatusHeading => 'Trạng thái luồng';

  @override
  String get cameraClientsHeading => 'Máy khách đã kết nối';

  @override
  String get cameraUnavailable => 'Không khả dụng';

  @override
  String get cameraStopped => 'Đã dừng';

  @override
  String get cameraStreaming => 'Đang phát trực tuyến';

  @override
  String get cameraIdle => 'Nhàn rỗi';

  @override
  String get cameraConnected => 'Đã kết nối';

  @override
  String get cameraChecking => 'Đang kiểm tra...';

  @override
  String get cameraCheckingStatus => 'Đang kiểm tra trạng thái luồng...';

  @override
  String get cameraStatusUnavailable => 'Trạng thái luồng không khả dụng.';

  @override
  String get cameraListenerStopped => 'Trình lắng nghe đã dừng.';

  @override
  String cameraViewer(String count, String resolution) {
    return '$count trình xem đã kết nối. Video thực tế: $resolution.';
  }

  @override
  String cameraViewers(String count, String resolution) {
    return '$count trình xem đã kết nối. Video thực tế: $resolution.';
  }

  @override
  String get cameraReady =>
      'Sẵn sàng. Bộ mã hóa sẽ khởi động khi có trình xem kết nối.';

  @override
  String cameraFallback(String requested, String actual) {
    return 'Đã yêu cầu $requested, camera cung cấp $actual.';
  }

  @override
  String cameraAudioError(String error) {
    return 'Âm thanh: $error';
  }

  @override
  String get cameraAudioPaused =>
      'Âm thanh tạm dừng khi trình duyệt sử dụng micrô.';

  @override
  String get cameraAudioStreaming => 'Đang phát trực tuyến âm thanh micrô.';

  @override
  String get cameraAudioIdle => 'Âm thanh micrô nhàn rỗi.';

  @override
  String cameraDiscoveryError(String error) {
    return 'Khám phá ONVIF: $error';
  }

  @override
  String get cameraOnvifUrl => 'URL ONVIF';

  @override
  String get cameraStreamUrl => 'URL luồng';

  @override
  String get cameraWaitingAddress => 'Đang chờ địa chỉ mạng';

  @override
  String get cameraClientsUnavailable => 'Thông tin máy khách không khả dụng.';

  @override
  String get cameraNoClients => 'Không có máy khách nào kết nối.';

  @override
  String cameraClientDetails(String status, String transport, String port) {
    return '$status · $transport · Cổng $port';
  }

  @override
  String cameraConnectedFor(String duration) {
    return 'Đã kết nối trong $duration';
  }

  @override
  String cameraDurationSeconds(String seconds) {
    return '$seconds giây';
  }

  @override
  String cameraDurationMinutes(String minutes, String seconds) {
    return '$minutes phút $seconds giây';
  }

  @override
  String cameraDurationHours(String hours, String minutes) {
    return '$hours giờ $minutes phút';
  }

  @override
  String get cameraCredentialsMissing =>
      'Đặt tên người dùng và mật khẩu phát trực tuyến để bật xác thực.';

  @override
  String get cameraPortWaiting => 'Đang chờ cổng RTSP được giải phóng.';

  @override
  String get cameraListenerFailed =>
      'Không thể khởi động trình lắng nghe RTSP.';

  @override
  String get settingCameraRtspEnabledTitle => 'Bật phát trực tuyến camera';

  @override
  String get settingCameraRtspEnabledDescription =>
      'Chia sẻ video H.264 với các máy khách RTSP hoặc ONVIF. Quá trình mã hóa video chỉ chạy khi có trình xem kết nối. Ưu tiên mã hóa phần cứng và dự phòng bằng phần mềm khi cần. Sử dụng camera đã chọn trong cài đặt Camera.';

  @override
  String get settingCameraStreamingProtocolTitle => 'Giao thức phát trực tuyến';

  @override
  String get settingCameraStreamingProtocolDescription =>
      'ONVIF cho phép các máy khách tương thích khám phá camera và kết nối tới luồng của nó.';

  @override
  String get settingCameraRtspPortTitle => 'Cổng';

  @override
  String get settingCameraRtspPortDescription => 'Cổng máy chủ RTSP.';

  @override
  String get settingCameraOnvifPortTitle => 'Cổng';

  @override
  String get settingCameraOnvifPortDescription => 'Cổng máy chủ ONVIF.';

  @override
  String get settingCameraRtspResolutionTitle => 'Độ phân giải';

  @override
  String get settingCameraRtspResolutionDescription =>
      'Các kích thước phát trực tuyến được hỗ trợ cho camera và bộ mã hóa đã chọn. Video tuân theo hướng xoay của thiết bị.';

  @override
  String get settingCameraRtspAnalysisTitle =>
      'Phân tích chuyển động khi phát trực tuyến';

  @override
  String get settingCameraRtspAnalysisDescription =>
      'Giữ cho tính năng phát hiện chuyển động, phát hiện khuôn mặt và cử chỉ tay hoạt động khi có trình xem kết nối. Tắt tùy chọn này có thể cho phép dùng độ phân giải cao hơn. Khi đó ảnh chụp nhanh sẽ sử dụng khung hình video ở độ phân giải phát trực tuyến.';

  @override
  String get settingCameraRtspFpsTitle => 'Tốc độ khung hình';

  @override
  String get settingCameraRtspFpsDescription =>
      'Số khung hình video mục tiêu mỗi giây. Tính năng phát hiện chuyển động giữ tốc độ phân tích riêng. Tốc độ thực tế phụ thuộc vào camera.';

  @override
  String get settingCameraRtspBitrateTitle => 'Tốc độ bit';

  @override
  String get settingCameraRtspBitrateDescription =>
      'Tốc độ bit video mục tiêu. Mức cao hơn giúp cải thiện độ chi tiết và sử dụng nhiều băng thông mạng hơn.';

  @override
  String get settingCameraRtspAudioTitle => 'Bao gồm âm thanh micrô';

  @override
  String get settingCameraRtspAudioDescription =>
      'Bao gồm âm thanh micrô trong luồng camera. Dùng chung cài đặt micrô của bạn. CẢNH BÁO: Tăng mức sử dụng CPU.';

  @override
  String get settingCameraRtspAuthTitle => 'Yêu cầu xác thực';

  @override
  String get settingCameraRtspAuthDescription =>
      'Yêu cầu tên người dùng và mật khẩu để xem luồng. Xác thực không bật mã hóa.';

  @override
  String get settingCameraRtspUsernameTitle => 'Tên người dùng';

  @override
  String get settingCameraRtspUsernameDescription =>
      'Tên người dùng cho các máy khách phát trực tuyến.';

  @override
  String get settingCameraRtspPasswordTitle => 'Mật khẩu';

  @override
  String get settingCameraRtspPasswordDescription =>
      'Đặt mật khẩu để bắt đầu luồng có xác thực.';

  @override
  String get cameraStreamingPage => 'Phát trực tuyến RTSP & ONVIF';

  @override
  String get cameraStreamingHint =>
      'Chia sẻ camera thiết bị qua RTSP hoặc ONVIF';

  @override
  String get cameraPortError => 'Nhập số cổng nguyên từ 1024 đến 65535.';

  @override
  String get cameraUsernameError =>
      'Sử dụng từ 1 đến 64 ký tự không có dấu cách, dấu ngoặc kép, dấu hai chấm hoặc dấu gạch chéo ngược.';

  @override
  String get cameraNoSizes => 'Không có kích thước được hỗ trợ nào';

  @override
  String get cameraNoSizesHelp =>
      'Không có kích thước được hỗ trợ nào. Hãy kiểm tra kết nối camera.';

  @override
  String get cameraResolutionSupport => 'Hỗ trợ độ phân giải';

  @override
  String get cameraCheckingSizes =>
      'Đang kiểm tra hỗ trợ của camera và bộ mã hóa H.264...';

  @override
  String get cameraSupportedSizes =>
      'Chỉ liệt kê các kích thước được camera và bộ mã hóa H.264 hỗ trợ ở cài đặt phát trực tuyến hiện tại.';

  @override
  String cameraExtraSizes(String sizes) {
    return 'Tắt Phân tích chuyển động khi phát trực tuyến để sử dụng thêm $sizes.';
  }

  @override
  String get cameraAnalysisOff =>
      'Phát hiện chuyển động, phát hiện khuôn mặt và cử chỉ tay tạm dừng khi có trình xem kết nối. Ảnh chụp nhanh sử dụng khung hình video ở độ phân giải phát trực tuyến.';

  @override
  String cameraRejectedSizes(String sizes) {
    return 'Bộ mã hóa không thể sử dụng $sizes ở các cài đặt này.';
  }

  @override
  String cameraRejectedCount(String count) {
    return '$count kích thước camera bị loại trừ vì bộ mã hóa không thể sử dụng ở các cài đặt này.';
  }

  @override
  String get cameraCaptureRejected =>
      'Các kích thước camera khác không khả dụng trong thiết lập ghi hình hiện tại.';

  @override
  String get cameraMotionEventsHeading => 'Sự kiện chuyển động';

  @override
  String get settingCameraOnvifEventsTitle => 'Gửi sự kiện chuyển động';

  @override
  String get settingCameraOnvifEventsDescription =>
      'Thông báo cho các máy khách ONVIF như NVR khi phát hiện chuyển động.';

  @override
  String get settingCameraOnvifEventsSourceTitle => 'Nguồn chuyển động';

  @override
  String get settingCameraOnvifEventsSourceDescription =>
      'Cảm biến gửi sự kiện chuyển động.';

  @override
  String get cameraOnvifEventsSourceCamera => 'Cảm biến chuyển động camera';

  @override
  String get cameraOnvifEventsSourcePerson => 'Cảm biến người';

  @override
  String get cameraOnvifEventsSourceEntity => 'Cảm biến Home Assistant';

  @override
  String get cameraOnvifEventsMotionSensorOff =>
      'Cảm biến chuyển động camera đang tắt. Hãy bật trong Camera > Cảm biến chuyển động.';

  @override
  String get cameraOnvifEventsAnalysisOff =>
      'Phân tích chuyển động khi phát trực tuyến đang tắt, vì vậy camera không thể phát hiện chuyển động khi có trình xem kết nối.';

  @override
  String get cameraOnvifEventsPersonSensorOff =>
      'Cảm biến người đang tắt. Hãy bật trong Camera > Cảm biến người.';

  @override
  String get cameraOverlaysHeading => 'Lớp phủ';

  @override
  String get settingCameraRtspDateTimeTitle => 'Hiển thị ngày và giờ';

  @override
  String get settingCameraRtspDateTimeDescription =>
      'Hiển thị ngày và giờ của thiết bị ở góc trên bên trái video theo định dạng ngày và cài đặt 12/24 giờ của thiết bị.';

  @override
  String get settingCameraRtspDateTimeBackgroundTitle => 'Nền đen';

  @override
  String get settingCameraRtspDateTimeBackgroundDescription =>
      'Thêm nền đen phía sau ngày và giờ để dễ nhìn hơn.';

  @override
  String get settingCameraRtspTlsTitle => 'Mã hóa luồng';

  @override
  String get settingCameraRtspTlsDescription =>
      'Sử dụng TLS để mã hóa video và âm thanh. Yêu cầu trình xem tương thích.';

  @override
  String get cameraStreamsNameRequired => 'yêu cầu tên';

  @override
  String get cameraStreamsBaseUrlRequired =>
      'yêu cầu baseUrl HTTP hoặc HTTPS hợp lệ';

  @override
  String get cameraStreamsServerNotFound => 'không tìm thấy máy chủ';

  @override
  String get cameraStreamsInvalidStreamList =>
      'Go2RTC trả về danh sách luồng không hợp lệ';

  @override
  String get cameraStreamsKindRequired => 'kind phải là go2rtc, whep hoặc ha';

  @override
  String get cameraStreamsProtocolRequired =>
      'preferredProtocol phải là auto, webrtc, hls hoặc mjpeg';

  @override
  String get cameraStreamsServerRequired => 'yêu cầu serverId hợp lệ';

  @override
  String get cameraStreamsStreamRequired => 'yêu cầu streamName';

  @override
  String get cameraStreamsEntityRequired => 'yêu cầu một entityId camera.*';

  @override
  String get cameraStreamsSnapshotSourceInvalid =>
      'snapshotSource phải là auto, entity, url hoặc off';

  @override
  String get cameraStreamsSnapshotEntityRequired =>
      'yêu cầu một snapshotEntityId camera.*';

  @override
  String get cameraStreamsSnapshotUrlRequired =>
      'yêu cầu URL ảnh chụp nhanh hợp lệ';

  @override
  String get cameraStreamsWhepRequired => 'yêu cầu URL WHEP hợp lệ';

  @override
  String get cameraStreamsCameraNotFound => 'không tìm thấy camera';

  @override
  String get cameraStreamsListRequired => 'cameraIds phải là một danh sách';

  @override
  String get cameraStreamsViewCount =>
      'một chế độ xem phải chứa từ 1 đến 12 camera';

  @override
  String get cameraStreamsRepeatedCamera =>
      'một camera chỉ có thể xuất hiện một lần trong mỗi chế độ xem';

  @override
  String get cameraStreamsUnknownViewCamera =>
      'chế độ xem chứa camera không xác định';

  @override
  String get cameraStreamsUniqueViewName => 'tên chế độ xem phải là duy nhất';

  @override
  String get cameraStreamsGridRange => 'lưới phải từ 1 đến 12';

  @override
  String get cameraStreamsGridTooSmall => 'lưới nhỏ hơn số lượng camera';

  @override
  String get cameraStreamsViewNotFound => 'không tìm thấy chế độ xem';

  @override
  String get cameraStreamsDefaultViewDelete =>
      'không thể xóa chế độ xem mặc định; hãy làm trống nó thay thế';

  @override
  String get cameraStreamsViewEmpty => 'chế độ xem không có camera nào';

  @override
  String cameraStreamsHaReadFailed(String error) {
    return 'không thể đọc Home Assistant: $error';
  }

  @override
  String cameraStreamsConnectFailed(String server, String error) {
    return 'không thể kết nối tới $server: $error';
  }

  @override
  String get cameraStreamsHaUnavailable =>
      'Home Assistant chưa được cấu hình hoặc không thể kết nối';

  @override
  String cameraStreamsHttpError(String status) {
    return 'Go2RTC trả về HTTP $status';
  }

  @override
  String get cameraStreamsImportHa => 'Nhập camera từ Home Assistant';

  @override
  String get cameraStreamsImportHaHelp =>
      'Thêm mọi camera của Home Assistant đã kết nối, phát qua WebRTC, HLS hoặc MJPEG. Nhập lại sẽ hợp nhất các camera mới.';

  @override
  String get cameraStreamsImportFailed => 'Nhập thất bại';

  @override
  String get cameraStreamsImportComplete => 'Nhập hoàn tất';

  @override
  String cameraStreamsImportCounts(String added, String missing) {
    return 'Đã thêm $added, thiếu $missing.';
  }

  @override
  String get settingCameraAllowH265Title => 'Cho phép luồng H.265';

  @override
  String get settingCameraAllowH265Description =>
      'Phát nguyên bản các luồng camera H.265. Thiết bị không thể giải mã H.265 sẽ hiển thị hình ảnh trống thay thế.';

  @override
  String get settingCameraPreferHlsTitle => 'Ưu tiên HLS hơn WebRTC';

  @override
  String get settingCameraPreferHlsGo2RtcDescription =>
      'Phát trực tuyến camera Go2RTC và Home Assistant qua HLS trước, dành cho các thiết bị không thể phát WebRTC. Sẽ tăng độ trễ thêm vài giây.';

  @override
  String get settingCameraSnapshotWhileConnectingTitle =>
      'Hiển thị ảnh chụp nhanh khi đang kết nối';

  @override
  String get settingCameraSnapshotWhileConnectingDescription =>
      'Hiển thị ảnh tĩnh cho đến khi luồng trực tiếp bắt đầu.';

  @override
  String get settingCameraSingleAudioTitle => 'Phát âm thanh cho một camera';

  @override
  String get settingCameraSingleAudioDescription =>
      'Phát âm thanh của camera khi chỉ có một camera trên màn hình. Lưới nhiều camera sẽ giữ im lặng.';

  @override
  String get settingCameraPinchZoomTitle =>
      'Chụm ngón tay để thu phóng một camera';

  @override
  String get settingCameraPinchZoomDescription =>
      'Thu phóng hình ảnh bằng hai ngón tay khi chỉ có một camera trên màn hình. Kéo để di chuyển xung quanh, chạm hai lần để đặt lại.';

  @override
  String get settingCameraAutoDismissSecondsTitle => 'Tự động đóng sau';

  @override
  String get settingCameraAutoDismissCompassDescription =>
      'Đóng chế độ xem camera đang mở sau khoảng thời gian này. Nhập 0 để giữ mở. Trình bảo vệ màn hình camera không bị ảnh hưởng. Trong bố cục La bàn, tính năng Quay về trung tâm sẽ được áp dụng thay thế.';

  @override
  String get cameraStreamsPlayback => 'Phát lại';

  @override
  String get cameraStreamsOff => 'Tắt';

  @override
  String cameraStreamsSeconds(String seconds) {
    return '$seconds giây';
  }

  @override
  String get cameraStreamsGridHelp =>
      'Lưới nhiều camera chỉ hiển thị video. Đối với các thiết bị cấu hình thấp, hãy dùng luồng Go2RTC độ phân giải thấp hơn trong chế độ xem và tùy chọn đặt luồng toàn màn hình riêng.';

  @override
  String get cameraStreamsServers => 'Máy chủ Go2RTC';

  @override
  String get cameraStreamsImportStreams => 'Nhập luồng';

  @override
  String get cameraStreamsDeleteServer => 'Xóa máy chủ';

  @override
  String get cameraStreamsAddServer => 'Thêm máy chủ Go2RTC';

  @override
  String get cameraStreamsAddServerHelp =>
      'Kết nối tới máy chủ và nhập các luồng của máy chủ đó.';

  @override
  String get cameraStreamsEditServer => 'Sửa máy chủ';

  @override
  String get cameraStreamsName => 'Tên';

  @override
  String get cameraStreamsBaseUrl => 'URL cơ sở';

  @override
  String get cameraStreamsUsername => 'Tên người dùng (tùy chọn)';

  @override
  String get cameraStreamsNewPassword =>
      'Mật khẩu mới (để trống nếu giữ nguyên)';

  @override
  String get cameraStreamsPassword => 'Mật khẩu (tùy chọn)';

  @override
  String get cameraStreamsInvalidCertificate =>
      'Cho phép chứng chỉ TLS không hợp lệ';

  @override
  String get cameraStreamsSaveServerFailed => 'Không thể lưu máy chủ';

  @override
  String get cameraStreamsDeleteServerHelp =>
      'Các camera của máy chủ này sẽ bị xóa khỏi mọi chế độ xem.';

  @override
  String get cameraStreamsCameras => 'Camera';

  @override
  String get cameraStreamsNoCameras => 'Chưa cấu hình camera nào';

  @override
  String get cameraStreamsNoCamerasHelp =>
      'Nhập camera từ Home Assistant hoặc Go2RTC, hoặc thêm thủ công.';

  @override
  String get cameraStreamsDeleteCamera => 'Xóa camera';

  @override
  String get cameraStreamsAddManually => 'Thêm camera thủ công';

  @override
  String get cameraStreamsAddManuallyHelp =>
      'Dùng tên luồng Go2RTC, URL WHEP hoặc thực thể camera Home Assistant.';

  @override
  String get cameraStreamsUnknownCamera => 'Camera không xác định';

  @override
  String get cameraStreamsUnknownServer => 'Máy chủ không xác định';

  @override
  String get cameraStreamsMissing => ' (bị thiếu)';

  @override
  String get cameraStreamsAddCamera => 'Thêm camera';

  @override
  String get cameraStreamsEditCamera => 'Sửa camera';

  @override
  String get cameraStreamsType => 'Loại';

  @override
  String get cameraStreamsGo2RtcStream => 'Luồng Go2RTC';

  @override
  String get cameraStreamsDirectWhep => 'URL WHEP trực tiếp';

  @override
  String get cameraStreamsHaCamera => 'Camera Home Assistant';

  @override
  String get cameraStreamsEntity => 'Thực thể camera';

  @override
  String get cameraStreamsProtocol => 'Giao thức ưu tiên';

  @override
  String get cameraStreamsAuto => 'Tự động';

  @override
  String get cameraStreamsServer => 'Máy chủ';

  @override
  String get cameraStreamsStreamName => 'Tên luồng';

  @override
  String get cameraStreamsGo2RtcStreamName => 'Tên luồng Go2RTC';

  @override
  String get cameraStreamsFullscreen => 'Luồng toàn màn hình (tùy chọn)';

  @override
  String get cameraStreamsSnapshot => 'Ảnh chụp nhanh khi đang kết nối';

  @override
  String get cameraStreamsSnapshotOwn => 'Từ camera này';

  @override
  String get cameraStreamsSnapshotGo2Rtc => 'Từ Go2RTC';

  @override
  String get cameraStreamsSnapshotHaCamera => 'Từ camera Home Assistant';

  @override
  String get cameraStreamsSnapshotUrlSource => 'Từ URL';

  @override
  String get cameraStreamsSnapshotCamera => 'Camera chụp ảnh nhanh';

  @override
  String get cameraStreamsSnapshotUrl => 'URL ảnh chụp nhanh';

  @override
  String get cameraStreamsWhep => 'URL WHEP';

  @override
  String get cameraStreamsSaveCameraFailed => 'Không thể lưu camera';

  @override
  String get cameraStreamsDeleteCameraHelp =>
      'Camera này sẽ bị xóa khỏi mọi chế độ xem.';

  @override
  String get cameraStreamsLoadFailed => 'Không thể tải camera.';

  @override
  String get cameraStreamsDeleteUnused => 'Xóa camera không sử dụng';

  @override
  String get cameraStreamsDeleteUnusedConfirm =>
      'Xóa các camera không sử dụng?';

  @override
  String cameraStreamsOneUnusedCamera(String count) {
    return '$count camera không nằm trong chế độ xem nào.';
  }

  @override
  String cameraStreamsManyUnusedCameras(String count) {
    return '$count camera không nằm trong chế độ xem nào.';
  }

  @override
  String get cameraStreamsViews => 'Chế độ xem';

  @override
  String get cameraStreamsEmptyView => 'Chưa có camera nào';

  @override
  String get cameraStreamsNamesShown => 'Đang hiện tên';

  @override
  String get cameraStreamsNamesHidden => 'Đang ẩn tên';

  @override
  String get cameraStreamsShowView => 'Hiển thị chế độ xem';

  @override
  String get cameraStreamsDeleteView => 'Xóa chế độ xem';

  @override
  String get cameraStreamsCreateView => 'Tạo chế độ xem camera';

  @override
  String get cameraStreamsAddFirst => 'Hãy thêm camera trước.';

  @override
  String get cameraStreamsChooseCameras => 'Chọn và sắp xếp tối đa 12 camera.';

  @override
  String get cameraStreamsShowFailed => 'Không thể hiển thị chế độ xem';

  @override
  String get cameraStreamsShowFailedRemote => 'Không thể hiển thị chế độ xem';

  @override
  String get cameraStreamsEditView => 'Sửa chế độ xem';

  @override
  String get cameraStreamsViewId => 'ID chế độ xem';

  @override
  String get cameraStreamsShowNames => 'Hiển thị tên camera';

  @override
  String get cameraStreamsShowNamesHelp => 'Hiển thị nhãn trên mỗi camera.';

  @override
  String get cameraStreamsGrid => 'Lưới';

  @override
  String cameraStreamsOneCamera(String count) {
    return '$count Camera';
  }

  @override
  String cameraStreamsManyCameras(String count) {
    return '$count Camera';
  }

  @override
  String get cameraStreamsInView => 'Trong chế độ xem này';

  @override
  String get cameraStreamsAvailable => 'Khả dụng';

  @override
  String cameraStreamsPosition(String position) {
    return 'Vị trí $position';
  }

  @override
  String get cameraStreamsMissingGo2Rtc => 'Bị thiếu trên Go2RTC';

  @override
  String get cameraStreamsSaveViewFailed => 'Không thể lưu chế độ xem';

  @override
  String cameraStreamsDeleteNamed(String name) {
    return 'Xóa $name?';
  }

  @override
  String get cameraStreamsCannotUndo => 'Không thể hoàn tác thao tác này.';

  @override
  String get cameraStreamsShow => 'Hiển thị';

  @override
  String get cameraStreamsStop => 'Dừng';

  @override
  String get settingAnalyticsBasicTitle => 'Phân tích cơ bản';

  @override
  String get settingAnalyticsBasicDescription =>
      'Thông tin về thiết bị của bạn, chẳng hạn như kiểu máy, phiên bản Android, phiên bản ứng dụng, kích thước màn hình và ngôn ngữ.';

  @override
  String get settingAnalyticsUsageTitle => 'Mức sử dụng';

  @override
  String get settingAnalyticsUsageDescription =>
      'Chi tiết về các tính năng bạn sử dụng với Kiosk Satellite.';

  @override
  String get settingAnalyticsDiagnosticsTitle => 'Chẩn đoán';

  @override
  String get settingAnalyticsDiagnosticsDescription =>
      'Chia sẻ báo cáo sự cố khi xảy ra lỗi không mong muốn.';

  @override
  String get deviceAnalyticsPage => 'Phân tích Kiosk Satellite';

  @override
  String get deviceAnalyticsIntro =>
      'Chia sẻ thông tin ẩn danh từ bản cài đặt của bạn để giúp cải thiện Kiosk Satellite và định hướng các thiết bị, tính năng cần được chú trọng.';

  @override
  String get deviceAnalyticsLearn =>
      'Tìm hiểu cách chúng tôi xử lý dữ liệu của bạn';

  @override
  String get deviceAnalyticsLearnHelp =>
      'Những gì Phân tích Kiosk Satellite gửi và những gì không bao giờ gửi.';

  @override
  String get deviceExportConfig => 'Xuất cấu hình';

  @override
  String get deviceExportConfigDashboardsHelp =>
      'Lưu mọi cài đặt, bộ nhớ cục bộ của trang và các bảng điều khiển gốc vào một tập tin.';

  @override
  String get deviceExportConfigDashboardsRemoteHelp =>
      'Tải xuống mọi cài đặt, bộ nhớ cục bộ của trang và các bảng điều khiển gốc.';

  @override
  String get deviceImportConfig => 'Nhập cấu hình';

  @override
  String get deviceImportConfigHelp =>
      'Thay thế cài đặt của thiết bị này từ một tập tin đã xuất.';

  @override
  String get deviceExportFailed => 'Xuất thất bại';

  @override
  String get deviceExported => 'Đã xuất cấu hình';

  @override
  String get deviceImportFailed => 'Nhập thất bại';

  @override
  String get deviceInvalidJson => 'Tập tin đó không phải là JSON hợp lệ.';

  @override
  String get deviceImportComplete => 'Nhập hoàn tất';

  @override
  String deviceAppliedSettings(String count) {
    return 'Đã áp dụng $count cài đặt.';
  }

  @override
  String deviceAppliedReload(String count) {
    return 'Đã áp dụng $count cài đặt. Trang có thể tải lại.';
  }

  @override
  String get deviceReplaceOriginal => 'Thay thế thiết bị gốc';

  @override
  String get deviceReplaceQuestion =>
      'Thay thế cài đặt của thiết bị này bằng cài đặt từ tập tin? Trang có thể tải lại.';

  @override
  String get deviceNewDevice => 'Thiết lập như thiết bị mới';

  @override
  String get deviceReplaceIdentity =>
      'Giữ nguyên tên và danh tính ESPHome của bản sao lưu; thiết bị gốc phải duy trì trạng thái ngoại tuyến.';

  @override
  String get deviceNewIdentity =>
      'Gán tên và danh tính ESPHome riêng để cả hai thiết bị đều tách biệt.';

  @override
  String get deviceRestoreStorage => 'Khôi phục bộ nhớ cục bộ của Webview';

  @override
  String get deviceRestoreStorageHelp =>
      'Bao gồm phiên đăng nhập Home Assistant và lựa chọn assist_satellite của Voice Satellite - hai thiết bị không được dùng chung một satellite.';

  @override
  String get deviceImportDashboards => 'Nhập bảng điều khiển gốc';

  @override
  String get deviceImportDashboardsWarning =>
      'Thay thế các bảng điều khiển có cùng ID trên kiosk này. Nếu kiosk này thuộc một đội thiết bị dùng chung bảng điều khiển gốc, các bảng điều khiển sẽ được lưu trên thiết bị dẫn đầu và thay thế bảng điều khiển của thiết bị đó trên mọi kiosk trong đội thiết bị.';

  @override
  String get deviceDownload => 'Tải xuống';

  @override
  String get deviceChooseFile => 'Chọn tập tin…';

  @override
  String get deviceImportFailedSentence => 'Nhập thất bại.';

  @override
  String deviceReplaceNamed(String name) {
    return 'Thay thế \"$name\"';
  }

  @override
  String get settingDeviceNameTitle => 'Tên thiết bị';

  @override
  String get settingDeviceNameDescription =>
      'Tên thân thiện hiển thị trong quản trị từ xa và dùng làm tên thiết bị xuất bản tới Home Assistant.';

  @override
  String get settingDeviceHostnameTitle => 'Tên mDNS';

  @override
  String get settingDeviceHostnameDescription =>
      'Truy cập trang quản trị từ xa bằng tên này và cổng đã cấu hình trên mạng cục bộ. Xóa trống để lấy lại tên thiết bị.';

  @override
  String get settingDisableImpellerTitle => 'Trình kết xuất cũ';

  @override
  String get settingDisableImpellerDescription =>
      'Sử dụng trình kết xuất Skia cũ hơn, dành cho các GPU cũ gặp sự cố khi khởi động. Tự động bật sau hai lần gặp sự cố như vậy; có hiệu lực ở lần khởi động ứng dụng tiếp theo.';

  @override
  String get settingLegacyWebViewTitle => 'Trình kết xuất WebView cũ';

  @override
  String get settingLegacyWebViewDescription =>
      'Vẽ bảng điều khiển vào một kết cấu (texture), dành cho các GPU cũ gặp sự cố khi hiển thị. Tự động bật khi thiết bị cần; có hiệu lực ở lần khởi động ứng dụng tiếp theo.';

  @override
  String get deviceHostnamePlaceholder => 'Đặt theo tên thiết bị';

  @override
  String get deviceConfiguration => 'Cấu hình';

  @override
  String get devicePermissionsManager => 'Trình quản lý quyền';

  @override
  String get deviceOptions => 'Tùy chọn';

  @override
  String get deviceStatus => 'Trạng thái';

  @override
  String get deviceConnection => 'Kết nối';

  @override
  String get devicePermissions => 'Quyền';

  @override
  String get deviceHelp => 'Trợ giúp';

  @override
  String get deviceAccess => 'Truy cập';

  @override
  String get deviceReading => 'Đang đọc…';

  @override
  String get deviceChecking => 'Đang kiểm tra...';

  @override
  String get deviceUnavailable => 'Trạng thái không khả dụng.';

  @override
  String get deviceGrantOnDevice => 'Cấp quyền trên thiết bị';

  @override
  String get deviceAppSettings => 'Cài đặt ứng dụng';

  @override
  String get deviceCopyCommand => 'Sao chép lệnh';

  @override
  String get deviceOpenGuide => 'Mở hướng dẫn';

  @override
  String get deviceNotSet => 'Chưa đặt';

  @override
  String get deviceGranted => 'Đã cấp quyền';

  @override
  String get deviceNotGranted => 'Chưa cấp quyền';

  @override
  String get deviceMissing => 'Thiếu';

  @override
  String get deviceNotOffered => 'Không hỗ trợ';

  @override
  String get deviceOn => 'bật';

  @override
  String get deviceOff => 'tắt';

  @override
  String get deviceServiceHint =>
      'Trạng thái, cơ chế duy trì hoạt động, các quyền bắt buộc';

  @override
  String get deviceRemoteHintActual =>
      'Quản lý kiosk này từ trình duyệt trên mạng của bạn';

  @override
  String get deviceUpdatesHint => 'Nơi ứng dụng tìm kiếm các bản phát hành mới';

  @override
  String get deviceShizukuHint => 'Kết nối, quyền Android và thiết lập';

  @override
  String get deviceHelperHint =>
      'Trạng thái cập nhật âm thầm, thiết lập ADB và hướng dẫn';

  @override
  String get deviceAnalyticsHint =>
      'Chia sẻ thông tin ẩn danh để giúp cải thiện Kiosk Satellite';

  @override
  String get deviceHardwareHint =>
      'Kiểu máy, phiên bản Android, địa chỉ, bộ nhớ, thời gian hoạt động';

  @override
  String get deviceHaHint => 'Kết nối, phiên bản và nội dung kiosk hiển thị';

  @override
  String get deviceWebViewHint =>
      'Phiên bản bộ máy, trình kết xuất và tác nhân người dùng';

  @override
  String get devicePasswordSet => '•••••• (đã đặt)';

  @override
  String get deviceSaveFailed => 'Không thể lưu cài đặt này. Hãy thử lại.';

  @override
  String get deviceOpenSettingsDevice => 'Mở cài đặt trên thiết bị';

  @override
  String get deviceHardwareButtons => 'Nút cứng';

  @override
  String get deviceHardwareButtonsHeld =>
      'Các nút trên thiết bị có thể điều khiển cử chỉ và Voice Satellite.';

  @override
  String get deviceHardwareButtonsMissing =>
      'Các nút trên thiết bị sẽ không hoạt động cho đến khi dịch vụ nút bấm được bật.';

  @override
  String get deviceHeadlessAdbMicrophone =>
      'Thiết bị này không có màn hình. Hãy cấp quyền qua adb: adb shell pm grant me.jxl.kiosk_satellite android.permission.RECORD_AUDIO';

  @override
  String get deviceHeadlessAdbNotifications =>
      'Thiết bị này không có màn hình. Hãy cấp quyền qua adb: adb shell pm grant me.jxl.kiosk_satellite android.permission.POST_NOTIFICATIONS';

  @override
  String get deviceHeadlessAdbLocation =>
      'Thiết bị này không có màn hình. Hãy cấp quyền qua adb: adb shell pm grant me.jxl.kiosk_satellite android.permission.ACCESS_FINE_LOCATION';

  @override
  String get deviceHeadlessAdbBluetooth =>
      'Thiết bị này không có màn hình. Hãy cấp quyền qua adb: adb shell pm grant me.jxl.kiosk_satellite android.permission.BLUETOOTH_SCAN, sau đó làm tương tự cho BLUETOOTH_CONNECT';

  @override
  String get deviceHeadlessAdbBattery =>
      'Thiết bị này không có màn hình. Hãy cấp quyền qua adb: adb shell dumpsys deviceidle whitelist +me.jxl.kiosk_satellite';

  @override
  String get deviceHeadlessAdbStorage =>
      'Thiết bị này không có màn hình. Hãy cấp quyền qua adb: adb shell pm grant me.jxl.kiosk_satellite android.permission.READ_EXTERNAL_STORAGE, sau đó làm tương tự cho WRITE_EXTERNAL_STORAGE';

  @override
  String get deviceHeadlessAdbButtons =>
      'Thiết bị này không có màn hình. Hãy bật qua adb: adb shell settings put secure enabled_accessibility_services me.jxl.kiosk_satellite/.HeadlessKeyService, sau đó chạy adb shell settings put secure accessibility_enabled 1';

  @override
  String get deviceHeadlessAdbButtonsRestart =>
      'Dịch vụ nút bấm đã được bật nhưng chưa khởi chạy. Hãy khởi động lại thiết bị để bắt đầu: adb reboot';

  @override
  String get deviceHardwarePage => 'Phần cứng';

  @override
  String get deviceWebViewPage => 'WebView';

  @override
  String get deviceModel => 'Kiểu thiết bị';

  @override
  String get deviceAndroidVersion => 'Phiên bản Android';

  @override
  String get deviceAndroidBuild => 'Bản dựng Android';

  @override
  String get deviceIpv4 => 'Địa chỉ IPv4';

  @override
  String get deviceIpv6 => 'Địa chỉ IPv6';

  @override
  String get deviceAppUptime => 'Thời gian hoạt động ứng dụng';

  @override
  String get deviceNetworkUptime => 'Thời gian hoạt động mạng';

  @override
  String get deviceCpuUsage => 'Mức sử dụng CPU';

  @override
  String get deviceCpuClock => 'Xung nhịp CPU';

  @override
  String get deviceCpuTemp => 'Nhiệt độ CPU';

  @override
  String get deviceBatteryLevel => 'Mức pin';

  @override
  String get deviceBatteryTemp => 'Nhiệt độ pin';

  @override
  String get deviceScreenBrightness => 'Độ sáng màn hình';

  @override
  String get deviceScreenStatus => 'Trạng thái màn hình';

  @override
  String get deviceScreenSize => 'Kích thước màn hình';

  @override
  String get deviceRam => 'RAM (trống/tổng)';

  @override
  String get deviceStorage => 'Bộ nhớ trong (trống/tổng)';

  @override
  String get deviceHaUrl => 'URL Home Assistant';

  @override
  String get deviceWakeDetection => 'Nhận diện từ đánh thức';

  @override
  String get deviceWakeStatus => 'Trạng thái từ đánh thức';

  @override
  String get deviceEngine => 'Bộ máy';

  @override
  String get deviceWakeWords => 'Từ đánh thức';

  @override
  String get deviceStopWord => 'Từ dừng';

  @override
  String get deviceMotionDetection => 'Phát hiện chuyển động';

  @override
  String get deviceFaceDetection => 'Phát hiện khuôn mặt';

  @override
  String get deviceProvider => 'Nhà cung cấp';

  @override
  String get deviceVersion => 'Phiên bản';

  @override
  String get deviceUserAgent => 'Tác nhân người dùng';

  @override
  String get devicePlugged => 'đang cắm sạc';

  @override
  String get deviceLowMemory => 'thấp';

  @override
  String get deviceRequiredPermissions => 'Các quyền hệ thống bắt buộc';

  @override
  String get devicePermissionIntro =>
      'Quyền được cấp trực tiếp trên thiết bị này, vì vậy mỗi nút sẽ mở hộp thoại hoặc màn hình cài đặt Android tại đây. Một số hãng có thêm trình quản lý pin hoặc tự khởi động riêng mà Android không thể báo cáo.';

  @override
  String get devicePermissionIntroRemote =>
      'Quyền được cấp trên thiết bị, vì vậy mỗi nút sẽ mở hộp thoại hoặc màn hình cài đặt Android ở đó. Một số hãng có thêm trình quản lý pin hoặc tự khởi động riêng mà Android không thể báo cáo.';

  @override
  String get deviceMicrophone => 'Micrô';

  @override
  String get deviceMicrophoneHeld =>
      'Cho phép sử dụng micrô để nhận diện từ đánh thức, chuyển giọng nói thành văn bản và gọi liên lạc nội bộ.';

  @override
  String get deviceBattery => 'Pin không hạn chế';

  @override
  String get deviceBatteryHeld =>
      'Cho phép tiến trình chạy nền mà không bị tạm dừng hoặc tắt.';

  @override
  String get deviceCamera => 'Camera';

  @override
  String get deviceCameraHeld =>
      'Tính năng phát hiện chuyển động và chụp ảnh nhanh có thể sử dụng camera.';

  @override
  String get deviceBluetooth => 'Thiết bị ở gần';

  @override
  String get deviceBluetoothHeld =>
      'Proxy Bluetooth có thể quét tìm các thiết bị ở gần.';

  @override
  String get deviceNotifications => 'Thông báo';

  @override
  String get deviceNotificationsHeld =>
      'Cho phép hiển thị thông báo liên tục của Dịch vụ Kiosk Satellite, cho biết các tính năng đang được duy trì hoạt động.';

  @override
  String get deviceOverlay => 'Hiển thị trên các ứng dụng khác';

  @override
  String get deviceOverlayHeld =>
      'Kiosk Satellite có thể tự đưa mình trở lại nền trước.';

  @override
  String get deviceWriteSettings => 'Sửa đổi cài đặt hệ thống';

  @override
  String get deviceWriteSettingsHeld =>
      'Thay đổi độ sáng sẽ điều chỉnh độ sáng thực tế của màn hình.';

  @override
  String get deviceUiGuard => 'Bảo vệ giao diện hệ thống';

  @override
  String get deviceUiGuardHeld =>
      'Tự động đóng ngăn thông báo và màn hình ứng dụng gần đây khi màn hình đang được bảo vệ.';

  @override
  String get deviceDeviceAdmin => 'Quản trị viên thiết bị';

  @override
  String get deviceDeviceAdminHeld => 'Cho phép ứng dụng tắt nguồn màn hình.';

  @override
  String get deviceAllFiles => 'Truy cập tất cả tập tin';

  @override
  String get deviceAllFilesHeld =>
      'Trình quản lý tập tin có thể duyệt bộ nhớ dùng chung.';

  @override
  String get deviceUsageAccess => 'Quyền truy cập mức sử dụng';

  @override
  String get deviceUsageAccessHeld =>
      'Cảm biến ứng dụng nền trước có thể xác định tên ứng dụng đang hiển thị trên màn hình.';

  @override
  String get deviceLocation => 'Vị trí';

  @override
  String get deviceLocationHeld =>
      'Các trang web, tính năng quét Bluetooth và cảm biến vị trí có thể sử dụng vị trí của thiết bị.';

  @override
  String get deviceMicBlocked =>
      'Đã bị chặn. Android sẽ không hỏi lại, vì vậy hãy cho phép trong cài đặt ứng dụng.';

  @override
  String get deviceMicMissing =>
      'Nhận diện từ đánh thức đang bật nhưng không có gì đang lắng nghe.';

  @override
  String get deviceMicIdle =>
      'Cần thiết cho nhận diện từ đánh thức, liên lạc nội bộ và các trang yêu cầu micrô.';

  @override
  String get deviceBatteryMissing =>
      'Android có thể tạm dừng ứng dụng khi tắt màn hình, làm ngắt kết nối Home Assistant và các thực thể ESPHome.';

  @override
  String get deviceCameraMissing => 'Camera đã được bật nhưng không thể mở.';

  @override
  String get deviceCameraIdle =>
      'Cần thiết cho phát hiện chuyển động, ảnh chụp nhanh camera và các trang yêu cầu camera.';

  @override
  String get deviceBluetoothMissing =>
      'Proxy Bluetooth đã được bật nhưng không thể quét.';

  @override
  String get deviceBluetoothLocation => 'Quét Bluetooth cần quyền Vị trí.';

  @override
  String get deviceBluetoothLocationOff =>
      'Vị trí đang tắt trong cài đặt thiết bị nên tính năng quét Bluetooth không tìm thấy gì.';

  @override
  String get deviceBluetoothIdle =>
      'Cần thiết để proxy Bluetooth quét tìm thiết bị.';

  @override
  String get deviceNotificationMissing =>
      'Cần thiết để hiển thị thông báo liên tục của Dịch vụ Kiosk Satellite.';

  @override
  String get deviceOverlayMissing =>
      'Nếu không có quyền này, ứng dụng không thể tự mở lại sau sự cố, cập nhật hoặc khi nghe thấy từ đánh thức phía sau ứng dụng khác.';

  @override
  String get deviceOverlayIdle =>
      'Cho phép ứng dụng tự đưa mình lên phía trước và lớp chắn khóa chặt che phủ toàn bộ màn hình.';

  @override
  String get deviceBrightnessMissing =>
      'Độ sáng chỉ làm mờ cửa sổ ứng dụng, vì vậy tấm nền màn hình và Home Assistant không nhận thấy thay đổi.';

  @override
  String get deviceBrightnessIdle =>
      'Cần thiết để đặt độ sáng thực tế của màn hình thay vì chỉ làm mờ cửa sổ ứng dụng.';

  @override
  String get deviceGuardMissing =>
      'Ngăn thông báo và ứng dụng gần đây vẫn có thể mở được. Hãy bật Kiosk Satellite trong mục Trợ năng.';

  @override
  String get deviceGuardIdle =>
      'Đóng ngăn thông báo và ứng dụng gần đây khi chế độ kiosk đang bảo vệ màn hình.';

  @override
  String get deviceAdminIdle =>
      'Cho phép tính năng Tắt màn hình tắt nguồn tấm nền thay vì chỉ hiển thị màu đen.';

  @override
  String get deviceFilesIdle =>
      'Cho phép Trình quản lý tập tin duyệt bộ nhớ dùng chung thay vì chỉ thư mục ứng dụng.';

  @override
  String get deviceUsageIdle =>
      'Cho phép cảm biến ứng dụng nền trước nhận diện tên các ứng dụng khác ngoài Kiosk Satellite.';

  @override
  String get deviceLocationMissing =>
      'Android sẽ không trả về kết quả quét Bluetooth nếu thiếu quyền Vị trí, và các cảm biến vị trí không thể đọc bộ thu GPS.';

  @override
  String get deviceLocationIdle =>
      'Được sử dụng bởi các trang yêu cầu vị trí của bạn, tính năng quét Bluetooth và các cảm biến vị trí ESPHome.';

  @override
  String get deviceServiceOverlayMissing =>
      'Nếu không có quyền này, dịch vụ không thể khởi chạy lại kiosk sau khi gặp sự cố hoặc bị đóng từ màn hình ứng dụng gần đây.';

  @override
  String get deviceServiceOverlayIdle =>
      'Cần thiết để khởi chạy lại kiosk sau sự cố.';

  @override
  String get deviceListeningMissing =>
      'Tính năng lắng nghe nền đang bật nhưng không có gì đang lắng nghe.';

  @override
  String get deviceListeningIdle => 'Cần thiết cho tính năng lắng nghe nền.';

  @override
  String get deviceMotionIdle =>
      'Cần thiết cho tính năng phát hiện chuyển động.';

  @override
  String get deviceBatteryAdb =>
      'Thiết bị này không có màn hình cài đặt cho quyền này. Hãy cấp qua adb: adb shell dumpsys deviceidle whitelist +me.jxl.kiosk_satellite';

  @override
  String get deviceOverlayAdb =>
      'Thiết bị này không có màn hình cài đặt cho quyền này. Hãy cấp qua adb: adb shell appops set me.jxl.kiosk_satellite SYSTEM_ALERT_WINDOW allow';

  @override
  String get deviceNotificationAccess => 'Quyền truy cập thông báo';

  @override
  String get deviceNotificationAccessHeld =>
      'Đang phát có thể theo dõi các ứng dụng đang phát nhạc trên thiết bị này.';

  @override
  String get deviceNotificationAccessMissing =>
      'Nếu không có quyền này, Android không liệt kê các phiên đa phương tiện nên Đang phát không thể theo dõi các ứng dụng đang phát trên thiết bị này.';

  @override
  String get deviceNotificationAccessIdle =>
      'Cho phép Đang phát theo dõi các ứng dụng đang phát nhạc trên thiết bị này.';

  @override
  String get settingRemoteEnabledTitle => 'Quản lý từ xa';

  @override
  String get settingRemoteEnabledDescription =>
      'Chạy máy chủ web quản trị tích hợp.';

  @override
  String get settingRemotePortTitle => 'Cổng máy chủ';

  @override
  String get settingRemotePortDescription =>
      'Cổng cho giao diện quản trị từ xa.';

  @override
  String get settingRemotePasswordTitle => 'Mật khẩu quản trị';

  @override
  String get settingRemotePasswordDescription =>
      'Bắt buộc để đăng nhập vào giao diện từ xa.';

  @override
  String get settingRemoteFleetDiscoveryTitle => 'Tìm kiosk khác';

  @override
  String get settingRemoteFleetDiscoveryDescription =>
      'Thông báo thiết bị này trên mạng và liệt kê các kiosk khác trong trang quản trị từ xa để chuyển đổi qua lại.';

  @override
  String get settingRemoteAdminUrlTitle => 'URL quản trị';

  @override
  String get settingRemoteAdminUrlDescription =>
      'Địa chỉ mà các kiosk khác mở trong Chuyển đổi kiosk để truy cập thiết bị này, chẳng hạn như tên reverse proxy. Để trống nếu dùng địa chỉ mạng.';

  @override
  String get deviceAdminUrlInvalid =>
      'Nhập địa chỉ hợp lệ, ví dụ https://kiosk.example.com';

  @override
  String get deviceAdminUrlPath =>
      'Chỉ nhập địa chỉ, không kèm đường dẫn. Ví dụ: https://kiosk.example.com';

  @override
  String get deviceRemotePage => 'Quản trị từ xa';

  @override
  String get deviceAdminAddress => 'Địa chỉ quản trị';

  @override
  String get deviceAdminAddressHelp =>
      'Mở địa chỉ này trong trình duyệt trên máy tính của bạn.';

  @override
  String get deviceByName => 'Theo tên';

  @override
  String get deviceByNameHelp =>
      'Cùng địa chỉ đó theo tên máy chủ, trên các mạng phân giải được tên .local.';

  @override
  String get deviceByCertificateNameHelp =>
      'Cùng địa chỉ đó theo tên trên chứng chỉ.';

  @override
  String get devicePasswordNeeded =>
      'Đặt mật khẩu quản trị bên dưới để khởi động máy chủ.';

  @override
  String get deviceServerStopped => 'Máy chủ hiện không chạy.';

  @override
  String devicePortError(String port, String error) {
    return 'Không thể lắng nghe trên cổng $port: $error';
  }

  @override
  String get settingRemoteTlsTitle => 'Sử dụng HTTPS';

  @override
  String get settingRemoteTlsDescription =>
      'Mã hóa trang quản trị từ xa, API và WebSocket. Trình duyệt có thể yêu cầu bạn chấp nhận chứng chỉ của thiết bị.';

  @override
  String get settingServiceCpuAwakeTitle => 'Giữ CPU thức khi tắt màn hình';

  @override
  String get settingServiceCpuAwakeDescription =>
      'Duy trì khóa đánh thức (wake lock) trong suốt thời gian tối màn hình để các kết nối và bộ hẹn giờ luôn chạy đúng giờ. Tốn pin hơn nếu máy tính bảng không cắm sạc.';

  @override
  String get deviceServicePage => 'Dịch vụ Kiosk Satellite';

  @override
  String get deviceKeepingRunning => 'Duy trì hoạt động';

  @override
  String get deviceService => 'Dịch vụ';

  @override
  String get deviceStopped => 'Đã dừng';

  @override
  String get deviceStoppedSentence => 'Đã dừng.';

  @override
  String get deviceRunning => 'Đang chạy';

  @override
  String get deviceRunningSentence => 'Đang chạy.';

  @override
  String get deviceRunningBackground =>
      'Đang chạy mà không có ngoại lệ nền trước.';

  @override
  String get deviceServiceTypes => 'Loại dịch vụ nền trước';

  @override
  String get deviceServiceTypesHelp =>
      'Những gì dịch vụ khai báo với Android cho các tính năng mà nó duy trì.';

  @override
  String get deviceNoneDeclared => 'Không khai báo.';

  @override
  String get deviceNone => 'không có';

  @override
  String get deviceCpuLock => 'Khóa đánh thức CPU';

  @override
  String get deviceCpuOff => 'Tắt: cài đặt bên dưới đang tắt.';

  @override
  String get deviceCpuHeld => 'Đang giữ: màn hình đang tắt.';

  @override
  String get deviceCpuReleased => 'Đã giải phóng khi màn hình đang bật.';

  @override
  String get deviceNotHeld => 'Không giữ.';

  @override
  String get deviceHeld => 'Đang giữ';

  @override
  String get deviceReleased => 'Đã giải phóng';

  @override
  String get deviceWifiLock => 'Khóa Wi-Fi';

  @override
  String get deviceWifiHeld =>
      'Đang giữ: bộ thu phát vô tuyến không chuyển sang chế độ tiết kiệm pin.';

  @override
  String get deviceWifiHelp =>
      'Giữ cho bộ thu phát vô tuyến không chuyển sang chế độ tiết kiệm pin khi tắt màn hình.';

  @override
  String get deviceNotification => 'Thông báo';

  @override
  String get deviceNotificationHidden =>
      'Đã ẩn: thông báo đang tắt đối với ứng dụng này. Dịch vụ vẫn chạy bình thường.';

  @override
  String get deviceNotificationShown =>
      'Hiển thị trong ngăn thông báo khi dịch vụ đang chạy.';

  @override
  String get deviceHidden => 'Đã ẩn';

  @override
  String get deviceShown => 'Đang hiển thị';

  @override
  String get deviceReasonHa => 'Kết nối Home Assistant';

  @override
  String get deviceReasonHaHelp =>
      'Giữ cho phiên bảng điều khiển và websocket luôn mở khi tắt màn hình.';

  @override
  String get deviceReasonListening => 'Lắng nghe nền';

  @override
  String get deviceReasonListeningHelp =>
      'Giữ cho bộ máy từ đánh thức và micrô chạy phía sau các ứng dụng khác.';

  @override
  String get deviceReasonRtsp => 'Âm thanh micrô RTSP';

  @override
  String get deviceReasonRtspHelp =>
      'Duy trì khả năng phát trực tuyến micrô cho các trình xem RTSP đang kết nối.';

  @override
  String get deviceReasonEspHome => 'Máy chủ ESPHome';

  @override
  String get deviceReasonEspHomeHelp =>
      'Giữ cho máy chủ API ESPHome phản hồi Home Assistant.';

  @override
  String get deviceReasonRemote => 'Quản trị từ xa';

  @override
  String get deviceReasonRemoteHelp => 'Giữ cho máy chủ web quản trị phản hồi.';

  @override
  String get deviceReasonProtections => 'Bảo vệ kiosk';

  @override
  String get deviceReasonProtectionsHelp =>
      'Khởi chạy lại kiosk khi bị đóng từ màn hình ứng dụng gần đây hoặc gặp sự cố.';

  @override
  String get deviceReasonBluetooth => 'Proxy Bluetooth';

  @override
  String get deviceReasonBluetoothHelp =>
      'Duy trì quét Bluetooth khi ứng dụng không hiển thị trên màn hình.';

  @override
  String get deviceReasonLocation => 'Cảm biến vị trí';

  @override
  String get deviceReasonLocationHelp =>
      'Duy trì cập nhật vị trí GPS khi tắt màn hình hoặc khi có ứng dụng khác ở phía trước.';

  @override
  String get deviceReasonPerson => 'Phát hiện người';

  @override
  String get deviceReasonPersonHelp =>
      'Tiếp tục đọc cảm biến người của thiết bị khi có ứng dụng khác ở phía trước.';

  @override
  String get deviceReasonCameraHelp =>
      'Giữ cho camera khả dụng sau khi tắt nguồn màn hình, phục vụ phát hiện chuyển động và khuôn mặt.';

  @override
  String deviceServiceStopped(String error) {
    return 'Đã dừng: $error';
  }

  @override
  String deviceServiceRunning(String uptime) {
    return 'Đã chạy trong $uptime.';
  }

  @override
  String get settingShizukuInstallUpdatesTitle =>
      'Cài đặt bản cập nhật qua Shizuku';

  @override
  String get settingShizukuInstallUpdatesDescription =>
      'Cài đặt bản cập nhật Kiosk Satellite mà không cần xác nhận trên thiết bị. Shizuku phải đang chạy và được cấp quyền.';

  @override
  String get deviceShizukuAccess => 'Quyền truy cập Shizuku';

  @override
  String get deviceShizukuCheck => 'Đang kiểm tra tính khả dụng';

  @override
  String get deviceShizukuRoot => 'Đã kết nối với quyền root';

  @override
  String get deviceShizukuShell => 'Đã kết nối với quyền shell';

  @override
  String get deviceShizukuGrant =>
      'Chạm để cấp quyền truy cập. Phê duyệt yêu cầu trên kiosk này.';

  @override
  String get deviceShizukuGrantRemote =>
      'Cấp quyền truy cập và phê duyệt yêu cầu trên kiosk này.';

  @override
  String get deviceShizukuDenied =>
      'Cho phép Kiosk Satellite trong ứng dụng Shizuku.';

  @override
  String get deviceShizukuUnsupported => 'Yêu cầu Shizuku 13 trở lên.';

  @override
  String get deviceShizukuStart => 'Khởi chạy Shizuku trên thiết bị này.';

  @override
  String get deviceShizukuTest => 'Kiểm tra kết nối';

  @override
  String get deviceShizukuTestHelp =>
      'Đọc danh tính tiến trình mà không làm thay đổi thiết bị.';

  @override
  String get deviceShizukuTestTitle => 'Kiểm tra kết nối';

  @override
  String get deviceShizukuTestFailed =>
      'Shizuku không thể hoàn tất kiểm tra kết nối.';

  @override
  String get deviceShizukuAlreadyGranted => 'Tất cả quyền đã được cấp.';

  @override
  String get deviceShizukuConfirmed =>
      'Android đã xác nhận các quyền được yêu cầu.';

  @override
  String get deviceShizukuResults => 'Kết quả cấp quyền';

  @override
  String get deviceShizukuGrantAll => 'Cấp tất cả quyền';

  @override
  String get deviceShizukuGrantAllHelp =>
      'Cấp tất cả quyền mà KS sử dụng, bao gồm cả các tính năng hiện đang tắt.';

  @override
  String get deviceShizukuSetup => 'Thiết lập Shizuku';

  @override
  String get deviceShizukuSetupHelp => 'Đọc hướng dẫn cài đặt và khởi chạy.';

  @override
  String get deviceShizukuLifetime =>
      'Shizuku được khởi chạy qua ADB phải được khởi chạy lại sau khi thiết bị khởi động lại. Quyền truy cập shell không cung cấp quyền root.';

  @override
  String get deviceShizukuFailed => 'Yêu cầu Shizuku thất bại';

  @override
  String get deviceShizukuApprove => 'Phê duyệt yêu cầu trên kiosk.';

  @override
  String deviceShizukuTestOk(String access) {
    return 'Shizuku đã chạy thành công một lệnh với quyền truy cập $access.';
  }

  @override
  String get shizukuPermissionUnconfirmed =>
      'Android chưa xác nhận quyền này. Hãy kiểm tra Trình quản lý quyền trên thiết bị.';

  @override
  String get shizukuPermissionReadFailed =>
      'Không thể đọc các quyền hiện tại. Hãy thử lại.';

  @override
  String get shizukuRestartTimedOut =>
      'Lệnh khởi động lại đã hết thời gian chờ';

  @override
  String get shizukuRestartRefused => 'Android đã từ chối khởi động lại';

  @override
  String get shizukuCommandTimedOut => 'Lệnh đã hết thời gian chờ';

  @override
  String get shizukuRequestRejected => 'Android đã từ chối yêu cầu';

  @override
  String get deviceDisconnectedError => 'Thiết bị đã ngắt kết nối';

  @override
  String get deviceResponseTimedOut =>
      'Phản hồi của thiết bị đã hết thời gian chờ';

  @override
  String get deviceRequestAborted => 'Yêu cầu đã bị hủy bỏ';

  @override
  String get shizukuActionBusy => 'Một tác vụ thiết bị của Shizuku đang chạy';

  @override
  String get shizukuGrantFirst => 'Hãy cấp quyền truy cập Shizuku trước';

  @override
  String get shizukuNoResponse => 'Lệnh Shizuku không phản hồi';

  @override
  String get shizukuCommandFailed => 'Lệnh Shizuku thất bại';

  @override
  String get shizukuStartRequired =>
      'Khởi chạy Shizuku 13 trở lên và cho phép Kiosk Satellite trong Shizuku';

  @override
  String get shizukuConnectionFailed => 'Kết nối Shizuku thất bại';

  @override
  String get shizukuHelperNotConnected => 'Trình trợ giúp Shizuku chưa kết nối';

  @override
  String get shizukuHelperUnavailable =>
      'Trình trợ giúp Shizuku không khả dụng';

  @override
  String get tlsTLS => 'TLS';

  @override
  String get tlsConnectionEncryptionAndCertificates =>
      'Mã hóa kết nối và chứng chỉ';

  @override
  String get tlsCertificateType => 'Loại chứng chỉ';

  @override
  String get tlsImported => 'Đã nhập';

  @override
  String get tlsSelfSigned => 'Tự ký';

  @override
  String get tlsExpires => 'Hết hạn';

  @override
  String get tlsSHA256Fingerprint => 'Dấu vân tay SHA-256';

  @override
  String get tlsCertificateExpiredRenewOrImportAReplacement =>
      'Chứng chỉ đã hết hạn. Hãy gia hạn hoặc nhập chứng chỉ thay thế.';

  @override
  String get tlsCopyPublicCertificate => 'Sao chép chứng chỉ công khai';

  @override
  String get tlsDownloadPublicCertificate => 'Tải xuống chứng chỉ công khai';

  @override
  String get tlsUseThisCertificateInBrowsersAndStreamingClients =>
      'Sử dụng chứng chỉ này trong trình duyệt và ứng dụng phát trực tuyến.';

  @override
  String get tlsRenewCertificate => 'Gia hạn chứng chỉ';

  @override
  String get tlsKeepTheCurrentPrivateKeyAndUpdateTheCertificateDates =>
      'Giữ khóa riêng tư hiện tại và cập nhật ngày hiệu lực của chứng chỉ.';

  @override
  String get tlsImportCertificate => 'Nhập chứng chỉ';

  @override
  String get tlsUseACertificateIssuedForThisDevice =>
      'Sử dụng chứng chỉ được cấp cho thiết bị này.';

  @override
  String get tlsReplaceCertificate => 'Thay thế chứng chỉ';

  @override
  String get tlsGenerateANewPrivateKeyAndSelfSignedCertificate =>
      'Tạo khóa riêng tư mới và chứng chỉ tự ký.';

  @override
  String
  get tlsGenerateANewPrivateKeyAndCertificateActiveEncryptedConnectionsWillCloseBrowsersMayAskYouToAcceptTheNewCertificate =>
      'Tạo khóa riêng tư và chứng chỉ mới? Các kết nối được mã hóa đang hoạt động sẽ đóng lại. Trình duyệt có thể yêu cầu bạn chấp nhận chứng chỉ mới.';

  @override
  String
  get tlsPasteThePEMCertificateChainAndItsUnencryptedPrivateKeyTheyAreValidatedBeforeReplacingTheCurrentCertificate =>
      'Dán chuỗi chứng chỉ PEM và khóa riêng tư chưa mã hóa của nó. Chúng sẽ được xác thực trước khi thay thế chứng chỉ hiện tại.';

  @override
  String get tlsCertificateChainPEM => 'Chuỗi chứng chỉ (PEM)';

  @override
  String get tlsPrivateKeyPEM => 'Khóa riêng tư (PEM)';

  @override
  String get tlsThisFieldIsRequired => 'Trường này là bắt buộc.';

  @override
  String get tlsReplace => 'Thay thế';

  @override
  String get tlsRenew => 'Gia hạn';

  @override
  String get tlsEnableHTTPSBeforeImportingAPrivateKeyRemotely =>
      'Hãy bật HTTPS trước khi nhập khóa riêng tư từ xa.';

  @override
  String get tlsCertificateOperationFailed => 'Thao tác chứng chỉ thất bại.';

  @override
  String get tlsChangeConnectionProtocol => 'Thay đổi giao thức kết nối';

  @override
  String get tlsConnectionProtocolHelp =>
      'Kết nối từ xa hiện tại sẽ đóng lại. Hãy kết nối lại bằng địa chỉ bên dưới. Bạn có thể cần đăng nhập lại.';

  @override
  String get tlsConfirm => 'Xác nhận';

  @override
  String get tlsCertificateManagement => 'Quản lý chứng chỉ';

  @override
  String get tlsServerCertificateRequired =>
      'Hãy sử dụng chứng chỉ máy chủ, không phải chứng chỉ CA.';

  @override
  String get tlsServerAuthenticationRequired =>
      'Chứng chỉ không cho phép xác thực máy chủ.';

  @override
  String get tlsKeyAlgorithmRequired =>
      'Hãy sử dụng khóa riêng tư EC hoặc RSA.';

  @override
  String get tlsKeyMismatch => 'Chứng chỉ và khóa riêng tư không khớp.';

  @override
  String get tlsMaterialTooLarge => 'Chứng chỉ hoặc khóa quá lớn.';

  @override
  String get tlsPemCertificatesRequired => 'Yêu cầu chứng chỉ định dạng PEM.';

  @override
  String get tlsCertificateMissing => 'Không tìm thấy chứng chỉ.';

  @override
  String get tlsUnencryptedKeyRequired =>
      'Hãy sử dụng khóa riêng tư PEM chưa mã hóa.';

  @override
  String get tlsHostnameRequired => 'Yêu cầu tên máy chủ hoặc địa chỉ IP.';

  @override
  String get tlsIssuerRenewalRequired =>
      'Hãy nhập chứng chỉ đã gia hạn từ đơn vị cấp phát.';

  @override
  String get tlsStoredIdentityDamaged => 'Danh tính TLS đã lưu bị hỏng.';

  @override
  String get tlsExpiredCertificate =>
      'Chứng chỉ TLS đã hết hạn. Hãy gia hạn hoặc nhập chứng chỉ thay thế.';

  @override
  String get deviceHelperPage => 'Trình trợ giúp cập nhật tùy chọn';

  @override
  String get deviceHelperStatus => 'Trạng thái trình trợ giúp';

  @override
  String get deviceHelperError => 'Không thể kiểm tra trình trợ giúp cập nhật.';

  @override
  String get deviceHelperUnneeded =>
      'Android hiện có thể cài đặt bản cập nhật âm thầm. Không cần trình trợ giúp nữa.';

  @override
  String get deviceHelperIntro =>
      'Thiết bị này hiện cần xác nhận trên màn hình để cài đặt bản cập nhật qua Android. Trình trợ giúp tùy chọn cho phép Kiosk Satellite cài đặt bản cập nhật mà không cần chạm.';

  @override
  String get deviceHelperBusy => 'Đang cài đặt bản cập nhật.';

  @override
  String get deviceHelperReady =>
      'Sẵn sàng. Các bản cập nhật sẽ cài đặt mà không cần xác nhận.';

  @override
  String get deviceHelperUnavailable =>
      'Không khả dụng. Hãy khởi chạy trình trợ giúp qua ADB để bật tính năng cập nhật không cần xác nhận.';

  @override
  String get deviceHelperLifetime =>
      'Trình trợ giúp vẫn duy trì sau khi khởi động lại và cập nhật ứng dụng nhưng sẽ dừng sau khi khởi động lại thiết bị. Hãy chạy lệnh từ máy tính có ADB để khởi chạy lại. Sau đó có thể ngắt kết nối máy tính.';

  @override
  String get deviceHelperStart => 'Khởi chạy qua ADB';

  @override
  String get deviceHelperGuide => 'Hướng dẫn thiết lập';

  @override
  String get deviceHelperGuideHelp =>
      'Đọc hướng dẫn và yêu cầu của trình trợ giúp cập nhật.';

  @override
  String get settingUpdateSourceTitle => 'Nguồn cập nhật';

  @override
  String get settingUpdateSourceDescription =>
      'Nơi ứng dụng tìm kiếm các bản phát hành mới.';

  @override
  String get settingUpdateSourceUrlTitle => 'URL kho lưu trữ';

  @override
  String get settingUpdateSourceUrlDescription =>
      'Một thư mục trên máy chủ web mà kiosk có thể truy cập, chứa releases.json và các tập tin APK phát hành.';

  @override
  String get deviceUpdatesPage => 'Cập nhật';

  @override
  String get deviceUpdateGithub => 'Kho lưu trữ GitHub';

  @override
  String get deviceUpdateCustom => 'Kho lưu trữ tùy chỉnh';

  @override
  String get deviceUpdateGuide => 'Hướng dẫn kho lưu trữ tùy chỉnh';

  @override
  String get deviceUpdateGuideHelp =>
      'Cách lưu trữ tập tin phát hành và các tập tin APK trên mạng của riêng bạn.';

  @override
  String get deviceInstallFile => 'Cài đặt từ tập tin';

  @override
  String get deviceInstallFileHelp =>
      'Tải lên tập tin APK của Kiosk Satellite từ máy tính thông qua quản trị từ xa ngay trên trang này. Dành cho kiosk không thể kết nối tới GitHub hoặc kho lưu trữ tùy chỉnh.';

  @override
  String get deviceInstallFileRemoteHelp =>
      'Tải lên tập tin APK của Kiosk Satellite từ máy tính này và cài đặt. Dành cho kiosk không thể kết nối tới GitHub hoặc kho lưu trữ tùy chỉnh.';

  @override
  String get deviceUploadedApk => 'APK đã tải lên';

  @override
  String get deviceInstalling => 'Đang cài đặt…';

  @override
  String get deviceDeviceNoAnswer => 'Thiết bị không phản hồi.';

  @override
  String get deviceInstallFailed =>
      'Cập nhật thất bại. Hãy kiểm tra nhật ký thiết bị.';

  @override
  String get deviceConfirmTablet => 'Xác nhận trên màn hình máy tính bảng';

  @override
  String deviceUploadedVersion(String version, String build, String size) {
    return 'Phiên bản $version (bản dựng $build, $size MB) đã có trên thiết bị, đang chờ cài đặt.';
  }

  @override
  String deviceInstallVersion(String version) {
    return 'Cài đặt phiên bản $version';
  }

  @override
  String deviceHttpError(String code) {
    return 'Thiết bị phản hồi mã HTTP $code.';
  }

  @override
  String get deviceUploadFailed => 'Tải lên thất bại.';

  @override
  String get deviceInstallFleet => 'Cài đặt trên đội thiết bị';

  @override
  String get deviceSendingFleet => 'Đang gửi tới đội thiết bị…';

  @override
  String get deviceSameBuild => 'Kiosk đã chạy bản dựng này rồi.';

  @override
  String get deviceInstallConfirmation =>
      'Việc cài đặt phải được xác nhận trên màn hình máy tính bảng trừ khi kiosk cài đặt âm thầm.';

  @override
  String get deviceSelfLast => 'Kiosk này sẽ cài đặt sau cùng.';

  @override
  String get deviceUpdatingFleet => 'Đang cập nhật đội thiết bị';

  @override
  String deviceUploading(String percent) {
    return 'Đang tải lên… $percent%';
  }

  @override
  String deviceUploadedDetails(String version, String build, String size) {
    return 'Tập tin APK đã tải lên là phiên bản $version (bản dựng $build, $size MB).';
  }

  @override
  String deviceCurrentBuild(String version, String build) {
    return 'Kiosk đang chạy phiên bản $version (bản dựng $build).';
  }

  @override
  String deviceSendingTo(String name, String percent) {
    return 'Đang gửi tới $name… $percent%';
  }

  @override
  String deviceInstallingOn(String name) {
    return 'Đang cài đặt trên $name…';
  }

  @override
  String deviceInstallingNames(String names) {
    return '$names đang cài đặt.';
  }

  @override
  String get deviceUpdateUrlInvalid =>
      'Nhập URL thư mục, ví dụ http://nas.local/kiosk-satellite';

  @override
  String get deviceUpdateUrlPath =>
      'Chỉ nhập URL thư mục, không kèm nội dung nào sau đường dẫn. Ví dụ: http://nas.local/kiosk-satellite';

  @override
  String get updateDownloadBusy =>
      'Quá trình tải xuống đang chạy. Hãy đợi hoàn tất.';

  @override
  String get updateInstallBusy =>
      'Quá trình cài đặt đang chạy. Hãy đợi hoàn tất.';

  @override
  String get updateNoAvailable => 'Không có bản cập nhật nào khả dụng.';

  @override
  String get updateNoUploaded =>
      'Không có tập tin APK đã tải lên nào đang chờ.';

  @override
  String get updateUploadEmpty => 'Tập tin tải lên bị trống.';

  @override
  String get updateInvalidApk => 'Tập tin không phải là APK Android.';

  @override
  String get updateUploadedGone =>
      'Tập tin APK đã tải lên không còn tồn tại. Hãy tải lên lại.';

  @override
  String get updateShizukuInstallerFailed =>
      'Shizuku không thể cài đặt bản cập nhật. Không có trình cài đặt xác nhận nào được mở.';

  @override
  String updateUploadSpace(String size, String required, String free) {
    return 'Không đủ dung lượng trống: tập tin APK có dung lượng $size MB và việc cài đặt cần khoảng $required MB, nhưng thiết bị chỉ còn trống $free MB.';
  }

  @override
  String updateUploadInterrupted(String size, String error) {
    return 'Quá trình tải lên bị gián đoạn sau $size MB: $error';
  }

  @override
  String updateUploadEarly(String received, String expected) {
    return 'Quá trình tải lên kết thúc sớm: đã nhận $received trên tổng số $expected MB.';
  }

  @override
  String updateWrongPackage(String package, String expected) {
    return 'Tập tin APK là $package, không phải Kiosk Satellite ($expected).';
  }

  @override
  String updateOlderBuild(
    String version,
    String build,
    String currentVersion,
    String currentBuild,
  ) {
    return 'Tập tin APK là phiên bản $version (bản dựng $build), cũ hơn phiên bản đang chạy $currentVersion (bản dựng $currentBuild). Không cho phép hạ cấp: Android cũng sẽ không cài đặt bản cũ hơn.';
  }

  @override
  String updateDownloadHttpFailed(String status) {
    return 'Tải xuống thất bại (HTTP $status).';
  }

  @override
  String updateDownloadStalled(String seconds) {
    return 'Quá trình tải xuống bị đình trệ: không nhận được dữ liệu nào trong $seconds giây.';
  }

  @override
  String deviceUpdateFailedDetail(String error) {
    return 'Cập nhật thất bại: $error';
  }

  @override
  String deviceInstallFailedDetail(String error) {
    return 'Cài đặt thất bại: $error';
  }

  @override
  String get updateAnotherPackage => 'một gói khác';

  @override
  String get deviceKioskSatelliteUpdates => 'Cập nhật Kiosk Satellite';

  @override
  String get deviceAndroidSystemUpdates => 'Cập nhật hệ thống Android';

  @override
  String get settingAndroidUpdatePolicyTitle => 'Cài đặt bản cập nhật Android';

  @override
  String get settingAndroidUpdatePolicyDescription =>
      'Các bản cập nhật cho chính hệ điều hành Android từ nhà sản xuất thiết bị, chẳng hạn như Google hoặc Samsung. Chế độ kiosk sẽ ẩn lời nhắc khởi động lại và cài đặt chúng.';

  @override
  String get deviceAndroidUpdateAsk => 'Hỏi trên thiết bị';

  @override
  String get deviceAndroidUpdateAutomatic => 'Ngay lập tức';

  @override
  String get deviceAndroidUpdateWindowed => 'Trong khung giờ';

  @override
  String get settingAndroidUpdateWindowStartTitle => 'Cài đặt từ';

  @override
  String get settingAndroidUpdateWindowStartDescription =>
      'Giờ địa phương bắt đầu khung giờ hằng ngày để cài đặt và khởi động lại.';

  @override
  String get settingAndroidUpdateWindowEndTitle => 'Cài đặt đến';

  @override
  String get settingAndroidUpdateWindowEndDescription =>
      'Giờ địa phương kết thúc khung giờ. Khung giờ qua nửa đêm sẽ kết thúc vào ngày hôm sau.';

  @override
  String get settingUiLanguageTitle => 'Ngôn ngữ';

  @override
  String get settingUiLanguageDescription =>
      'Ngôn ngữ cho Kiosk Satellite và trang quản trị từ xa. Home Assistant giữ ngôn ngữ riêng của nó.';

  @override
  String get settingUiThemeTitle => 'Giao diện ứng dụng';

  @override
  String get settingUiThemeDescription =>
      'Sáng hoặc tối cho các màn hình riêng của ứng dụng: menu, cài đặt, hộp thoại. Hệ thống sẽ tuân theo cài đặt của Android.';

  @override
  String get settingUiScaleTitle => 'Tỷ lệ giao diện';

  @override
  String get settingUiScaleDescription =>
      'Kích thước các màn hình riêng của ứng dụng: menu, cài đặt, hộp thoại. Dành cho màn hình mật độ điểm ảnh cao. Nội dung web giữ nguyên kích thước.';

  @override
  String get deviceUserInterface => 'Giao diện người dùng';

  @override
  String get deviceThemeDark => 'Tối';

  @override
  String get deviceThemeLight => 'Sáng';

  @override
  String get deviceThemeSystem => 'Hệ thống';

  @override
  String get settingUiToastsHiddenTitle => 'Hiển thị thông báo nổi hệ thống';

  @override
  String get settingUiToastsHiddenDescription =>
      'Chọn các thông báo bật lên hiển thị phía trên bảng điều khiển. Thông báo trong Cài đặt luôn hiển thị.';

  @override
  String get deviceToastsAll => 'Tất cả';

  @override
  String get deviceToastsNone => 'Không có';

  @override
  String get deviceToastBack => 'Gợi ý nút quay lại';

  @override
  String get deviceToastGestures => 'Hành động cử chỉ';

  @override
  String get deviceToastHoldMode => 'Chế độ giữ';

  @override
  String get deviceToastLinks => 'Liên kết bảng điều khiển';

  @override
  String get deviceToastDownloads => 'Tải xuống';

  @override
  String get deviceToastNetwork => 'Trạng thái mạng';

  @override
  String get deviceToastUpdates => 'Kiểm tra cập nhật';

  @override
  String get deviceToastVoice => 'Thông báo Voice Satellite';

  @override
  String get deviceToastTimers => 'Bộ hẹn giờ';

  @override
  String get deviceToastAlarms => 'Báo thức';

  @override
  String get deviceToastMusicLibrary => 'Thư viện nhạc';

  @override
  String get deviceToastIntercom => 'Liên lạc nội bộ';

  @override
  String get deviceToastAppLauncher => 'Trình khởi chạy ứng dụng';

  @override
  String get deviceToastPlugins => 'Hành động plugin';

  @override
  String get settingUiDrawerItemsTitle => 'Mục menu ngăn kéo';

  @override
  String get settingUiDrawerItemsDescription =>
      'Chọn các mục hiển thị trong menu ngăn kéo và thứ tự của chúng.';

  @override
  String get settingShowInKioskMenuTitle => 'Hiển thị trong menu kiosk';

  @override
  String get settingDlnaEnabledTitle => 'Bật trình kết xuất DLNA';

  @override
  String get settingDlnaEnabledDescription =>
      'Hiển thị hình ảnh và phát nội dung đa phương tiện được đẩy từ Home Assistant hoặc bất kỳ ứng dụng DLNA nào. Thiết bị sẽ xuất hiện dưới dạng trình phát đa phương tiện được đặt theo tên thiết bị.';

  @override
  String get settingDlnaAudioBackgroundTitle => 'Giữ âm thanh chạy nền';

  @override
  String get settingDlnaAudioBackgroundDescription =>
      'Âm thanh được đẩy tới sẽ phát mà không chiếm màn hình.';

  @override
  String get settingDlnaPortTitle => 'Cổng máy chủ';

  @override
  String get settingDlnaPortDescription =>
      'Cổng mà trình kết xuất đang chạy, được tự điền khi khởi động. Thay đổi cổng để chuyển trình kết xuất, hoặc xóa trống để tự chọn lại.';

  @override
  String get settingDlnaPortPlaceholder => 'Đặt khi trình kết xuất khởi động';

  @override
  String get settingEsphomeRealMacTitle => 'Sử dụng địa chỉ MAC Wi-Fi thật';

  @override
  String get settingEsphomeRealMacDescription =>
      'Home Assistant liên kết kiosk này với cùng thiết bị mà các tích hợp mạng của bạn đã theo dõi. Thay đổi tùy chọn này sẽ tạo một thiết bị ESPHome mới trong Home Assistant.';

  @override
  String get settingEsphomeMacOverrideTitle => 'Giả mạo địa chỉ MAC Wi-Fi';

  @override
  String get settingEsphomeMacOverrideDescription =>
      'Vì không thể phân giải địa chỉ MAC, bạn có thể dùng trường này để tự nhập địa chỉ. Thay đổi tùy chọn này sẽ tạo một thiết bị ESPHome mới trong Home Assistant.';

  @override
  String get esphomeAdvanced => 'Cài đặt nâng cao';

  @override
  String get esphomeAdvancedHelp => 'Địa chỉ MAC Wi-Fi thật hoặc giả mạo';

  @override
  String get esphomeMacInvalid => 'Nhập địa chỉ MAC hợp lệ.';

  @override
  String esphomeMacHardware(String mac) {
    return 'Đang báo cáo $mac.';
  }

  @override
  String esphomeMacManual(String mac) {
    return 'Đang báo cáo $mac, được nhập bên dưới.';
  }

  @override
  String get esphomeMacUnavailable =>
      'Android không tiết lộ địa chỉ phần cứng của thiết bị này.';

  @override
  String get settingAnnouncementsEnabledTitle => 'Bật thông báo';

  @override
  String get settingAnnouncementsEnabledDescription =>
      'Phát các thông báo mà Home Assistant gửi bằng hành động announce.';

  @override
  String get esphomeTtsSection => 'Chuyển văn bản thành giọng nói';

  @override
  String get settingAnnouncementsTtsEngineTitle =>
      'Bộ máy chuyển văn bản thành giọng nói';

  @override
  String get settingAnnouncementsTtsEngineDescription =>
      'Thực thể chuyển văn bản thành giọng nói của Home Assistant dùng để đọc thông báo.';

  @override
  String get settingAnnouncementsTtsLanguageTitle => 'Ngôn ngữ';

  @override
  String get settingAnnouncementsTtsLanguageDescription =>
      'Ngôn ngữ dùng để đọc thông báo.';

  @override
  String get settingAnnouncementsTtsVoiceTitle => 'Giọng đọc';

  @override
  String get settingAnnouncementsTtsVoiceDescription =>
      'Giọng đọc dùng để đọc thông báo.';

  @override
  String get esphomeTtsFirst => 'Bộ máy khả dụng đầu tiên';

  @override
  String get esphomeTtsDefault => 'Mặc định';

  @override
  String get settingAnnouncementsChimeTitle => 'Phát chuông báo trước';

  @override
  String get settingAnnouncementsChimeDescription =>
      'Phát âm báo trước khi đọc thông báo.';

  @override
  String get settingAnnouncementsChimeFileTitle => 'Âm thanh chuông báo';

  @override
  String get settingAnnouncementsChimeFileDescription =>
      'Phát ở mức âm lượng bằng với thông báo.';

  @override
  String get esphomeAnnouncements => 'Thông báo';

  @override
  String get esphomeAnnouncementsHelp =>
      'Thông báo bằng giọng nói từ Home Assistant';

  @override
  String get esphomeChime => 'Chuông báo';

  @override
  String get esphomeTtsUnavailable => 'Không thể kết nối tới Home Assistant';

  @override
  String get esphomeTtsNoVoices => 'Không có giọng đọc nào để chọn';

  @override
  String get settingBtproxyEnabledTitle => 'Bật proxy Bluetooth';

  @override
  String get settingBtproxyEnabledDescription =>
      'Chuyển tiếp các thiết bị Bluetooth ở gần tới Home Assistant.';

  @override
  String get settingBtproxyScanDutyTitle => 'Cường độ quét';

  @override
  String get settingBtproxyScanDutyDescription =>
      'Tỷ lệ thời gian bộ thu phát vô tuyến lắng nghe. Mức thấp hơn giúp giảm tải CPU; các thiết bị ít phát quảng bá sẽ mất nhiều thời gian hơn để xuất hiện.';

  @override
  String get settingBtproxyScreenOffScanTitle =>
      'Tiếp tục quét khi tắt màn hình';

  @override
  String get settingBtproxyScreenOffScanDescription =>
      'Bật nếu proxy ngừng chuyển tiếp khi tắt màn hình. Sẽ sử dụng nhiều CPU hơn.';

  @override
  String get settingBtproxyDeviceMacTitle =>
      'Sử dụng địa chỉ MAC của thiết bị cho Bluetooth';

  @override
  String get settingBtproxyDeviceMacDescription =>
      'Cho phép các tích hợp như Bermuda liên kết proxy này với thiết bị của nó. Thay đổi địa chỉ của proxy trong Home Assistant.';

  @override
  String get settingBtproxyConnectionsTitle => 'Cho phép kết nối thiết bị';

  @override
  String get settingBtproxyConnectionsDescription =>
      'Home Assistant có thể kết nối tới các thiết bị Bluetooth thông qua proxy này.';

  @override
  String get settingBtproxyMacLookupTitle =>
      'Tra cứu nhà sản xuất thiết bị trực tuyến';

  @override
  String get settingBtproxyMacLookupDescription =>
      'Đặt tên cho các thiết bị ở gần chưa xác định dựa trên tiền tố địa chỉ phần cứng thông qua api.macvendors.com. Chỉ tiền tố nhà sản xuất 3 byte được gửi đi, một lần cho mỗi nhà sản xuất; không có thông tin nào khác rời khỏi thiết bị.';

  @override
  String get settingBtproxyNearbySortTitle => 'Sắp xếp theo';

  @override
  String get settingBtproxyNearbySortDescription =>
      'Thứ tự của danh sách thiết bị ở gần bên dưới.';

  @override
  String get settingBtproxyMinConnectRssiTitle =>
      'Tín hiệu tối thiểu để kết nối';

  @override
  String get settingBtproxyMinConnectRssiDescription =>
      'Từ chối kết nối với các thiết bị có tín hiệu yếu hơn mức này, để một proxy ở gần hơn tiếp nhận thay.';

  @override
  String get esphomeOptionContinuous => 'Liên tục';

  @override
  String get esphomeOptionBalanced => 'Cân bằng';

  @override
  String get esphomeOptionLowPower => 'Tiết kiệm pin';

  @override
  String get esphomeOptionLastSeen => 'Lần thấy gần nhất';

  @override
  String get esphomeOptionName => 'Tên';

  @override
  String get esphomeOptionMacAddress => 'Địa chỉ MAC';

  @override
  String get esphomeOptionSignalStrength => 'Cường độ tín hiệu';

  @override
  String get esphomeOptionNoLimit => 'Không giới hạn';

  @override
  String get esphomeOption70DbmSameRoom => '-70 dBm (cùng phòng)';

  @override
  String get esphomeOption80Dbm => '-80 dBm';

  @override
  String get esphomeOption85Dbm => '-85 dBm';

  @override
  String get esphomeOption90DbmEdgeOfRange => '-90 dBm (rìa vùng phủ sóng)';

  @override
  String get esphomeBluetooth => 'Proxy Bluetooth';

  @override
  String get esphomeBluetoothHelp =>
      'Chuyển tiếp các thiết bị Bluetooth ở gần tới Home Assistant';

  @override
  String get esphomeBluetoothOff =>
      'Bluetooth đang tắt. Hãy bật lên để sử dụng proxy.';

  @override
  String get esphomeBluetoothUnsupported =>
      'Không khả dụng trên thiết bị này: thiết bị không có Bluetooth.';

  @override
  String get esphomeBluetoothBuildUnsupported =>
      'Không khả dụng trên thiết bị này: bản dựng Android của thiết bị không hỗ trợ Bluetooth LE.';

  @override
  String get esphomeIdentityBthome => 'Cảm biến BTHome';

  @override
  String get esphomeIdentityXiaomi => 'Cảm biến Xiaomi';

  @override
  String get esphomeIdentityQingping => 'Cảm biến Qingping';

  @override
  String get esphomeIdentityGoogleNest => 'Thiết bị Google/Nest';

  @override
  String get esphomeIdentityEddystone => 'Đèn hiệu Eddystone';

  @override
  String get esphomeIdentityGoogleFastPair => 'Thiết bị Google Fast Pair';

  @override
  String get esphomeIdentityAppleFindMy => 'Thiết bị Apple Find My';

  @override
  String get esphomeIdentityExposure => 'Thông báo tiếp xúc (điện thoại)';

  @override
  String get esphomeIdentityAugustYale => 'Khóa August/Yale';

  @override
  String get esphomeIdentityAmazon => 'Thiết bị Amazon';

  @override
  String get esphomeIdentityTile => 'Thiết bị theo dõi Tile';

  @override
  String get esphomeIdentityInput =>
      'Thiết bị nhập liệu (điều khiển từ xa/bàn phím)';

  @override
  String get esphomeIdentityHeartRate => 'Cảm biến nhịp tim';

  @override
  String get esphomeIdentityEnvironmental => 'Cảm biến môi trường';

  @override
  String get esphomeIdentityApple => 'Thiết bị Apple';

  @override
  String get esphomeIdentityWindows => 'Máy tính Windows';

  @override
  String get esphomeIdentitySamsung => 'Thiết bị Samsung';

  @override
  String get esphomeIdentityGoogle => 'Thiết bị Google';

  @override
  String get esphomeIdentityUnknown => 'Thiết bị không xác định';

  @override
  String esphomeIdentityVendor(String vendor) {
    return 'Thiết bị $vendor';
  }

  @override
  String get esphomeNearby => 'Thiết bị ở gần';

  @override
  String get esphomeNearbySearch =>
      'Các thiết bị Bluetooth mà kiosk này thu được tín hiệu, kèm theo tên nếu biết.';

  @override
  String get esphomeNearbyEmpty => 'Chưa thu được tín hiệu nào.';

  @override
  String get esphomeNearbyWaiting =>
      'Chưa thu được tín hiệu nào. Các thiết bị sẽ xuất hiện tại đây sau khi proxy bắt đầu quét.';

  @override
  String get esphomeRotating => '(địa chỉ xoay vòng)';

  @override
  String esphomeNearbyCount(String count, String total) {
    return 'Đang hiển thị $count trên tổng số $total thiết bị đầu tiên.';
  }

  @override
  String esphomeSlots(String count) {
    return 'Có thể kết nối tối đa $count thiết bị cùng lúc qua proxy này. Home Assistant sẽ định tuyến các thiết bị khác qua các proxy khác.';
  }

  @override
  String esphomeSecondsAgo(String count) {
    return '$count giây trước';
  }

  @override
  String esphomeMinutesAgo(String count) {
    return '$count phút trước';
  }

  @override
  String esphomeHoursAgo(String count) {
    return '$count giờ trước';
  }

  @override
  String get settingLocationEnabledTitle => 'Báo cáo vị trí';

  @override
  String get settingLocationEnabledDescription =>
      'Đọc vị trí GPS và cung cấp cho Home Assistant dưới dạng các cảm biến vĩ độ, kinh độ, độ chính xác, độ cao và tốc độ. Bật hoặc tắt tính năng này sẽ đăng ký lại thiết bị ESPHome.';

  @override
  String get settingLocationIntervalTitle => 'Khoảng thời gian cập nhật';

  @override
  String get settingLocationIntervalDescription =>
      'Số giây giữa các lần đọc vị trí.';

  @override
  String get esphomeGps => 'Cảm biến GPS';

  @override
  String get esphomeGpsHelp =>
      'Hiển thị dữ liệu cảm biến GPS cho Home Assistant';

  @override
  String get esphomeLocationOff => 'Tắt.';

  @override
  String get esphomeLocationWaiting =>
      'Đang chờ định vị lần đầu. Quá trình khởi động nguội ngoài trời quang đãng có thể mất vài phút.';

  @override
  String get esphomeCoordinates => 'Tọa độ gần nhất';

  @override
  String get esphomeLocationDenied => 'Chưa cấp quyền vị trí.';

  @override
  String get esphomeLocationAbsent => 'Không có bộ thu GPS.';

  @override
  String esphomeLocationError(String error) {
    return 'GPS không khả dụng: $error';
  }

  @override
  String get esphomeLocationUnsupported =>
      'Không khả dụng trên thiết bị này: thiết bị không có bộ thu GPS.';

  @override
  String get settingNotificationsTransparencyTitle => 'Độ trong suốt';

  @override
  String get settingNotificationsTransparencyDescription =>
      'Cho phép nhìn xuyên qua thẻ thông báo thấy màn hình phía sau. Văn bản và biểu tượng vẫn giữ độ rõ nét.';

  @override
  String get settingNotificationsBlurTitle => 'Làm mờ nền';

  @override
  String get settingNotificationsBlurDescription =>
      'Làm mờ phần hiển thị xuyên qua thẻ thông báo trong suốt. Lưu ý: Không thể áp dụng hiệu ứng làm mờ phía trên bề mặt bảng điều khiển Home Assistant.';

  @override
  String get settingNotificationsChimeFileTitle => 'Âm thanh thông báo';

  @override
  String get settingNotificationsChimeFileDescription =>
      'Các tập tin âm thanh được đọc từ Android/data/me.jxl.kiosk_satellite/files/sounds trên thiết bị, cũng có thể truy cập từ Trình quản lý tập tin.';

  @override
  String get settingNotificationsVolumeTitle => 'Âm lượng thông báo';

  @override
  String get settingNotificationsVolumeDescription =>
      'Mức âm lượng phát âm thanh thông báo, tách biệt với âm lượng đa phương tiện và trợ lý.';

  @override
  String get esphomeNotifications => 'Thông báo';

  @override
  String get esphomeNotificationsHelp =>
      'Độ trong suốt, làm mờ, âm thanh thông báo, thông báo thử nghiệm';

  @override
  String get esphomeAppearance => 'Giao diện';

  @override
  String get esphomeSound => 'Âm thanh';

  @override
  String get esphomeNotificationTest => 'Thông báo thử nghiệm';

  @override
  String esphomeNotificationHelp(String action) {
    return 'Thông báo được gửi từ Home Assistant bằng hành động $action. Nhấn Thử nghiệm để hiển thị một thông báo trên bảng điều khiển.';
  }

  @override
  String get esphomeNotificationBody =>
      'Đây là giao diện và âm thanh của một thông báo từ Home Assistant.';

  @override
  String get esphomeNotificationSearch =>
      'Hành động Home Assistant dùng để gửi thông báo và nút để hiển thị thông báo mẫu.';

  @override
  String get esphomeLocation => 'Vị trí';

  @override
  String get esphomeLocationSearch =>
      'Quyền Vị trí mà các cảm biến vị trí cần.';

  @override
  String get esphomeBluetoothSearch =>
      'Quyền Thiết bị ở gần mà proxy Bluetooth cần để quét.';

  @override
  String get esphomeLocationMissing =>
      'Nếu không có quyền này, không thể đọc bộ thu GPS và các cảm biến vị trí sẽ ở trạng thái không xác định.';

  @override
  String get esphomeLocationServicesOff =>
      'Vị trí đang tắt trong cài đặt thiết bị nên bộ thu không trả về dữ liệu nào.';

  @override
  String get esphomeLocationApproximate =>
      'Chỉ cho phép vị trí gần đúng, trong khi bộ thu GPS cần vị trí chính xác.';

  @override
  String get esphomeLocationGranted =>
      'Các cảm biến vị trí có thể đọc bộ thu GPS.';

  @override
  String get esphomeBluetoothGranted =>
      'Proxy có thể quét tìm các thiết bị Bluetooth ở gần.';

  @override
  String get esphomeBluetoothMissing =>
      'Nếu không có quyền này, proxy không thể quét tìm thiết bị.';

  @override
  String get esphomeBluetoothLocationMissing =>
      'Android chỉ trả về kết quả quét Bluetooth, bao gồm cả đèn hiệu, khi đã cấp quyền Vị trí. Proxy không bao giờ đọc vị trí của thiết bị.';

  @override
  String get esphomeBluetoothLocationOff =>
      'Vị trí đang tắt trong cài đặt thiết bị nên tính năng quét Bluetooth không tìm thấy gì.';

  @override
  String get esphomeBluetoothBeacons =>
      'Quét Bluetooth có thể nhận tín hiệu từ các đèn hiệu (beacon).';

  @override
  String get esphomeSent => 'Đã gửi';

  @override
  String get esphomeNotsaved => 'Chưa lưu';

  @override
  String get settingEsphomeEnabledTitle => 'Bật ESPHome';

  @override
  String get settingEsphomeEnabledDescription =>
      'Cung cấp kiosk này cho Home Assistant dưới dạng một thiết bị ESPHome: các cảm biến và điều khiển của thiết bị trở thành thực thể gốc. Được tự động khám phá.';

  @override
  String get settingEsphomeEntitiesTitle => 'Hiển thị thực thể kiosk';

  @override
  String get settingEsphomeEntitiesDescription =>
      'Cung cấp các cảm biến và điều khiển của thiết bị này dưới dạng thực thể ESPHome.';

  @override
  String get settingEsphomeExcludedEntitiesTitle => 'Thực thể loại trừ';

  @override
  String get settingEsphomeExcludedEntitiesDescription =>
      'Chọn các thực thể muốn loại trừ khỏi Home Assistant. Tất cả thực thể khả dụng khác đều được hiển thị. Lưu thay đổi sẽ kết nối lại ESPHome.';

  @override
  String get settingEsphomeNodeNameTitle => 'Tên nút';

  @override
  String get settingEsphomeNodeNameDescription =>
      'Đặt tên cho kiosk này trên mạng và Home Assistant sẽ tạo tên hành động từ tên này. Đổi tên nút sẽ đổi tên các hành động đó.';

  @override
  String get settingEsphomeNodeNamePlaceholder => 'Đặt khi khởi động lần đầu';

  @override
  String get settingBtproxyKeyTitle => 'Khóa mã hóa';

  @override
  String get settingBtproxyKeyDescription =>
      'Dán khóa này vào Home Assistant khi được yêu cầu khóa mã hóa. Được tự động tạo khi khởi động lần đầu.';

  @override
  String get settingBtproxyKeyPlaceholder => 'Được tạo khi khởi động lần đầu';

  @override
  String get settingBtproxyPortTitle => 'Cổng API';

  @override
  String get settingBtproxyPortDescription =>
      'Cổng mà Home Assistant kết nối tới. Để trống để dùng cổng tiêu chuẩn của ESPHome là 6053.';

  @override
  String esphomeStartFailed(String error) {
    return 'Máy chủ ESPHome khởi động thất bại: $error';
  }

  @override
  String get esphomeExcludedInvalid => 'Chọn một danh sách ID thực thể.';

  @override
  String settingsMadeBy(String heart, String author) {
    return 'Tạo bằng $heart bởi $author';
  }

  @override
  String get settingsBuyCoffee => 'Mời tôi một ly cà phê';

  @override
  String get settingClapStrictnessTitle => 'Phát hiện vỗ tay';

  @override
  String get settingClapDetectionDescription =>
      'Mức Nghiêm ngặt yêu cầu tiếng vỗ tay to hơn và cách đều nhau. Phòng rộng cho phép tiếng vỗ tay có thời gian tắt dần trong phòng có tiếng vang.';

  @override
  String get gestureStrictnessStandard => 'Tiêu chuẩn';

  @override
  String get gestureStrictnessStrict => 'Nghiêm ngặt';

  @override
  String get gestureStrictnessLargeRoom => 'Phòng rộng';

  @override
  String get gestureOff => 'Cử chỉ đang tắt';

  @override
  String get gestureOffHelp =>
      'Tính năng Vô hiệu hóa cử chỉ đang bật trong cài đặt Chế độ kiosk.';

  @override
  String get gestureEmpty => 'Chưa cấu hình cử chỉ nào';

  @override
  String get gestureEmptyHelp =>
      'Cử chỉ sẽ kích hoạt hành động của nó mà không cần nút điều khiển hiển thị.';

  @override
  String get gestureDeleteTooltip => 'Xóa cử chỉ';

  @override
  String get gestureDeleteTitle => 'Xóa cử chỉ?';

  @override
  String gestureDeleteMessage(String trigger, String action) {
    return 'Xóa cử chỉ này? Trình kích hoạt: $trigger. Hành động: $action.';
  }

  @override
  String get gestureAdd => 'Thêm cử chỉ';

  @override
  String get gestureAddHelp => 'Chọn một cử chỉ và hành động mà nó kích hoạt.';

  @override
  String get gestureTouchHelp =>
      'Cử chỉ được quan sát chứ không bị chặn: các thao tác chạm cũng tác động tới bảng điều khiển, vì vậy các góc và hình dạng nhiều ngón tay giúp tránh kích hoạt nhầm trên bảng điều khiển.';

  @override
  String get gestureClapper => 'Nhận diện vỗ tay';

  @override
  String get gestureReadFailed => 'Không thể đọc cài đặt.';

  @override
  String get gestureHandGestures => 'Cử chỉ tay';

  @override
  String get settingHandGestureHoldSecondsTitle => 'Thời lượng nhấn giữ';

  @override
  String get settingHandGestureHoldSecondsDescription =>
      'Giữ nguyên cử chỉ ngón tay trong khoảng thời gian này trước khi hành động chạy. Tăng mức này để giảm kích hoạt nhầm.';

  @override
  String get gestureHoldInstant => 'Tức thì';

  @override
  String gestureHoldSeconds(String seconds) {
    return '$seconds giây';
  }

  @override
  String get gestureGroundControlVisionMatch => 'Ground Control Vision Match';

  @override
  String get settingGesturesFaceWhoTitle => 'Cử chỉ ngón tay dành cho';

  @override
  String get settingGesturesFaceWhoDescription =>
      'Với Người được chọn, cử chỉ Giơ ngón tay chỉ chạy khi một trong những người được chọn bên dưới được nhận diện tại kiosk.';

  @override
  String get gesturesFaceWhoOptionAnyone => 'Bất kỳ ai';

  @override
  String get gesturesFaceWhoOptionPeople => 'Người được chọn';

  @override
  String get settingGesturesFacePeopleTitle => 'Mọi người';

  @override
  String get settingGesturesFacePeopleDescription =>
      'Chọn những người có thể chạy cử chỉ ngón tay. Nếu không chọn ai, bất kỳ ai được nhận diện đều có thể sử dụng.';

  @override
  String get settingGroundControlEnabledTitle => 'Bật Ground Control';

  @override
  String get settingGroundControlEnabledDescriptionVisionMatch =>
      'Kết nối tới Kiosk Satellite Ground Control, ứng dụng chạy Voice Match và Vision Match trên một máy tính đủ cấu hình.';

  @override
  String get settingGroundControlAddressTitle => 'Địa chỉ';

  @override
  String get settingGroundControlAddressDescription =>
      'Để trống để tìm Ground Control trên mạng cục bộ. Nhập địa chỉ nếu Ground Control nằm trên mạng khác.';

  @override
  String get groundControlLooking => 'Đang tìm Ground Control trên mạng.';

  @override
  String get groundControlWaitingApproval => 'Đang chờ phê duyệt';

  @override
  String get groundControlApproveHint =>
      'Phê duyệt kiosk này trên trang Kiosks của ứng dụng Ground Control.';

  @override
  String get groundControlDeclined => 'Đã từ chối';

  @override
  String get groundControlDeclinedHint =>
      'Kiosk này đã bị từ chối trong ứng dụng Ground Control. Hãy phê duyệt trên trang Kiosks.';

  @override
  String get groundControlNotAccepted => 'Không được chấp nhận';

  @override
  String get groundControlUnsignedBuild =>
      'Bản dựng Kiosk Satellite này không thể kết nối tới Ground Control.';

  @override
  String get groundControlApp => 'Ứng dụng Ground Control';

  @override
  String get groundControlArchitecture => 'Kiến trúc';

  @override
  String get groundControlRunsOn => 'Chạy trên';

  @override
  String get groundControlFeatures => 'Tính năng';

  @override
  String get settingGroundControlVoiceMatchTitle => 'Voice Match';

  @override
  String get settingVisionMatchEnabledTitle => 'Vision Match';

  @override
  String get settingVisionMatchEnableTitle => 'Bật Vision Match';

  @override
  String get settingVisionMatchFaceDetectionTitle => 'Bật phát hiện khuôn mặt';

  @override
  String get settingVisionMatchHandGesturesTitle => 'Bật cử chỉ tay';

  @override
  String get visionMatchFeaturesHint =>
      'Nhận diện khuôn mặt, phát hiện khuôn mặt, cử chỉ tay và phát hiện hiện diện';

  @override
  String get settingVisionMatchEnabledDescriptionGroundControl =>
      'Phát hiện khuôn mặt, Cử chỉ tay và Nhận diện khuôn mặt. Cần có Ground Control.';

  @override
  String get settingVisionMatchFaceDetectionDescriptionGroundControl =>
      'Chạy phát hiện khuôn mặt trên Ground Control. Tắt để chạy trực tiếp trên thiết bị.';

  @override
  String get settingVisionMatchHandGesturesDescriptionGroundControl =>
      'Chạy phát hiện cử chỉ lòng bàn tay và ngón tay trên Ground Control. Tắt để chạy trực tiếp trên thiết bị.';

  @override
  String get settingVisionMatchFaceRecognitionTitle =>
      'Bật nhận diện khuôn mặt';

  @override
  String get settingVisionMatchFaceRecognitionDescriptionGroundControl =>
      'Nhận diện người đang nhìn vào kiosk và hiển thị trong cảm biến Face. Cần bật Phát hiện khuôn mặt trên Ground Control.';

  @override
  String get groundControlFaceRecognition => 'Nhận diện khuôn mặt';

  @override
  String get faceEnrollRowTitle => 'Đăng ký khuôn mặt';

  @override
  String get faceEnrollRowDescription =>
      'Chọn một người, sau đó làm theo các bước trên màn hình. Quá trình này mất khoảng nửa phút.';

  @override
  String get faceEnrollPickTitle => 'Khuôn mặt của ai?';

  @override
  String get faceEnrollNewPerson => 'Người mới';

  @override
  String get faceEnrollEnrolled => 'Đã đăng ký khuôn mặt';

  @override
  String get faceEnrollNameLabel => 'Tên';

  @override
  String get faceEnrollStart => 'Bắt đầu';

  @override
  String get settingVisionMatchFaceConfirmsVoiceTitle =>
      'Xác nhận giọng nói bằng khuôn mặt';

  @override
  String get settingVisionMatchFaceConfirmsVoiceDescription =>
      'Chấp nhận kết quả khớp giọng nói gần đúng khi khuôn mặt của cùng người đó được nhận diện tại kiosk. Chỉ người có mẫu giọng nói gần nhất mới có thể khớp theo cách này.';

  @override
  String get groundControlUsedElsewhere => 'Được sử dụng trong cài đặt khác';

  @override
  String get settingVisionMatchLinkFaceWhoDescription =>
      'Trình bảo vệ màn hình > Phát hiện khuôn mặt > Ground Control Vision Match';

  @override
  String get groundControlValueOn => 'Bật';

  @override
  String get groundControlValueOff => 'Tắt';

  @override
  String groundControlValuePeople(String option, String names) {
    return '$option: $names';
  }

  @override
  String get groundControlTagHint =>
      'Cài đặt của Ground Control. Tìm hiểu thêm';

  @override
  String get groundControlTagTitle => 'Cài đặt của Ground Control';

  @override
  String get groundControlTagVision =>
      'Cài đặt này cần Kiosk Satellite Ground Control. Ground Control là một ứng dụng riêng chạy trên máy tính trong nhà bạn. Cài đặt này sử dụng Nhận diện khuôn mặt và chỉ hiển thị khi Nhận diện khuôn mặt đang bật trong Cài đặt > Ground Control > Vision Match.';

  @override
  String get groundControlTagVoice =>
      'Cài đặt này cần Kiosk Satellite Ground Control. Ground Control là một ứng dụng riêng chạy trên máy tính trong nhà bạn. Cài đặt này sử dụng Voice Match và chỉ hiển thị khi Voice Match đang bật trong Cài đặt > Ground Control > Voice Match.';

  @override
  String get settingVisionMatchLinkKioskPinDescription =>
      'Chế độ kiosk > Ground Control Vision Match';

  @override
  String get settingVisionMatchLinkLockdownDescription =>
      'Chế độ khóa chặt > Ground Control Vision Match';

  @override
  String get groundControlRecognitionCards => 'Thẻ nhận diện';

  @override
  String get settingVisionMatchShowArrivalsTitle => 'Hiển thị người đến';

  @override
  String get settingVisionMatchShowArrivalsDescription =>
      'Hiển thị thẻ kèm ảnh và tên khi có người được nhận diện tại kiosk. Thẻ sẽ hiển thị lại cho cùng người đó sau khi họ rời đi một phút.';

  @override
  String get settingVisionMatchShowActionsTitle =>
      'Hiển thị hành động khuôn mặt';

  @override
  String get settingVisionMatchShowActionsGeneralDescription =>
      'Hiển thị một thẻ nhỏ mỗi khi có thay đổi trên kiosk nhờ nhận diện được khuôn mặt.';

  @override
  String get settingVisionMatchCardPositionTitle => 'Vị trí thẻ';

  @override
  String get settingVisionMatchCardPositionDescription =>
      'Góc màn hình nơi cả hai thẻ hiển thị. Khi bản xem trước camera đang mở, các thẻ sẽ hiển thị bên cạnh bản xem trước.';

  @override
  String get recognitionCardPinSkipped => 'Đã bỏ qua mã PIN';

  @override
  String get recognitionCardLockdownOff => 'Đã tắt Chế độ khóa chặt';

  @override
  String get recognitionCardVoiceConfirmed => 'Đã xác nhận giọng nói';

  @override
  String get recognitionCardCalendarFocused => 'Đã ưu tiên lịch';

  @override
  String get recognitionCardGlanceActionAllowed => 'Cho phép thao tác chạm';

  @override
  String get settingVisionMatchPresenceSensorsTitle => 'Cảm biến hiện diện';

  @override
  String get settingVisionMatchPresenceSensorsDescription =>
      'Thêm các cảm biến Presence và Looking at the kiosk vào Home Assistant. Camera luôn bật và kiểm tra khuôn mặt bất cứ khi nào có chuyển động, ngay cả khi tắt màn hình.';

  @override
  String get settingVisionMatchLinkGestureWhoDescription =>
      'Cử chỉ > Ground Control Vision Match';

  @override
  String get settingVisionMatchLinkGlanceWhoDescription =>
      'Trình bảo vệ màn hình > Xem nhanh > Ground Control Vision Match';

  @override
  String get settingVisionMatchLinkCalendarFocusDescription =>
      'Lịch > Ground Control Vision Match';

  @override
  String get haCustomPages => 'Trang tùy chỉnh';

  @override
  String get haCustomPagesHintDashboard =>
      'Các trang HTML tùy chỉnh của bạn được hiển thị như một bảng điều khiển';

  @override
  String get settingHaCustomPagesSocketTitle =>
      'Chia sẻ kết nối Home Assistant';

  @override
  String get settingHaCustomPagesSocketDescription =>
      'Các trang tùy chỉnh giao tiếp với Home Assistant thông qua kết nối của kiosk mà không cần đặt mã thông báo trong trang.';

  @override
  String get haCustomPagesAdd => 'Thêm trang';

  @override
  String get haCustomPagesEmptyAnyServer =>
      'Thêm các trang HTML từ thư mục www của Home Assistant hoặc từ máy chủ khác để chọn chúng như một bảng điều khiển.';

  @override
  String get haCustomPagesGuide => 'Hướng dẫn tạo trang tùy chỉnh';

  @override
  String get haCustomPagesGuideHint =>
      'Cách xây dựng một trang giao tiếp với Home Assistant.';

  @override
  String get haCustomPageAddTitle => 'Thêm trang tùy chỉnh';

  @override
  String get haCustomPageEditTitle => 'Sửa trang tùy chỉnh';

  @override
  String get haCustomPageName => 'Tên';

  @override
  String get haCustomPageLocation => 'Đường dẫn hoặc URL';

  @override
  String get haCustomPageLocationHint =>
      'Một tập tin trong thư mục www của Home Assistant, chẳng hạn như /local/dashboard.html, hoặc URL của một trang trên máy chủ khác.';

  @override
  String get haCustomPageNameMissing => 'Nhập tên.';

  @override
  String get haCustomPageLocationInvalid =>
      'Nhập đường dẫn thuộc /local/ hoặc URL http hay https.';

  @override
  String get haCustomPageDuplicate =>
      'Một trang khác đã sử dụng đường dẫn này.';

  @override
  String get haCustomPageNotFound =>
      'Home Assistant không có tập tin nào tại đường dẫn này.';

  @override
  String get haCustomPageUrlNotFound =>
      'Máy chủ không có trang nào tại URL này.';

  @override
  String get haCustomPageUnreachable => 'Không thể kết nối tới Home Assistant.';

  @override
  String get haCustomPageUrlUnreachable => 'Không thể kết nối tới máy chủ.';

  @override
  String haCustomPageStatus(String code) {
    return 'Home Assistant phản hồi với mã HTTP $code.';
  }

  @override
  String haCustomPageUrlStatus(String code) {
    return 'Máy chủ phản hồi với mã HTTP $code.';
  }

  @override
  String get settingHaHoldModeTitle => 'Chế độ giữ';

  @override
  String get settingHaHoldModeDescription =>
      'Giữ chế độ xem hiện tại trên màn hình: trình bảo vệ màn hình, xoay vòng chế độ xem bảng điều khiển và bộ hẹn giờ quay về trang chính sẽ tạm dừng cho đến khi tắt.';

  @override
  String get settingHaHoldReleaseMinutesTitle => 'Tự động kết thúc giữ sau';

  @override
  String get settingHaHoldReleaseMinutesDescription =>
      'Tự động tắt chế độ giữ sau thời gian đã đặt. Đặt thành 0 để giữ cho đến khi tắt thủ công.';

  @override
  String get haHoldHint => 'Ghim chế độ xem hiện tại, tự động nhả, mục menu';

  @override
  String get haNever => 'Không bao giờ';

  @override
  String haMinutes(String minutes) {
    return '$minutes phút';
  }

  @override
  String haHours(String hours) {
    return '$hours giờ';
  }

  @override
  String haHoursMinutes(String hours, String minutes) {
    return '$hours giờ $minutes phút';
  }

  @override
  String get settingDisableSuspendTitle => 'Duy trì kết nối ở chế độ nền';

  @override
  String get settingDisableSuspendDescription =>
      'Tắt cài đặt \"Tạm ngưng kết nối nền\" của Home Assistant, vốn sẽ ngắt kết nối vài phút sau khi tắt màn hình.';

  @override
  String get settingFreezeOnScreensaverTitle =>
      'Tạm dừng bảng điều khiển khi bật trình bảo vệ màn hình';

  @override
  String get settingFreezeOnScreensaverDescription =>
      'Ngừng vẽ bảng điều khiển trong lúc trình bảo vệ màn hình che phủ, giúp giảm mức sử dụng CPU và GPU; kết nối vẫn được duy trì. Không áp dụng cho trình bảo vệ màn hình Làm mờ.';

  @override
  String get settingWsFilterTitle => 'Lọc cập nhật bảng điều khiển';

  @override
  String get settingWsFilterDescription =>
      'Chỉ xử lý cập nhật cho các thực thể trên chế độ xem hiện tại, giúp giảm giật lag trên máy tính bảng cấu hình yếu. Các chế độ xem không thể phân giải sẽ không bị lọc.';

  @override
  String get settingPauseDashboardCamerasTitle =>
      'Tạm dừng luồng camera trên bảng điều khiển HA khi bật trình bảo vệ màn hình';

  @override
  String get settingPauseDashboardCamerasDescription =>
      'Tạm dừng các luồng camera đã tắt tiếng được hỗ trợ trên bảng điều khiển Home Assistant trong lúc trình bảo vệ màn hình che phủ. Luồng sẽ kết nối lại khi trình bảo vệ màn hình đóng. Không ảnh hưởng đến camera thiết bị hoặc tính năng Luồng camera.';

  @override
  String get haOptimizations => 'Tối ưu hóa';

  @override
  String get haOptimizationsHint =>
      'Kết nối nền, tạm dừng bảng điều khiển và camera, bộ lọc cập nhật';

  @override
  String get haScanUnavailable =>
      'Chi tiết quét không khả dụng cho chế độ xem hiện tại.';

  @override
  String get haScanDetails => 'Chi tiết quét bảng điều khiển';

  @override
  String haWatchedTitle(String count) {
    return 'Thực thể đang theo dõi ($count)';
  }

  @override
  String get haWatched => 'Thực thể đang theo dõi';

  @override
  String get haEntityListUnavailable =>
      'Danh sách thực thể hiện không khả dụng.';

  @override
  String haWatching(String count) {
    return 'Đang theo dõi $count thực thể trên chế độ xem này.';
  }

  @override
  String get haNoUpdates => 'Không có cập nhật nào trong phút vừa qua.';

  @override
  String haFiltered(String percent, String dropped, String total) {
    return 'Đã lọc $percent% cập nhật trong phút vừa qua ($dropped trên $total).';
  }

  @override
  String get haRawUpdates =>
      'Một thành phần nào đó trên trang này vẫn nhận mọi cập nhật thực thể, nên việc lọc sẽ tiết kiệm ít hơn tại đây.';

  @override
  String get haAllStates =>
      'Chế độ xem này đọc tất cả trạng thái thực thể, nên các cập nhật của nó không bị lọc.';

  @override
  String get haUnknownEntities =>
      'Không thể xác định các thực thể của chế độ xem này, nên các cập nhật của nó không bị lọc.';

  @override
  String get haWaiting => 'Đang chờ tải bảng điều khiển…';

  @override
  String get haShowScan => 'Hiển thị chi tiết quét.';

  @override
  String haThreshold(String count) {
    return 'Chế độ xem này sử dụng $count thực thể, vượt quá ngưỡng lọc. Tính năng lọc đã bị tắt.';
  }

  @override
  String get haCustomPageFilter => 'Không sử dụng trên trang tùy chỉnh.';

  @override
  String get settingHaReturnHomeEnabledTitle =>
      'Quay về chế độ xem bảng điều khiển chính';

  @override
  String get settingHaReturnHomeEnabledDescription =>
      'Quay lại bảng điều khiển đã cấu hình ở trên sau một khoảng thời gian không hoạt động.';

  @override
  String get settingHaReturnHomeSecondsTitle => 'Quay lại sau (giây)';

  @override
  String get settingHaReturnHomeSecondsDescription =>
      'Thời gian không hoạt động trước khi kiosk quay lại.';

  @override
  String get haReturnHint => 'Quay về chế độ xem chính khi để nhàn rỗi';

  @override
  String get haReturnDisabled =>
      'Đã tắt khi tính năng Xoay vòng chế độ xem bảng điều khiển đang bật.';

  @override
  String get haReturnNoPath =>
      'Bảng điều khiển đã cấu hình không có đường dẫn chế độ xem để quay lại.';

  @override
  String haReturnPath(String path) {
    return 'Quay lại \"$path\" sau khi hết thời gian chờ.';
  }

  @override
  String get haReturnCompass =>
      'Với điều hướng La bàn, mỗi chế độ xem bảng điều khiển trong bố cục sẽ quay lại chế độ xem được chọn cho nó sau khi hết thời gian chờ.';

  @override
  String get settingHaRotationEnabledTitle =>
      'Bật xoay vòng chế độ xem bảng điều khiển';

  @override
  String get settingHaRotationEnabledDescription =>
      'Chuyển tuần tự qua các chế độ xem bảng điều khiển đã chọn theo vòng lặp vô tận, hiển thị mỗi chế độ xem trong số giây đã chọn.';

  @override
  String get settingHaRotationSecondsTitle => 'Số giây mỗi chế độ xem';

  @override
  String get settingHaRotationSecondsDescription =>
      'Thời gian mỗi chế độ xem hiển thị trên màn hình.';

  @override
  String get settingHaRotationPauseSecondsTitle =>
      'Tạm dừng xoay vòng khi tương tác (giây)';

  @override
  String get settingHaRotationPauseSecondsDescription =>
      'Chạm vào màn hình sẽ tạm dừng xoay vòng trong khoảng thời gian này và mỗi lần chạm sẽ bắt đầu lại bộ đếm ngược. Tương tác bằng giọng nói sẽ tạm dừng cho đến khi kết thúc. Đặt 0 để tiếp tục xoay vòng ngay cả khi chạm.';

  @override
  String get settingHaRotationCrossfadeTitle =>
      'Làm mờ chuyển tiếp giữa các chế độ xem';

  @override
  String get settingHaRotationCrossfadeDescription =>
      'Làm mờ dần về nền rồi hiện dần chế độ xem tiếp theo thay vì chuyển ngay lập tức. Khi chuyển sang bảng điều khiển khác hoặc trang bên ngoài vẫn sẽ chuyển ngay lập tức.';

  @override
  String get settingHaRotationFadeSecondsTitle => 'Thời lượng làm mờ (giây)';

  @override
  String get settingHaRotationFadeSecondsDescription =>
      'Tổng thời gian mờ dần và hiện dần. Việc tải chế độ xem tiếp theo có thể tốn thêm thời gian, đặc biệt ở lần truy cập đầu tiên.';

  @override
  String get haRotation => 'Xoay vòng chế độ xem bảng điều khiển';

  @override
  String get haRotationHint =>
      'Chuyển tuần tự qua các chế độ xem, thời gian dừng, hiệu ứng mờ';

  @override
  String get haExternalPages => 'Trang bên ngoài';

  @override
  String get haFadeError => 'Chọn thời lượng làm mờ từ 0,2 đến 5 giây.';

  @override
  String get haPauseRemoteHelp =>
      'Thao tác chạm sẽ tạm dừng xoay vòng trong khoảng thời gian này; mỗi lần chạm sẽ đặt lại bộ đếm. Tương tác giọng nói luôn tạm dừng cho đến khi kết thúc. Đặt 0 để tiếp tục xoay vòng.';

  @override
  String get settingHaUrlTitle => 'URL cơ sở Home Assistant';

  @override
  String get settingHaUrlDescription =>
      'Ví dụ: https://homeassistant.local:8123, không kèm đường dẫn bảng điều khiển.';

  @override
  String get settingHaTokenTitle => 'Mã thông báo truy cập dài hạn';

  @override
  String get settingHaTokenDescription =>
      'Được tạo trong hồ sơ HA của bạn → Bảo mật.';

  @override
  String get settingHaAutoLoginTitle => 'Tự động đăng nhập';

  @override
  String get settingHaAutoLoginDescription =>
      'Đăng nhập vào bảng điều khiển bằng mã thông báo truy cập ở trên thay vì hiển thị trang đăng nhập Home Assistant.';

  @override
  String get haValidate => 'Xác thực';

  @override
  String get haValidateConnection => 'Xác thực kết nối';

  @override
  String get haChecking => 'Đang kiểm tra…';

  @override
  String get haConnected => 'Đã kết nối';

  @override
  String get haConnectedRemote => 'Đã kết nối.';

  @override
  String get haNotValidated =>
      'Chưa xác thực. Các cài đặt bên dưới sẽ mở khóa sau khi kết nối được kiểm tra thành công.';

  @override
  String get haConnectFailed => 'Không thể kết nối.';

  @override
  String get haNotConfigured =>
      'Chưa cấu hình URL và mã thông báo Home Assistant';

  @override
  String get haInvalidToken => 'mã thông báo không hợp lệ';

  @override
  String haUnreachable(String error) {
    return 'Không thể kết nối tới Home Assistant: $error';
  }

  @override
  String get haProxy => 'Proxy ngữ cảnh bảo mật';

  @override
  String get haProxyHelp =>
      'Định tuyến Home Assistant dùng http thuần túy qua một proxy trong ứng dụng để trình duyệt mở khóa micrô và các tính năng chỉ dành cho https khác. Chỉ dùng cho URL http.';

  @override
  String get haProxyRemoteHelp =>
      'Định tuyến Home Assistant dùng http thuần túy qua một proxy bên trong ứng dụng để trình duyệt mở khóa micrô và các tính năng chỉ dành cho https khác. Chỉ khả dụng cho URL http.';

  @override
  String get haProxyNotice =>
      'URL Home Assistant này sử dụng http thuần túy và trình duyệt sẽ chặn micrô cùng các tính năng khác trên trang http. Kiosk Satellite sẽ định tuyến bảng điều khiển qua một proxy bảo mật bên trong ứng dụng để mọi thứ hoạt động. Bạn có thể cần đăng nhập lại vào Home Assistant.';

  @override
  String get haProxyRemoteNotice =>
      'URL Home Assistant này sử dụng http thuần túy và trình duyệt sẽ chặn micrô cùng các tính năng khác trên trang http. Kiosk Satellite sẽ định tuyến bảng điều khiển qua một proxy bảo mật bên trong ứng dụng để mọi thứ hoạt động. Bạn có thể cần đăng nhập lại vào Home Assistant trên máy tính bảng.';

  @override
  String get haDashboard => 'Bảng điều khiển';

  @override
  String get haChooseView => 'Chọn chế độ xem';

  @override
  String get settingHaThemeTitle => 'Giao diện';

  @override
  String get settingHaThemeDescription =>
      'Sáng hoặc tối cho bảng điều khiển Home Assistant, cũng có thể đặt từ thực thể Theme trong Home Assistant. Tự động sẽ tuân theo các cài đặt bên dưới.';

  @override
  String get settingThemeMatchAppTitle =>
      'Đồng bộ hóa giao diện Home Assistant với Kiosk Satellite';

  @override
  String get settingThemeMatchAppDescription =>
      'Tự động khớp giao diện Home Assistant với giao diện Kiosk Satellite của bạn.';

  @override
  String get settingThemeAutoTitle =>
      'Khớp giao diện theo thời gian trong ngày';

  @override
  String get settingThemeAutoDescription =>
      'Chuyển đổi Home Assistant giữa sáng và tối theo lịch trình. Giữ nguyên giao diện đã chọn, chỉ chuyển đổi biến thể sáng/tối của giao diện đó.';

  @override
  String get settingThemeDarkAtTitle => 'Giao diện tối lúc';

  @override
  String get settingThemeDarkAtDescription =>
      'Giờ địa phương để chuyển sang giao diện tối.';

  @override
  String get settingThemeLightAtTitle => 'Giao diện sáng lúc';

  @override
  String get settingThemeLightAtDescription =>
      'Giờ địa phương để chuyển lại sang giao diện sáng.';

  @override
  String get settingThemeAutoAppTitle =>
      'Đồng thời chuyển đổi giao diện ứng dụng';

  @override
  String get settingThemeAutoAppDescription =>
      'Chuyển đổi giao diện riêng của Kiosk Satellite (menu, cài đặt) cùng lúc với thay đổi theo lịch trình của Home Assistant.';

  @override
  String get haThemeHint =>
      'Khớp với ứng dụng, hoặc chuyển đổi tối và sáng theo lịch trình';

  @override
  String get haThemeAuto => 'Tự động';

  @override
  String get settingHaKioskModeTitle => 'Chế độ HA kiosk';

  @override
  String get settingHaKioskModeDescription =>
      'Ẩn thanh tiêu đề và thanh bên của Home Assistant. Áp dụng ngay lập tức.';

  @override
  String get settingHaKioskHideHeaderTitle => 'Ẩn thanh tiêu đề';

  @override
  String get settingHaKioskHideHeaderDescription =>
      'Ẩn thanh công cụ bảng điều khiển và các thẻ chế độ xem khi chế độ HA kiosk đang bật. Tắt tùy chọn này nếu bạn chuyển đổi chế độ xem từ thanh tiêu đề.';

  @override
  String get settingHaKioskHideSidebarTitle => 'Ẩn thanh bên';

  @override
  String get settingHaKioskHideSidebarDescription =>
      'Ẩn thanh bên điều hướng khi chế độ HA kiosk đang bật.';

  @override
  String get settingHaDashboardCarouselTitle =>
      'Bật băng chuyền bảng điều khiển';

  @override
  String get settingHaDashboardCarouselDescription =>
      'Vuốt sang trái hoặc phải trên bảng điều khiển để di chuyển giữa các chế độ xem. Thao tác vuốt trên thanh trượt, bản đồ và thẻ cuộn vẫn giữ nguyên.';

  @override
  String get settingHaCarouselOverCardsTitle => 'Bắt cử chỉ vuốt trên thẻ';

  @override
  String get settingHaCarouselOverCardsDescription =>
      'Chuyển đổi chế độ xem ngay cả khi thao tác vuốt bắt đầu trên thẻ có phản hồi vuốt. Thanh trượt vẫn hoạt động bình thường.';

  @override
  String get settingHaHapticsTitle => 'Bật phản hồi xúc giác';

  @override
  String get settingHaHapticsDescription =>
      'Rung khi sử dụng nút bấm, công tắc, thẻ, thanh trượt và núm điều chỉnh nhiệt độ. Yêu cầu thiết bị có mô-tơ rung.';

  @override
  String get settingHaHapticsStrengthTitle => 'Cường độ rung';

  @override
  String get settingHaHapticsStrengthDescription => 'Mức độ rung mạnh hay nhẹ.';

  @override
  String get settingHaTapSoundTitle => 'Phát âm thanh chạm';

  @override
  String get settingHaTapSoundDescription =>
      'Phát âm thanh chạm tiêu chuẩn khi sử dụng nút bấm, công tắc, thẻ, thanh trượt và núm điều chỉnh nhiệt độ.';

  @override
  String get settingHaTapSoundVolumeTitle => 'Âm lượng âm thanh chạm';

  @override
  String get settingHaTapSoundVolumeDescription =>
      'Mức âm lượng phát âm thanh chạm.';

  @override
  String get haUserInterface => 'Giao diện người dùng';

  @override
  String get haInterfaceHint =>
      'Chế độ kiosk, băng chuyền bảng điều khiển, phản hồi xúc giác, âm thanh chạm';

  @override
  String get haHaptics => 'Phản hồi xúc giác';

  @override
  String get haVibrationLight => 'Nhẹ';

  @override
  String get haVibrationMedium => 'Vừa';

  @override
  String get haVibrationStrong => 'Mạnh';

  @override
  String get settingHomeLauncherEnabledTitle => 'Đặt làm màn hình chính';

  @override
  String get settingHomeLauncherEnabledDescription =>
      'Đăng ký Kiosk Satellite làm màn hình chính của thiết bị: kiosk sẽ khởi chạy khi khởi động máy và mọi thao tác nhấn nút Trang chính đều quay về ứng dụng. Tự động tắt và khôi phục trình khởi chạy trước đó nếu ứng dụng khởi động thất bại nhiều lần.';

  @override
  String get settingHomeKeepPinningTitle => 'Giữ ghim màn hình';

  @override
  String get settingHomeKeepPinningDescription =>
      'Ghim màn hình ngay cả khi Kiosk Satellite là màn hình chính. Chặn màn hình ứng dụng gần đây và nút quay lại ở cấp hệ thống, nhưng sẽ hiển thị lại hộp thoại xác nhận ghim trên các thiết bị không có quyền chủ sở hữu thiết bị.';

  @override
  String get kioskHomeScreen => 'Màn hình chính';

  @override
  String get kioskCheckingDevice => 'Đang kiểm tra thiết bị...';

  @override
  String get kioskFireOs =>
      'Fire OS không cho phép thay thế trình khởi chạy mặc định.';

  @override
  String get kioskUnsupported =>
      'Thiết bị này không cho phép thay đổi màn hình chính.';

  @override
  String get kioskRecovered =>
      'Đã tự động tắt sau nhiều lần khởi động thất bại; trình khởi chạy trước đó đã được khôi phục. Hãy bật lại công tắc để thử lại.';

  @override
  String get kioskHeld =>
      'Kiosk Satellite đang là màn hình chính. Kiosk sẽ khởi chạy khi khởi động máy và mọi thao tác nhấn nút Trang chính đều quay về ứng dụng.';

  @override
  String get kioskDisabled =>
      'Chưa phải là màn hình chính. Hãy bật Đặt làm màn hình chính ở trên.';

  @override
  String get kioskWaiting =>
      'Chưa phải là màn hình chính hiện tại: thiết bị đang chờ xác nhận.';

  @override
  String get kioskOpenHomeSettings => 'Mở cài đặt màn hình chính';

  @override
  String get kioskSetDefault => 'Đặt làm mặc định';

  @override
  String get kioskActive => 'Đang hoạt động';

  @override
  String get kioskNotHome => 'Không phải màn hình chính.';

  @override
  String get kioskWaitingRemote =>
      'Đang chờ xác nhận trên thiết bị: hộp thoại hệ thống hoặc cài đặt màn hình chính đang mở tại đó.';

  @override
  String get kioskSetDevice => 'Đặt trên thiết bị';

  @override
  String get settingIntercomAnswerModeTitle => 'Chế độ trả lời';

  @override
  String get settingIntercomAnswerModeDescription =>
      'Đổ chuông sẽ hiển thị lời nhắc trên màn hình. Trả lời tự động sẽ mở cuộc gọi sau một tiếng chuông báo.';

  @override
  String get settingIntercomRingSecondsTitle => 'Đổ chuông trong';

  @override
  String get settingIntercomRingSecondsDescription =>
      'Thời gian cuộc gọi đổ chuông trước khi tính là cuộc gọi nhỡ.';

  @override
  String get settingIntercomRingSoundTitle => 'Âm thanh chuông';

  @override
  String get settingIntercomRingSoundVolumeDescription =>
      'Phát ở mức âm lượng chuông.';

  @override
  String get settingIntercomRingVolumeTitle => 'Âm lượng chuông';

  @override
  String get settingIntercomRingVolumeDescription =>
      'Mức âm lượng chuông cuộc gọi, tách biệt với âm lượng đa phương tiện.';

  @override
  String get settingIntercomAcceptAnnouncementsTitle => 'Chấp nhận thông báo';

  @override
  String get settingIntercomAcceptAnnouncementsDescription =>
      'Phát Thông báo tới tất cả từ các kiosk khác.';

  @override
  String get intercomOptionAnswerRing => 'Đổ chuông';

  @override
  String get intercomOptionAnswerAuto => 'Trả lời tự động';

  @override
  String get intercomOptionAnswerDnd => 'Không làm phiền';

  @override
  String get intercomOptionAnswer15 => '15 giây';

  @override
  String get intercomOptionAnswer30 => '30 giây';

  @override
  String get intercomOptionAnswer45 => '45 giây';

  @override
  String get intercomOptionAnswer60 => '60 giây';

  @override
  String get intercomAnswerSection => 'Trả lời';

  @override
  String get settingIntercomEnabledTitle => 'Bật liên lạc nội bộ';

  @override
  String get settingIntercomEnabledDescription =>
      'Gọi các kiosk khác trên mạng này và nhận cuộc gọi từ chúng.';

  @override
  String get settingIntercomKeyTitle => 'Khóa liên lạc nội bộ';

  @override
  String get settingIntercomKeyDescription =>
      'Các kiosk có cùng khóa có thể gọi cho nhau. Quản lý đội thiết bị có thể đồng bộ hóa khóa này.';

  @override
  String get settingIntercomKeyPlaceholder =>
      'Được tạo khi bật liên lạc nội bộ';

  @override
  String get intercomNeedsAdmin => 'Liên lạc nội bộ cần bật quản trị từ xa';

  @override
  String get intercomAdminHelp =>
      'Các kiosk tìm và kết nối với nhau thông qua tính năng này. Hãy bật Quản lý từ xa và Tìm kiosk khác trong mục Thiết bị, sau đó quay lại.';

  @override
  String get intercomChangeKey => 'Đổi khóa';

  @override
  String get intercomChangeKeyHelp =>
      'Dán khóa từ một kiosk khác hoặc tạo khóa mới.';

  @override
  String get intercomChange => 'Đổi';

  @override
  String get intercomKeyWarning =>
      'Các kiosk dùng khóa này có thể gọi cho nhau. Tạo khóa mới sẽ ngắt kết nối kiosk này khỏi các thiết bị khác cho đến khi chúng cũng nhận được khóa mới.';

  @override
  String get intercomRegenerate => 'Tạo lại';

  @override
  String get intercomKeyChanged => 'Đã đổi khóa';

  @override
  String get intercomNotSet => 'Chưa đặt';

  @override
  String get intercomOpen => 'Mở';

  @override
  String get settingIntercomTlsTitle => 'Mã hóa liên lạc';

  @override
  String get settingIntercomTlsDescription =>
      'Sử dụng TLS để mã hóa các cuộc gọi liên lạc nội bộ giữa các kiosk. Tất cả kiosk tham gia cuộc gọi đều cần bật tính năng này.';

  @override
  String get intercomKiosks => 'Kiosk';

  @override
  String get intercomRosterHelp =>
      'Các kiosk được tìm thấy và thành viên đội thiết bị đã lưu. Kiosk sẵn sàng khi có thể kết nối với tính năng liên lạc nội bộ đang bật, dùng chung khóa và khớp cài đặt mã hóa.';

  @override
  String get intercomNoOther => 'Không tìm thấy kiosk nào khác';

  @override
  String get intercomRosterDeviceHelp =>
      'Các kiosk đang bật Quản lý từ xa và Tìm kiosk khác sẽ hiển thị tại đây.';

  @override
  String get intercomNoneHeard => 'Không tìm thấy kiosk nào';

  @override
  String get intercomRosterRemoteHelp =>
      'Các kiosk sẽ xuất hiện thông qua tìm kiếm trên mạng hoặc danh sách thành viên đội thiết bị đã lưu. Phải bật Quản lý từ xa và Tìm kiosk khác.';

  @override
  String get intercomReady => 'Sẵn sàng';

  @override
  String get intercomOff => 'Liên lạc nội bộ đang tắt';

  @override
  String get intercomDifferentKey => 'Khóa khác';

  @override
  String get intercomUnreachable => 'Không thể kết nối';

  @override
  String get intercomOffline => 'Ngoại tuyến';

  @override
  String get intercomChecking => 'Đang kiểm tra…';

  @override
  String get settingIntercomTalkModeTitle => 'Chế độ đàm thoại';

  @override
  String get settingIntercomTalkModeDescription =>
      'Nhấn để nói sẽ truyền âm thanh khi nhấn giữ nút. Rảnh tay sẽ giữ micrô mở trong suốt cuộc gọi.';

  @override
  String get intercomOptionTalkPtt => 'Nhấn để nói';

  @override
  String get intercomOptionTalkHandsfree => 'Rảnh tay';

  @override
  String get settingIntercomMaxCallMinutesTitle => 'Thời lượng cuộc gọi tối đa';

  @override
  String get settingIntercomMaxCallMinutesDescription =>
      'Cuộc gọi sẽ tự động kết thúc sau khoảng thời gian này.';

  @override
  String get intercomOptionCallUnlimited => 'Không giới hạn';

  @override
  String get intercomOptionCall1 => '1 phút';

  @override
  String get intercomOptionCall2 => '2 phút';

  @override
  String get intercomOptionCall5 => '5 phút';

  @override
  String get intercomOptionCall10 => '10 phút';

  @override
  String get intercomOptionCall15 => '15 phút';

  @override
  String get intercomOptionCall20 => '20 phút';

  @override
  String get intercomOptionCall30 => '30 phút';

  @override
  String get intercomOptionCall45 => '45 phút';

  @override
  String get intercomOptionCall60 => '60 phút';

  @override
  String get settingIntercomHangupKeyTitle => 'Ngắt cuộc gọi khi nhấn nút này';

  @override
  String get settingIntercomHangupKeyDescription =>
      'Trong khi gọi, nút này sẽ kết thúc cuộc gọi thay vì thực hiện hành động thông thường.';

  @override
  String get intercomOptionHangupOff => 'Tắt';

  @override
  String get intercomOptionHangupVolumeUp => 'Tăng âm lượng';

  @override
  String get intercomOptionHangupVolumeDown => 'Giảm âm lượng';

  @override
  String get intercomOptionHangupMute => 'Tắt tiếng';

  @override
  String get intercomOptionHangupHelp => 'Trợ giúp';

  @override
  String get settingIntercomHangupKeyRingingTitle =>
      'Nút ngắt cuộc gọi khi đang đổ chuông';

  @override
  String get settingIntercomHangupKeyRingingDescription =>
      'Hành động của nút này khi có cuộc gọi đổ chuông tại đây.';

  @override
  String get intercomOptionHangupRingingAnswer => 'Chấp nhận';

  @override
  String get intercomOptionHangupRingingDecline => 'Từ chối';

  @override
  String get intercomOptionHangupRingingIgnore => 'Bỏ qua';

  @override
  String get settingIntercomCallButtonsTitle => 'Nút gọi';

  @override
  String get settingIntercomCallButtonsDescription =>
      'Các nút trên màn hình của kiosk bạn gọi. Chạm vào nút sẽ chạy hành động trên kiosk này.';

  @override
  String get intercomCallButtonsAdd => 'Thêm nút';

  @override
  String get intercomCallButtonIcon => 'Biểu tượng';

  @override
  String get intercomTalkSection => 'Đàm thoại';

  @override
  String get settingIntercomVideoTitle => 'Cuộc gọi video';

  @override
  String get settingIntercomVideoDescription =>
      'Gửi và hiển thị video trong cuộc gọi.';

  @override
  String get settingIntercomVideoQualityTitle => 'Chất lượng video';

  @override
  String get settingIntercomVideoQualityDescription =>
      'Chất lượng cao hơn sẽ sử dụng nhiều CPU hơn.';

  @override
  String get intercomOptionVideoLow => 'Thấp';

  @override
  String get intercomOptionVideoMedium => 'Trung bình';

  @override
  String get intercomOptionVideoHigh => 'Cao';

  @override
  String get intercomVideoSection => 'Video';

  @override
  String get settingIntercomAutoAnswerCameraTitle => 'Trả lời với camera bật';

  @override
  String get settingIntercomAutoAnswerCameraDescription =>
      'Cuộc gọi video được trả lời tự động sẽ mở với camera đang bật.';

  @override
  String get settingKioskAllowDrawerTitle =>
      'Cho phép menu với hành động nhanh';

  @override
  String get settingKioskAllowQuickControlsDescription =>
      'Hiển thị menu mà không cần cử chỉ thoát hoặc mã PIN, giới hạn ở các hành động được chọn bên dưới. Ở kiểu điều hướng Cổ điển, vuốt từ cạnh màn hình sẽ mở menu. Ở kiểu La bàn, đó là chế độ xem Điều khiển nhanh.';

  @override
  String get settingKioskAllowDashboardTitle => 'Bảng điều khiển';

  @override
  String get settingKioskAllowDashboardDescription => 'Tải lại trang bắt đầu.';

  @override
  String get settingKioskAllowHaKioskTitle => 'Chế độ HA Kiosk';

  @override
  String get settingKioskAllowHaKioskDescription =>
      'Hiện hoặc ẩn thanh tiêu đề và thanh bên của Home Assistant.';

  @override
  String get settingKioskAllowCameraTitle => 'Chế độ xem camera';

  @override
  String get settingKioskAllowCameraDescription =>
      'Mở chế độ xem camera mặc định.';

  @override
  String get settingKioskAllowIntercomTitle => 'Liên lạc nội bộ';

  @override
  String get settingKioskAllowIntercomDescription =>
      'Gọi các kiosk khác từ menu kiosk.';

  @override
  String get settingKioskAllowMusicTitle => 'Music Assistant';

  @override
  String get settingKioskAllowMusicDescription =>
      'Mở giao diện web Music Assistant.';

  @override
  String get settingKioskAllowSendspinPlayerTitle => 'Trình phát nổi';

  @override
  String get settingKioskAllowSendspinPlayerDescription =>
      'Hiện hoặc ẩn trình phát nổi và mở Đang phát.';

  @override
  String get settingKioskAllowScreensaverTitle =>
      'Bắt đầu trình bảo vệ màn hình';

  @override
  String get settingKioskAllowScreensaverDescription =>
      'Bắt đầu trình bảo vệ màn hình ngay bây giờ.';

  @override
  String get settingKioskAllowHoldTitle => 'Chế độ giữ';

  @override
  String get settingKioskAllowHoldDescription => 'Bật hoặc tắt chế độ giữ.';

  @override
  String get settingKioskAllowLockdownTitle => 'Chế độ khóa chặt';

  @override
  String get settingKioskAllowLockdownDescription =>
      'Khóa màn hình cho đến khi dùng cử chỉ thoát hoặc mở khóa từ xa.';

  @override
  String get settingKioskAllowThemeTitle => 'Bộ chọn giao diện';

  @override
  String get settingKioskAllowThemeDescription =>
      'Chuyển đổi giữa giao diện sáng và tối.';

  @override
  String get settingKioskAllowAppsTitle => 'Ứng dụng';

  @override
  String get settingKioskAllowAppsDescription =>
      'Mở trình khởi chạy ứng dụng. Khi bật Vô hiệu hóa nút Trang chính, việc khởi chạy ứng dụng sẽ bỏ ghim kiosk cho đến khi quay lại.';

  @override
  String get kioskAllowedActions => 'Hành động được phép';

  @override
  String get kioskAllowedHelp => 'Các hành động nhanh mà menu kiosk cung cấp';

  @override
  String get settingKioskAllowedAppsTitle => 'Ứng dụng được phép';

  @override
  String get settingKioskAllowedAppsDescription =>
      'Các ứng dụng trong trình khởi chạy được cung cấp khi chế độ kiosk đang bật.';

  @override
  String get kioskAllowedAppsEmpty =>
      'Hãy thêm ứng dụng trong Cài đặt > Trình khởi chạy ứng dụng trước.';

  @override
  String get settingKioskEnabledTitle => 'Bật chế độ kiosk';

  @override
  String get settingKioskEnabledDescription =>
      'Khóa máy tính bảng vào Kiosk Satellite. Thao tác vuốt mở menu được thay thế bằng cử chỉ thoát, nút quay lại chỉ hoạt động bên trong kiosk và các lớp bảo vệ bên dưới được kích hoạt.';

  @override
  String get settingKioskStartOnBootTitle => 'Khởi chạy khi khởi động máy';

  @override
  String get settingKioskStartOnBootDescription =>
      'Khởi chạy Kiosk Satellite khi bật nguồn thiết bị. Trên Android 10+, tính năng này cần quyền hiển thị trên các ứng dụng khác; Android sẽ hỏi khi bật lần đầu.';

  @override
  String get settingKioskExitGestureTitle => 'Cử chỉ thoát kiosk';

  @override
  String get settingKioskExitGestureDescription =>
      'Chạm nhanh vào bất kỳ đâu để mở menu, sau khi nhập mã PIN nếu có đặt. Các biến thể nhấn giữ yêu cầu giữ nguyên lần chạm cuối. Khi tắt, chỉ quản trị từ xa mới có thể truy cập cài đặt.';

  @override
  String get settingKioskPinTitle => 'Mã PIN chế độ kiosk';

  @override
  String get settingKioskPinDescription =>
      'Được hỏi sau khi thực hiện cử chỉ thoát trước khi mở menu. Để trống nếu không dùng mã PIN.';

  @override
  String get settingKioskDisableStatusBarTitle =>
      'Vô hiệu hóa thanh trạng thái';

  @override
  String get settingKioskDisableStatusBarDescription =>
      'Chặn kéo thanh trạng thái xuống bằng lớp chắn ở cạnh trên. Cần quyền hiển thị trên các ứng dụng khác; Android sẽ hỏi khi bật lần đầu.';

  @override
  String get settingKioskDisableVolumeTitle => 'Vô hiệu hóa nút âm lượng';

  @override
  String get settingKioskDisableVolumeDescription =>
      'Chặn các phím cứng điều chỉnh âm lượng.';

  @override
  String get settingKioskDisablePowerTitle => 'Vô hiệu hóa nút nguồn';

  @override
  String get settingKioskDisablePowerDescription =>
      'Android không thể chặn nút nguồn, vì vậy màn hình sẽ bật sáng lại ngay khi nhấn. Tính năng tắt màn hình từ xa vẫn hoạt động.';

  @override
  String get settingKioskDisableHomeTitle => 'Vô hiệu hóa nút Trang chính';

  @override
  String get settingKioskDisableHomeDescription =>
      'Ghim ứng dụng bằng tính năng ghim màn hình của Android, giúp chặn nút Trang chính và ứng dụng gần đây. Android sẽ yêu cầu xác nhận ở lần đầu tiên.';

  @override
  String get settingKioskDisableContextMenusTitle =>
      'Vô hiệu hóa menu ngữ cảnh';

  @override
  String get settingKioskDisableContextMenusDescription =>
      'Chặn menu nhấn giữ và chọn văn bản bên trong khung web.';

  @override
  String get settingKioskDisablePullRefreshTitle =>
      'Vô hiệu hóa kéo để làm mới';

  @override
  String get settingKioskDisablePullRefreshDescription =>
      'Bỏ qua cử chỉ kéo để làm mới khi chế độ kiosk đang bật.';

  @override
  String get settingKioskDisableGesturesTitle => 'Vô hiệu hóa cử chỉ';

  @override
  String get settingKioskDisableGesturesDescription =>
      'Bỏ qua các cử chỉ từ trang Cử chỉ khi chế độ kiosk đang bật.';

  @override
  String get settingKioskDisableGlanceActionsTitle =>
      'Vô hiệu hóa hành động chạm Xem nhanh';

  @override
  String get settingKioskDisableGlanceActionsDescription =>
      'Bỏ qua các hành động chạm của thực thể Xem nhanh khi chế độ kiosk đang bật.';

  @override
  String get kioskGestureTaps5 => '5 lần chạm nhanh';

  @override
  String get kioskGestureTaps7 => '7 lần chạm nhanh';

  @override
  String get kioskGestureTaps5Hold => '5 lần chạm nhanh, nhấn giữ lần cuối';

  @override
  String get kioskGestureTaps7Hold => '7 lần chạm nhanh, nhấn giữ lần cuối';

  @override
  String get kioskGestureNone => 'Tắt (chỉ quản trị từ xa)';

  @override
  String get kioskGroundControlVisionMatch => 'Ground Control Vision Match';

  @override
  String get settingKioskFaceSkipPinTitle => 'Bỏ qua mã PIN cho';

  @override
  String get settingKioskFaceSkipPinDescription =>
      'Với Người được chọn, menu sẽ mở sau cử chỉ thoát mà không cần mã PIN khi một trong những người được chọn bên dưới được nhận diện tại kiosk.';

  @override
  String get kioskFaceSkipPinNobody => 'Không ai cả';

  @override
  String get kioskFaceSkipPinPeople => 'Người được chọn';

  @override
  String get settingKioskFacePeopleTitle => 'Mọi người';

  @override
  String get settingKioskFacePeopleDescription =>
      'Chọn những người có thể bỏ qua mã PIN. Nếu không chọn ai, bất kỳ ai được nhận diện đều có thể bỏ qua.';

  @override
  String get kioskForeground =>
      'Kiosk Satellite có thể tự đưa mình trở lại nền trước.';

  @override
  String get kioskOverlayMissing =>
      'Nếu không có quyền này, kiosk không thể tự đưa mình trở lại và lớp chắn khóa chặt chỉ che phủ ứng dụng.';

  @override
  String get kioskGuardHeld =>
      'Tự động đóng ngăn thông báo và màn hình ứng dụng gần đây khi màn hình đang được bảo vệ.';

  @override
  String get kioskGuardMissing =>
      'Nếu không có quyền này, ngăn thông báo và ứng dụng gần đây vẫn có thể mở được. Hãy bật Kiosk Satellite trong mục Trợ năng.';

  @override
  String get kioskOverlayRemote =>
      'Nếu không có quyền này, kiosk không thể tự đưa mình trở lại. Màn hình cấp quyền sẽ xuất hiện trên máy tính bảng.';

  @override
  String get kioskGuardRemote =>
      'Nếu không có quyền này, ngăn thông báo và ứng dụng gần đây vẫn có thể mở được. Hãy bật Kiosk Satellite trong mục Trợ năng trên máy tính bảng.';

  @override
  String get kioskGrantDevice => 'Cấp quyền trên thiết bị';

  @override
  String get kioskOpenSettingsDevice => 'Mở cài đặt trên thiết bị';

  @override
  String get settingLedEnabledTitle => 'Bật Điều khiển đèn LED';

  @override
  String get settingLedEnabledDescription =>
      'Cho phép Kiosk Satellite điều khiển đèn.';

  @override
  String get settingLedBrightnessTitle => 'Độ sáng';

  @override
  String get settingLedBrightnessDescription =>
      'Độ sáng tổng thể của đèn. Độ sáng của từng nhóm bên dưới tính theo tỷ lệ phần trăm của mức này.';

  @override
  String get settingLedAnimationsTitle => 'Hiệu ứng chuyển động';

  @override
  String get settingLedAnimationsDescription =>
      'Di chuyển các vòng cung và làm mờ dần nhịp xung. Tắt để giữ mọi hiệu ứng ở trạng thái tĩnh.';

  @override
  String get settingLedIdleEnabledTitle => 'Phát sáng khi chờ';

  @override
  String get settingLedIdleEnabledDescription =>
      'Giữ đèn sáng khi không có nội dung nào khác hiển thị.';

  @override
  String get settingLedIdleBrightnessTitle => 'Độ sáng';

  @override
  String get settingLedIdleBrightnessDescription =>
      'Độ sáng của đèn cho trạng thái này.';

  @override
  String get settingLedIdleLightColorTitle => 'Màu sắc';

  @override
  String get settingLedIdleLightColorDescription =>
      'Màu sắc của đèn cho trạng thái này.';

  @override
  String get settingLedIdleStyleTitle => 'Hiệu ứng';

  @override
  String get settingLedIdleStyleDescription =>
      'Cách đèn hiển thị khi ở trạng thái chờ.';

  @override
  String get settingLedIdleStyleOptionSolid => 'Sáng đều';

  @override
  String get settingLedIdleStyleOptionBreathe => 'Nhịp thở';

  @override
  String get settingLedIdleStyleOptionPulse => 'Xung nhịp';

  @override
  String get settingLedIdleStyleOptionHeartbeat => 'Nhịp tim';

  @override
  String get settingLedIdleStyleOptionWave => 'Sóng';

  @override
  String get settingLedIdleStyleOptionShimmer => 'Lung linh';

  @override
  String get settingLedIdleStyleOptionSparkle => 'Lấp lánh';

  @override
  String get settingLedIdleStyleOptionFlicker => 'Lập lòe';

  @override
  String get settingLedIdleStyleOptionComet => 'Sao chổi';

  @override
  String get settingLedIdleStyleOptionMarquee => 'Chạy đuổi';

  @override
  String get settingLedIdleStyleOptionSweep => 'Quét';

  @override
  String get settingLedIdleStyleOptionFan => 'Quạt';

  @override
  String get settingLedIdleStyleOptionFill => 'Lấp đầy';

  @override
  String get settingLedIdleStyleOptionTwinOrbit => 'Quỹ đạo đôi';

  @override
  String get settingLedIdleStyleOptionPendulum => 'Con lắc';

  @override
  String get settingLedIdleStyleOptionRainbow => 'Cầu vồng';

  @override
  String get settingLedIdleStyleOptionColorCycle => 'Chu kỳ màu';

  @override
  String get settingLedIdleStyleOptionRainbowComet => 'Sao chổi cầu vồng';

  @override
  String get settingLedIdleStyleOptionRainbowSparkle => 'Lấp lánh cầu vồng';

  @override
  String get settingLedIdleStyleOptionCandlelight => 'Ánh nến';

  @override
  String get settingLedIdleStyleOptionCampfire => 'Lửa trại';

  @override
  String get settingLedIdleStyleOptionLava => 'Dung nham';

  @override
  String get settingLedIdleStyleOptionNorthernLights => 'Cực quang';

  @override
  String get settingLedIdleStyleOptionSunset => 'Hoàng hôn';

  @override
  String get settingLedIdleStyleOptionOcean => 'Đại dương';

  @override
  String get settingLedIdleStyleOptionFrost => 'Băng giá';

  @override
  String get settingLedIdleStyleOptionForest => 'Rừng xanh';

  @override
  String get settingLedIdleStyleOptionCandyCane => 'Kẹo gậy';

  @override
  String get settingLedIdleStyleOptionHoliday => 'Lễ hội';

  @override
  String get settingLedIdleStyleOptionNeon => 'Neon';

  @override
  String get settingLedVoiceEnabledTitle => 'Hiển thị hoạt động giọng nói';

  @override
  String get settingLedVoiceEnabledDescription =>
      'Phát sáng khi Voice Satellite đang lắng nghe, suy nghĩ và trả lời.';

  @override
  String get settingLedVoiceBrightnessTitle => 'Độ sáng';

  @override
  String get settingLedVoiceBrightnessDescription =>
      'Độ sáng của đèn cho trạng thái này.';

  @override
  String get settingLedVoiceLightColorTitle => 'Màu sắc';

  @override
  String get settingLedVoiceLightColorDescription =>
      'Nằm dưới vòng cung xoay khi lắng nghe, xen kẽ khi suy nghĩ và mờ dần khi trả lời.';

  @override
  String get settingLedVoiceAccentColorTitle => 'Màu nhấn';

  @override
  String get settingLedVoiceAccentColorDescription =>
      'Vòng cung di chuyển xung quanh đèn.';

  @override
  String get settingLedVoiceMutedTitle => 'Hiển thị khi tắt tiếng';

  @override
  String get settingLedVoiceMutedDescription =>
      'Giữ đèn sáng khi Voice Satellite đang tắt tiếng.';

  @override
  String get settingLedVoiceMutedColorTitle => 'Màu khi tắt tiếng';

  @override
  String get settingLedVoiceMutedColorDescription =>
      'Màu sắc của đèn khi tắt tiếng.';

  @override
  String get settingLedTimersEnabledTitle => 'Hiển thị bộ hẹn giờ';

  @override
  String get settingLedTimersEnabledDescription =>
      'Nhấp nháy theo nhịp khi bộ hẹn giờ reo.';

  @override
  String get settingLedTimersBrightnessTitle => 'Độ sáng';

  @override
  String get settingLedTimersBrightnessDescription =>
      'Độ sáng của đèn cho trạng thái này.';

  @override
  String get settingLedTimersLightColorTitle => 'Màu sắc';

  @override
  String get settingLedTimersLightColorDescription =>
      'Màu sắc của đèn cho trạng thái này.';

  @override
  String get settingLedTimersCountdownTitle => 'Hiển thị đếm ngược';

  @override
  String get settingLedTimersCountdownDescription =>
      'Các đèn sẽ tắt lần lượt từng bóng khi bộ hẹn giờ tiếp theo đếm ngược.';

  @override
  String get settingLedAlarmsEnabledTitle => 'Hiển thị báo thức';

  @override
  String get settingLedAlarmsEnabledDescription =>
      'Nhấp nháy theo nhịp khi báo thức reo.';

  @override
  String get settingLedAlarmsBrightnessTitle => 'Độ sáng';

  @override
  String get settingLedAlarmsBrightnessDescription =>
      'Độ sáng của đèn cho trạng thái này.';

  @override
  String get settingLedAlarmsLightColorTitle => 'Màu sắc';

  @override
  String get settingLedAlarmsLightColorDescription =>
      'Màu sắc của đèn cho trạng thái này.';

  @override
  String get settingLedIntercomEnabledTitle =>
      'Hiển thị cuộc gọi liên lạc nội bộ';

  @override
  String get settingLedIntercomEnabledDescription =>
      'Nhấp nháy theo nhịp khi cuộc gọi đổ chuông và xoay vòng khi đang nói chuyện.';

  @override
  String get settingLedIntercomBrightnessTitle => 'Độ sáng';

  @override
  String get settingLedIntercomBrightnessDescription =>
      'Độ sáng của đèn cho trạng thái này.';

  @override
  String get settingLedIntercomLightColorTitle => 'Màu sắc';

  @override
  String get settingLedIntercomLightColorDescription =>
      'Màu sắc của đèn cho trạng thái này.';

  @override
  String get settingLedNotificationsEnabledTitle => 'Hiển thị thông báo';

  @override
  String get settingLedNotificationsEnabledDescription =>
      'Nhấp nháy chậm khi có thông báo đang chờ.';

  @override
  String get settingLedNotificationsBrightnessTitle => 'Độ sáng';

  @override
  String get settingLedNotificationsBrightnessDescription =>
      'Độ sáng của đèn cho trạng thái này.';

  @override
  String get settingLedNotificationsLightColorTitle => 'Màu sắc';

  @override
  String get settingLedNotificationsLightColorDescription =>
      'Màu sắc của đèn cho trạng thái này.';

  @override
  String get settingLedMediaEnabledTitle => 'Hiển thị nhạc';

  @override
  String get settingLedMediaEnabledDescription =>
      'Phát sáng khi nhạc đang phát trên thiết bị này.';

  @override
  String get settingLedMediaBrightnessTitle => 'Độ sáng';

  @override
  String get settingLedMediaBrightnessDescription =>
      'Độ sáng của đèn cho trạng thái này.';

  @override
  String get settingLedMediaLightColorTitle => 'Màu sắc';

  @override
  String get settingLedMediaLightColorDescription =>
      'Màu sắc của đèn cho trạng thái này.';

  @override
  String get settingLedMediaStyleTitle => 'Hiệu ứng';

  @override
  String get settingLedMediaStyleDescription => 'Cách đèn hiển thị theo nhạc.';

  @override
  String get settingLedMediaStyleOptionSolid => 'Sáng đều';

  @override
  String get settingLedMediaStyleOptionBreathe => 'Nhịp thở';

  @override
  String get settingLockdownEnabledTitle => 'Bật Chế độ khóa chặt';

  @override
  String get settingLockdownEnabledDescription =>
      'Vô hiệu hóa tương tác màn hình cho đến khi tắt từ Home Assistant hoặc bằng cử chỉ thoát.';

  @override
  String get settingLockdownAutoUnlockMinutesTitle => 'Tự động mở khóa sau';

  @override
  String get settingLockdownAutoUnlockMinutesDescription =>
      'Tự động tắt Chế độ khóa chặt sau khoảng thời gian này khi được bật từ menu kiosk. Đặt thành 0 để giữ khóa.';

  @override
  String get settingLockdownBlackoutTitle => 'Tắt tối màn hình';

  @override
  String get settingLockdownBlackoutDescription =>
      'Chuyển màn hình sang màu đen khi đang khóa.';

  @override
  String get settingLockdownAllowScreensaverTitle =>
      'Cho phép trình bảo vệ màn hình';

  @override
  String get settingLockdownAllowScreensaverDescription =>
      'Cho phép trình bảo vệ màn hình chạy khi đang khóa. Tính năng tắt khi có chuyển động vẫn bị vô hiệu hóa cho đến khi mở khóa.';

  @override
  String get settingLockdownAllowGlanceTitle =>
      'Cho phép hành động chạm Xem nhanh';

  @override
  String get settingLockdownAllowGlanceDescription =>
      'Cho phép các thực thể Xem nhanh chạy hành động chạm trên trình bảo vệ màn hình khi đang khóa. Phần còn lại của màn hình vẫn bị khóa.';

  @override
  String get settingLockdownAllowVoiceTitle => 'Cho phép Voice Satellite';

  @override
  String get settingLockdownAllowVoiceDescription =>
      'Tiếp tục lắng nghe từ đánh thức khi đang khóa. Thao tác chạm vẫn bị chặn.';

  @override
  String get settingLockdownExitGestureTitle => 'Cử chỉ thoát khóa chặt';

  @override
  String get settingLockdownExitGestureDescription =>
      'Chạm nhanh vào bất kỳ đâu để tắt Chế độ khóa chặt, sau khi nhập mã PIN kiosk nếu có đặt. Các biến thể nhấn giữ yêu cầu giữ nguyên lần chạm cuối. Khi tắt, chỉ quản trị từ xa hoặc Home Assistant mới có thể tắt chế độ này.';

  @override
  String get lockdownGestureNone => 'Tắt (chỉ từ xa)';

  @override
  String get lockdownExplanation =>
      'Chế độ khóa chặt khiến bảng điều khiển không thể tương tác, kích hoạt mọi lớp bảo vệ của Chế độ kiosk mà không làm thay đổi cài đặt Chế độ kiosk của bạn, đồng thời tắt tiếng nhận diện từ đánh thức khi đang bật. Khi bật Bảo vệ giao diện hệ thống (ở trên), ngăn thông báo và màn hình ứng dụng gần đây cũng bị chặn. Home Assistant sẽ có công tắc Chế độ khóa chặt thông qua ESPHome.';

  @override
  String get lockdownSearch =>
      'Lớp chắn cảm ứng chỉ điều khiển từ xa. Thiết lập từ giao diện Quản trị từ xa; các quyền của tính năng này nằm trong mục Các quyền hệ thống bắt buộc.';

  @override
  String get settingLockdownFaceDisableTitle => 'Tắt Chế độ khóa chặt cho';

  @override
  String get settingLockdownFaceDisableDescription =>
      'Với Người được chọn, Chế độ khóa chặt sẽ tắt khi một trong những người được chọn bên dưới được nhận diện tại kiosk. Hãy để ở mức Không ai cả nếu bạn khóa màn hình để lau chùi.';

  @override
  String get settingLockdownFacePeopleDescription =>
      'Chọn những người sẽ được tự động tắt Chế độ khóa chặt. Nếu không chọn ai, chế độ này sẽ tắt cho bất kỳ ai được nhận diện.';

  @override
  String get settingLockdownFaceRelockTitle =>
      'Tự động bật lại Chế độ khóa chặt';

  @override
  String get settingLockdownFaceRelockDescription =>
      'Tự động bật lại Chế độ khóa chặt sau 10 giây kể từ khi không còn ai trong danh sách được chọn ở trong khung hình.';

  @override
  String get lockdownOverlayHeld =>
      'Lớp chắn khóa chặt có thể che phủ toàn bộ màn hình.';

  @override
  String get lockdownOverlayMissing =>
      'Nếu không có quyền này, lớp chắn chỉ che phủ ứng dụng. Màn hình cấp quyền sẽ xuất hiện trên máy tính bảng.';

  @override
  String get lockdownPermissionsSearch =>
      'Các quyền mà các lớp bảo vệ khóa chặt dựa vào.';

  @override
  String get settingAirplayEnabledTitle => 'Bật bộ thu AirPlay';

  @override
  String get settingAirplayEnabledDescription =>
      'Thiết bị sẽ hiển thị dưới dạng loa AirPlay trong menu AirPlay của iPhone, iPad hoặc Mac.';

  @override
  String get settingAirplayNameTitle => 'Tên loa';

  @override
  String get settingAirplayNameDescription =>
      'Tên hiển thị trong menu AirPlay. Để trống sẽ dùng tên thiết bị.';

  @override
  String get settingAirplaySenderVolumeTitle =>
      'Theo âm lượng của thiết bị phát';

  @override
  String get settingAirplaySenderVolumeDescription =>
      'Điều khiển âm lượng trên iPhone, iPad hoặc Mac sẽ thay đổi mức âm lượng phát của thiết bị này. Khi tắt, chỉ âm lượng trên thiết bị này có tác dụng.';

  @override
  String get settingAirplaySyncOffsetDescription =>
      'Giá trị âm giúp thiết bị này phát sớm hơn để khớp âm thanh với video trên thiết bị gửi. Áp dụng trực tiếp.';

  @override
  String get settingAirplayTakeoverTitle =>
      'Cho phép thiết bị gửi khác chiếm quyền phát';

  @override
  String get settingAirplayTakeoverDescription =>
      'Một chiếc iPhone, iPad hoặc Mac thứ hai có thể chiếm quyền phát trong khi thiết bị đầu tiên đang phát. Khi tắt, thiết bị thứ hai phải đợi thiết bị đầu tiên ngắt kết nối.';

  @override
  String get mediaAirplayHint => 'Phát âm thanh từ iPhone, iPad hoặc Mac';

  @override
  String get mediaCacheTitle => 'Bộ nhớ đệm ảnh bìa album';

  @override
  String get mediaCacheReadFailed => 'Không thể đọc dung lượng bộ nhớ đệm.';

  @override
  String get mediaCacheClearFailed => 'Không thể xóa bộ nhớ đệm.';

  @override
  String get mediaCacheChecking => 'Đang kiểm tra dung lượng bộ nhớ đệm...';

  @override
  String get mediaCacheClearing => 'Đang xóa...';

  @override
  String mediaCacheUsage(String used, String limit) {
    return 'Đã dùng $used trên $limit. Ảnh thu nhỏ trong hàng đợi được lưu đệm tự động.';
  }

  @override
  String get settingSendspinShowPlayerTitle => 'Hiển thị trình phát nổi';

  @override
  String get settingSendspinShowPlayerDescription =>
      'Khi nhạc đang phát, hiển thị một cửa sổ nhỏ đang phát phía trên bảng điều khiển với ảnh bìa, thông tin bài hát và tiến trình. Kéo đến bất kỳ đâu; vị trí sẽ được ghi nhớ.';

  @override
  String get settingSendspinPlayerSizeTitle => 'Kích thước trình phát';

  @override
  String get settingSendspinPlayerSizeDescription =>
      'Thu gọn là cửa sổ đang phát nhỏ gọn, ít gây chú ý. Lớn sẽ thêm các nút bài trước, phát/tạm dừng và bài tiếp theo với kích thước phù hợp cho thao tác chạm, điều khiển toàn bộ nhóm phát.';

  @override
  String get settingSendspinPausedHideMinutesTitle =>
      'Ẩn trình phát đang tạm dừng sau';

  @override
  String get settingSendspinPausedHideMinutesDescription =>
      'Thời gian trình phát đang tạm dừng hiển thị trên màn hình. Áp dụng cho cả trình phát nổi và chế độ xem Đang phát.';

  @override
  String get settingSendspinDismissKeepsPlayingTitle =>
      'Tiếp tục phát khi đóng';

  @override
  String get settingSendspinDismissKeepsPlayingDescription =>
      'Vuốt gạt trình phát nổi đi sẽ ẩn cửa sổ mà không dừng nhạc.';

  @override
  String get mediaFloatingPage => 'Trình phát nổi';

  @override
  String get mediaFloatingHint => 'Thẻ nhỏ phía trên bảng điều khiển';

  @override
  String get mediaCompact => 'Thu gọn';

  @override
  String get mediaLargeControls => 'Lớn kèm nút điều khiển';

  @override
  String get settingSendspinPlayerSourceTitle => 'Nguồn trình phát';

  @override
  String get settingSendspinPlayerSourceDescription =>
      'Nội dung mà trình phát nổi và Đang phát hiển thị cũng như điều khiển: thiết bị này hoặc một trình phát ở nơi khác.';

  @override
  String get settingSendspinPlayerTitle => 'Trình phát';

  @override
  String get settingSendspinPlayerDescription =>
      'Trình phát của nguồn đó để hiển thị và điều khiển.';

  @override
  String get settingSendspinShowBluetoothTitle => 'Hiển thị Bluetooth';

  @override
  String get settingSendspinShowBluetoothDescription =>
      'Hiển thị hoạt động trong trình phát đa phương tiện khi ngõ vào Bluetooth đang hoạt động.';

  @override
  String get settingSendspinDuckPercentTitle =>
      'Giảm âm lượng khi tương tác bằng giọng nói';

  @override
  String get settingSendspinDuckPercentDescription =>
      'Nhạc sẽ giảm xuống mức tỷ lệ âm lượng này trong khi tương tác bằng giọng nói và gọi liên lạc nội bộ, sau đó khôi phục lại.';

  @override
  String get settingSendspinEsphomeEntitiesTitle => 'Hiển thị thực thể ESPHome';

  @override
  String get settingSendspinEsphomeEntitiesDescription =>
      'Các nút phát, tạm dừng, bài tiếp theo và bài trước cho trình phát đang theo dõi trong Home Assistant, kèm theo các cảm biến trạng thái, tiêu đề, nghệ sĩ và nguồn.';

  @override
  String get settingSendspinVolumeKeysTitle =>
      'Nút âm lượng điều khiển trình phát';

  @override
  String get settingSendspinVolumeKeysGroupDescription =>
      'Các nút âm lượng của thiết bị này sẽ thay đổi âm lượng của trình phát đang theo dõi thay vì âm lượng của chính thiết bị. Khi thiết bị này phát trong một nhóm, các nút sẽ thay đổi âm lượng của cả nhóm. Chỉ áp dụng khi chế độ xem Đang phát hiển thị trên màn hình hoặc bất cứ khi nào trình phát đang phát.';

  @override
  String get settingSendspinVolumeKeyStepTitle => 'Bước tăng giảm nút âm lượng';

  @override
  String get settingSendspinVolumeKeyStepDescription =>
      'Mức thay đổi âm lượng của trình phát sau mỗi lần nhấn nút âm lượng.';

  @override
  String get mediaIntro =>
      'Trình phát nổi và Đang phát chỉ hiển thị khi trình phát đã chọn đang phát một bài hát hoặc đã nạp hàng đợi. Nếu không có gì đang phát hoặc trong hàng đợi, cả hai đều không xuất hiện.';

  @override
  String get mediaThisDevice => 'Thiết bị này';

  @override
  String get mediaOff => 'Tắt';

  @override
  String get mediaKeysNowPlaying => 'Khi Đang phát đang hiển thị';

  @override
  String get mediaKeysPlaying => 'Khi trình phát đang phát';

  @override
  String get mediaAnotherPlayer => 'một trình phát khác';

  @override
  String mediaOfflineSendspin(String player) {
    return 'Trình phát Sendspin duy trì trạng thái ngoại tuyến khi đang chọn $player.';
  }

  @override
  String mediaOfflineAirplay(String player) {
    return 'Bộ thu AirPlay duy trì trạng thái tắt khi đang chọn $player.';
  }

  @override
  String mediaOfflineBoth(String player) {
    return 'Trình phát Sendspin và bộ thu AirPlay duy trì trạng thái ngoại tuyến khi đang chọn $player.';
  }

  @override
  String get settingSendspinLyricsEnabledTitle => 'Bật lời bài hát';

  @override
  String get settingSendspinLyricsEnabledDescription =>
      'Lời bài hát đồng bộ trên chế độ xem Đang phát, dành cho mọi nguồn trình phát.';

  @override
  String get settingSendspinLyricsSourceTitle => 'Nguồn lời bài hát';

  @override
  String get settingSendspinLyricsSourceDescription =>
      'Nơi lấy lời bài hát. Music Assistant cần có địa chỉ máy chủ và mã thông báo trên trang cài đặt của nó.';

  @override
  String get settingSendspinLyricsFallbackTitle =>
      'Dự phòng bằng Music Assistant';

  @override
  String get settingSendspinLyricsFallbackDescription =>
      'Nếu không thể kết nối tới LRCLIB, hệ thống sẽ hỏi Music Assistant thay thế. Cần có kết nối Music Assistant.';

  @override
  String get settingSendspinLyricsOffsetTitle =>
      'Đồng bộ thời gian lời bài hát';

  @override
  String get settingSendspinLyricsOffsetDescription =>
      'Dịch chuyển lời bài hát so với nhạc. Giá trị dương hiển thị từng dòng sớm hơn, giá trị âm hiển thị muộn hơn. Hữu ích để tinh chỉnh cho các bài hát luôn bị lệch nhịp.';

  @override
  String get mediaLyricsPage => 'Lời bài hát';

  @override
  String get mediaLyricsHint =>
      'Lời bài hát đồng bộ, nguồn và thời gian hiển thị';

  @override
  String get settingSendspinMaUrlTitle => 'Địa chỉ máy chủ';

  @override
  String get settingSendspinMaUrlDescription =>
      'Địa chỉ của máy chủ Music Assistant, giống như hiển thị trên giao diện web. Thường là https và cổng 8095.';

  @override
  String get settingSendspinMaTokenTitle => 'Mã thông báo xác thực';

  @override
  String get settingSendspinMaTokenDescription =>
      'Mã thông báo dài hạn từ Music Assistant (Cài đặt, sau đó chọn Người dùng). Quyền đọc là đủ cho lời bài hát; lối tắt trên menu kiosk sẽ mở giao diện web dưới danh nghĩa chủ sở hữu của mã thông báo.';

  @override
  String get settingSendspinMaOpenFullscreenTitle =>
      'Mở trực tiếp vào Đang phát';

  @override
  String get settingSendspinMaOpenFullscreenDescription =>
      'Mở trình phát toàn màn hình của Music Assistant từ menu kiosk hoặc cử chỉ Mở Music Assistant.';

  @override
  String get settingSendspinMaAutoCloseTitle => 'Đóng khi không hoạt động';

  @override
  String get settingSendspinMaAutoCloseDescription =>
      'Quay lại bảng điều khiển khi không có ai chạm vào trang Music Assistant trong khoảng thời gian này. Nhập 0 để giữ mở cho đến khi tự đóng.';

  @override
  String get settingSendspinMaHideCloseTitle => 'Ẩn nút đóng';

  @override
  String get settingSendspinMaHideCloseDescription =>
      'Nút đóng nổi có thể nằm đè lên các nút điều khiển riêng của Music Assistant, chẳng hạn như menu Đang phát. Khi ẩn nút này, hãy đóng bằng nút quay lại hoặc dùng menu ngăn kéo của kiosk.';

  @override
  String get settingSendspinMaZoomDescription =>
      'Thu phóng toàn bộ trang Music Assistant.';

  @override
  String get mediaMaHint => 'Máy chủ, mã thông báo, lối tắt menu kiosk';

  @override
  String get mediaKioskMenu => 'Menu kiosk';

  @override
  String get mediaValidateConnection => 'Xác thực kết nối';

  @override
  String get mediaValidate => 'Xác thực';

  @override
  String get mediaChecking => 'Đang kiểm tra…';

  @override
  String get mediaConnected => 'Đã kết nối';

  @override
  String mediaConnectedVersion(String version) {
    return 'Đã kết nối tới Music Assistant $version';
  }

  @override
  String get mediaValidateHint =>
      'Kiểm tra địa chỉ và mã thông báo trước khi bật lối tắt hoặc lời bài hát.';

  @override
  String get mediaDeviceNoAnswer => 'Thiết bị không phản hồi.';

  @override
  String get mediaValidationFailed => 'Xác thực thất bại.';

  @override
  String get mediaNoAddress => 'Chưa đặt địa chỉ máy chủ.';

  @override
  String get mediaNoToken => 'Chưa đặt mã thông báo xác thực.';

  @override
  String get mediaTimeout => 'Music Assistant không phản hồi kịp thời.';

  @override
  String mediaUnreachable(String host, String error) {
    return 'Không thể kết nối tới $host: $error';
  }

  @override
  String get mediaServerClosed => 'máy chủ đã đóng kết nối';

  @override
  String get settingSendspinFullscreenControlsTitle =>
      'Hiển thị điều khiển đa phương tiện';

  @override
  String get settingSendspinFullscreenControlsDescription =>
      'Các nút bài trước, phát/tạm dừng, bài tiếp theo và thanh tiến trình trên chế độ xem Đang phát. Khi bật nút điều khiển, nút đóng sẽ tắt chế độ xem thay vì chạm vào bất kỳ đâu.';

  @override
  String get settingSendspinFullscreenTextScaleTitle => 'Tỷ lệ văn bản';

  @override
  String get settingSendspinFullscreenTextScaleDescription =>
      'Kích thước của tiêu đề bài hát, nghệ sĩ, album, lời bài hát và văn bản hàng đợi. Áp dụng cho cả hai bố cục và khi hiển thị cùng trình bảo vệ màn hình. Ảnh bìa sẽ tự điều chỉnh để chừa chỗ cho văn bản.';

  @override
  String get settingSendspinFullscreenButtonScaleTitle => 'Tỷ lệ nút bấm';

  @override
  String get settingSendspinFullscreenButtonScaleDescription =>
      'Kích thước của các nút phát lại và thanh tiến trình, độc lập với kích thước văn bản. Áp dụng cho cả hai bố cục và khi hiển thị cùng trình bảo vệ màn hình. Các nút điều khiển sẽ vừa vặn với không gian khả dụng trong trình phát.';

  @override
  String get settingSendspinFullscreenLayoutTitle => 'Chế độ bố cục';

  @override
  String get settingSendspinFullscreenLayoutDescription =>
      'Cách Đang phát sắp xếp ảnh bìa, chi tiết bài hát và nút điều khiển. Ngang sẽ chia đôi màn hình thành nửa trái và nửa phải. Chỉ ảnh bìa sẽ lấp đầy màn hình bằng ảnh bìa và hiển thị chi tiết bài hát cùng nút điều khiển trong vài giây sau khi chạm, tự chuyển sang Dọc khi mở lời bài hát hoặc hàng đợi. Bị bỏ qua khi Đang phát hiển thị cùng trình bảo vệ màn hình.';

  @override
  String get mediaLayoutVertical => 'Dọc';

  @override
  String get mediaLayoutHorizontal => 'Ngang';

  @override
  String get mediaLayoutArtOnly => 'Chỉ ảnh bìa';

  @override
  String get settingSendspinFullscreenDoubleTapTitle => 'Chạm hai lần để đóng';

  @override
  String get settingSendspinFullscreenDoubleTapDescription =>
      'Chạm hai lần vào bất kỳ đâu trên chế độ xem Đang phát để đóng. Nút đóng sẽ không hiển thị. Bị bỏ qua khi Đang phát hiển thị cùng trình bảo vệ màn hình.';

  @override
  String get settingSendspinFullscreenCloseButtonTitle =>
      'Luôn hiển thị nút đóng';

  @override
  String get settingSendspinFullscreenCloseButtonDescription =>
      'Hiển thị nút đóng ngay cả khi Chạm hai lần để đóng đang bật.';

  @override
  String get settingSendspinFullscreenOnPlayTitle =>
      'Mở Đang phát khi nhạc bắt đầu phát';

  @override
  String get settingSendspinFullscreenOnPlayDescription =>
      'Mở chế độ xem Đang phát ngay khi bắt đầu phát nhạc thay vì đợi hết thời gian chờ trình bảo vệ màn hình.';

  @override
  String get settingSendspinFullscreenMotionTitle =>
      'Đóng \"Đang phát\" khi có chuyển động';

  @override
  String get settingSendspinFullscreenMotionDescription =>
      'Cho phép chuyển động đóng Đang phát giống như trình bảo vệ màn hình thông thường. Khi tắt, chỉ thao tác chạm mới đóng được để việc đi ngang qua không làm gián đoạn màn hình nhạc. Bị bỏ qua khi Đang phát hiển thị cùng trình bảo vệ màn hình.';

  @override
  String get settingSendspinFullscreenReturnTitle => 'Sau khi đóng';

  @override
  String get settingSendspinFullscreenReturnDescription =>
      'Chế độ xem bảng điều khiển hiển thị sau khi đóng Đang phát. Mặc định sẽ tuân theo Quay về chế độ xem bảng điều khiển chính.';

  @override
  String get mediaReturnLastView => 'Chế độ xem gần nhất';

  @override
  String get mediaReturnChosenView => 'Chế độ xem đã chọn';

  @override
  String get settingSendspinFullscreenReturnViewTitle =>
      'Chế độ xem bảng điều khiển';

  @override
  String get settingSendspinFullscreenReturnViewDescription =>
      'Chế độ xem hiển thị sau khi đóng Đang phát.';

  @override
  String get settingSendspinSpeakerPillTitle => 'Hiển thị thẻ chọn loa';

  @override
  String get settingSendspinSpeakerPillDescription =>
      'Hiển thị lựa chọn loa trong 5 giây sau khi tương tác màn hình. Thêm hoặc xóa loa khỏi nhóm hiện tại.';

  @override
  String get settingSendspinSpeakerPillPlayersTitle => 'Lọc thẻ chọn loa';

  @override
  String get settingSendspinSpeakerPillPlayersDescription =>
      'Chỉ những loa này mới hiển thị trong thẻ. Các loa đã có trong nhóm luôn hiển thị.';

  @override
  String get settingSendspinAudioQualityTitle => 'Hiển thị chất lượng âm thanh';

  @override
  String get settingSendspinAudioQualityDescription =>
      'Hiển thị định dạng, độ sâu bit, tần số lấy mẫu, tốc độ bit và nguồn của bài hát hiện tại ở cuối màn hình Đang phát. Yêu cầu Music Assistant.';

  @override
  String get mediaAllSpeakers => 'Tất cả loa';

  @override
  String get settingSendspinQueueArtTitle =>
      'Hiển thị ảnh bìa album trong hàng đợi';

  @override
  String get settingSendspinQueueArtDescription =>
      'Hiển thị ảnh bìa trên mỗi hàng của bảng hàng đợi.';

  @override
  String get mediaNowPlayingHint =>
      'Chế độ xem toàn màn hình khi đang phát nhạc';

  @override
  String get mediaInterfaceHeading => 'Giao diện người dùng';

  @override
  String get settingSendspinFullscreenTitle =>
      '\"Đang phát\" thay cho trình bảo vệ màn hình';

  @override
  String get settingSendspinFullscreenDescription =>
      'Khi nhạc đang phát, trình bảo vệ màn hình sẽ trở thành chế độ xem Đang phát toàn màn hình kèm ảnh bìa album. Khi không có gì phát, trình bảo vệ màn hình thông thường sẽ chạy.';

  @override
  String get settingSendspinFullscreenSplitTitle =>
      'Hiển thị cùng trình bảo vệ màn hình';

  @override
  String get settingSendspinFullscreenSplitDescription =>
      'Giữ trình bảo vệ màn hình hiển thị bên cạnh Đang phát. Màn hình dọc sẽ xếp trình bảo vệ màn hình phía trên trình phát. Màn hình nhỏ sẽ giữ trình phát toàn màn hình.';

  @override
  String get settingSendspinFullscreenPhotoFillTitle => 'Lấp đầy màn hình';

  @override
  String get settingSendspinFullscreenPhotoFillDescription =>
      'Ghi đè cách lấp đầy ảnh khi trình bảo vệ màn hình chia sẻ màn hình với Đang phát. Mặc định dùng cài đặt riêng của từng trình bảo vệ màn hình. Tắt giữ toàn bộ ảnh giữa các dải đen. Thông minh phóng to các ảnh có tỷ lệ gần với màn hình và đóng khung phần còn lại trên nền mờ. Luôn luôn phóng to mọi ảnh và cắt bỏ phần không vừa.';

  @override
  String get settingSendspinFullscreenOverrideBrightnessTitle =>
      'Ghi đè độ sáng trình bảo vệ màn hình';

  @override
  String get settingSendspinFullscreenOverrideBrightnessDescription =>
      'Sử dụng độ sáng màn hình thông thường thay vì độ sáng trình bảo vệ màn hình khi Đang phát hiển thị cùng trình bảo vệ màn hình. Tùy chọn này cũng ghi đè độ sáng trình bảo vệ màn hình theo lịch trình.';

  @override
  String get mediaScreensaverHeading => 'Trình bảo vệ màn hình';

  @override
  String get mediaDefaultFill => 'Mặc định';

  @override
  String get mediaFillOff => 'Tắt';

  @override
  String get mediaFillSmart => 'Thông minh';

  @override
  String get mediaFillAlways => 'Luôn luôn';

  @override
  String get settingSendspinFullscreenSplitHideArtTitle => 'Ẩn ảnh bìa album';

  @override
  String get settingSendspinFullscreenSplitHideArtDescription =>
      'Chỉ hiển thị chi tiết bài hát và nút điều khiển khi Đang phát hiển thị cùng trình bảo vệ màn hình.';

  @override
  String get settingSendspinFullscreenSplitHideLyricsTitle => 'Ẩn lời bài hát';

  @override
  String get settingSendspinFullscreenSplitHideLyricsDescription =>
      'Xóa nút lời bài hát và phần lời bài hát khi Đang phát hiển thị cùng trình bảo vệ màn hình.';

  @override
  String get mediaPickPlayer => 'Chọn trình phát';

  @override
  String get mediaMaPlayer => 'Trình phát Music Assistant';

  @override
  String get mediaHaPlayer => 'Trình phát đa phương tiện Home Assistant';

  @override
  String get mediaSonosRoom => 'Phòng Sonos';

  @override
  String get mediaSearchPlayers => 'Tìm kiếm trình phát';

  @override
  String get mediaOffline => 'Ngoại tuyến';

  @override
  String mediaOfflineName(String name) {
    return '$name (ngoại tuyến)';
  }

  @override
  String get mediaSetUpMa =>
      'Thiết lập Music Assistant để liệt kê các trình phát của nó.';

  @override
  String get mediaSetUpHa =>
      'Kết nối Home Assistant để liệt kê các trình phát đa phương tiện của nó.';

  @override
  String get mediaSetUpSonos =>
      'Chưa biết loa Sonos nào. Hãy tìm hoặc thêm một loa trên trang Sonos.';

  @override
  String mediaHaFailed(String error) {
    return 'Home Assistant không phản hồi: $error';
  }

  @override
  String get mediaSaveFailed => 'Không thể lưu trình phát.';

  @override
  String get mediaSelectFailed => 'Không thể chọn trình phát';

  @override
  String get mediaNotificationAccessRemote =>
      'Nếu không có quyền này, Android sẽ không liệt kê phiên đa phương tiện nào nên Đang phát không thể theo dõi các ứng dụng đang phát trên thiết bị này. Màn hình cấp quyền sẽ xuất hiện trên máy tính bảng.';

  @override
  String get mediaLocalMediaSession => 'Phiên đa phương tiện cục bộ';

  @override
  String get settingSendspinEnabledTitle => 'Bật trình phát Sendspin';

  @override
  String get settingSendspinEnabledDescription =>
      'Biến thiết bị này thành trình phát Sendspin đồng bộ. Thiết bị sẽ xuất hiện trong Music Assistant theo tên thiết bị, đồng bộ với mọi loa Sendspin khác.';

  @override
  String get settingSendspinServerTitle => 'Máy chủ';

  @override
  String get settingSendspinServerDescription =>
      'Địa chỉ máy chủ Sendspin, ví dụ 192.168.1.10:8927. Để trống để tự động tìm máy chủ trên mạng.';

  @override
  String get settingSendspinCodecTitle => 'Bộ giải mã âm thanh ưu tiên';

  @override
  String get settingSendspinCodecDescription =>
      'FLAC không suy hao chất lượng và lý tưởng trên Wi-Fi hoặc ethernet. Máy chủ sẽ đưa ra lựa chọn cuối cùng từ các định dạng thiết bị này hỗ trợ.';

  @override
  String get settingSendspinSyncOffsetTitle => 'Độ trễ đồng bộ âm thanh (ms)';

  @override
  String get settingSendspinSyncOffsetDescription =>
      'Giá trị âm giúp thiết bị này phát sớm hơn, dành cho các loa bị trễ nhịp so với nhóm (Bluetooth). Tinh chỉnh bằng tai; áp dụng trực tiếp.';

  @override
  String get settingSendspinGroupVolumeDescription =>
      'Khi thiết bị này phát trong nhóm, thanh trượt âm lượng sẽ điều chỉnh âm lượng của cả nhóm. Khi tắt, chỉ điều chỉnh âm lượng của thiết bị này. Cần có kết nối Music Assistant.';

  @override
  String get settingSendspinMasterVolumeTitle => 'Điều khiển âm lượng thiết bị';

  @override
  String get settingSendspinMasterVolumeDescription =>
      'Music Assistant sẽ đặt mức âm lượng mà các nút âm lượng thay đổi, thay vì âm lượng đa phương tiện. Âm thanh trợ lý cũng tuân theo mức này.';

  @override
  String get mediaSendspinPage => 'Trình phát Sendspin';

  @override
  String get mediaSendspinHint =>
      'Biến thiết bị này thành trình phát Music Assistant đồng bộ';

  @override
  String get mediaFlac => 'FLAC (không suy hao)';

  @override
  String get mediaOpus => 'Opus (hiệu quả cao)';

  @override
  String get mediaPcm => 'PCM (không nén)';

  @override
  String get settingSendspinSonosGroupVolumeTitle => 'Điều chỉnh âm lượng nhóm';

  @override
  String get settingSendspinSonosGroupVolumeDescription =>
      'Khi phòng đang theo dõi phát trong một nhóm, thanh trượt âm lượng sẽ điều chỉnh âm lượng của cả nhóm. Khi tắt, chỉ điều chỉnh âm lượng của phòng đó.';

  @override
  String get settingSendspinSonosInputsTitle =>
      'Hiển thị TV và ngõ vào âm thanh (line-in)';

  @override
  String get settingSendspinSonosInputsDescription =>
      'Hiển thị hoạt động trong trình phát đa phương tiện khi ngõ vào eARC hoặc line-in đang hoạt động.';

  @override
  String get mediaSonosHint => 'Loa trên mạng, thêm loa theo địa chỉ';

  @override
  String get mediaSonosSpeakers => 'Loa';

  @override
  String get mediaSonosNoneFound => 'Không tìm thấy Sonos';

  @override
  String get mediaSonosDiscoveryEmpty =>
      'Không có thiết bị nào phản hồi trên mạng này. Hãy thêm theo địa chỉ.';

  @override
  String get mediaSonosAddTitle => 'Thêm Sonos theo địa chỉ';

  @override
  String get mediaSonosLooking => 'Đang tìm…';

  @override
  String get mediaSonosEmpty => 'Chưa có loa nào';

  @override
  String get mediaSonosEmptyHelp =>
      'Tìm kiếm trên mạng này hoặc thêm loa theo địa chỉ của loa.';

  @override
  String get mediaSonosForget => 'Quên';

  @override
  String get mediaSonosSearchTitle => 'Tìm kiếm trên mạng';

  @override
  String get mediaSonosSearchHelp =>
      'Tìm loa Sonos trên mạng này. Các loa phải nằm trên cùng VLAN với thiết bị này để được tự động khám phá.';

  @override
  String get mediaSonosSearch => 'Tìm kiếm';

  @override
  String get mediaSonosSearching => 'Đang tìm kiếm…';

  @override
  String get mediaSonosAddAddress => 'Thêm theo địa chỉ';

  @override
  String get mediaSonosAddressHelp =>
      'Địa chỉ của loa trên mạng. Toàn bộ hệ thống trong nhà sẽ được thêm từ địa chỉ này.';

  @override
  String get mediaSonosPickRoom =>
      'Chọn một phòng trong mục Nguồn trình phát, Sonos.';

  @override
  String get mediaSonosAdded => 'Đã thêm Sonos';

  @override
  String get mediaSonosNoRooms => 'Loa không liệt kê phòng nào.';

  @override
  String get mediaSonosNoAddress => 'không có địa chỉ';

  @override
  String mediaSonosUnreachable(String host) {
    return 'Không có thiết bị Sonos nào phản hồi tại $host.';
  }

  @override
  String get settingsMenuHomeAssistant => 'Home Assistant';

  @override
  String get settingsMenuHomeAssistantSummary =>
      'Kết nối, bảng điều khiển, chế độ kiosk';

  @override
  String get settingsMenuVoiceSatellite => 'Voice Satellite';

  @override
  String get settingsMenuVoiceSatelliteSummary => 'Từ đánh thức, lắng nghe nền';

  @override
  String get settingsMenuEsphome => 'ESPHome';

  @override
  String get settingsMenuEsphomeSummary => 'Thực thể gốc và proxy Bluetooth';

  @override
  String get settingsMenuScreenAudio => 'Màn hình & Âm thanh';

  @override
  String get settingsMenuScreenAudioSummary => 'Độ sáng, âm lượng, micrô';

  @override
  String get settingsMenuScreensaver => 'Trình bảo vệ màn hình';

  @override
  String get settingsMenuScreensaverSummary =>
      'Thời gian chờ, chế độ, đánh thức bằng chuyển động';

  @override
  String get settingsMenuBrowser => 'Duyệt web';

  @override
  String get settingsMenuBrowserSummary => 'Bộ nhớ đệm, SSL, Mức thu phóng';

  @override
  String get settingsMenuMediaPlayer => 'Trình phát đa phương tiện';

  @override
  String get settingsMenuMediaPlayerSummary =>
      'Music Assistant, Sendspin, Sonos';

  @override
  String get settingsMenuDlna => 'Trình kết xuất DLNA';

  @override
  String get settingsMenuDlnaSummary =>
      'Phát hình ảnh, video và âm thanh từ xa';

  @override
  String get settingsMenuIntercom => 'Liên lạc nội bộ';

  @override
  String get settingsMenuIntercomSummary => 'Trò chuyện giữa các kiosk';

  @override
  String get settingsMenuCamera => 'Camera';

  @override
  String get settingsMenuCameraSummary =>
      'Camera thiết bị, chuyển động, phát trực tuyến';

  @override
  String get settingsMenuCameraStreams => 'Luồng camera';

  @override
  String get settingsMenuCameraStreamsSummary =>
      'Camera Go2RTC và Home Assistant';

  @override
  String get settingsMenuKiosk => 'Chế độ kiosk';

  @override
  String get settingsMenuKioskSummary => 'Cử chỉ thoát, mã PIN, nút cứng';

  @override
  String get settingsMenuHomeLauncher => 'Trình khởi chạy chính';

  @override
  String get settingsMenuHomeLauncherSummary =>
      'Thay thế màn hình chính của thiết bị';

  @override
  String get settingsMenuAppLauncher => 'Trình khởi chạy ứng dụng';

  @override
  String get settingsMenuAppLauncherSummary => 'Mở ứng dụng khác từ kiosk';

  @override
  String get settingsMenuGestures => 'Cử chỉ';

  @override
  String get settingsMenuGesturesSummary =>
      'Cử chỉ chạm, lòng bàn tay và vỗ tay';

  @override
  String get settingsMenuDevice => 'Thiết bị';

  @override
  String get settingsMenuDeviceSummary =>
      'Tên, giao diện ứng dụng, truy cập từ xa';

  @override
  String get settingsMenuFleet => 'Quản lý đội thiết bị';

  @override
  String get settingsMenuFleetSummary => 'Dẫn đầu hoặc theo dõi các kiosk khác';

  @override
  String get settingsMenuPlugins => 'Trình quản lý plugin';

  @override
  String get settingsMenuPluginsSummary => 'Cài đặt và quản lý plugin';

  @override
  String get settingsMenuLogs => 'Nhật ký';

  @override
  String get settingsMenuLogsSummary =>
      'Nhật ký ứng dụng và bảng điều khiển web';

  @override
  String get settingsMenuAbout => 'Giới thiệu';

  @override
  String get settingsMenuAboutSummary => 'Phiên bản, tác giả, giấy phép';

  @override
  String get settingsMenuOverview => 'Tổng quan';

  @override
  String get settingsMenuOverviewSummary => 'Màn hình và điều khiển nhanh';

  @override
  String get settingsMenuLockdown => 'Chế độ khóa chặt';

  @override
  String get settingsMenuLockdownSummary => 'Vô hiệu hóa tương tác màn hình';

  @override
  String get settingsMenuFiles => 'Trình quản lý tập tin';

  @override
  String get settingsMenuFilesSummary => 'Duyệt, tải xuống và tải lên tập tin';

  @override
  String get settingsGroupHomeAssistant => 'Home Assistant';

  @override
  String get settingsGroupDisplay => 'Hiển thị';

  @override
  String get settingsGroupMediaCameras => 'Đa phương tiện & Camera';

  @override
  String get settingsGroupHousehold => 'Gia đình';

  @override
  String get settingsGroupKiosk => 'Kiosk';

  @override
  String get settingsGroupSystem => 'Hệ thống';

  @override
  String get settingsMenuMenu => 'Menu';

  @override
  String get settingsMenuTheme => 'Giao diện';

  @override
  String get settingsMenuLogout => 'Đăng xuất';

  @override
  String get settingsMenuSwitchKiosk => 'Chuyển đổi kiosk';

  @override
  String settingsMenuThemeState(String theme) {
    return 'Giao diện: $theme';
  }

  @override
  String get settingsMenuThemeAuto => 'Tự động';

  @override
  String get settingsMenuOverviewHeadlessSummary =>
      'Trạng thái và điều khiển nhanh';

  @override
  String get settingsMenuHomeAssistantHeadlessSummary => 'Kết nối';

  @override
  String get settingsMenuAudio => 'Âm thanh';

  @override
  String get settingsMenuAudioSummary => 'Âm lượng, micrô';

  @override
  String get settingsGroupMedia => 'Đa phương tiện';

  @override
  String get settingsMenuDlnaHeadlessSummary => 'Phát âm thanh từ xa';

  @override
  String get settingsMenuGesturesHeadlessSummary => 'Cử chỉ nút bấm và vỗ tay';

  @override
  String get settingsMenuLeds => 'Điều khiển đèn LED';

  @override
  String get settingsMenuLedsSummary => 'Màu sắc và hiệu ứng đèn trạng thái';

  @override
  String get settingsLedTimers => 'Bộ hẹn giờ';

  @override
  String get settingsLedNotifications => 'Thông báo';

  @override
  String get settingsLedIdle => 'Chờ';

  @override
  String get settingsLedEffects => 'Hiệu ứng';

  @override
  String get settingsGroupKioskSatellite => 'Kiosk Satellite';

  @override
  String get settingsMenuNavigation => 'Điều hướng';

  @override
  String get settingsMenuNavigationSummary => 'Cổ điển hoặc La bàn';

  @override
  String get navigationStyleSection => 'Kiểu điều hướng';

  @override
  String get navigationLayoutSection => 'Bố cục La bàn';

  @override
  String get navigationOptionsSection => 'Tùy chọn La bàn';

  @override
  String get settingNavStyleTitle => 'Kiểu điều hướng';

  @override
  String get settingNavStyleDescription =>
      'Cổ điển giữ lại menu ngăn kéo, kéo để làm mới và băng chuyền bảng điều khiển. La bàn vuốt chuyển đổi giữa các chế độ xem được bố trí theo hình chữ thập.';

  @override
  String get settingNavCompassLayoutTitle => 'Bố cục La bàn';

  @override
  String get settingNavCompassLayoutViewsDescription =>
      'Tối đa hai chế độ xem ở mỗi phía. Thêm nhiều chế độ xem bảng điều khiển Home Assistant và một chế độ xem cho mỗi loại khác.';

  @override
  String get settingNavCompassAnimationTitle => 'Hiệu ứng chuyển động vuốt';

  @override
  String get settingNavCompassAnimationDescription =>
      'Thu nhỏ để hiển thị các chế độ xem xung quanh, hoặc trượt thẳng sang.';

  @override
  String get settingNavCompassPositionTitle => 'Hiển thị vị trí khi vuốt';

  @override
  String get settingNavCompassPositionDescription =>
      'Một bản đồ nhỏ cho biết vị trí hiện tại của bạn.';

  @override
  String get settingNavCompassReturnMinutesTitle => 'Quay về trung tâm';

  @override
  String get settingNavCompassReturnMinutesDescription =>
      'Quay lại chế độ xem trung tâm sau khi không chạm trong khoảng thời gian này. Đặt thành 0 để giữ nguyên chế độ xem.';

  @override
  String get settingNavCompassMenuItemsTitle => 'Mục menu';

  @override
  String get settingNavQuickControlsItemsDescription =>
      'Những gì chế độ xem Điều khiển nhanh hiển thị. Dùng chung với menu ngăn kéo.';

  @override
  String get navigationClassic => 'Cổ điển';

  @override
  String get navigationCompass => 'La bàn';

  @override
  String get navigationZoom => 'Thu phóng';

  @override
  String get navigationSlide => 'Trượt';

  @override
  String get compassClassicViewHint =>
      'Chế độ xem Home Assistant kèm menu ngăn kéo.';

  @override
  String get compassCompassHint =>
      'Vuốt giữa các chế độ xem bố trí theo hình chữ thập.';

  @override
  String get compassLayoutViewsHint =>
      'Tối đa hai chế độ xem ở mỗi phía. Thêm nhiều chế độ xem bảng điều khiển Home Assistant và một chế độ xem cho mỗi loại khác. Chạm vào một chế độ xem để thay đổi, kể cả chế độ xem trung tâm.';

  @override
  String get compassOffNote =>
      'Tính năng kéo để làm mới, băng chuyền bảng điều khiển và vuốt cạnh mở menu ngăn kéo sẽ tắt khi La bàn đang bật.';

  @override
  String get settingOffUnderCompass => 'Tắt khi điều hướng La bàn đang bật.';

  @override
  String get compassQuickControlsView => 'Điều khiển nhanh';

  @override
  String get compassHomeDashboard => 'Home Assistant';

  @override
  String get compassAppLauncher => 'Trình khởi chạy ứng dụng';

  @override
  String get compassCenter => 'Trung tâm';

  @override
  String get compassAddTile => 'Thêm';

  @override
  String get compassAddView => 'Thêm chế độ xem';

  @override
  String get compassMoveIn => 'Di chuyển vào trong';

  @override
  String get compassMoveOut => 'Di chuyển ra ngoài';

  @override
  String get compassReplace => 'Thay thế';

  @override
  String get compassRemove => 'Xóa';

  @override
  String get compassChange => 'Thay đổi';

  @override
  String get compassSideUp => 'Trên';

  @override
  String get compassSideRight => 'Phải';

  @override
  String get compassSideDown => 'Dưới';

  @override
  String get compassSideLeft => 'Trái';

  @override
  String compassFirstView(String side) {
    return '$side, chế độ xem thứ nhất';
  }

  @override
  String compassSecondView(String side) {
    return '$side, chế độ xem thứ hai';
  }

  @override
  String get compassAddAbove => 'Thêm chế độ xem phía trên';

  @override
  String get compassAddBelow => 'Thêm chế độ xem phía dưới';

  @override
  String get compassAddLeft => 'Thêm chế độ xem bên trái';

  @override
  String get compassAddRight => 'Thêm chế độ xem bên phải';

  @override
  String get compassChangeCenter => 'Thay đổi chế độ xem trung tâm';

  @override
  String compassReplaceTitle(String name) {
    return 'Thay thế $name';
  }

  @override
  String get compassKindDashboard => 'Bảng điều khiển Home Assistant';

  @override
  String get compassKindDashboardHint =>
      'Bất kỳ chế độ xem nào, Trang tùy chỉnh và trang ứng dụng';

  @override
  String get compassKindTaken => 'Đã đặt';

  @override
  String get compassKindUnavailable => 'Chưa thiết lập trên kiosk này';

  @override
  String get compassKioskLocked => 'Kiosk đã khóa';

  @override
  String get compassQuickControls => 'Điều khiển nhanh';

  @override
  String get compassOpen => 'Mở';

  @override
  String get compassStateOn => 'Bật';

  @override
  String get compassStateOff => 'Tắt';

  @override
  String get compassHoldMode => 'Chế độ giữ';

  @override
  String get settingsMenuGroundControl => 'Ground Control';

  @override
  String get settingsMenuGroundControlFeatures => 'Voice Match và Vision Match';

  @override
  String get settingsMenuNativeDashboards => 'Bảng điều khiển gốc';

  @override
  String get settingNativeDashboardsHapticsDescription =>
      'Rung khi sử dụng nút bấm, thanh trượt và núm xoay trên bảng điều khiển gốc. Yêu cầu thiết bị có mô-tơ rung.';

  @override
  String get settingNativeDashboardsThemeDescription =>
      'Giao diện và âm thanh của bảng điều khiển gốc.';

  @override
  String get nativeDashboardsThemeDefault => 'Mặc định';

  @override
  String get nativeDashboardsThemeHint =>
      'Giao diện, phản hồi xúc giác và âm thanh chạm';

  @override
  String get nativeDashboardsThemeGlass => 'Kính';

  @override
  String get settingNativeDashboardsBackgroundColorDescription =>
      'Màu nền phía sau các thẻ.';

  @override
  String get settingNativeDashboardsBackgroundImageTitle => 'Hình nền';

  @override
  String get settingNativeDashboardsBackgroundImageDescription =>
      'Một bức ảnh từ thư viện của thiết bị.';

  @override
  String get nativeDashboardsBackgroundImage => 'Hình ảnh';

  @override
  String get settingNativeDashboardsBackgroundUrlDescription =>
      'Địa chỉ của hình ảnh mà thiết bị tải về.';

  @override
  String get settingNativeDashboardsBackgroundRefreshTitle =>
      'Làm mới hình ảnh';

  @override
  String get settingNativeDashboardsBackgroundRefreshDescription =>
      'Số phút giữa các lần tải hình ảnh. Nhập 0 để chỉ tải khi lưu địa chỉ.';

  @override
  String get nativeDashboardsNew => 'Bảng điều khiển mới';

  @override
  String get nativeDashboardsEmptyTitle => 'Chưa có bảng điều khiển gốc nào';

  @override
  String get nativeDashboardsEmptyText =>
      'Bảng điều khiển gốc được vẽ trực tiếp mà không cần trình duyệt, nên mở nhanh hơn và tốn ít bộ nhớ hơn bảng điều khiển Home Assistant.';

  @override
  String get nativeDashboardsCreate => 'Tạo';

  @override
  String get nativeDashboardsCopyLink => 'Sao chép liên kết';

  @override
  String get nativeDashboardsLinkCopied => 'Đã sao chép liên kết';

  @override
  String get nativeDashboardsReplaceFromFile => 'Thay thế từ tập tin';

  @override
  String nativeDashboardsReplaceTitle(String name) {
    return 'Thay thế $name?';
  }

  @override
  String get nativeDashboardsReplaceText =>
      'Các chế độ xem, thẻ và thanh neo trong tập tin sẽ thay thế nội dung của bảng điều khiển này. Tên và liên kết được giữ nguyên, nên bảng điều khiển vẫn giữ vị trí là bảng điều khiển khởi động, trong xoay vòng chế độ xem và trong La bàn.';

  @override
  String get nativeDashboardsReplace => 'Thay thế';

  @override
  String get nativeDashboardsReplaced => 'Đã thay thế bảng điều khiển';

  @override
  String nativeDashboardsDeleteTitle(String name) {
    return 'Xóa $name?';
  }

  @override
  String get nativeDashboardsDeleteText =>
      'Các liên kết mở bảng điều khiển này sẽ ngừng hoạt động.';

  @override
  String get nativeDashboardsThemeNotebook => 'Sổ tay';

  @override
  String get nativeDashboardsThemeWood => 'Gỗ';

  @override
  String get nativeDashboardsRedo => 'Làm lại';

  @override
  String get nativeDashboardsAddCard => 'Thêm thẻ';

  @override
  String get nativeDashboardsCover => 'Rèm / Cửa cuốn';

  @override
  String get nativeDashboardsCoverHint =>
      'Rèm / cửa cuốn kèm nút bấm và thanh trượt';

  @override
  String get nativeDashboardsControls => 'Điều khiển';

  @override
  String get nativeDashboardsCoverButtons => 'Nút bấm';

  @override
  String get nativeDashboardsCoverPosition => 'Thanh trượt vị trí';

  @override
  String get nativeDashboardsCoverTilt => 'Thanh trượt độ nghiêng';

  @override
  String get nativeDashboardsViewOrder => 'Thứ tự chế độ xem';

  @override
  String get nativeDashboardsMargins => 'Lề';

  @override
  String get nativeDashboardsMarginTop => 'Trên';

  @override
  String get nativeDashboardsMarginLeft => 'Trái';

  @override
  String get nativeDashboardsGraphExtrema => 'Nhỏ nhất và lớn nhất';

  @override
  String get nativeDashboardsGraphAverageShown => 'Trung bình';

  @override
  String get nativeDashboardsGraphValueLabels => 'Nhãn giá trị';

  @override
  String get nativeDashboardsGraphTimeLabels => 'Nhãn thời gian';

  @override
  String get nativeDashboardsLineColor => 'Màu đường';

  @override
  String get nativeDashboardsColorThresholds => 'Màu theo giá trị';

  @override
  String get nativeDashboardsAddColor => 'Thêm màu';

  @override
  String get nativeDashboardsColorRules => 'Màu theo trạng thái';

  @override
  String get nativeDashboardsColorRulesHint =>
      'Hiển thị màu đầu tiên có điều kiện được đáp ứng.';

  @override
  String get nativeDashboardsCardEntity => 'Thực thể của thẻ';

  @override
  String get nativeDashboardsEachEntity => 'Từng thực thể của thẻ';

  @override
  String get nativeDashboardsPointsPerHour => 'Số điểm mỗi giờ';

  @override
  String get nativeDashboardsPointValue => 'Mỗi điểm hiển thị';

  @override
  String get nativeDashboardsPointHighest => 'Cao nhất';

  @override
  String get nativeDashboardsPointLowest => 'Thấp nhất';

  @override
  String get nativeDashboardsPointFirst => 'Đầu tiên';

  @override
  String get nativeDashboardsPointLast => 'Cuối cùng';

  @override
  String get nativeDashboardsStateSize => 'Kích thước trạng thái';

  @override
  String get nativeDashboardsAspectRatio => 'Tỷ lệ khung hình';

  @override
  String get nativeDashboardsIconSize => 'Kích thước biểu tượng';

  @override
  String get nativeDashboardsStack => 'Ngăn xếp';

  @override
  String get nativeDashboardsStackHint =>
      'Các thẻ xếp trên dưới hoặc cạnh nhau, gộp lại thành một thẻ.';

  @override
  String get nativeDashboardsStackFrame => 'Hiển thị như một thẻ';

  @override
  String get nativeDashboardsStackCards => 'Thẻ';

  @override
  String get nativeDashboardsGauge => 'Đồng hồ đo';

  @override
  String get nativeDashboardsMap => 'Bản đồ';

  @override
  String get nativeDashboardsMapHint =>
      'Người, trình theo dõi và khu vực trên bản đồ đường phố.';

  @override
  String get nativeDashboardsMapStyle => 'Kiểu bản đồ';

  @override
  String get nativeDashboardsMapTileUrl => 'URL ô bản đồ';

  @override
  String get nativeDashboardsMapGray => 'Xám';

  @override
  String get nativeDashboardsMapMuted => 'Dịu';

  @override
  String get nativeDashboardsMapMarkers => 'Điểm đánh dấu';

  @override
  String get nativeDashboardsMapPin => 'Ghim';

  @override
  String get nativeDashboardsMapDot => 'Chấm';

  @override
  String get nativeDashboardsMapAccuracy => 'Độ chính xác GPS';

  @override
  String get nativeDashboardsMapDefaultZoom => 'Mức thu phóng mặc định';

  @override
  String get nativeDashboardsMapFollow => 'Theo dõi thực thể';

  @override
  String get nativeDashboardsMapFitZones => 'Vừa khung các khu vực';

  @override
  String get nativeDashboardsMapPanZoom => 'Kéo và thu phóng';

  @override
  String get nativeDashboardsMapRecenter => 'Căn giữa lại';

  @override
  String get nativeDashboardsGaugeHint =>
      'Giá trị của cảm biến trên mặt đồng hồ hoặc thanh.';

  @override
  String get nativeDashboardsGaugeClassic => 'Cổ điển';

  @override
  String get nativeDashboardsGaugeRing => 'Vòng';

  @override
  String get nativeDashboardsGaugeBar => 'Thanh';

  @override
  String get nativeDashboardsGaugeNeedle => 'Kim';

  @override
  String get nativeDashboardsUnit => 'Đơn vị';

  @override
  String get nativeDashboardsSeparator => 'Đường phân cách';

  @override
  String get nativeDashboardsSeparatorHint =>
      'Một đường kẻ, một đường kẻ có tiêu đề hoặc một khoảng trống giữa các thẻ.';

  @override
  String get nativeDashboardsPill => 'Viên nang';

  @override
  String get nativeDashboardsPillHint =>
      'Một nút bo tròn để bật và tắt hoặc trượt để chỉnh mức, kèm các nút phụ.';

  @override
  String get nativeDashboardsPopup => 'Cửa sổ bật lên';

  @override
  String get nativeDashboardsPopupHint =>
      'Các thẻ trong một bảng trượt lên khi một nút hoặc liên kết mở nó.';

  @override
  String get nativeDashboardsSeparatorLine => 'Đường kẻ';

  @override
  String get nativeDashboardsSeparatorSpace => 'Khoảng trống';

  @override
  String get nativeDashboardsLineStyle => 'Kiểu đường';

  @override
  String get nativeDashboardsLineSolid => 'Liền';

  @override
  String get nativeDashboardsLineDashed => 'Gạch ngang';

  @override
  String get nativeDashboardsLineDotted => 'Chấm chấm';

  @override
  String get nativeDashboardsThickness => 'Độ dày';

  @override
  String get nativeDashboardsSpacing => 'Khoảng cách';

  @override
  String get nativeDashboardsPillSwitch => 'Công tắc';

  @override
  String get nativeDashboardsPillSlider => 'Thanh trượt';

  @override
  String get nativeDashboardsSlideToOff => 'Trượt để tắt';

  @override
  String get nativeDashboardsSubButtons => 'Nút phụ';

  @override
  String get nativeDashboardsCloseAfter => 'Đóng sau';

  @override
  String get nativeDashboardsSwipe => 'Vuốt';

  @override
  String get nativeDashboardsSwipeHint =>
      'Nhiều thẻ ở cùng một chỗ, vuốt để xem lần lượt từng thẻ.';

  @override
  String get nativeDashboardsTabs => 'Thẻ tab';

  @override
  String get nativeDashboardsTabsHint =>
      'Các thẻ nằm dưới một hàng tab, mỗi lần hiển thị một tab.';

  @override
  String get nativeDashboardsAutoAdvance => 'Tự động chuyển';

  @override
  String get nativeDashboardsPageDots => 'Chấm chỉ trang';

  @override
  String get nativeDashboardsLoopPages => 'Lặp vòng các trang';

  @override
  String get nativeDashboardsDefaultTab => 'Tab mặc định';

  @override
  String get nativeDashboardsTab => 'Tab';

  @override
  String get nativeDashboardsGraphMin => 'Thấp';

  @override
  String get nativeDashboardsGraphAverage => 'TB';

  @override
  String get nativeDashboardsGraphMax => 'Cao';

  @override
  String get nativeDashboardsFeaturesPosition => 'Vị trí tính năng';

  @override
  String get nativeDashboardsFeaturesInline => 'Cùng hàng';

  @override
  String get nativeDashboardsMarginBottom => 'Dưới';

  @override
  String get nativeDashboardsMarginRight => 'Phải';

  @override
  String get nativeDashboardsVisibilityHint =>
      'Hiển thị khi đáp ứng mọi điều kiện.';

  @override
  String get nativeDashboardsAddCondition => 'Thêm điều kiện';

  @override
  String get nativeDashboardsConditionState => 'Trạng thái thực thể';

  @override
  String get nativeDashboardsConditionNumericState => 'Trạng thái số';

  @override
  String get nativeDashboardsConditionScreen => 'Kích thước màn hình';

  @override
  String get nativeDashboardsConditionPerson => 'Người đứng trước kiosk';

  @override
  String get nativeDashboardsConditionKiosk => 'Kiosk';

  @override
  String get nativeDashboardsConditionKioskState => 'Trạng thái kiosk';

  @override
  String get nativeDashboardsConditionAnd => 'Tất cả điều kiện';

  @override
  String get nativeDashboardsConditionOr => 'Bất kỳ điều kiện nào';

  @override
  String get nativeDashboardsStateIs => 'Là';

  @override
  String get nativeDashboardsStateIsNot => 'Không phải là';

  @override
  String get nativeDashboardsOtherState => 'Trạng thái khác';

  @override
  String get nativeDashboardsAbove => 'Trên';

  @override
  String get nativeDashboardsBelow => 'Dưới';

  @override
  String get nativeDashboardsScreenMobile => 'Điện thoại';

  @override
  String get nativeDashboardsScreenTablet => 'Máy tính bảng';

  @override
  String get nativeDashboardsScreenDesktop => 'Máy tính để bàn';

  @override
  String get nativeDashboardsScreenWide => 'Màn hình rộng';

  @override
  String get nativeDashboardsAfter => 'Sau';

  @override
  String get nativeDashboardsBefore => 'Trước';

  @override
  String get nativeDashboardsDays => 'Ngày';

  @override
  String get nativeDashboardsTimerRunning => 'Bộ hẹn giờ đang chạy';

  @override
  String get nativeDashboardsAlarmRinging => 'Báo thức đang reo';

  @override
  String get nativeDashboardsHaUnreachable =>
      'Không thể kết nối tới Home Assistant';

  @override
  String get nativeDashboardsHiddenNow => 'Hiện đang ẩn';

  @override
  String get nativeDashboardsPreviewAs => 'Xem trước dưới dạng';

  @override
  String get nativeDashboardsAsItIs => 'Như hiện tại';

  @override
  String get nativeDashboardsNobody => 'Không có ai';

  @override
  String get nativeDashboardsDay => 'Ngày';

  @override
  String get nativeDashboardsRemoveSectionTitle => 'Xóa phần này?';

  @override
  String get nativeDashboardsRemoveSectionMessage =>
      'Các thẻ trong phần này cũng sẽ bị xóa theo. Hoàn tác sẽ khôi phục lại cho đến khi bạn nhấn Xong.';

  @override
  String get nativeDashboardsRemoveViewTitle => 'Xóa chế độ xem này?';

  @override
  String get nativeDashboardsRemoveViewMessage =>
      'Các phần và thẻ bên trong cũng sẽ bị xóa theo. Hoàn tác sẽ khôi phục lại cho đến khi bạn nhấn Xong.';

  @override
  String get nativeDashboardsEditOnKiosk => 'Sửa trên kiosk';

  @override
  String get nativeDashboardsHeight => 'Chiều cao';

  @override
  String get nativeDashboardsPreviewFailed =>
      'Kiosk không thể vẽ chế độ xem này.';

  @override
  String get nativeDashboardsInformation => 'Thông tin';

  @override
  String get nativeDashboardsSearchCards => 'Tìm kiếm thẻ';

  @override
  String get nativeDashboardsShowCurrentWeather =>
      'Hiển thị thời tiết hiện tại';

  @override
  String get nativeDashboardsCardSettings => 'Cài đặt thẻ';

  @override
  String get nativeDashboardsAddSection => 'Thêm phần';

  @override
  String get nativeDashboardsSectionSettings => 'Cài đặt phần';

  @override
  String get nativeDashboardsSectionWidthHint =>
      'Số cột của chế độ xem mà phần này chiếm khi màn hình đủ chỗ.';

  @override
  String get nativeDashboardsHeadingStyle => 'Kiểu';

  @override
  String get nativeDashboardsHeadingStyleTitle => 'Tiêu đề chính';

  @override
  String get nativeDashboardsHeadingStyleSubtitle => 'Tiêu đề phụ';

  @override
  String get nativeDashboardsAlignment => 'Căn chỉnh';

  @override
  String get nativeDashboardsAlignLeft => 'Trái';

  @override
  String get nativeDashboardsAlignCenter => 'Giữa';

  @override
  String get nativeDashboardsAlignRight => 'Phải';

  @override
  String get nativeDashboardsViewSettings => 'Cài đặt chế độ xem';

  @override
  String get nativeDashboardsMaxSections => 'Số phần tối đa theo chiều ngang';

  @override
  String get nativeDashboardsIconColor => 'Màu biểu tượng';

  @override
  String get nativeDashboardsIconColorsWhenOff => 'Màu biểu tượng khi tắt';

  @override
  String get nativeDashboardsColumnWidths => 'Độ rộng cột';

  @override
  String nativeDashboardsColumnNumber(String number) {
    return 'Cột $number';
  }

  @override
  String get nativeDashboardsEqualWidths => 'Độ rộng bằng nhau';

  @override
  String get nativeDashboardsHeader => 'Đầu trang';

  @override
  String get nativeDashboardsFooter => 'Chân trang';

  @override
  String get nativeDashboardsMiniGraph => 'Biểu đồ thu nhỏ';

  @override
  String get nativeDashboardsMiniGraphHint =>
      'Cảm biến và lịch sử dưới dạng đường biểu diễn';

  @override
  String get nativeDashboardsClockWeather => 'Đồng hồ và thời tiết';

  @override
  String get nativeDashboardsClockWeatherHint =>
      'Thời gian, thời tiết hiện tại và các ngày tới';

  @override
  String get nativeDashboardsHoursToShow => 'Số giờ hiển thị';

  @override
  String get nativeDashboardsForecastDays => 'Số ngày dự báo';

  @override
  String get nativeDashboardsLayout => 'Bố cục';

  @override
  String get nativeDashboardsVertical => 'Dọc';

  @override
  String get nativeDashboardsHorizontal => 'Ngang';

  @override
  String get nativeDashboardsSecondaryInfo => 'Thông tin phụ';

  @override
  String get nativeDashboardsInfoState => 'Trạng thái';

  @override
  String get nativeDashboardsInfoLastChanged => 'Thay đổi lần cuối';

  @override
  String get nativeDashboardsShowEntityPicture => 'Hiển thị ảnh thực thể';

  @override
  String get nativeDashboardsShowState => 'Hiển thị trạng thái';

  @override
  String get nativeDashboardsShowName => 'Hiển thị tên';

  @override
  String get nativeDashboardsGraphHeight => 'Chiều cao biểu đồ';

  @override
  String get nativeDashboardsLineWidth => 'Độ dày đường';

  @override
  String get nativeDashboardsDecimals => 'Số chữ số thập phân';

  @override
  String get nativeDashboardsAuto => 'Tự động';

  @override
  String get nativeDashboardsShow => 'Hiển thị';

  @override
  String get nativeDashboardsLegend => 'Chú giải';

  @override
  String get nativeDashboardsFill => 'Tô nền';

  @override
  String get nativeDashboardsSmoothing => 'Làm mượt đường';

  @override
  String get nativeDashboardsTemperatureSensor => 'Cảm biến nhiệt độ';

  @override
  String get nativeDashboardsCamera => 'Camera';

  @override
  String get nativeDashboardsCameraHint =>
      'Hình ảnh hoặc video trực tiếp của camera';

  @override
  String get nativeDashboardsLiveVideo => 'Video trực tiếp';

  @override
  String get nativeDashboardsFit => 'Vừa khung';

  @override
  String get nativeDashboardsFitCover => 'Che phủ';

  @override
  String get nativeDashboardsFitContain => 'Chứa trọn';

  @override
  String get nativeDashboardsFitFill => 'Kéo giãn lấp đầy';

  @override
  String get nativeDashboardsGraph => 'Biểu đồ';

  @override
  String get nativeDashboardsFromEntity => 'Từ thực thể';

  @override
  String get nativeDashboardsHeading => 'Tiêu đề';

  @override
  String get nativeDashboardsAddEntity => 'Thêm thực thể';

  @override
  String get nativeDashboardsSize => 'Kích thước';

  @override
  String get nativeDashboardsWidth => 'Chiều rộng';

  @override
  String get nativeDashboardsRows => 'Số hàng';

  @override
  String get nativeDashboardsTap => 'Chạm';

  @override
  String get nativeDashboardsMoreInfo => 'Thông tin chi tiết';

  @override
  String get nativeDashboardsCustomAction => 'Hành động tùy chỉnh';

  @override
  String get nativeDashboardsTile => 'Thẻ ô';

  @override
  String get nativeDashboardsLightCard => 'Đèn';

  @override
  String get nativeDashboardsThermostat => 'Bộ điều nhiệt';

  @override
  String get nativeDashboardsTileHint =>
      'Bất kỳ thực thể nào, kèm các tính năng như độ sáng hoặc nút điều khiển rèm.';

  @override
  String get nativeDashboardsLightHint =>
      'Bộ điều khiển độ sáng hình tròn cho một đèn.';

  @override
  String get nativeDashboardsThermostatHint =>
      'Núm xoay cho thực thể điều hòa khí hậu.';

  @override
  String get nativeDashboardsButtonHint =>
      'Chạy một hành động chỉ với một lần chạm.';

  @override
  String get nativeDashboardsEntitiesHint =>
      'Danh sách các thực thể, mỗi hàng một thực thể.';

  @override
  String get nativeDashboardsSensorHint => 'Giá trị của một cảm biến.';

  @override
  String get nativeDashboardsHeadingHint => 'Tiêu đề cho một phần.';

  @override
  String get nativeDashboardsLightBrightness => 'Độ sáng đèn';

  @override
  String get nativeDashboardsCoverOpenClose => 'Mở và đóng rèm';

  @override
  String get nativeDashboardsSelectOptions => 'Tùy chọn lựa chọn';

  @override
  String get nativeDashboardsFanSpeed => 'Tốc độ quạt';

  @override
  String get nativeDashboardsFeatureLightColorTemp => 'Nhiệt độ màu đèn';

  @override
  String get nativeDashboardsFeatureCoverPosition => 'Vị trí rèm';

  @override
  String get nativeDashboardsFeatureToggle => 'Bật/tắt';

  @override
  String get nativeDashboardsFeatureTargetTemperature => 'Nhiệt độ mục tiêu';

  @override
  String get nativeDashboardsFeatureLockCommands => 'Lệnh khóa';

  @override
  String get nativeDashboardsFeatureAlarmModes => 'Chế độ báo động';

  @override
  String get nativeDashboardsFeatureNumericInput => 'Nhập số';

  @override
  String get nativeDashboardsFeatureVolumeSlider =>
      'Thanh trượt âm lượng trình phát đa phương tiện';

  @override
  String get nativeDashboardsEnterCode => 'Nhập mã';

  @override
  String get nativeDashboardsHvacModes => 'Chế độ HVAC';

  @override
  String get nativeDashboardsEmptyView => 'Chế độ xem này chưa có thẻ nào.';

  @override
  String get nativeDashboardsAddDock => 'Thêm thanh neo';

  @override
  String get nativeDashboardsDock => 'Thanh neo';

  @override
  String get nativeDashboardsDockSettings => 'Cài đặt thanh neo';

  @override
  String get nativeDashboardsDockEdge => 'Cạnh';

  @override
  String get nativeDashboardsDockOrderHint =>
      'Các thanh neo được bố trí theo thứ tự. Thanh đầu tiên chạy hết chiều dài cạnh của nó và các thanh tiếp theo nằm vừa trong khoảng trống còn lại. Trên điện thoại, thanh neo bên trái và bên phải sẽ chuyển xuống dưới cùng.';

  @override
  String get nativeDashboardsMoveEarlier => 'Di chuyển lên trước';

  @override
  String get nativeDashboardsMoveLater => 'Di chuyển ra sau';

  @override
  String get nativeDashboardsRemoveDockTitle => 'Xóa thanh neo này?';

  @override
  String get nativeDashboardsRemoveDockMessage =>
      'Các thẻ trong thanh neo cũng sẽ bị xóa theo. Hoàn tác sẽ khôi phục lại cho đến khi bạn nhấn Xong.';

  @override
  String get nativeDashboardsNavigationHint =>
      'Các nút cho chế độ xem của bảng điều khiển, thiết kế cho thanh neo.';

  @override
  String get nativeDashboardsDockFloating => 'Nổi';

  @override
  String get nativeDashboardsDockFlat => 'Phẳng';

  @override
  String get nativeDashboardsAddButton => 'Thêm nút';

  @override
  String get nativeDashboardsEditButton => 'Sửa nút';

  @override
  String get nativeDashboardsGoTo => 'Đi tới';

  @override
  String get nativeDashboardsLink => 'Liên kết';

  @override
  String get nativeDashboardsUseViews =>
      'Dùng các chế độ xem của bảng điều khiển';

  @override
  String get nativeDashboardsFoldedDocks => 'Các thanh neo không đủ chỗ';

  @override
  String get nativeDashboardsGlance => 'Xem nhanh';

  @override
  String get nativeDashboardsGlanceHint =>
      'Nhiều thực thể đặt cạnh nhau, kèm biểu tượng và trạng thái.';

  @override
  String get nativeDashboardsPicture => 'Hình ảnh';

  @override
  String get nativeDashboardsPictureHint =>
      'Hình ảnh từ liên kết hoặc Home Assistant, kèm hành động chạm.';

  @override
  String get nativeDashboardsBadges => 'Huy hiệu';

  @override
  String get nativeDashboardsBadgesHint =>
      'Các thẻ nhỏ kèm biểu tượng và trạng thái thực thể, thiết kế cho đầu trang.';

  @override
  String get nativeDashboardsBadge => 'Huy hiệu';

  @override
  String get nativeDashboardsColumns => 'Số cột';

  @override
  String get nativeDashboardsFromTemplate => 'Bắt đầu từ mẫu';

  @override
  String get nativeDashboardsTemplateScenes => 'Ngữ cảnh';

  @override
  String get nativeDashboardsNewHint =>
      'Tạo một bảng điều khiển gốc trống mới.';

  @override
  String get nativeDashboardsLightExtraButton => 'Nút phụ';

  @override
  String get nativeDashboardsLightExtraIcon => 'Biểu tượng nút phụ';

  @override
  String get nativeDashboardsPowerButton => 'Nút nguồn';

  @override
  String get nativeDashboardsColorTempButton => 'Nút nhiệt độ màu';

  @override
  String get nativeDashboardsColorButton => 'Nút màu sắc';

  @override
  String get nativeDashboardsFanModes => 'Chế độ quạt';

  @override
  String get nativeDashboardsSwingModes => 'Chế độ đảo gió';

  @override
  String get nativeDashboardsSwingHorizontalModes => 'Chế độ đảo gió ngang';

  @override
  String get nativeDashboardsPresetModes => 'Chế độ đặt sẵn';

  @override
  String get nativeDashboardsCompactStyle => 'Kiểu thu gọn';

  @override
  String get nativeDashboardsDropdown => 'Danh sách thả xuống';

  @override
  String get nativeDashboardsModes => 'Chế độ';

  @override
  String get nativeDashboardsEditEntity => 'Sửa thực thể';

  @override
  String get nativeDashboardsViewport => 'Khung nhìn';

  @override
  String get nativeDashboardsShowClock => 'Hiển thị đồng hồ';

  @override
  String get nativeDashboardsShowWeather => 'Hiển thị thời tiết';

  @override
  String get nativeDashboardsShowForecast => 'Hiển thị dự báo';

  @override
  String get nativeDashboardsDigitalClock => 'Đồng hồ kỹ thuật số';

  @override
  String get nativeDashboardsDigitalClockHint =>
      'Thời gian hiển thị bằng chữ số lớn';

  @override
  String get nativeDashboardsClockSize => 'Kích thước đồng hồ';

  @override
  String get nativeDashboardsSmall => 'Nhỏ';

  @override
  String get nativeDashboardsMedium => 'Vừa';

  @override
  String get nativeDashboardsLarge => 'Lớn';

  @override
  String get nativeDashboardsMiniMediaPlayer =>
      'Trình phát đa phương tiện thu nhỏ';

  @override
  String get nativeDashboardsMiniMediaPlayerHint =>
      'Nội dung kiosk này đang phát, kèm các nút điều khiển';

  @override
  String get nativeDashboardsTimersHint =>
      'Các bộ hẹn giờ của kiosk này, kèm nút bắt đầu nhanh';

  @override
  String get nativeDashboardsCalendarHint =>
      'Các sự kiện sắp tới từ lịch của bạn';

  @override
  String get nativeDashboardsCalendarAgenda => 'Danh sách sự kiện';

  @override
  String get nativeDashboardsCalendarWeekStrip => 'Dải tuần';

  @override
  String get nativeDashboardsCalendarDays => 'Số ngày hiển thị';

  @override
  String get nativeDashboardsCalendarEvents => 'Số sự kiện hiển thị';

  @override
  String nativeDashboardsCalendarTimeLeft(String duration) {
    return 'còn $duration';
  }

  @override
  String get nativeDashboardsQuickTimers => 'Hẹn giờ nhanh';

  @override
  String get nativeDashboardsTimerInput => 'Cách nhập hẹn giờ';

  @override
  String get nativeDashboardsTimerKeypad => 'Bàn phím số';

  @override
  String nativeDashboardsTimerMinutes(String count) {
    return '$count phút';
  }

  @override
  String nativeDashboardsTimerHours(String count) {
    return '$count giờ';
  }

  @override
  String get nativeDashboardsLibraryButton => 'Nút Thư viện nhạc';

  @override
  String get nativeDashboardsFitContent => 'Vừa khít nội dung';

  @override
  String get nativeDashboardsPerformAction => 'Thực hiện hành động';

  @override
  String get nativeDashboardsNavigate => 'Điều hướng';

  @override
  String get nativeDashboardsActionData => 'Dữ liệu (tùy chọn)';

  @override
  String get nativeDashboardsConfirmAction => 'Hỏi xác nhận';

  @override
  String get nativeDashboardsConfirmQuestion => 'Câu hỏi';

  @override
  String get nativeDashboardsConfirmOpen => 'Hỏi trước khi mở';

  @override
  String get nativeDashboardsConfirmClose => 'Hỏi trước khi đóng';

  @override
  String get nativeDashboardsConfirmDefault => 'Bạn có chắc không?';

  @override
  String get nativeDashboardsActionDataInvalid =>
      'Dữ liệu phải là một đối tượng JSON.';

  @override
  String get nativeDashboardsFleetShared =>
      'Chia sẻ với đội thiết bị. Thay đổi được lưu trên thiết bị dẫn đầu trước.';

  @override
  String nativeDashboardsFleetUnreachable(String leader) {
    return 'Không thể thay đổi bảng điều khiển đội thiết bị khi không thể kết nối tới $leader.';
  }

  @override
  String get nativeDashboardsFleetChanged =>
      'Bảng điều khiển này đã bị thay đổi ở nơi khác trong lúc bạn đang chỉnh sửa. Thay đổi của bạn chưa được lưu.';

  @override
  String nativeDashboardsFleetRefused(String leader) {
    return 'Kiosk này không còn quyền thay đổi bảng điều khiển của đội thiết bị trên $leader.';
  }

  @override
  String get nativeDashboardsMoveToPrevious => 'Di chuyển về trước';

  @override
  String get nativeDashboardsMoveToNext => 'Di chuyển ra sau';

  @override
  String get nativeDashboardsKioskAction => 'Hành động Kiosk Satellite';

  @override
  String nativeDashboardsDefaultAction(String action) {
    return 'Mặc định ($action)';
  }

  @override
  String get nativeDashboardsActionRun => 'Chạy';

  @override
  String get nativeDashboardsActionPress => 'Nhấn';

  @override
  String get nativeDashboardsCardBackground => 'Màu nền';

  @override
  String get settingNativeDashboardsUiScaleTitle => 'Tỷ lệ giao diện';

  @override
  String get settingNativeDashboardsUiScaleDescription =>
      'Kích thước của mọi thành phần trên bảng điều khiển gốc.';

  @override
  String get settingNativeDashboardsTextScaleDescription =>
      'Kích thước văn bản trên bảng điều khiển gốc.';

  @override
  String get nativeDashboardsSizing => 'Kích cỡ';

  @override
  String get compassKindNativeDashboard => 'Bảng điều khiển gốc';

  @override
  String get compassKindNativeDashboardHint =>
      'Nhiều bảng điều khiển tùy theo không gian của bố cục';

  @override
  String get nativeDashboardsCoverOpens => 'Hướng mở';

  @override
  String get nativeDashboardsOpensLeft => 'Sang trái';

  @override
  String get nativeDashboardsOpensRight => 'Sang phải';

  @override
  String get nativeDashboardsOpensBoth => 'Sang hai bên';

  @override
  String get nativeDashboardsOpensUp => 'Lên trên';

  @override
  String get nativeDashboardsOpensDown => 'Xuống dưới';

  @override
  String get nativeDashboardsCreatedOn => 'Tạo trên';

  @override
  String get nativeDashboardsSizeHint =>
      'Kích thước tính bằng điểm ảnh logic, tức số điểm ảnh của màn hình chia cho tỷ lệ của nó.';

  @override
  String nativeDashboardsSizeThisKiosk(String size, String pixels) {
    return 'Kiosk này có kích thước $size ($pixels).';
  }

  @override
  String get nativeDashboardsDiscardTitle => 'Hủy bỏ thay đổi?';

  @override
  String get nativeDashboardsDiscardRevertMessage =>
      'Hoàn nguyên mọi thay đổi đã thực hiện đối với bảng điều khiển trong phiên chỉnh sửa này.';

  @override
  String get nativeDashboardsDiscard => 'Hủy bỏ';

  @override
  String get nativeDashboardsShowProtocol => 'Hiển thị giao thức';

  @override
  String get nativeDashboardsSnapshot => 'Ảnh chụp nhanh';

  @override
  String get nativeDashboardsShowFullScreenButton =>
      'Hiển thị nút toàn màn hình';

  @override
  String get nativeDashboardsFullScreen => 'Toàn màn hình';

  @override
  String get nativeDashboardsDiscardChangedElsewhere =>
      'Không thể hủy bỏ vì bảng điều khiển này cũng đã bị thay đổi ở nơi khác trong cùng phiên chỉnh sửa.';

  @override
  String get nativeDashboardsShowArtworkBackground =>
      'Hiển thị ảnh bìa làm nền';

  @override
  String get nativeDashboardsSkin => 'Giao diện trang trí';

  @override
  String get settingsMenuNativeDashboardsSummary =>
      'Bảng điều khiển và giao diện người dùng';

  @override
  String get nativeDashboardsUserInterfaceSkinHint =>
      'Giao diện trang trí, kích cỡ, phản hồi xúc giác và âm thanh chạm';

  @override
  String get settingNativeDashboardsTapSoundSkinDescription =>
      'Phát âm thanh chạm của giao diện trang trí khi sử dụng nút bấm, thanh trượt và núm xoay trên bảng điều khiển gốc.';

  @override
  String get settingNativeDashboardsBackgroundSkinDescription =>
      'Phần nền phía sau các thẻ: nền riêng của giao diện trang trí, màu sắc hoặc hình ảnh.';

  @override
  String get nativeDashboardsMarkdown => 'Markdown';

  @override
  String get nativeDashboardsMarkdownHint =>
      'Văn bản với Markdown và bản mẫu Home Assistant.';

  @override
  String get nativeDashboardsTemplateCard => 'Bản mẫu';

  @override
  String get nativeDashboardsTemplateCardHint =>
      'Một biểu tượng và hai dòng văn bản từ bản mẫu Home Assistant.';

  @override
  String get nativeDashboardsContent => 'Nội dung';

  @override
  String get nativeDashboardsPrimaryInfo => 'Thông tin chính';

  @override
  String get nativeDashboardsBadgeIcon => 'Biểu tượng huy hiệu';

  @override
  String get nativeDashboardsBadgeColor => 'Màu huy hiệu';

  @override
  String get nativeDashboardsShowCardBackground => 'Hiển thị nền thẻ';

  @override
  String get nativeDashboardsWrapSecondaryInfo => 'Xuống dòng thông tin phụ';

  @override
  String get nativeDashboardsChooseTemplate => 'Chọn bản mẫu';

  @override
  String nativeDashboardsUseTemplateSkin(String skin) {
    return 'Sử dụng giao diện trang trí $skin?';
  }

  @override
  String get nativeDashboardsUseTemplateSkinText =>
      'Bảng điều khiển này được thiết kế cho giao diện này. Giao diện trang trí sẽ áp dụng cho tất cả bảng điều khiển gốc.';

  @override
  String get nativeDashboardMoreInfoFailed =>
      'Không thể hiển thị nội dung này. Chạm để đóng.';

  @override
  String get nativeDashboardsUseSkin => 'Dùng giao diện';

  @override
  String get nativeDashboardsTemplatesBuiltIn => 'Tích hợp sẵn';

  @override
  String get nativeDashboardsTemplatesPlugins => 'Plugin';

  @override
  String nativeDashboardsTemplateFromPlugin(String plugin) {
    return 'Từ $plugin';
  }

  @override
  String get nativeDashboardsTemplateTablet => 'Máy tính bảng (1920x1080)';

  @override
  String get nativeDashboardsTemplateTabletHint =>
      'Tổng quan có camera, đèn theo phòng và điều hòa.';

  @override
  String get nativeDashboardsTemplateSmall => 'Màn hình nhỏ (1280x800)';

  @override
  String get nativeDashboardsTemplateSmallHint =>
      'Ít thẻ hơn, kích thước lớn hơn cho màn hình 8 inch.';

  @override
  String get nativeDashboardsTemplateExtraSmall =>
      'Màn hình siêu nhỏ (960x480)';

  @override
  String get nativeDashboardsTemplateExtraSmallHint =>
      'Các mục thiết yếu trong vài thẻ lớn cho màn hình 5 inch.';

  @override
  String get nativeDashboardsIntro =>
      'Bảng điều khiển gốc được Kiosk Satellite vẽ trực tiếp mà không qua WebView, giúp mở nhanh và cuộn mượt mà ngay cả trên các thiết bị cấu hình thấp.';

  @override
  String get nativeDashboardsNameStep => 'Đặt tên bảng điều khiển';

  @override
  String get nativeDashboardsAfterCreating => 'Sau khi tạo bảng điều khiển:';

  @override
  String get nativeDashboardsSetDefaultCheck =>
      'Đặt làm bảng điều khiển mặc định';

  @override
  String get nativeDashboardsEditCheck => 'Chỉnh sửa bảng điều khiển';

  @override
  String get nativeDashboardsSetAsDefault => 'Đặt làm mặc định';

  @override
  String nativeDashboardsDefaultSet(String name) {
    return '$name hiện là bảng điều khiển mặc định.';
  }

  @override
  String get nativeDashboardsCompassFull =>
      'La bàn không còn chỗ trống cho bảng điều khiển. Hãy xóa một chế độ xem khỏi bố cục trước.';

  @override
  String get nativeDashboardsOpenedTitle => 'Đã mở trên kiosk';

  @override
  String nativeDashboardsKioskEditing(String name) {
    return '$name đang mở trong trình chỉnh sửa của kiosk. Hãy nhấn Xong hoặc Hủy bỏ ở đó trước.';
  }

  @override
  String nativeDashboardsOpenedText(String name) {
    return '$name hiện đang hiển thị trên kiosk.';
  }

  @override
  String get nativeDashboardsImport => 'Nhập từ tập tin';

  @override
  String get nativeDashboardsExport => 'Xuất thành tập tin';

  @override
  String get nativeDashboardsExportTitle => 'Bao gồm ID thực thể?';

  @override
  String get nativeDashboardsExportText =>
      'Bao gồm để khôi phục nguyên trạng bảng điều khiển này trên các kiosk của riêng bạn hoặc từ bản sao lưu. Bỏ qua để chia sẻ. Khi đó, mỗi thẻ sẽ chỉ cho biết loại thực thể cần thiết để người nhập tự điền từ nhà của họ. Tên và tiêu đề bạn đã nhập vẫn được giữ lại trong tập tin dù chọn cách nào.';

  @override
  String get nativeDashboardsExportInclude => 'Bao gồm';

  @override
  String get nativeDashboardsExportLeaveOut => 'Bỏ qua';

  @override
  String get nativeDashboardsExported => 'Đã xuất bảng điều khiển';

  @override
  String get nativeDashboardsImportTitle =>
      'Sử dụng các ID thực thể trong tập tin?';

  @override
  String get nativeDashboardsImportText =>
      'Sử dụng chúng cho bảng điều khiển từ ngôi nhà này. Hoặc chọn từ ngôi nhà này để điền các thực thể của riêng bạn vào các thẻ.';

  @override
  String get nativeDashboardsImportUse => 'Sử dụng';

  @override
  String get nativeDashboardsImportPick => 'Chọn từ ngôi nhà này';

  @override
  String get nativeDashboardsImportBadFile =>
      'Tập tin này không phải là bảng điều khiển Kiosk Satellite.';

  @override
  String get nativeDashboardsImportNewerFile =>
      'Bảng điều khiển này thuộc phiên bản Kiosk Satellite mới hơn. Hãy cập nhật ứng dụng để nhập.';

  @override
  String nativeDashboardsImportMissingPlugins(String plugins) {
    return 'Một số thẻ cần các plugin chưa được cài đặt: $plugins';
  }

  @override
  String get nativeDashboardsFromTemplateEntitiesHint =>
      'Sử dụng các thực thể Home Assistant của bạn và tùy chỉnh theo màn hình.';

  @override
  String get nativeDashboardsImportFileHint =>
      'Tải lên bảng điều khiển đã xuất trước đó.';

  @override
  String get nativeDashboardsDashboardSettings => 'Cài đặt bảng điều khiển';

  @override
  String get nativeDashboardsReturnToView => 'Quay về một chế độ xem';

  @override
  String get nativeDashboardsReturnWhenIdle => 'Quay về khi không hoạt động';

  @override
  String get nativeDashboardsReturnWhenIdleHint =>
      'Quay về chế độ xem đã chọn sau một khoảng thời gian không hoạt động.';

  @override
  String get nativeDashboardsReturnAfter => 'Quay về sau';

  @override
  String get nativeDashboardsCloseButton => 'Nút đóng';

  @override
  String get nativeDashboardsShowCloseButton => 'Hiển thị nút đóng';

  @override
  String get nativeDashboardsShowCloseButtonHint =>
      'Dấu X của bảng điều khiển được mở đè lên một trang khác. Khi ẩn nút này, hãy đóng bảng điều khiển bằng nút quay lại.';

  @override
  String get nativeDashboardsEntityNames => 'Tên thực thể';

  @override
  String get nativeDashboardsShortNames => 'Tên thực thể ngắn';

  @override
  String get nativeDashboardsShortNamesHint =>
      'Tên riêng của từng thực thể, không kèm tên thiết bị, ví dụ Công suất thay cho Tủ đông Công suất. Thẻ đã có tên riêng vẫn giữ tên đó.';

  @override
  String get nativeDashboardsSkinSameAsSettings => 'Giống trong Cài đặt';

  @override
  String get nativeDashboardsVisibility => 'Khả năng hiển thị';

  @override
  String get nativeDashboardsPopupPosition => 'Vị trí';

  @override
  String get nativeDashboardsPopupPositionDashboard => 'Theo bảng điều khiển';

  @override
  String get nativeDashboardsEditCode => 'Chỉnh sửa dưới dạng mã';

  @override
  String get nativeDashboardsCodeDashboard => 'Mã bảng điều khiển';

  @override
  String get nativeDashboardsCodeView => 'Mã chế độ xem';

  @override
  String get nativeDashboardsCodeCard => 'Mã thẻ';

  @override
  String get nativeDashboardsCodeNote =>
      'Các khóa có thể thay đổi giữa các phiên bản. Bảng điều khiển đã lưu được cập nhật tự động.';

  @override
  String get nativeDashboardsCodePreview => 'Xem trước';

  @override
  String get nativeDashboardsCodeNoProblems => 'Không tìm thấy vấn đề nào.';

  @override
  String nativeDashboardsCodeLine(String line) {
    return 'Dòng $line';
  }

  @override
  String get nativeDashboardsCodeDraft => 'Bản xem trước của mã chưa được lưu.';

  @override
  String get nativeDashboardsCodeSaved => 'Đã lưu mã';

  @override
  String get nativeDashboardsCodeChanged =>
      'Bảng điều khiển đã bị thay đổi ở nơi khác. Hãy tải lại mã để tiếp tục chỉnh sửa.';

  @override
  String get nativeDashboardsCodeReload => 'Tải lại';

  @override
  String get nativeDashboardsCodeDiscardTitle => 'Hủy bỏ thay đổi mã?';

  @override
  String get nativeDashboardsCodeDiscardMessage =>
      'Mã bạn đã nhập chưa được lưu.';

  @override
  String get nativeDashboardsCodeTooLarge => 'Mã quá lớn.';

  @override
  String get nativeDashboardsCodeTooDeep => 'Mã được lồng quá sâu.';

  @override
  String get nativeDashboardsCodeAlias =>
      'Không hỗ trợ neo và bí danh (& và *). Hãy viết đầy đủ phần đó tại nơi sử dụng.';

  @override
  String get nativeDashboardsCodeKeyNotText =>
      'Khóa phải là văn bản. Hãy đặt khóa trong dấu ngoặc kép.';

  @override
  String get nativeDashboardsCodeBadNumber => 'Không hỗ trợ số này.';

  @override
  String nativeDashboardsCodeUnknownKey(String key) {
    return 'Khóa không xác định \"$key\".';
  }

  @override
  String nativeDashboardsCodeUnknownKeySuggest(String key, String suggestion) {
    return 'Khóa không xác định \"$key\". Ý bạn là \"$suggestion\"?';
  }

  @override
  String nativeDashboardsCodeUnknownCardType(String type) {
    return 'Không có thẻ nào thuộc loại \"$type\".';
  }

  @override
  String nativeDashboardsCodeCannotHold(String holder, String type) {
    return 'Thẻ $holder không thể chứa thẻ $type.';
  }

  @override
  String nativeDashboardsCodeExpectText(String key) {
    return '\"$key\" phải là văn bản.';
  }

  @override
  String nativeDashboardsCodeExpectNumber(String key) {
    return '\"$key\" phải là một số.';
  }

  @override
  String nativeDashboardsCodeExpectWhole(String key) {
    return '\"$key\" phải là một số nguyên.';
  }

  @override
  String nativeDashboardsCodeExpectFlag(String key) {
    return '\"$key\" phải là true hoặc false.';
  }

  @override
  String nativeDashboardsCodeExpectList(String key) {
    return '\"$key\" phải là một danh sách.';
  }

  @override
  String nativeDashboardsCodeExpectMap(String key) {
    return '\"$key\" phải gồm các dòng khóa: giá trị.';
  }

  @override
  String nativeDashboardsCodeWrongValue(String key) {
    return '\"$key\" có giá trị không đúng kiểu.';
  }

  @override
  String nativeDashboardsCodeUnknownValue(
    String key,
    String value,
    String values,
  ) {
    return '\"$key\" không nhận \"$value\". Giá trị hợp lệ: $values.';
  }

  @override
  String get nativeDashboardsCodeRootNotMap =>
      'Phần này phải gồm các dòng khóa: giá trị.';

  @override
  String nativeDashboardsCodeEntryNotMap(String key) {
    return 'Mỗi mục của \"$key\" phải gồm các dòng khóa: giá trị.';
  }

  @override
  String nativeDashboardsCodeReadOnlyKey(String key) {
    return '\"$key\" do ứng dụng đặt. Hãy xóa khóa này.';
  }

  @override
  String nativeDashboardsCodeBadPath(String key) {
    return '\"$key\" chỉ nhận chữ thường, chữ số và dấu gạch nối.';
  }

  @override
  String nativeDashboardsCodeRepeatedViewPath(String path) {
    return 'Một chế độ xem khác đã có đường dẫn \"$path\".';
  }

  @override
  String nativeDashboardsCodeRetiredKey(String key) {
    return '\"$key\" không còn được dùng và bị bỏ qua.';
  }

  @override
  String nativeDashboardsCodeDrawFailed(String detail) {
    return 'Kiosk không thể vẽ nội dung này: $detail';
  }

  @override
  String nativeDashboardsCodeDrawFailedCard(String type, String detail) {
    return 'Kiosk không thể vẽ thẻ $type: $detail';
  }

  @override
  String nativeDashboardsCodeUnused(String count) {
    return 'Dòng không được dùng trong bảng điều khiển này: $count';
  }

  @override
  String nativeDashboardsCodeEmptyValue(String key) {
    return '\"$key\" không có giá trị. Hãy nhập giá trị hoặc xóa dòng này.';
  }

  @override
  String nativeDashboardsCodeEmptyEntry(String key) {
    return '\"$key\" có một mục không có giá trị.';
  }

  @override
  String nativeDashboardsCodeOutOfRange(String key, String min, String max) {
    return '\"$key\" nhận giá trị từ $min đến $max.';
  }

  @override
  String nativeDashboardsCodeTooSmall(String key, String min) {
    return '\"$key\" phải ít nhất là $min.';
  }

  @override
  String nativeDashboardsCodeMissingKey(String keys) {
    return 'Phần này thiếu $keys.';
  }

  @override
  String nativeDashboardsCodeBadEntity(String value) {
    return '\"$value\" không phải là ID thực thể. ID thực thể có dạng light.kitchen.';
  }

  @override
  String nativeDashboardsCodeUnknownEntity(String value) {
    return 'Home Assistant không có thực thể \"$value\".';
  }

  @override
  String nativeDashboardsCodeWrongDomain(String type, String domains) {
    return 'Thẻ $type nhận thực thể thuộc $domains.';
  }

  @override
  String nativeDashboardsCodeBadService(String value) {
    return '\"$value\" không phải là hành động của Home Assistant. Hành động có dạng light.turn_on.';
  }

  @override
  String nativeDashboardsCodeBadTime(String key) {
    return '\"$key\" phải là giờ, ví dụ 08:30.';
  }

  @override
  String nativeDashboardsCodeUnknownColor(String value) {
    return '\"$value\" không phải là màu mà ứng dụng nhận biết.';
  }

  @override
  String nativeDashboardsCodeBadIcon(String value) {
    return '\"$value\" không phải là tên biểu tượng. Biểu tượng có dạng mdi:home.';
  }

  @override
  String nativeDashboardsCodeBadMediaQuery(String key) {
    return '\"$key\" cần có một phần như (min-width: 768px).';
  }

  @override
  String nativeDashboardsCodeUnknownView(String path) {
    return 'Không có chế độ xem nào có đường dẫn \"$path\".';
  }

  @override
  String nativeDashboardsCodeUnknownPopup(String hash) {
    return 'Không có cửa sổ bật lên nào mở bằng \"$hash\".';
  }

  @override
  String nativeDashboardsCodeStillUsed(String target) {
    return 'Các phần khác của bảng điều khiển dẫn đến \"$target\", mà thay đổi này sẽ loại bỏ. Hãy sửa chúng trong mã bảng điều khiển trước.';
  }

  @override
  String nativeDashboardsCodeLinksStop(String path) {
    return 'Các liên kết đến chế độ xem \"$path\" sẽ ngừng hoạt động.';
  }

  @override
  String nativeDashboardsCodeDuplicateId(String id) {
    return 'Một phần khác của bảng điều khiển đã có id \"$id\".';
  }

  @override
  String nativeDashboardsCodeEarlier(String count) {
    return 'Vấn đề đã có sẵn trong bảng điều khiển này: $count';
  }

  @override
  String get nativeDashboardsImageEntity => 'Thực thể hình ảnh';

  @override
  String get nativeDashboardsStatistic => 'Thống kê';

  @override
  String get nativeDashboardsStatisticHint =>
      'Giá trị trung bình, thấp nhất, cao nhất hoặc mức thay đổi của một thực thể trong một khoảng thời gian.';

  @override
  String get nativeDashboardsStatisticChange => 'Thay đổi';

  @override
  String get nativeDashboardsStatisticPeriod => 'Khoảng thời gian';

  @override
  String get nativeDashboardsPeriodYesterday => 'Hôm qua';

  @override
  String get nativeDashboardsPeriodThisWeek => 'Tuần này';

  @override
  String get nativeDashboardsPeriodLastWeek => 'Tuần trước';

  @override
  String get nativeDashboardsPeriodThisMonth => 'Tháng này';

  @override
  String get nativeDashboardsPeriodLastMonth => 'Tháng trước';

  @override
  String get nativeDashboardsPeriodThisYear => 'Năm nay';

  @override
  String get nativeDashboardsPeriodLastYear => 'Năm ngoái';

  @override
  String get nativeDashboardsGrid => 'Lưới';

  @override
  String get nativeDashboardsGridHint =>
      'Các thẻ xếp thành hàng với các cột bằng nhau, gộp lại thành một thẻ.';

  @override
  String get nativeDashboardsBadgeEntity => 'Thực thể của huy hiệu';

  @override
  String get nativeDashboardsGridSquare => 'Ô vuông';

  @override
  String get settingAdaptiveBrightnessTitle => 'Độ sáng thích ứng';

  @override
  String get settingAdaptiveBrightnessDescription =>
      'Giảm độ sáng màn hình khi phòng tối hơn bằng cảm biến ánh sáng xung quanh.';

  @override
  String get settingAdaptiveUseEntityTitle => 'Sử dụng thực thể Home Assistant';

  @override
  String get settingAdaptiveUseEntityDescription =>
      'Đọc mức ánh sáng của phòng từ một cảm biến Home Assistant.';

  @override
  String get settingAdaptiveLightEntityTitle => 'Thực thể cảm biến ánh sáng';

  @override
  String get settingAdaptiveLightEntityDescription =>
      'Cảm biến Home Assistant báo cáo mức ánh sáng theo đơn vị lux.';

  @override
  String get settingAdaptiveMinBrightnessTitle => 'Độ sáng tối thiểu';

  @override
  String get settingAdaptiveMinBrightnessDescription =>
      'Độ sáng màn hình trong phòng tối.';

  @override
  String get settingAdaptiveMaxBrightnessTitle => 'Độ sáng tối đa';

  @override
  String get settingAdaptiveMaxBrightnessDescription =>
      'Độ sáng màn hình trong phòng sáng.';

  @override
  String get settingAdaptiveDarkLuxTitle => 'Phòng tối (lx)';

  @override
  String get settingAdaptiveDarkLuxDescription =>
      'Mức ánh sáng bằng hoặc thấp hơn ngưỡng này thì màn hình giữ ở Độ sáng tối thiểu.';

  @override
  String get settingAdaptiveBrightLuxTitle => 'Phòng sáng (lx)';

  @override
  String get settingAdaptiveBrightLuxDescription =>
      'Mức ánh sáng bằng hoặc cao hơn ngưỡng này thì màn hình giữ ở Độ sáng tối đa.';

  @override
  String get screenAudioAdaptiveHint =>
      'Điều chỉnh theo ánh sáng phòng bằng cảm biến ánh sáng xung quanh';

  @override
  String get screenAudioAdaptiveNote =>
      'Mức độ sáng trong phòng sáng. Độ sáng thích ứng sẽ giảm dần từ mức này.';

  @override
  String get screenAudioAdaptiveOwns => 'Độ sáng thích ứng đang bật.';

  @override
  String get screenAudioNoSensor =>
      'Thiết bị này không có cảm biến ánh sáng xung quanh.';

  @override
  String get screenAudioAmbientLight => 'Ánh sáng xung quanh';

  @override
  String get screenAudioAmbientHelp =>
      'Giá trị mà cảm biến ánh sáng xung quanh đang đo được hiện tại.';

  @override
  String get screenAudioNoReading => 'Chưa có số đo';

  @override
  String screenAudioLux(String lux) {
    return '$lux lx';
  }

  @override
  String screenAudioLuxLast(String lux) {
    return '$lux lx (đo được gần nhất)';
  }

  @override
  String get screenAudioSetsMaximum =>
      'Đặt Độ sáng tối đa: độ sáng thích ứng đang bật.';

  @override
  String get screenAudioSetsDefault => 'Đặt Độ sáng mặc định.';

  @override
  String get screenAudioBrightnessCurve => 'Đường cong độ sáng';

  @override
  String get screenAudioCurveHint =>
      'Kéo một điểm hoặc chạm vào điểm đó để nhập giá trị chính xác. Đèn Screen trong Home Assistant sẽ di chuyển điểm cao nhất và đường cong sẽ điều chỉnh theo.';

  @override
  String screenAudioCurvePoint(String number) {
    return 'Điểm $number';
  }

  @override
  String get screenAudioCurveLightLevel => 'Mức ánh sáng (lx)';

  @override
  String get screenAudioCurveBrightness => 'Độ sáng (%)';

  @override
  String screenAudioCurveLuxRange(String low, String high) {
    return 'Nhập mức ánh sáng từ $low đến $high lx';
  }

  @override
  String screenAudioCurveLevelRange(String low, String high) {
    return 'Nhập độ sáng từ $low% đến $high%';
  }

  @override
  String get settingAdaptiveVolumeTitle => 'Bật âm lượng thích ứng';

  @override
  String get settingAdaptiveVolumeDescription =>
      'Giảm âm lượng khi phòng yên tĩnh hơn bằng micrô.';

  @override
  String get settingAdaptiveVolumeAssistantTitle => 'Trợ lý';

  @override
  String get settingAdaptiveVolumeAssistantDescription =>
      'Phản hồi bằng giọng nói và âm báo.';

  @override
  String get settingAdaptiveVolumeMediaTitle => 'Đa phương tiện';

  @override
  String get settingAdaptiveVolumeMediaDescription =>
      'Nhạc và video. Được đặt khi bắt đầu phát.';

  @override
  String get settingAdaptiveVolumeIntercomTitle => 'Liên lạc nội bộ';

  @override
  String get settingAdaptiveVolumeIntercomDescription =>
      'Cuộc gọi. Được đặt khi bắt đầu cuộc gọi.';

  @override
  String get settingAdaptiveVolumeCurveTitle => 'Đường cong âm lượng';

  @override
  String get settingAdaptiveVolumeCurveSliderDescription =>
      'Mức âm lượng tại mỗi mức độ ồn của phòng, tính theo tỷ lệ phần trăm của thanh trượt âm lượng tương ứng trong Màn hình & Âm thanh.';

  @override
  String get screenAudioAdaptiveVolume => 'Âm lượng thích ứng';

  @override
  String get screenAudioAdaptiveVolumeHint =>
      'Điều chỉnh theo tiếng ồn trong phòng bằng micrô';

  @override
  String get screenAudioAdaptiveVolumes => 'Âm lượng';

  @override
  String get screenAudioRoomNoise => 'Tiếng ồn phòng';

  @override
  String get screenAudioRoomNoiseNote =>
      'Mức âm thanh micrô đo được khi thiết bị này đang im lặng.';

  @override
  String get screenAudioRoomNoiseHolds =>
      'Số đo được giữ nguyên khi thiết bị này đang phát âm thanh. Các thay đổi tiếng ồn trong phòng lúc đang phát sẽ không được sử dụng.';

  @override
  String get screenAudioRoomNoiseNoReading =>
      'Nếu chưa có số đo, hãy bật âm lượng thích ứng hoặc nhận diện từ đánh thức và kiểm tra xem micrô có bị tắt tiếng không.';

  @override
  String screenAudioDbfs(String level) {
    return '$level dBFS';
  }

  @override
  String get screenAudioVolumeCurveSliderHint =>
      'Kéo một điểm hoặc chạm vào điểm đó để nhập giá trị chính xác. Tỷ lệ phần trăm áp dụng cho thanh trượt âm lượng Trợ lý, Đa phương tiện và Liên lạc nội bộ trong Màn hình & Âm thanh: 100% phát ở mức của thanh trượt và 50% phát như khi đặt thanh trượt ở một nửa.';

  @override
  String get screenAudioVolumeCurveNoise => 'Tiếng ồn phòng (dBFS)';

  @override
  String get screenAudioVolumeCurveAssistant => 'Trợ lý (%)';

  @override
  String get screenAudioVolumeCurveMedia => 'Đa phương tiện (%)';

  @override
  String get screenAudioVolumeCurveIntercom => 'Liên lạc nội bộ (%)';

  @override
  String screenAudioVolumeCurveNoiseRange(String low, String high) {
    return 'Nhập mức tiếng ồn phòng từ $low đến $high dBFS';
  }

  @override
  String screenAudioVolumeCurveLevelRange(String low, String high) {
    return 'Nhập mức âm lượng từ $low% đến $high%';
  }

  @override
  String get screenAudioVolumeTest => 'Kiểm tra âm lượng';

  @override
  String get screenAudioVolumeTestAssistant => 'Kiểm tra âm lượng Trợ lý';

  @override
  String get screenAudioVolumeTestAssistantHint =>
      'Phát thông báo Voice Satellite ở mức âm lượng Trợ lý. Cần thiết lập Voice Satellite trong Home Assistant.';

  @override
  String get screenAudioVolumeTestMedia => 'Kiểm tra âm lượng Đa phương tiện';

  @override
  String get screenAudioVolumeTestMediaHint =>
      'Phát thông báo ESPHome ở mức âm lượng Đa phương tiện. Cần bật Thông báo trong mục ESPHome.';

  @override
  String get screenAudioVolumeTestMessage =>
      'Đây là mức âm lượng phát thông báo ngay lúc này.';

  @override
  String get settingAudioMicDeviceTitle => 'Micrô';

  @override
  String get settingAudioMicDeviceDescription =>
      'Micrô dùng để thu âm cho tính năng nhận diện từ đánh thức và các lượt thoại.';

  @override
  String get settingAudioSpeakerDeviceTitle => 'Loa';

  @override
  String get settingAudioSpeakerDeviceDescription =>
      'Đầu ra cho âm thanh của Voice Satellite; phát đa phương tiện sẽ tuân theo định tuyến của hệ thống.';

  @override
  String get screenAudioDevices => 'Thiết bị âm thanh';

  @override
  String get screenAudioSelectedDevice => 'Thiết bị đã chọn';

  @override
  String screenAudioDisconnected(String name) {
    return '$name (chưa kết nối)';
  }

  @override
  String get settingEqualizerEnabledTitle => 'Bật bộ cân bằng âm thanh';

  @override
  String get settingEqualizerEnabledDescription =>
      'Tinh chỉnh âm thanh của nhạc, trợ lý, chuông báo và liên lạc nội bộ. Âm thanh video và bảng điều khiển không đi qua bộ cân bằng.';

  @override
  String get settingEqualizerBand1Title => '100 Hz';

  @override
  String get settingEqualizerBand1Description =>
      'Âm trầm (Bass). Loa nhỏ dễ bị rè sớm nếu tăng quá mức ở dải này.';

  @override
  String get settingEqualizerBand2Title => '300 Hz';

  @override
  String get settingEqualizerBand2Description =>
      'Trung trầm. Giảm dải này giúp loại bỏ âm thanh bị ồm hoặc vang hộp.';

  @override
  String get settingEqualizerBand3Title => '1 kHz';

  @override
  String get settingEqualizerBand3Description =>
      'Âm trung, nơi tập trung phần lớn giọng nói.';

  @override
  String get settingEqualizerBand4Title => '3 kHz';

  @override
  String get settingEqualizerBand4Description =>
      'Trung cao. Tăng dải này giúp giọng nói rõ nét hơn.';

  @override
  String get settingEqualizerBand5Title => '10 kHz';

  @override
  String get settingEqualizerBand5Description => 'Âm bổng (Treble).';

  @override
  String get settingEqualizerPreampTitle => 'Tiền khuếch đại tự động';

  @override
  String get settingEqualizerPreampDescription =>
      'Giảm mức tín hiệu theo mức tăng lớn nhất để loa không bị méo tiếng và tính năng khử tiếng vọng vẫn hoạt động.';

  @override
  String get screenAudioEqualizer => 'Bộ cân bằng âm thanh';

  @override
  String get screenAudioEqualizerHint =>
      'Âm trầm, âm trung, âm bổng, tiền khuếch đại';

  @override
  String get settingMicCaptureModeTitle => 'Chế độ thu âm';

  @override
  String get settingMicCaptureModeDescription =>
      'Chọn Liên lạc thoại khi micrô bị im lặng tại đây hoặc ngừng hoạt động sau khi kiosk phát âm thanh. Một số thiết bị chỉ ghi âm bình thường trên đường dẫn âm thanh cuộc gọi.';

  @override
  String get settingMicSoftwareEchoCancellationTitle => 'Khử tiếng vọng';

  @override
  String get settingMicSoftwareEchoCancellationDescription =>
      'Loại bỏ âm thanh do chính kiosk phát ra khỏi micrô để từ đánh thức và trợ lý không nghe nhầm. Hãy giữ bật trừ khi micrô có sẵn tính năng khử tiếng vọng hoạt động kém hơn khi bật tùy chọn này.';

  @override
  String get settingMicEchoCancellationMethodTitle =>
      'Phương pháp khử tiếng vọng';

  @override
  String get settingMicEchoCancellationMethodDescription =>
      'Tự động sẽ kiểm tra GTCRN khi kiosk phát âm thanh và chuyển sang AEC3 nếu vẫn còn quá nhiều tiếng vọng. Chọn Tự động để kiểm tra lại.';

  @override
  String get settingMicNoiseSuppressionTitle => 'Giảm tiếng ồn';

  @override
  String get settingMicNoiseSuppressionDescription =>
      'Loại bỏ tiếng xì nền khỏi micrô. Tính năng này làm thay đổi âm thanh mà bộ nhận diện từ đánh thức nghe được, vì vậy hãy bật nếu micrô bị nhiễu xì.';

  @override
  String get settingMicChannelTitle => 'Kênh micrô';

  @override
  String get settingMicChannelDescription =>
      'Micrô đa kênh thường dành riêng một kênh cho nhận diện giọng nói; chọn đúng kênh này có thể cải thiện khả năng nhận diện.';

  @override
  String get settingMicGainDbTitle => 'Độ khuếch đại micrô';

  @override
  String get settingMicGainDbDescription =>
      'Tăng hoặc giảm mức tín hiệu micrô trước khi xử lý. Hãy điều chỉnh sao cho mức tín hiệu gần 0,05 trong trình kiểm tra từ đánh thức; khuếch đại quá lớn sẽ làm méo tiếng và giảm độ chính xác.';

  @override
  String get settingMicCaptureFormatTitle => 'Định dạng thu âm';

  @override
  String get settingMicCaptureFormatDescription =>
      'Chọn 48 kHz stereo khi micrô hoạt động ở ứng dụng khác nhưng không hoạt động tại đây: một số card âm thanh chỉ ghi âm ở định dạng đó và ứng dụng sẽ tự chuyển đổi.';

  @override
  String get screenAudioMicrophoneSettings => 'Cài đặt micrô';

  @override
  String get screenAudioMicrophoneHint =>
      'Khử tiếng vọng, tiếng ồn, độ khuếch đại, định dạng, mức tín hiệu trực tiếp';

  @override
  String get screenAudioMicrophoneNote =>
      'Điều chỉnh thông số thu âm cho micrô và phòng của bạn. Hãy kiểm tra từ đánh thức và tương tác giọng nói sau khi thay đổi các cài đặt này.';

  @override
  String get screenAudioAutomaticDefault => 'Tự động (mặc định)';

  @override
  String get screenAudioStereo => '48 kHz stereo';

  @override
  String get screenAudioCaptureRawMicrophone => 'Micrô thô (mặc định)';

  @override
  String get screenAudioCaptureVoiceCommunication => 'Liên lạc thoại';

  @override
  String get screenAudioEchoMethodGtcrnDetected => 'GTCRN (đã phát hiện)';

  @override
  String get screenAudioEchoMethodAec3Detected => 'AEC3 (đã phát hiện)';

  @override
  String get screenAudioDownmix => 'Trộn kênh (mặc định)';

  @override
  String screenAudioChannel(String channel) {
    return 'Kênh $channel';
  }

  @override
  String screenAudioChannelMissing(String channel) {
    return 'Kênh $channel (không có trên micrô này)';
  }

  @override
  String get screenAudioMicrophoneLevel => 'Mức tín hiệu micrô';

  @override
  String get screenAudioMicrophoneLevelHelp =>
      'Nói từ vị trí bạn sử dụng thiết bị; điều chỉnh độ khuếch đại cho đến khi giọng nói bình thường đạt đỉnh ở gần cuối vùng màu xanh lá.';

  @override
  String get settingBrowserCutoutModeTitle => 'Vùng khuyết màn hình';

  @override
  String get settingBrowserCutoutModeDescription =>
      'Cách xử lý vùng màn hình xung quanh phần khuyết camera hoặc nốt ruồi. Chọn Tránh vùng khuyết nếu camera nằm đè lên các nút ở đầu bảng điều khiển.';

  @override
  String get settingScreenOrientationTitle => 'Hướng màn hình';

  @override
  String get settingScreenOrientationDescription =>
      'Cố định màn hình theo một hướng. Sử dụng tùy chọn này trên thiết bị không có cảm biến xoay hoặc thiết bị được gắn theo chiều mà cảm biến nhận diện sai.';

  @override
  String get settingScreenHideStatusBarTitle => 'Ẩn thanh trạng thái';

  @override
  String get settingScreenHideStatusBarDescription =>
      'Tắt để giữ đồng hồ và biểu tượng thông báo ở đầu màn hình. Chế độ kiosk luôn ẩn thanh này.';

  @override
  String get settingScreenHideNavigationBarTitle => 'Ẩn thanh điều hướng';

  @override
  String get settingScreenHideNavigationBarDescription =>
      'Tắt để giữ các nút điều hướng trên màn hình, cùng với thanh tác vụ trên máy tính bảng. Chế độ kiosk luôn ẩn thanh này.';

  @override
  String get settingScreenShowOnLockScreenTitle =>
      'Hiển thị trên màn hình khóa';

  @override
  String get settingScreenShowOnLockScreenDescription =>
      'Hiển thị bảng điều khiển phía trên màn hình khóa bằng mã PIN, hình vẽ hoặc mật khẩu. Phần còn lại của thiết bị vẫn bị khóa.';

  @override
  String get settingKeepScreenOnTitle => 'Giữ màn hình luôn bật';

  @override
  String get settingKeepScreenOnDescription =>
      'Ngăn hệ điều hành tắt màn hình.';

  @override
  String get settingSetBrightnessOnLaunchTitle => 'Đặt độ sáng khi khởi chạy';

  @override
  String get settingSetBrightnessOnLaunchDescription =>
      'Áp dụng độ sáng mặc định mỗi khi ứng dụng khởi động.';

  @override
  String get settingDefaultBrightnessTitle => 'Độ sáng mặc định';

  @override
  String get settingDefaultBrightnessDescription =>
      'Độ sáng màn hình được áp dụng khi ứng dụng khởi động. Di chuyển thanh trượt sẽ áp dụng ngay lập tức.';

  @override
  String get screenAudioScreen => 'Màn hình';

  @override
  String get screenAudioCutoutAlways => 'Sử dụng vùng khuyết';

  @override
  String get screenAudioCutoutShort => 'Chỉ các cạnh ngắn';

  @override
  String get screenAudioCutoutDefault => 'Mặc định hệ thống';

  @override
  String get screenAudioCutoutNever => 'Tránh vùng khuyết';

  @override
  String get screenAudioAutomatic => 'Tự động';

  @override
  String get screenAudioLandscape => 'Ngang';

  @override
  String get screenAudioReverseLandscape => 'Ngang đảo ngược';

  @override
  String get screenAudioPortrait => 'Dọc';

  @override
  String get screenAudioReversePortrait => 'Dọc đảo ngược';

  @override
  String get screenAudioPermission => 'Quyền';

  @override
  String get screenAudioBrightnessFallback =>
      'Độ sáng đang dùng cơ chế dự phòng';

  @override
  String get screenAudioBrightnessPermission =>
      'Nếu không có quyền \"Sửa đổi cài đặt hệ thống\", thay đổi độ sáng chỉ làm mờ ứng dụng này thay vì đặt độ sáng thực tế của tấm nền màn hình.';

  @override
  String get screenAudioBrightnessPermissionRemote =>
      'Nếu không có quyền \"Sửa đổi cài đặt hệ thống\", thay đổi độ sáng chỉ làm mờ ứng dụng thay vì đặt độ sáng thực tế của tấm nền màn hình.';

  @override
  String get screenAudioAlwaysOn => 'Màn hình luôn bật (Always-on display)';

  @override
  String get screenAudioAlwaysOnClock =>
      'Thiết bị này giữ một đồng hồ mờ luôn hiển thị';

  @override
  String get screenAudioAlwaysOnHelp =>
      'Tắt màn hình sẽ đưa thiết bị vào chế độ ngủ, nhưng màn hình luôn bật sẽ làm sáng lại màn hình khóa và không ứng dụng nào có thể ngăn chặn. Hãy tắt \"Luôn hiển thị thời gian và thông tin\" trong cài đặt Android mục Hiển thị, gần các tùy chọn màn hình khóa; một số ROM gọi là màn hình luôn bật. Thực thể màn hình Home Assistant sẽ không khả dụng cho đến khi bạn tắt tính năng này.';

  @override
  String get settingMediaVolumeTitle => 'Âm lượng đa phương tiện';

  @override
  String get settingMediaVolumeDescription =>
      'Nhạc và video phát ở mức tỷ lệ này của âm lượng chính. Âm lượng trình phát Sendspin trong Music Assistant sẽ di chuyển thanh trượt này.';

  @override
  String get settingAssistantVolumeTitle => 'Âm lượng trợ lý';

  @override
  String get settingAssistantVolumeDescription =>
      'Phản hồi bằng giọng nói và âm báo phát ở mức tỷ lệ này của âm lượng chính, độc lập với âm lượng đa phương tiện.';

  @override
  String get settingIntercomVolumeTitle => 'Âm lượng liên lạc nội bộ';

  @override
  String get settingIntercomVolumeDescription =>
      'Giọng nói và thông báo từ kiosk khác phát ở mức tỷ lệ này của âm lượng chính.';

  @override
  String get screenAudioVolume => 'Âm lượng';

  @override
  String get screenAudioMasterVolume => 'Âm lượng chính';

  @override
  String get screenAudioMasterHelp =>
      'Âm lượng của thiết bị. Âm lượng đa phương tiện, liên lạc nội bộ và trợ lý sẽ điều chỉnh theo tỷ lệ dựa trên mức này.';

  @override
  String get settingScreensaverBlackHideExtrasTitle =>
      'Ẩn tất cả thành phần bổ sung';

  @override
  String get settingScreensaverBlackHideExtrasDescription =>
      'Giữ màn hình đen hoàn toàn: không có đồng hồ nhỏ, thực thể Xem nhanh hay các lớp phủ khác.';

  @override
  String get screensaverBlackSection => 'Trình bảo vệ màn hình đen';

  @override
  String get settingScreensaverCelestialLocationTitle => 'Vị trí';

  @override
  String get settingScreensaverCelestialLocationDescription =>
      'Nơi quan sát bầu trời.';

  @override
  String get settingScreensaverCelestialEntityTitle => 'Thực thể';

  @override
  String get settingScreensaverCelestialEntityDescription =>
      'Một người, trình theo dõi thiết bị hoặc khu vực có vị trí.';

  @override
  String get settingScreensaverCelestialCoordinatesTitle => 'Tọa độ';

  @override
  String get settingScreensaverCelestialCoordinatesDescription =>
      'Vĩ độ và kinh độ, ví dụ 40.71, -74.01.';

  @override
  String get settingScreensaverCelestialTerrainTitle => 'Địa hình';

  @override
  String get settingScreensaverCelestialTerrainDescription =>
      'Mặt đất dọc theo đường chân trời.';

  @override
  String get settingScreensaverCelestialFollowDeviceTitle =>
      'Hướng lên bầu trời';

  @override
  String get settingScreensaverCelestialFollowDeviceDescription =>
      'Giơ thiết bị lên và bầu trời trên màn hình sẽ xoay theo để bạn biết tên thiên thể mình đang nhìn. Cần có cảm biến la bàn.';

  @override
  String get settingScreensaverCelestialDaytimeTitle => 'Bầu trời ban ngày';

  @override
  String get settingScreensaverCelestialDaytimeDescription =>
      'Làm sáng bầu trời và làm mờ các ngôi sao khi Mặt Trời mọc. Tắt để hiển thị bầu trời đêm cả ngày.';

  @override
  String get settingScreensaverCelestialMilkyWayTitle => 'Dải Ngân Hà';

  @override
  String get settingScreensaverCelestialMilkyWayDescription =>
      'Hiển thị dải ánh sáng của thiên hà chúng ta vắt ngang bầu trời đêm.';

  @override
  String get settingScreensaverCelestialPlanetsTitle => 'Hành tinh';

  @override
  String get settingScreensaverCelestialPlanetsDescription =>
      'Hiển thị các hành tinh tại vị trí của chúng tối nay.';

  @override
  String get settingScreensaverCelestialDeepSkyTitle => 'Thiên hà và tinh vân';

  @override
  String get settingScreensaverCelestialDeepSkyDescription =>
      'Hiển thị Thiên hà Tiên Nữ, Tinh vân Lạp Hộ và các thiên thể khác có thể nhìn thấy bằng mắt thường.';

  @override
  String get settingScreensaverCelestialLightPollutionTitle =>
      'Ô nhiễm ánh sáng';

  @override
  String get settingScreensaverCelestialLightPollutionDescription =>
      'Mô phỏng ánh sáng đèn đô thị. Giá trị cao hơn sẽ làm ẩn các ngôi sao mờ và Dải Ngân Hà.';

  @override
  String get settingScreensaverCelestialTwinkleTitle => 'Sao lấp lánh';

  @override
  String get settingScreensaverCelestialTwinkleDescription =>
      'Tạo hiệu ứng sao lấp lánh, rõ nhất ở gần đường chân trời. Tắt để tiết kiệm pin.';

  @override
  String get settingScreensaverCelestialLargeMoonTitle => 'Mặt Trăng lớn hơn';

  @override
  String get settingScreensaverCelestialLargeMoonDescription =>
      'Vẽ Mặt Trăng lớn gấp ba lần kích thước thật và Mặt Trời lớn gấp đôi để dễ quan sát pha Mặt Trăng.';

  @override
  String get settingScreensaverCelestialLinesTitle => 'Đường nối chòm sao';

  @override
  String get settingScreensaverCelestialLinesDescription =>
      'Nối các ngôi sao của từng chòm sao.';

  @override
  String get settingScreensaverCelestialConstellationNamesTitle =>
      'Tên chòm sao';

  @override
  String get settingScreensaverCelestialConstellationNamesDescription =>
      'Hiển thị tên các chòm sao. Nhiều tên hơn sẽ xuất hiện khi bạn phóng to.';

  @override
  String get settingScreensaverCelestialNamesTitle => 'Tên sao và hành tinh';

  @override
  String get settingScreensaverCelestialNamesDescription =>
      'Hiển thị tên Mặt Trời, Mặt Trăng, các hành tinh, những ngôi sao sáng nhất và các thiên hà. Nhiều ngôi sao sẽ hiện tên hơn khi bạn phóng to.';

  @override
  String get settingScreensaverCelestialCompassTitle => 'Điểm la bàn';

  @override
  String get settingScreensaverCelestialCompassDescription =>
      'Đánh dấu hướng bắc, đông, nam và tây trên đường chân trời.';

  @override
  String get settingScreensaverCelestialLabelScaleTitle => 'Kích thước nhãn';

  @override
  String get settingScreensaverCelestialLabelScaleDescription =>
      'Thu phóng các nhãn trên bầu trời từ 50 đến 200 phần trăm.';

  @override
  String get settingScreensaverCelestialControlCoordinatesTitle => 'Vị trí';

  @override
  String get settingScreensaverCelestialControlCoordinatesDescription =>
      'Hiển thị vĩ độ và kinh độ nơi quan sát bầu trời.';

  @override
  String get settingScreensaverCelestialControlAzimuthTitle => 'Góc phương vị';

  @override
  String get settingScreensaverCelestialControlAzimuthDescription =>
      'Hiển thị hướng la bàn mà tâm màn hình đang hướng tới.';

  @override
  String get settingScreensaverCelestialControlAltitudeTitle => 'Độ cao góc';

  @override
  String get settingScreensaverCelestialControlAltitudeDescription =>
      'Hiển thị độ cao của tâm màn hình so với đường chân trời.';

  @override
  String get settingScreensaverCelestialControlFovTitle => 'Trường nhìn';

  @override
  String get settingScreensaverCelestialControlFovDescription =>
      'Hiển thị phạm vi bầu trời mà màn hình bao quát, tính bằng độ.';

  @override
  String get settingScreensaverCelestialControlTimeTitle => 'Thời gian';

  @override
  String get settingScreensaverCelestialControlTimeDescription =>
      'Hiển thị thời gian của bầu trời, kèm nút Bây giờ sau khi tua nhanh thời gian.';

  @override
  String get settingScreensaverCelestialControlTimelapseTitle =>
      'Tua nhanh thời gian';

  @override
  String get settingScreensaverCelestialControlTimelapseDescription =>
      'Tăng tốc thời gian để quan sát bầu trời xoay chuyển. Chạm để thay đổi tốc độ.';

  @override
  String get settingScreensaverCelestialControlPointAtSkyTitle =>
      'Công tắc Hướng lên bầu trời';

  @override
  String get settingScreensaverCelestialControlPointAtSkyDescription =>
      'Bật và tắt tính năng Hướng lên bầu trời. Chỉ hiển thị trên thiết bị có la bàn.';

  @override
  String get settingScreensaverCelestialControlMoonPhaseTitle =>
      'Pha Mặt Trăng';

  @override
  String get settingScreensaverCelestialControlMoonPhaseDescription =>
      'Hiển thị pha của Mặt Trăng và tỷ lệ phần trăm được chiếu sáng.';

  @override
  String get settingScreensaverCelestialControlScaleTitle =>
      'Kích thước điều khiển';

  @override
  String get settingScreensaverCelestialControlScaleDescription =>
      'Thu phóng các nút điều khiển từ 50 đến 200 phần trăm.';

  @override
  String get screensaverModeCelestial => 'Bầu trời sao';

  @override
  String get screensaverCelestialTerrainHills => 'Đồi';

  @override
  String get screensaverCelestialTerrainMountains => 'Núi';

  @override
  String get screensaverCelestialTerrainPlains => 'Đồng bằng';

  @override
  String get screensaverCelestialTerrainNone => 'Không có';

  @override
  String get screensaverCelestialLocationGps => 'GPS';

  @override
  String get screensaverCelestialLocationHaHome => 'Nhà trên Home Assistant';

  @override
  String get screensaverCelestialLocationHaEntity => 'Thực thể Home Assistant';

  @override
  String get screensaverCelestialLocationManual => 'Thủ công';

  @override
  String get screensaverCelestialCurrentLocation => 'Vị trí hiện tại';

  @override
  String get screensaverCelestialNoGpsReceiver =>
      'Thiết bị này không có bộ thu GPS.';

  @override
  String get screensaverCelestialLocationPermission => 'Chưa cấp quyền vị trí.';

  @override
  String get screensaverCelestialNoGpsFix => 'Chưa định vị được GPS.';

  @override
  String get screensaverCelestialNoHomeZone =>
      'Home Assistant không có khu vực nhà.';

  @override
  String get screensaverCelestialHaNotConnected =>
      'Chưa kết nối Home Assistant.';

  @override
  String get screensaverCelestialPickEntity => 'Chọn một thực thể có vị trí.';

  @override
  String get screensaverCelestialEntityNoLocation =>
      'Thực thể này không có vị trí.';

  @override
  String get screensaverCelestialPage => 'Trình bảo vệ màn hình Bầu trời sao';

  @override
  String get screensaverCelestialSummary =>
      'Vị trí, địa hình, bầu trời, nhãn, điều khiển';

  @override
  String get screensaverCelestialSkyGroup => 'Bầu trời';

  @override
  String get screensaverCelestialLabelsGroup => 'Nhãn';

  @override
  String get screensaverCelestialControlsGroup => 'Điều khiển';

  @override
  String get screensaverCelestialLocationGrantMissing =>
      'Nếu không có quyền này, không thể đọc bộ thu GPS và bầu trời sẽ không có vị trí.';

  @override
  String get screensaverCelestialLocationGrantReady =>
      'Bầu trời có thể theo dõi bộ thu GPS.';

  @override
  String get screensaverCelestialCoordinatesInvalid =>
      'Nhập vĩ độ và kinh độ, ví dụ 40.71, -74.01';

  @override
  String get screensaverCelestialNoLocation =>
      'Chọn một vị trí trong Cài đặt > Trình bảo vệ màn hình > Bầu trời sao.';

  @override
  String get screensaverCelestialWaitingForGps => 'Đang chờ định vị GPS...';

  @override
  String get screensaverCelestialDoubleTapHint => 'Chạm hai lần để đóng';

  @override
  String get screensaverCelestialCalibrate =>
      'Di chuyển thiết bị theo hình số tám để hiệu chuẩn la bàn.';

  @override
  String get celestialSun => 'Mặt Trời';

  @override
  String get celestialMoon => 'Mặt Trăng';

  @override
  String get celestialMercury => 'Sao Thủy';

  @override
  String get celestialVenus => 'Sao Kim';

  @override
  String get celestialMars => 'Sao Hỏa';

  @override
  String get celestialJupiter => 'Sao Mộc';

  @override
  String get celestialSaturn => 'Sao Thổ';

  @override
  String get celestialUranus => 'Sao Thiên Vương';

  @override
  String get celestialNeptune => 'Sao Hải Vương';

  @override
  String get celestialAndromedaGalaxy => 'Thiên hà Tiên Nữ';

  @override
  String get celestialTriangulumGalaxy => 'Thiên hà Tam Giác';

  @override
  String get celestialLargeMagellanicCloud => 'Đám mây Magellan Lớn';

  @override
  String get celestialSmallMagellanicCloud => 'Đám mây Magellan Nhỏ';

  @override
  String get celestialOrionNebula => 'Tinh vân Lạp Hộ';

  @override
  String get celestialLagoonNebula => 'Tinh vân Phá';

  @override
  String get celestialCarinaNebula => 'Tinh vân Thuyền Để';

  @override
  String get celestialPleiades => 'Cụm sao Thất Nữ';

  @override
  String get celestialBeehiveCluster => 'Cụm sao Tổ Ong';

  @override
  String get celestialDoubleCluster => 'Cụm sao Đôi';

  @override
  String get celestialOmegaCentauri => 'Omega Centauri';

  @override
  String get celestialTucanae47 => '47 Tucanae';

  @override
  String get celestialCompassNorth => 'B';

  @override
  String get celestialCompassEast => 'Đ';

  @override
  String get celestialCompassSouth => 'N';

  @override
  String get celestialCompassWest => 'T';

  @override
  String get celestialCompassNorthEast => 'ĐB';

  @override
  String get celestialCompassSouthEast => 'ĐN';

  @override
  String get celestialCompassSouthWest => 'TN';

  @override
  String get celestialCompassNorthWest => 'TB';

  @override
  String get celestialAzimuthShort => 'PV';

  @override
  String get celestialAltitudeShort => 'ĐC';

  @override
  String get celestialFovShort => 'FOV';

  @override
  String get celestialNow => 'Bây giờ';

  @override
  String get celestialMoonNew => 'Trăng non';

  @override
  String get celestialMoonWaxingCrescent => 'Trăng lưỡi liềm đầu tháng';

  @override
  String get celestialMoonFirstQuarter => 'Trăng thượng huyền';

  @override
  String get celestialMoonWaxingGibbous => 'Trăng khuyết đầu tháng';

  @override
  String get celestialMoonFull => 'Trăng tròn';

  @override
  String get celestialMoonWaningGibbous => 'Trăng khuyết cuối tháng';

  @override
  String get celestialMoonLastQuarter => 'Trăng hạ huyền';

  @override
  String get celestialMoonWaningCrescent => 'Trăng lưỡi liềm cuối tháng';

  @override
  String get settingScreensaverClockStyleTitle => 'Kiểu';

  @override
  String get settingScreensaverClockStyleDescription =>
      'Cách hiển thị đồng hồ.';

  @override
  String get settingScreensaverClockVerticalTitle => 'Chế độ dọc';

  @override
  String get settingScreensaverClockVerticalDescription =>
      'Xếp giờ phía trên phút, dành cho màn hình dọc.';

  @override
  String get settingScreensaverClockFontTitle => 'Phông chữ';

  @override
  String get settingScreensaverClockFontDescription =>
      'Kiểu chữ dùng để hiển thị đồng hồ.';

  @override
  String get settingScreensaverClockFontWeightTitle => 'Độ đậm phông chữ';

  @override
  String get settingScreensaverClockFontWeightDescription =>
      'Độ đậm của các chữ số đồng hồ. Mặc định là độ đậm riêng của từng phông chữ.';

  @override
  String get settingScreensaverClock24hTitle => 'Đồng hồ 24 giờ';

  @override
  String get settingScreensaverClock24hDescription =>
      'Hiển thị định dạng 24 giờ thay vì SA/CH.';

  @override
  String get settingScreensaverClockSecondsTitle => 'Hiển thị giây';

  @override
  String get settingScreensaverClockSecondsDescription =>
      'Bao gồm giây trên đồng hồ.';

  @override
  String get settingScreensaverClockDateTitle => 'Hiển thị ngày';

  @override
  String get settingScreensaverClockDateDescription =>
      'Hiển thị thứ và ngày bên dưới đồng hồ.';

  @override
  String get settingScreensaverClockScaleTitle => 'Kích thước đồng hồ';

  @override
  String get settingScreensaverClockScaleDescription =>
      'Thu phóng đồng hồ từ 50 đến 300 phần trăm cho màn hình này.';

  @override
  String get settingScreensaverClockColorTitle => 'Màu đồng hồ';

  @override
  String get settingScreensaverClockColorDescription =>
      'Màu của văn bản đồng hồ.';

  @override
  String get settingScreensaverClockBgColorTitle => 'Màu nền';

  @override
  String get settingScreensaverClockBgColorDescription =>
      'Màu nền phía sau đồng hồ.';

  @override
  String get settingScreensaverClockBackgroundTitle => 'Ảnh nền';

  @override
  String get settingScreensaverClockBackgroundDescription =>
      'Hiển thị ảnh phía sau đồng hồ thay vì màu đơn sắc. Đường dẫn tới hình ảnh trên thiết bị hoặc URL hình ảnh mà thiết bị tải về.';

  @override
  String get settingScreensaverClockBackgroundRefreshTitle =>
      'Làm mới ảnh nền URL';

  @override
  String get settingScreensaverClockBackgroundRefreshDescription =>
      'Số phút giữa các lần tải lại ảnh nền URL. Nhập 0 để chỉ tải một lần khi lưu cài đặt.';

  @override
  String get settingScreensaverFlipDigitColorTitle => 'Màu chữ số';

  @override
  String get settingScreensaverFlipDigitColorDescription =>
      'Màu của các chữ số lật.';

  @override
  String get settingScreensaverFlipBgColorTitle => 'Màu thẻ';

  @override
  String get settingScreensaverFlipBgColorDescription => 'Màu của các thẻ lật.';

  @override
  String get settingScreensaverFlipBackdropColorTitle => 'Màu nền';

  @override
  String get settingScreensaverFlipBackdropColorDescription =>
      'Màu nền phía sau các thẻ.';

  @override
  String get settingScreensaverRollerDigitColorTitle => 'Màu chữ số';

  @override
  String get settingScreensaverRollerDigitColorDescription =>
      'Màu của các chữ số cuộn.';

  @override
  String get settingScreensaverRollerBgColorTitle => 'Màu nền';

  @override
  String get settingScreensaverRollerBgColorDescription =>
      'Màu nền phía sau các chữ số.';

  @override
  String get settingScreensaverHandNumbersTitle => 'Chữ số';

  @override
  String get settingScreensaverHandNumbersDescription =>
      'Các mốc giờ hiển thị dưới dạng số trên mặt đồng hồ.';

  @override
  String get settingScreensaverHandSecondsTitle => 'Hiển thị kim giây';

  @override
  String get settingScreensaverHandSecondsDescription =>
      'Vẽ kim giây trên mặt đồng hồ.';

  @override
  String get settingScreensaverHandColorTitle => 'Màu đồng hồ';

  @override
  String get settingScreensaverHandColorDescription =>
      'Màu của kim, số và vạch chia giờ.';

  @override
  String get settingScreensaverHandBgColorTitle => 'Màu nền';

  @override
  String get settingScreensaverHandBgColorDescription =>
      'Màu nền phía sau đồng hồ.';

  @override
  String get settingScreensaverClockNightTitle => 'Chế độ ban đêm';

  @override
  String get settingScreensaverClockNightDescription =>
      'Đổi màu đồng hồ khi phòng tối.';

  @override
  String get settingScreensaverClockNightLuxTitle => 'Mức ánh sáng';

  @override
  String get settingScreensaverClockNightLuxDescription =>
      'Ở mức ánh sáng này hoặc thấp hơn, đồng hồ sẽ chuyển sang màu ban đêm.';

  @override
  String get settingScreensaverClockNightColorTitle => 'Màu ban đêm';

  @override
  String get settingScreensaverClockNightColorDescription =>
      'Màu của đồng hồ và tiện ích trong bóng tối.';

  @override
  String get settingScreensaverClockNightBgColorTitle => 'Nền ban đêm';

  @override
  String get settingScreensaverClockNightBgColorDescription =>
      'Màu nền phía sau đồng hồ trong bóng tối.';

  @override
  String get settingScreensaverClockNightHideBackgroundTitle => 'Ẩn ảnh nền';

  @override
  String get settingScreensaverClockNightHideBackgroundDescription =>
      'Sử dụng màu nền ban đêm thay cho ảnh nền khi Chế độ ban đêm đang bật.';

  @override
  String get settingScreensaverClockNightHideWidgetsTitle =>
      'Ẩn tiện ích và Xem nhanh';

  @override
  String get settingScreensaverClockNightHideWidgetsDescription =>
      'Chỉ hiển thị đồng hồ khi Chế độ ban đêm đang bật.';

  @override
  String get settingScreensaverClockNightCardColorTitle => 'Màu thẻ ban đêm';

  @override
  String get settingScreensaverClockNightCardColorDescription =>
      'Màu của các thẻ lật trong bóng tối.';

  @override
  String get screensaverClockSection => 'Trình bảo vệ màn hình đồng hồ';

  @override
  String get screensaverClockHint =>
      'Kiểu, phông chữ, kích thước, màu sắc, chế độ ban đêm, ảnh nền';

  @override
  String get screensaverStyleDigital => 'Đồng hồ kỹ thuật số';

  @override
  String get screensaverStyleFlip => 'Đồng hồ lật';

  @override
  String get screensaverStyleRoller => 'Đồng hồ cuộn';

  @override
  String get screensaverStyleHand => 'Đồng hồ kim';

  @override
  String get screensaverHandNumbersQuarters => '12, 3, 6 và 9';

  @override
  String get screensaverHandNumbersAll => 'Tất cả các giờ';

  @override
  String get screensaverFontDefault => 'Mặc định';

  @override
  String get screensaverFontLight => 'Mảnh';

  @override
  String get screensaverFontRegular => 'Thường';

  @override
  String get screensaverFontMedium => 'Vừa';

  @override
  String get screensaverFontBold => 'Đậm';

  @override
  String get screensaverFontBlack => 'Siêu đậm';

  @override
  String get screensaverNoPhoto => 'Chưa chọn ảnh nào';

  @override
  String get screensaverBackgroundHint =>
      'Đường dẫn tới hình ảnh trên thiết bị hoặc URL hình ảnh';

  @override
  String get screensaverImageUrlError => 'Nhập URL hình ảnh đầy đủ';

  @override
  String get screensaverRefreshError => 'Nhập số phút nguyên từ 0 đến 1440';

  @override
  String screensaverMaxCharacters(String count) {
    return 'Sử dụng tối đa $count ký tự';
  }

  @override
  String get settingScreensaverClockAmPmTitle => 'Hiển thị SA/CH';

  @override
  String get settingScreensaverClockAmPmDescription =>
      'Thêm SA hoặc CH sau thời gian.';

  @override
  String get settingScreensaverClockNightTurnOffMinutesTitle =>
      'Tắt màn hình vào ban đêm sau';

  @override
  String get settingScreensaverClockNightTurnOffMinutesDescription =>
      'Tắt màn hình sau khi Chế độ ban đêm duy trì đủ thời gian đã đặt và bật lại khi phòng sáng lên. Đặt thành 0 để giữ màn hình bật. Yêu cầu quyền Quản trị viên thiết bị.';

  @override
  String get screensaverNightTurnOffWarning =>
      'Khi màn hình thực sự tắt nguồn, cơ chế quản lý năng lượng của máy tính bảng sẽ tiếp quản. Nhiều mẫu máy Android hoạt động bất ổn ở trạng thái này: Wi-Fi tạm ngủ hoặc ngắt kết nối, các thực thể Home Assistant không khả dụng, quyền camera có thể bị thu hồi và một số mẫu máy sẽ đóng các ứng dụng chạy nền. Một số cảm biến ánh sáng cũng ngừng báo cáo khi tắt màn hình, nên màn hình có thể không tự bật lại khi phòng sáng lên. Điều gì xảy ra tùy thuộc vào nhà sản xuất.\n\nGiải pháp thay thế đáng tin cậy là sử dụng màn hình đen. Tấm nền trông tối tương đương mà ứng dụng vẫn giữ toàn quyền kiểm soát.';

  @override
  String get screensaverOverlayEntity => 'Thực thể';

  @override
  String get screensaverOverlayNotSet => 'Chưa đặt';

  @override
  String get screensaverOverlayName => 'Tên';

  @override
  String get screensaverOverlayNameHelp =>
      'Để trống để sử dụng tên của Home Assistant.';

  @override
  String get screensaverOverlayValue => 'Giá trị hiển thị';

  @override
  String get screensaverOverlayTapAction => 'Hành động chạm';

  @override
  String get screensaverOverlayShowConfirmation => 'Hiển thị xác nhận';

  @override
  String get screensaverOverlayShowConfirmationHelp =>
      'Hiển thị thông báo khi hành động chạy. Thông báo lỗi luôn hiển thị.';

  @override
  String get screensaverOverlayState => 'Trạng thái';

  @override
  String get screensaverOverlayEntityRequired => 'Chọn một thực thể.';

  @override
  String get screensaverOverlaySearching => 'Đang tìm kiếm…';

  @override
  String get screensaverOverlayUnreachable =>
      'Không thể kết nối tới Home Assistant';

  @override
  String get screensaverOverlayNoAnswer => 'Thiết bị không phản hồi.';

  @override
  String get settingScreensaverDismissOnFaceTitle =>
      'Tắt khi phát hiện khuôn mặt';

  @override
  String get settingScreensaverDismissOnFaceDescription =>
      'Đánh thức màn hình khi có người nhìn vào kiosk, không chỉ dựa vào chuyển động. Camera chỉ chạy trong lúc trình bảo vệ màn hình hoạt động. CẢNH BÁO: Cần khuôn mặt được chiếu sáng; trong bóng tối, hãy lên lịch phát hiện chuyển động thay thế.';

  @override
  String get settingScreensaverDismissOnFaceScreenOffOnlyTitle =>
      'Chỉ khi màn hình tắt';

  @override
  String get settingScreensaverDismissOnFaceScreenOffOnlyDescription =>
      'Giữ trình bảo vệ màn hình hiển thị khi phát hiện khuôn mặt lúc màn hình đang bật. Sau khi màn hình tắt, tính năng phát hiện sẽ đánh thức bảng điều khiển. Thao tác chạm vẫn tắt trình bảo vệ màn hình.';

  @override
  String get settingScreensaverPostponeOnFaceTitle =>
      'Hoãn trình bảo vệ màn hình khi có khuôn mặt';

  @override
  String get settingScreensaverPostponeOnFaceDescription =>
      'Trì hoãn kích hoạt trình bảo vệ màn hình khi có người đang nhìn vào kiosk. CẢNH BÁO: Giữ camera chạy liên tục, kèm theo chi phí xử lý CPU của tính năng phát hiện khuôn mặt.';

  @override
  String get settingFaceSensitivityTitle => 'Độ nhạy khuôn mặt';

  @override
  String get settingFaceSensitivityDescription =>
      'Mức cao hơn sẽ đánh thức với khuôn mặt nhỏ hơn và ở xa hơn. Mức 1 cần khuôn mặt ở gần màn hình; mức 100 phản ứng với bất kỳ khuôn mặt nào camera có thể nhận ra.';

  @override
  String get screensaverDetectionFacePage => 'Phát hiện khuôn mặt';

  @override
  String get screensaverDetectionFaceHint =>
      'Tắt trình bảo vệ màn hình khi có người nhìn vào';

  @override
  String get screensaverDetectionMotionPrecedence =>
      'Tính năng Tắt khi có chuyển động đang bật và được ưu tiên hơn, nên phát hiện khuôn mặt sẽ ở trạng thái nhàn rỗi cho đến khi tính năng đó được tắt.';

  @override
  String get screensaverDetectionFaceTuning =>
      'Tốc độ khung hình, lựa chọn camera và độ trễ khởi động được điều chỉnh trong cài đặt Camera.';

  @override
  String get screensaverDetectionAndroidUnsupported =>
      'Không khả dụng trên phiên bản Android này.';

  @override
  String get screensaverDetectionX86Unsupported =>
      'Không khả dụng trên thiết bị x86.';

  @override
  String get settingScreensaverFaceWhoTitle => 'Phát hiện khuôn mặt';

  @override
  String get settingScreensaverFaceWhoDescription =>
      'Với Người được chọn, chỉ những người được chọn bên dưới mới tắt hoặc hoãn được trình bảo vệ màn hình.';

  @override
  String get screensaverFaceWhoOptionAnyone => 'Bất kỳ ai';

  @override
  String get screensaverFaceWhoOptionPeople => 'Người được chọn';

  @override
  String get settingScreensaverFacePeopleTitle => 'Mọi người';

  @override
  String get settingScreensaverFacePeopleDescription =>
      'Chọn những người có thể tắt hoặc hoãn trình bảo vệ màn hình bằng cách nhìn vào kiosk. Nếu không chọn ai, bất kỳ ai được nhận diện đều có thể thực hiện.';

  @override
  String get screensaverFacePeopleNone => 'Bất kỳ ai được nhận diện';

  @override
  String get screensaverGroundControlVisionMatch =>
      'Ground Control Vision Match';

  @override
  String get settingScreensaverFaceLockTitle =>
      'Chỉ người được chọn mới tắt được';

  @override
  String get settingScreensaverFaceLockDescription =>
      'Thao tác chạm, nút bấm, chuyển động, cảm biến và cử chỉ từ người khác sẽ không còn tắt được trình bảo vệ màn hình. Kiosk Satellite và Home Assistant vẫn có thể tắt.';

  @override
  String get settingScreensaverFaceDarkLooksTitle =>
      'Tìm khuôn mặt trong bóng tối';

  @override
  String get settingScreensaverFaceDarkLooksDescription =>
      'Kiểm tra khuôn mặt mỗi giây khi phòng tối, ngay cả khi không có gì chuyển động.';

  @override
  String get settingScreensaverFaceLightTitle => 'Đèn chiếu khuôn mặt';

  @override
  String get settingScreensaverFaceLightDescription =>
      'Bật đèn khi khuôn mặt đang nhìn vào kiosk quá tối để nhận diện.';

  @override
  String get settingScreensaverFaceLightSourceTitle => 'Đèn';

  @override
  String get settingScreensaverFaceLightSourceDescription =>
      'Đèn màn hình hiển thị phía trên trình bảo vệ màn hình. Đèn pin là đèn flash camera.';

  @override
  String get screensaverFaceLightScreen => 'Đèn màn hình';

  @override
  String get settingScreensaverFaceLightBrightnessTitle =>
      'Độ sáng đèn màn hình';

  @override
  String get settingScreensaverFaceLightBrightnessDescription =>
      'Độ sáng cao nhất mà đèn màn hình đạt tới.';

  @override
  String get settingScreensaverFaceLightFadeTitle =>
      'Thời gian sáng dần của đèn màn hình';

  @override
  String get settingScreensaverFaceLightFadeDescription =>
      'Thời gian để đèn màn hình đạt tới độ sáng đã đặt.';

  @override
  String get settingFacePreviewTitle => 'Hiển thị bản xem trước camera';

  @override
  String get settingFacePreviewDescription =>
      'Hiển thị khung hình trực tiếp hình tròn nhỏ của camera ở một góc màn hình trong vài giây khi khuôn mặt đánh thức kiosk.';

  @override
  String get settingFacePreviewSecondsTitle => 'Thời lượng xem trước';

  @override
  String get settingFacePreviewSecondsDescription =>
      'Thời gian bản xem trước hiển thị trên màn hình.';

  @override
  String get settingFacePreviewScaleTitle => 'Tỷ lệ bản xem trước';

  @override
  String get settingFacePreviewScaleDescription =>
      'Thu phóng bản xem trước để phù hợp hơn với kích thước màn hình của bạn.';

  @override
  String get settingFacePreviewPositionTitle => 'Vị trí bản xem trước';

  @override
  String get settingFacePreviewPositionDescription =>
      'Góc màn hình nơi bản xem trước hiển thị.';

  @override
  String get screensaverDetectionPreviewSection => 'Bản xem trước camera';

  @override
  String get facePreviewRecognized => 'Đã nhận diện';

  @override
  String get settingScreensaverEnabledTitle => 'Trình bảo vệ màn hình';

  @override
  String get settingScreensaverEnabledDescription =>
      'Làm mờ hoặc tắt tối màn hình sau một khoảng thời gian không hoạt động.';

  @override
  String get settingScreensaverTimeoutSecondsTitle =>
      'Thời gian chờ nhàn rỗi (giây)';

  @override
  String get settingScreensaverTimeoutSecondsDescription =>
      'Khoảng thời gian không hoạt động trước khi trình bảo vệ màn hình bắt đầu.';

  @override
  String get settingScreensaverFadeTitle => 'Mờ dần khi bật và tắt';

  @override
  String get settingScreensaverFadeDescription =>
      'Trình bảo vệ màn hình sẽ hiện dần đè lên bảng điều khiển và mờ dần khi tắt. Không áp dụng cho trình bảo vệ màn hình Phương tiện Home Assistant, Trang web hoặc Luồng camera.';

  @override
  String get settingScreensaverModeTitle => 'Chế độ trình bảo vệ màn hình';

  @override
  String get settingScreensaverModeDescription =>
      'Nội dung trình bảo vệ màn hình hiển thị sau thời gian chờ nhàn rỗi. Làm mờ chỉ giảm độ sáng đèn nền và giữ nguyên bảng điều khiển trên màn hình.';

  @override
  String get settingScreensaverPixelShiftTitle => 'Dịch chuyển điểm ảnh';

  @override
  String get settingScreensaverPixelShiftDescription =>
      'Dịch chuyển nhẹ hình ảnh mỗi phút để bảo vệ tấm nền OLED. Không áp dụng cho trình bảo vệ màn hình đen vì các điểm ảnh đã tắt.';

  @override
  String get settingScreensaverFollowAnimationScaleTitle =>
      'Theo cài đặt hoạt ảnh của Android';

  @override
  String get settingScreensaverFollowAnimationScaleDescription =>
      'Tạm dừng trình bảo vệ màn hình động khi hoạt ảnh Android bị tắt.';

  @override
  String get settingScreensaverDimLevelTitle => 'Mức làm mờ';

  @override
  String get settingScreensaverDimLevelDescription =>
      'Độ sáng màn hình trong khi trình bảo vệ màn hình đang làm mờ.';

  @override
  String get settingScreensaverBrightnessEnabledTitle =>
      'Độ sáng trình bảo vệ màn hình';

  @override
  String get settingScreensaverBrightnessEnabledDescription =>
      'Sử dụng mức độ sáng riêng khi trình bảo vệ màn hình đang hiển thị.';

  @override
  String get settingScreensaverBrightnessLevelTitle => 'Mức độ sáng';

  @override
  String get settingScreensaverBrightnessLevelDescription =>
      'Áp dụng cho mọi chế độ ngoại trừ Làm mờ và Đen.';

  @override
  String get settingScreensaverNotificationBrightnessTitle =>
      'Làm sáng khi có thông báo';

  @override
  String get settingScreensaverNotificationBrightnessDescription =>
      'Tạm ngừng làm mờ trình bảo vệ màn hình khi có thông báo hiển thị trên màn hình.';

  @override
  String get settingScreensaverTouchBrightnessSecondsTitle =>
      'Làm sáng khi có tương tác chạm';

  @override
  String get settingScreensaverTouchBrightnessSecondsDescription =>
      'Tạm ngừng làm mờ trình bảo vệ màn hình trong khoảng thời gian này sau một lần chạm không làm tắt trình bảo vệ màn hình. Đặt thành 0 để tắt.';

  @override
  String get settingScreensaverScreenOffMinutesTitle => 'Tắt màn hình sau';

  @override
  String get settingScreensaverScreenOffMinutesDescription =>
      'Tắt nguồn tấm nền hiển thị sau khi trình bảo vệ màn hình đã chạy đủ thời lượng đặt trước. Đặt thành 0 để giữ màn hình bật vô thời hạn. Yêu cầu quyền Quản trị viên thiết bị.';

  @override
  String get settingScreensaverScreenOffWakeToScreensaverTitle =>
      'Đánh thức vào trình bảo vệ màn hình';

  @override
  String get settingScreensaverScreenOffWakeToScreensaverDescriptionSources =>
      'Chọn tác nhân đưa trình bảo vệ màn hình quay lại thay vì bảng điều khiển sau khi màn hình đã tắt. Bộ đếm ngược Tắt màn hình sau sẽ bắt đầu lại.';

  @override
  String get screensaverWakeSourcesAll => 'Tất cả';

  @override
  String get screensaverWakeSourceMotion => 'Chuyển động';

  @override
  String get screensaverWakeSourceFace => 'Khuôn mặt';

  @override
  String get screensaverWakeSourceProximity => 'Tiệm cận';

  @override
  String get screensaverWakeSourcePerson => 'Người';

  @override
  String get screensaverWakeSourcePower => 'Nút nguồn';

  @override
  String get screensaverWakeSourceTouch => 'Chạm';

  @override
  String get screensaverWakeSourceTouchRequires =>
      'Yêu cầu bật cả \"Tắt màn hình sau\" và \"Sử dụng màn hình đen thay thế.\"';

  @override
  String get screensaverModeDim => 'Làm mờ';

  @override
  String get screensaverModeBlack => 'Đen';

  @override
  String get screensaverModeClock => 'Đồng hồ';

  @override
  String get screensaverModeMedia => 'Phương tiện Home Assistant';

  @override
  String get screensaverModeLocal => 'Phương tiện cục bộ';

  @override
  String get screensaverModeGallery => 'Thư viện ảnh';

  @override
  String get screensaverModeImmich => 'Phương tiện Immich';

  @override
  String get screensaverModeWebsite => 'Trang web';

  @override
  String get screensaverModeCamera => 'Luồng camera';

  @override
  String get screensaverDimSection => 'Trình bảo vệ màn hình làm mờ';

  @override
  String get screensaverWarningTitle => 'CẢNH BÁO: Vui lòng đọc!';

  @override
  String get screensaverScreenOffProceed => 'Vẫn tắt màn hình';

  @override
  String get screensaverAdminMissing =>
      'Chưa cấp quyền nên màn hình không thể tắt.';

  @override
  String get screensaverAdminMissingRemote =>
      'Thiếu quyền quản trị viên thiết bị';

  @override
  String get screensaverAdminMissingRemoteHelp =>
      'Nếu không có quyền này, không thể tắt màn hình. Hộp thoại cấp quyền sẽ xuất hiện trên màn hình máy tính bảng.';

  @override
  String get screensaverDimWarning =>
      'CẢNH BÁO: Làm mờ vẫn giữ bảng điều khiển hiển thị, nên tính năng tối ưu hóa \"Tạm dừng bảng điều khiển khi bật trình bảo vệ màn hình\" sẽ không được áp dụng và bảng điều khiển vẫn tiếp tục sử dụng CPU, GPU và pin.';

  @override
  String get screensaverUnavailablePlugin =>
      'Trình bảo vệ màn hình plugin không khả dụng';

  @override
  String get screensaverScreenOffWarning =>
      'Khi màn hình thực sự tắt nguồn, cơ chế quản lý năng lượng của máy tính bảng sẽ tiếp quản và nhiều mẫu máy Android hoạt động bất ổn ở trạng thái này: Wi-Fi tạm ngủ hoặc ngắt kết nối, các thực thể Home Assistant không khả dụng, quyền camera có thể bị thu hồi và một số mẫu máy sẽ đóng hoàn toàn các ứng dụng chạy nền. Điều gì xảy ra tùy thuộc vào nhà sản xuất.\n\nGiải pháp thay thế đáng tin cậy là chọn trình bảo vệ màn hình Đen và giữ cài đặt này ở mức 0: tấm nền trông tối tương đương mà ứng dụng vẫn giữ toàn quyền kiểm soát.';

  @override
  String get settingScreensaverScreenOffBlackTitle =>
      'Sử dụng màn hình đen thay thế';

  @override
  String get settingScreensaverScreenOffBlackDescription =>
      'Hiển thị màn hình đen thuần túy ở độ sáng bằng không thay vì tắt nguồn màn hình. Ẩn các tiện ích và Đang phát. Không cần quyền Quản trị viên thiết bị.';

  @override
  String get screensaverModeDashboard => 'Bảng điều khiển Home Assistant';

  @override
  String get screensaverModeNativeDashboard => 'Bảng điều khiển gốc';

  @override
  String get settingScreensaverNativeDashboardTitle => 'Bảng điều khiển gốc';

  @override
  String get settingScreensaverNativeDashboardDescription =>
      'Chế độ xem bảng điều khiển gốc mà trình bảo vệ màn hình hiển thị.';

  @override
  String get settingScreensaverNativeDashboardDoubleTapTitle =>
      'Chạm hai lần để tắt';

  @override
  String get settingScreensaverNativeDashboardDoubleTapDescription =>
      'Chạm một lần sẽ tương tác với bảng điều khiển thay vì tắt trình bảo vệ màn hình.';

  @override
  String get screensaverNativeDashboardSection =>
      'Trình bảo vệ màn hình Bảng điều khiển gốc';

  @override
  String get settingScreensaverDashboardViewTitle =>
      'Chế độ xem bảng điều khiển';

  @override
  String get settingScreensaverDashboardViewDescription =>
      'Chế độ xem bảng điều khiển Home Assistant mà trình bảo vệ màn hình hiển thị.';

  @override
  String get settingScreensaverDashboardDoubleTapTitle =>
      'Chạm hai lần để đóng';

  @override
  String get settingScreensaverDashboardDoubleTapDescription =>
      'Chạm một lần sẽ tương tác với bảng điều khiển thay vì đóng.';

  @override
  String get settingScreensaverDashboardKioskTitle => 'Ghi đè chế độ HA kiosk';

  @override
  String get settingScreensaverDashboardKioskDescription =>
      'Chọn thành phần trình bảo vệ màn hình sẽ ẩn, tách biệt với chế độ HA kiosk.';

  @override
  String get settingScreensaverDashboardHideHeaderTitle => 'Ẩn thanh tiêu đề';

  @override
  String get settingScreensaverDashboardHideHeaderDescription =>
      'Ẩn thanh công cụ bảng điều khiển và các thẻ chế độ xem trên trình bảo vệ màn hình.';

  @override
  String get settingScreensaverDashboardHideSidebarTitle => 'Ẩn thanh bên';

  @override
  String get settingScreensaverDashboardHideSidebarDescription =>
      'Ẩn thanh bên điều hướng trên trình bảo vệ màn hình.';

  @override
  String get screensaverDashboardSection =>
      'Trình bảo vệ màn hình Bảng điều khiển Home Assistant';

  @override
  String get screensaverModeUrl => 'URL hình ảnh';

  @override
  String get screensaverCalendarSection => 'Trình bảo vệ màn hình lịch';

  @override
  String get settingScreensaverCalendarViewTitle => 'Chế độ xem lịch';

  @override
  String get settingScreensaverCalendarViewDescription =>
      'Chế độ xem lịch hiển thị khi mở trình bảo vệ màn hình.';

  @override
  String get settingScreensaverGlanceScaleTitle => 'Tỷ lệ hàng';

  @override
  String get settingScreensaverGlanceScaleDescription =>
      'Thu phóng hàng để phù hợp hơn với kích thước màn hình của bạn.';

  @override
  String get settingScreensaverGlanceFontTitle => 'Phông chữ';

  @override
  String get settingScreensaverGlanceFontDescription =>
      'Kiểu chữ dùng để hiển thị hàng.';

  @override
  String get settingScreensaverGlanceFontWeightTitle => 'Độ đậm phông chữ';

  @override
  String get settingScreensaverGlanceFontWeightDescription =>
      'Độ đậm của văn bản trên hàng. Mặc định là độ đậm riêng của từng dòng: tên dùng nét thường, giá trị dùng nét bán đậm.';

  @override
  String get settingScreensaverGlanceHideNamesTitle => 'Ẩn tên';

  @override
  String get settingScreensaverGlanceHideNamesDescription =>
      'Chỉ hiển thị biểu tượng và giá trị, với giá trị được vẽ lớn hơn.';

  @override
  String get settingScreensaverGlanceBwIconsTitle => 'Biểu tượng đơn sắc';

  @override
  String get settingScreensaverGlanceBwIconsDescription =>
      'Giữ mọi biểu tượng ở màu xám trung tính thay vì màu trạng thái của chúng.';

  @override
  String get settingScreensaverGlanceTextOnlyTitle => 'Kiểu văn bản nổi';

  @override
  String get settingScreensaverGlanceTextOnlyDescription =>
      'Hiển thị các thực thể dưới dạng văn bản nổi thay vì thẻ.';

  @override
  String get screensaverOverlayAppearance => 'Giao diện';

  @override
  String get settingScreensaverGlanceEnabledTitle => 'Xem nhanh';

  @override
  String get settingScreensaverGlanceEnabledDescription =>
      'Hiển thị một hàng trạng thái thực thể Home Assistant trên trình bảo vệ màn hình.';

  @override
  String get settingScreensaverGlanceEntitiesTitle => 'Thực thể';

  @override
  String get settingScreensaverGlanceEntitiesDescription =>
      'Hiển thị tối đa bốn thực thể, mỗi thực thể có thể đặt tên tùy chỉnh.';

  @override
  String get settingScreensaverGlanceNowPlayingTitle =>
      'Hiển thị trên Đang phát';

  @override
  String get settingScreensaverGlanceNowPlayingDescription =>
      'Hiển thị hàng này trên chế độ xem Đang phát toàn màn hình. Hàng sẽ ẩn khi lời bài hát đang hiển thị.';

  @override
  String get settingScreensaverGlanceHapticsTitle => 'Phản hồi xúc giác';

  @override
  String get settingScreensaverGlanceHapticsDescription =>
      'Rung khi bạn chạm vào một thực thể có hành động chạm. Yêu cầu thiết bị có mô-tơ rung.';

  @override
  String get settingScreensaverGlanceTapSoundDescription =>
      'Phát âm thanh ngắn khi bạn chạm vào thực thể có hành động chạm.';

  @override
  String get settingScreensaverGlanceTapSoundVolumeDescription =>
      'Mức âm lượng phát âm thanh chạm, tính theo tỷ lệ của âm lượng đa phương tiện.';

  @override
  String get settingScreensaverGlanceFaceWhoDescription =>
      'Với Người được chọn, các hành động chạm chỉ chạy khi một trong những người được chọn bên dưới được nhận diện tại kiosk.';

  @override
  String get settingScreensaverGlanceFacePeopleDescription =>
      'Chọn những người có thể chạy hành động chạm. Nếu không chọn ai, bất kỳ ai được nhận diện đều có thể thực hiện.';

  @override
  String get screensaverOverlayShowing => 'Đang hiển thị';

  @override
  String get screensaverOverlayNone => 'Chưa có';

  @override
  String get screensaverOverlayGlancePage => 'Xem nhanh';

  @override
  String get screensaverOverlayGlanceHint =>
      'Các thực thể hiển thị phía trên trình bảo vệ màn hình';

  @override
  String get glanceUnavailable => 'Không khả dụng';

  @override
  String get glanceUnknown => 'Không xác định';

  @override
  String get settingScreensaverImmichUrlTitle => 'Địa chỉ máy chủ';

  @override
  String get settingScreensaverImmichUrlDescription =>
      'Địa chỉ máy chủ Immich của bạn, kèm theo cổng.';

  @override
  String get settingScreensaverImmichApiKeyTitle => 'Khóa API';

  @override
  String get settingScreensaverImmichApiKeyDescription =>
      'Được tạo trong Immich tại mục Cài đặt tài khoản → Khóa API.';

  @override
  String get screensaverMediaImmichPage =>
      'Trình bảo vệ màn hình Phương tiện Immich';

  @override
  String get screensaverMediaImmichHint =>
      'Máy chủ, phương tiện, trình chiếu, siêu dữ liệu, bộ lọc';

  @override
  String get screensaverMediaServerConnection => 'Kết nối máy chủ';

  @override
  String get screensaverMediaValidateFailedLog =>
      'Xác thực thất bại. Xem nhật ký ứng dụng để biết lệnh gọi bị lỗi.';

  @override
  String get screensaverMediaValidateFailed => 'Xác thực thất bại.';

  @override
  String get screensaverMediaNoAnswer => 'Thiết bị không phản hồi.';

  @override
  String get screensaverMediaAddressFirst => 'Hãy nhập địa chỉ máy chủ trước.';

  @override
  String get screensaverMediaKeyFirst => 'Hãy nhập khóa API trước.';

  @override
  String get screensaverMediaBadAddress =>
      'Địa chỉ máy chủ không phải là URL hợp lệ.';

  @override
  String get screensaverMediaKeyRejected => 'Khóa API đã bị từ chối.';

  @override
  String screensaverMediaScopeMissing(String scope) {
    return 'Khóa API thiếu quyền $scope.';
  }

  @override
  String screensaverMediaPermissionMissing(String error) {
    return 'Khóa API thiếu một quyền: $error';
  }

  @override
  String screensaverMediaServerError(String status, String error) {
    return 'Máy chủ phản hồi $status: $error';
  }

  @override
  String screensaverMediaUnreachable(String url) {
    return 'Không thể kết nối tới $url.';
  }

  @override
  String screensaverMediaTalkError(String error) {
    return 'Không thể giao tiếp với máy chủ: $error';
  }

  @override
  String get settingScreensaverImmichPeopleTitle => 'Mọi người';

  @override
  String get settingScreensaverImmichPeopleDescription =>
      'Chỉ hiển thị phương tiện có bất kỳ người nào trong số này.';

  @override
  String get settingScreensaverImmichExcludePeopleTitle => 'Loại trừ người';

  @override
  String get settingScreensaverImmichExcludePeopleDescription =>
      'Bỏ qua phương tiện có bất kỳ người nào trong số này.';

  @override
  String get settingScreensaverImmichTagsTitle => 'Thẻ';

  @override
  String get settingScreensaverImmichTagsDescription =>
      'Chỉ hiển thị phương tiện có bất kỳ thẻ nào trong số này.';

  @override
  String get settingScreensaverImmichExcludeTagsTitle => 'Loại trừ thẻ';

  @override
  String get settingScreensaverImmichExcludeTagsDescription =>
      'Bỏ qua phương tiện có bất kỳ thẻ nào trong số này.';

  @override
  String get settingScreensaverImmichFavoritesOnlyTitle => 'Chỉ mục yêu thích';

  @override
  String get settingScreensaverImmichFavoritesOnlyDescription =>
      'Chỉ hiển thị phương tiện được đánh dấu là yêu thích.';

  @override
  String get settingScreensaverImmichTakenWithinTitle => 'Chụp trong khoảng';

  @override
  String get settingScreensaverImmichTakenWithinDescription =>
      'Chỉ hiển thị phương tiện được chụp trong khoảng thời gian này.';

  @override
  String get settingScreensaverImmichTakenFromTitle => 'Từ ngày';

  @override
  String get settingScreensaverImmichTakenFromDescription =>
      'Bỏ qua phương tiện được chụp trước ngày này.';

  @override
  String get settingScreensaverImmichTakenToTitle => 'Đến ngày';

  @override
  String get settingScreensaverImmichTakenToDescription =>
      'Bỏ qua phương tiện được chụp sau ngày này. Bao gồm cả ngày được chọn.';

  @override
  String get screensaverMediaFilters => 'Bộ lọc';

  @override
  String get screensaverMediaAnyone => 'Bất kỳ ai';

  @override
  String get screensaverMediaAnyoneDevice => 'Bất kỳ ai.';

  @override
  String get screensaverMediaNoOne => 'Không ai cả';

  @override
  String get screensaverMediaNoOneDevice => 'Không ai cả.';

  @override
  String get screensaverMediaAny => 'Bất kỳ';

  @override
  String get screensaverMediaAnyDevice => 'Bất kỳ.';

  @override
  String get screensaverMediaNoTagsChosen => 'Không có thẻ nào';

  @override
  String get screensaverMediaNoTagsChosenDevice => 'Không có thẻ nào.';

  @override
  String get screensaverMediaNoPeople =>
      'Chưa có người được đặt tên. Hãy đặt tên họ trong Immich trước.';

  @override
  String get screensaverMediaNoTags =>
      'Chưa có thẻ nào. Hãy tạo thẻ trong Immich trước.';

  @override
  String get screensaverMediaPeopleFailed =>
      'Không thể liệt kê danh sách người';

  @override
  String get screensaverMediaTagsFailed => 'Không thể liệt kê danh sách thẻ';

  @override
  String get screensaverMediaHidden => 'Đã ẩn';

  @override
  String get screensaverMediaAnyTime => 'Bất kỳ lúc nào';

  @override
  String get screensaverMediaPastMonth => 'Tháng trước';

  @override
  String get screensaverMediaPast3Months => '3 tháng trước';

  @override
  String get screensaverMediaPastYear => 'Năm trước';

  @override
  String get screensaverMediaPast2Years => '2 năm trước';

  @override
  String get screensaverMediaPast5Years => '5 năm trước';

  @override
  String get screensaverMediaPast10Years => '10 năm trước';

  @override
  String get screensaverMediaSince => 'Kể từ';

  @override
  String get screensaverMediaTimeframe => 'Khung thời gian';

  @override
  String get screensaverMediaToday => 'Hôm nay';

  @override
  String get screensaverMediaDateFormat => 'Sử dụng định dạng YYYY-MM-DD.';

  @override
  String get screensaverMediaNotDate => 'Đó không phải là ngày hợp lệ.';

  @override
  String get settingScreensaverImmichMetadataTitle => 'Hiển thị siêu dữ liệu';

  @override
  String get settingScreensaverImmichMetadataDescription =>
      'Album, ngày tháng, máy ảnh và vị trí phía trên phương tiện.';

  @override
  String get settingScreensaverImmichMetadataAlbumTitle => 'Tên album';

  @override
  String get settingScreensaverImmichMetadataAlbumDescription =>
      'Hiển thị ảnh thuộc album nào.';

  @override
  String get settingScreensaverImmichMetadataDateTitle => 'Ngày chụp';

  @override
  String get settingScreensaverImmichMetadataDateDescription =>
      'Hiển thị thời điểm chụp ảnh.';

  @override
  String get settingScreensaverImmichMetadataCameraTitle => 'Chi tiết máy ảnh';

  @override
  String get settingScreensaverImmichMetadataCameraDescription =>
      'Hiển thị tiêu cự, khẩu độ và ISO.';

  @override
  String get settingScreensaverImmichMetadataLocationTitle => 'Vị trí';

  @override
  String get settingScreensaverImmichMetadataLocationDescription =>
      'Hiển thị địa điểm chụp ảnh.';

  @override
  String get settingScreensaverImmichMetadataDescriptionTitle => 'Mô tả';

  @override
  String get settingScreensaverImmichMetadataDescriptionDescription =>
      'Hiển thị mô tả của ảnh ở cuối màn hình.';

  @override
  String get settingScreensaverImmichMetadataPositionTitle =>
      'Vị trí siêu dữ liệu';

  @override
  String get settingScreensaverImmichMetadataPositionDescription =>
      'Góc màn hình nơi thông tin chi tiết hiển thị.';

  @override
  String get settingScreensaverImmichMetadataTextShadowTitle => 'Đổ bóng chữ';

  @override
  String get settingScreensaverImmichMetadataTextShadowDescription =>
      'Thêm bóng đổ cho văn bản siêu dữ liệu để dễ đọc trên ảnh.';

  @override
  String get settingScreensaverImmichMetadataScaleTitle => 'Tỷ lệ văn bản';

  @override
  String get settingScreensaverImmichMetadataScaleDescription =>
      'Thu phóng chi tiết ảnh để phù hợp hơn với kích thước màn hình của bạn.';

  @override
  String get settingScreensaverImmichVignetteStrengthTitle =>
      'Độ tối viền (Vignette)';

  @override
  String get settingScreensaverImmichVignetteStrengthDescription =>
      'Độ tối của vùng phủ mờ phía sau thông tin chi tiết để dễ đọc trên ảnh sáng. Nhập 0 để tắt.';

  @override
  String get screensaverMediaMetadata => 'Siêu dữ liệu';

  @override
  String get screensaverMediaTopLeft => 'Trên bên trái';

  @override
  String get screensaverMediaTopRight => 'Trên bên phải';

  @override
  String get screensaverMediaBottomLeft => 'Dưới bên trái';

  @override
  String get screensaverMediaBottomRight => 'Dưới bên phải';

  @override
  String get settingScreensaverImmichIntervalTitle => 'Số giây mỗi hình ảnh';

  @override
  String get settingScreensaverImmichShuffleTitle => 'Phát ngẫu nhiên';

  @override
  String get settingScreensaverImmichShuffleDescription =>
      'Chuyển đổi phương tiện theo thứ tự ngẫu nhiên.';

  @override
  String get settingScreensaverImmichTransitionTitle => 'Hiệu ứng chuyển cảnh';

  @override
  String get settingScreensaverImmichTransitionDescription =>
      'Cách chuyển tiếp từ mục này sang mục tiếp theo.';

  @override
  String get settingScreensaverImmichFillTitle => 'Lấp đầy màn hình';

  @override
  String get settingScreensaverImmichFillDescription =>
      'Tắt giữ toàn bộ ảnh giữa các dải đen. Thông minh phóng to các ảnh có tỷ lệ gần với màn hình và đóng khung phần còn lại trên nền mờ. Luôn luôn phóng to mọi ảnh và cắt bỏ phần không vừa.';

  @override
  String get settingScreensaverImmichCropFacesTitle => 'Cắt quanh khuôn mặt';

  @override
  String get settingScreensaverImmichCropFacesDescription =>
      'Ảnh được cắt để lấp đầy màn hình sẽ giữ các khuôn mặt mà Immich tìm thấy nằm trong khung hình. Cần có quyền face.read.';

  @override
  String get settingScreensaverImmichCropVideosTitle => 'Cắt video';

  @override
  String get settingScreensaverImmichCropVideosDescription =>
      'Video được cắt để lấp đầy màn hình giống như ảnh. Tắt để hiển thị toàn bộ mọi video.';

  @override
  String get settingScreensaverImmichPairPortraitTitle => 'Ghép cặp ảnh dọc';

  @override
  String get settingScreensaverImmichPairPortraitDescription =>
      'Hiển thị hai ảnh dọc cạnh nhau để lấp đầy màn hình.';

  @override
  String get settingScreensaverImmichPairLandscapeTitle => 'Ghép cặp ảnh ngang';

  @override
  String get settingScreensaverImmichPairLandscapeDescription =>
      'Hiển thị hai ảnh ngang xếp chồng lên nhau để lấp đầy màn hình dọc.';

  @override
  String get settingScreensaverImmichEdgeTapsTitle =>
      'Chạm vào cạnh để đổi trang chiếu';

  @override
  String get settingScreensaverImmichEdgeTapsDescription =>
      'Chạm vào một phần năm bên trái hoặc bên phải màn hình sẽ hiển thị trang chiếu trước hoặc tiếp theo thay vì tắt trình bảo vệ màn hình.';

  @override
  String get settingScreensaverImmichDoubleTapTitle => 'Chạm hai lần để đóng';

  @override
  String get settingScreensaverImmichDoubleTapDescription =>
      'Chạm một lần không có tác dụng và chạm hai lần sẽ tắt trình bảo vệ màn hình.';

  @override
  String get settingScreensaverImmichProgressBarTitle =>
      'Hiển thị thanh tiến trình';

  @override
  String get settingScreensaverImmichProgressBarDescription =>
      'Một thanh mảnh hiển thị thời gian còn lại trước trang chiếu tiếp theo.';

  @override
  String get settingScreensaverImmichProgressBarPositionTitle =>
      'Vị trí thanh tiến trình';

  @override
  String get settingScreensaverImmichProgressBarPositionDescription =>
      'Cạnh màn hình nơi thanh tiến trình chạy dọc theo.';

  @override
  String get screensaverImmichProgressBarTop => 'Trên';

  @override
  String get screensaverImmichProgressBarBottom => 'Dưới';

  @override
  String get settingScreensaverImmichProgressBarColorTitle =>
      'Màu thanh tiến trình';

  @override
  String get settingScreensaverImmichProgressBarColorDescription =>
      'Màu sắc của thanh tiến trình.';

  @override
  String get settingScreensaverImmichProgressBarTransparencyTitle =>
      'Độ trong suốt thanh tiến trình';

  @override
  String get settingScreensaverImmichProgressBarTransparencyDescription =>
      'Mức độ hiển thị của ảnh xuyên qua thanh tiến trình.';

  @override
  String get screensaverMediaSlideshow => 'Trình chiếu';

  @override
  String get settingScreensaverImmichAlbumTitle => 'Nguồn phương tiện';

  @override
  String get settingScreensaverImmichAlbumDescription =>
      'Toàn bộ thư viện hoặc các album bạn chọn.';

  @override
  String get settingScreensaverImmichPhotosOnlyTitle => 'Chỉ hiển thị ảnh';

  @override
  String get settingScreensaverImmichPhotosOnlyDescription =>
      'Bỏ qua video trong trình chiếu.';

  @override
  String get settingScreensaverImmichCacheTitle => 'Lưu đệm phương tiện cục bộ';

  @override
  String get settingScreensaverImmichCacheDescription =>
      'Lưu bản sao trên thiết bị để hình ảnh tải tức thì.';

  @override
  String get settingScreensaverImmichCacheMaxTitle =>
      'Kích thước bộ nhớ đệm (mục)';

  @override
  String get settingScreensaverImmichCacheMaxDescription =>
      'Các mục cũ nhất sẽ bị xóa khi bộ nhớ đệm đầy.';

  @override
  String get screensaverMediaAll => 'Tất cả phương tiện';

  @override
  String get screensaverMediaAllDevice => 'Tất cả phương tiện.';

  @override
  String get screensaverMediaNoAlbums =>
      'Chưa có album nào. Hãy tạo một album trong Immich trước.';

  @override
  String get screensaverMediaAlbumsFailed => 'Không thể liệt kê album';

  @override
  String screensaverMediaListError(String error) {
    return 'Không thể liệt kê: $error';
  }

  @override
  String get screensaverMediaListingFailed => 'liệt kê thất bại';

  @override
  String screensaverMediaItems(String count) {
    return '$count mục';
  }

  @override
  String screensaverMediaCached(String count, String size) {
    return 'Đã lưu đệm $count, $size';
  }

  @override
  String get settingScreensaverCameraViewsTitle => 'Chế độ xem camera';

  @override
  String get settingScreensaverCameraViewsDescription =>
      'Các chế độ xem camera mà trình bảo vệ màn hình hiển thị theo thứ tự này.';

  @override
  String get settingScreensaverCameraViewSecondsTitle =>
      'Số giây mỗi chế độ xem camera';

  @override
  String get settingScreensaverCameraViewSecondsDescription =>
      'Thời gian mỗi chế độ xem hiển thị trên màn hình trước khi chuyển sang chế độ tiếp theo. Nếu chỉ chọn một chế độ xem thì sẽ không xoay vòng.';

  @override
  String get settingScreensaverCameraMuteTitle => 'Tắt tiếng tất cả chế độ xem';

  @override
  String get settingScreensaverCameraMuteDescription =>
      'Giữ mọi chế độ xem im lặng, kể cả khi chỉ có một camera.';

  @override
  String get screensaverMediaCameraPage => 'Trình bảo vệ màn hình Luồng camera';

  @override
  String get screensaverMediaCameraHint =>
      'Chế độ xem hiển thị, số giây mỗi chế độ xem, âm thanh';

  @override
  String get screensaverMediaNoCameras =>
      'Chưa có chế độ xem camera nào có camera. Hãy thêm camera trong mục Luồng camera.';

  @override
  String get screensaverMediaNoCamerasRemote =>
      'Chưa có chế độ xem camera nào có camera';

  @override
  String get screensaverMediaAddCameras =>
      'Hãy thêm camera trong mục Luồng camera.';

  @override
  String get screensaverMediaNoViews =>
      'Chưa có. Hãy chọn các chế độ xem mà trình bảo vệ màn hình sẽ chuyển tuần tự.';

  @override
  String get screensaverMediaRotation => 'Trong vòng xoay (kéo để sắp xếp lại)';

  @override
  String get screensaverMediaAvailable => 'Khả dụng';

  @override
  String screensaverMediaOneCamera(String count) {
    return '$count camera';
  }

  @override
  String screensaverMediaCameras(String count) {
    return '$count camera';
  }

  @override
  String screensaverMediaPosition(String index, String cameras) {
    return 'Vị trí $index · $cameras';
  }

  @override
  String get screensaverMediaTransitionNone => 'Không có';

  @override
  String get screensaverMediaTransitionFade => 'Làm mờ chéo';

  @override
  String get screensaverMediaTransitionSlide => 'Trượt';

  @override
  String get screensaverMediaTransitionZoom => 'Thu phóng';

  @override
  String get screensaverMediaTransitionKenBurns => 'Ken Burns';

  @override
  String get screensaverMediaTransitionRandom => 'Ngẫu nhiên';

  @override
  String get screensaverMediaFillOff => 'Tắt';

  @override
  String get screensaverMediaFillSmart => 'Thông minh';

  @override
  String get screensaverMediaFillAlways => 'Luôn luôn';

  @override
  String get settingScreensaverVideoLengthTitle => 'Thời lượng video';

  @override
  String get settingScreensaverVideoLengthDescription =>
      'Thời gian phát mỗi video trước khi chuyển sang mục tiếp theo.';

  @override
  String get screensaverMediaVideoLengthFull => 'Toàn bộ video';

  @override
  String get screensaverMediaVideoLengthInterval => 'Giống như ảnh';

  @override
  String get screensaverMediaVideoLength15 => 'Tối đa 15 giây';

  @override
  String get screensaverMediaVideoLength30 => 'Tối đa 30 giây';

  @override
  String get screensaverMediaVideoLength60 => 'Tối đa 1 phút';

  @override
  String get screensaverMediaVideoLength120 => 'Tối đa 2 phút';

  @override
  String get screensaverMediaVideoLength300 => 'Tối đa 5 phút';

  @override
  String get settingScreensaverImageIntervalDescription =>
      'Thời gian mỗi hình ảnh hiển thị trước khi chuyển sang hình tiếp theo.';

  @override
  String get settingScreensaverPhotoIntervalDescription =>
      'Thời gian mỗi ảnh hiển thị trước khi chuyển sang ảnh tiếp theo.';

  @override
  String get settingScreensaverGalleryItemsTitle => 'Ảnh';

  @override
  String get settingScreensaverGalleryItemsDescription =>
      'Các ảnh và video mà trình bảo vệ màn hình này chuyển tuần tự. Được chọn từ thư viện trên thiết bị; chọn lại sẽ thay thế lựa chọn cũ.';

  @override
  String get settingScreensaverGalleryIntervalTitle => 'Số giây mỗi ảnh';

  @override
  String get settingScreensaverGalleryShuffleTitle => 'Phát ngẫu nhiên';

  @override
  String get settingScreensaverGalleryShuffleDescription =>
      'Chuyển đổi các mục đã chọn theo thứ tự ngẫu nhiên.';

  @override
  String get settingScreensaverGalleryTransitionTitle => 'Hiệu ứng chuyển cảnh';

  @override
  String get settingScreensaverGalleryTransitionDescription =>
      'Cách chuyển tiếp từ ảnh này sang ảnh tiếp theo.';

  @override
  String get settingScreensaverGalleryFillTitle => 'Lấp đầy màn hình';

  @override
  String get settingScreensaverGalleryFillDescription =>
      'Tắt giữ toàn bộ ảnh giữa các dải đen. Thông minh phóng to các ảnh có tỷ lệ gần với màn hình và đóng khung phần còn lại trên nền mờ. Luôn luôn phóng to mọi ảnh và cắt bỏ phần không vừa.';

  @override
  String get settingScreensaverGalleryEdgeTapsTitle =>
      'Chạm vào cạnh để đổi trang chiếu';

  @override
  String get settingScreensaverGalleryEdgeTapsDescription =>
      'Chạm vào một phần năm bên trái hoặc bên phải màn hình sẽ hiển thị trang chiếu trước hoặc tiếp theo thay vì tắt trình bảo vệ màn hình.';

  @override
  String get screensaverMediaGalleryPage =>
      'Trình bảo vệ màn hình Thư viện ảnh';

  @override
  String get screensaverMediaGalleryHint =>
      'Ảnh, thời gian, phát ngẫu nhiên, hiệu ứng chuyển cảnh';

  @override
  String get screensaverMediaLoadingPhotos => 'Đang tải ảnh...';

  @override
  String screensaverMediaCopying(String index, String total) {
    return 'Đang sao chép ảnh $index / $total...';
  }

  @override
  String get screensaverMediaCopyFailed => 'Không thể sao chép ảnh';

  @override
  String get screensaverMediaSmallerSelection => 'Hãy thử chọn ít ảnh hơn.';

  @override
  String get screensaverMediaNoPhotos => 'Chưa chọn ảnh nào';

  @override
  String screensaverMediaSelected(String count) {
    return 'Đã chọn $count';
  }

  @override
  String get screensaverMediaPickOnDevice =>
      'Chưa chọn mục nào. Hãy chọn trên thiết bị.';

  @override
  String get settingScreensaverMediaIdTitle => 'Nguồn phương tiện';

  @override
  String get settingScreensaverMediaIdDescription =>
      'Một mục phương tiện, thư mục hoặc camera của Home Assistant. Dùng Duyệt để chọn.';

  @override
  String get settingScreensaverMediaIntervalTitle => 'Số giây mỗi hình ảnh';

  @override
  String get settingScreensaverMediaShuffleTitle => 'Phát ngẫu nhiên';

  @override
  String get settingScreensaverMediaShuffleDescription =>
      'Phát thư mục theo thứ tự ngẫu nhiên.';

  @override
  String get settingScreensaverMediaRecursiveTitle => 'Bao gồm thư mục con';

  @override
  String get settingScreensaverMediaRecursiveDescription =>
      'Đi sâu vào các thư mục con khi chọn một thư mục.';

  @override
  String get settingScreensaverMediaTransitionTitle => 'Hiệu ứng chuyển cảnh';

  @override
  String get settingScreensaverMediaTransitionDescription =>
      'Cách chuyển tiếp từ mục này sang mục tiếp theo.';

  @override
  String get settingScreensaverMediaFillTitle => 'Lấp đầy màn hình';

  @override
  String get settingScreensaverMediaFillDescription =>
      'Tắt giữ toàn bộ ảnh giữa các dải đen. Thông minh phóng to các ảnh có tỷ lệ gần với màn hình và đóng khung phần còn lại trên nền mờ. Luôn luôn phóng to mọi ảnh và cắt bỏ phần không vừa.';

  @override
  String get settingScreensaverMediaEdgeTapsTitle =>
      'Chạm vào cạnh để đổi trang chiếu';

  @override
  String get settingScreensaverMediaEdgeTapsDescription =>
      'Chạm vào một phần năm bên trái hoặc bên phải màn hình sẽ hiển thị trang chiếu trước hoặc tiếp theo thay vì tắt trình bảo vệ màn hình.';

  @override
  String get settingScreensaverMediaMetadataTitle => 'Hiển thị siêu dữ liệu';

  @override
  String get settingScreensaverMediaMetadataDescription =>
      'Ngày tháng và chi tiết máy ảnh phía trên ảnh.';

  @override
  String get settingScreensaverMediaMetadataDateTitle => 'Ngày chụp';

  @override
  String get settingScreensaverMediaMetadataDateDescription =>
      'Hiển thị thời điểm chụp ảnh.';

  @override
  String get settingScreensaverMediaMetadataCameraTitle => 'Chi tiết máy ảnh';

  @override
  String get settingScreensaverMediaMetadataCameraDescription =>
      'Hiển thị tiêu cự, khẩu độ và ISO.';

  @override
  String get settingScreensaverMediaMetadataPositionTitle =>
      'Vị trí siêu dữ liệu';

  @override
  String get settingScreensaverMediaMetadataPositionDescription =>
      'Góc màn hình nơi thông tin chi tiết hiển thị.';

  @override
  String get settingScreensaverMediaMetadataTextShadowTitle => 'Đổ bóng chữ';

  @override
  String get settingScreensaverMediaMetadataTextShadowDescription =>
      'Thêm bóng đổ cho văn bản siêu dữ liệu để dễ đọc trên ảnh.';

  @override
  String get settingScreensaverMediaMetadataScaleTitle => 'Tỷ lệ văn bản';

  @override
  String get settingScreensaverMediaMetadataScaleDescription =>
      'Thu phóng chi tiết ảnh để phù hợp hơn với kích thước màn hình của bạn.';

  @override
  String get settingScreensaverMediaVignetteStrengthTitle =>
      'Độ tối viền (Vignette)';

  @override
  String get settingScreensaverMediaVignetteStrengthDescription =>
      'Độ tối của vùng phủ mờ phía sau thông tin chi tiết để dễ đọc trên ảnh sáng. Nhập 0 để tắt.';

  @override
  String get screensaverMediaHaMetadata =>
      'Siêu dữ liệu Phương tiện Home Assistant';

  @override
  String get screensaverMediaHaPage =>
      'Trình bảo vệ màn hình Phương tiện Home Assistant';

  @override
  String get screensaverMediaHaPageHint =>
      'Nguồn phương tiện, thời gian, phát ngẫu nhiên, lấp đầy, siêu dữ liệu';

  @override
  String get screensaverMediaChoose => 'Chọn phương tiện';

  @override
  String get screensaverMediaRoot => 'Phương tiện';

  @override
  String get screensaverMediaHaUnavailable =>
      'Không thể kết nối tới Home Assistant hoặc thiếu mã thông báo.';

  @override
  String get screensaverMediaEmpty => 'Không có gì ở đây.';

  @override
  String get screensaverMediaUseFolder => 'Dùng thư mục này';

  @override
  String get screensaverMediaFolder => 'thư mục';

  @override
  String get screensaverMediaCamera => 'camera';

  @override
  String get screensaverMediaItem => 'mục';

  @override
  String get screensaverMediaBrowseFailed => 'duyệt thất bại';

  @override
  String screensaverMediaBrowseError(String error) {
    return 'Không thể duyệt: $error';
  }

  @override
  String get screensaverMediaNotSet => 'Chưa đặt';

  @override
  String get settingScreensaverLocalFolderTitle => 'Thư mục cục bộ';

  @override
  String get settingScreensaverLocalFolderDescription =>
      'Thư mục trên thiết bị này chứa ảnh và video mà trình bảo vệ màn hình chuyển tuần tự. Được chọn trên thiết bị; cũng có thể nhập đường dẫn tại đây từ xa.';

  @override
  String get settingScreensaverLocalIntervalTitle => 'Số giây mỗi ảnh';

  @override
  String get settingScreensaverLocalShuffleTitle => 'Phát ngẫu nhiên';

  @override
  String get settingScreensaverLocalShuffleDescription =>
      'Chuyển đổi thư mục theo thứ tự ngẫu nhiên thay vì theo tên.';

  @override
  String get settingScreensaverLocalRecursiveTitle => 'Bao gồm thư mục con';

  @override
  String get settingScreensaverLocalRecursiveDescription =>
      'Cũng chuyển tuần tự ảnh và video bên trong các thư mục con.';

  @override
  String get settingScreensaverLocalTransitionTitle => 'Hiệu ứng chuyển cảnh';

  @override
  String get settingScreensaverLocalTransitionDescription =>
      'Cách chuyển tiếp từ ảnh này sang ảnh tiếp theo.';

  @override
  String get settingScreensaverLocalFillTitle => 'Lấp đầy màn hình';

  @override
  String get settingScreensaverLocalFillDescription =>
      'Tắt giữ toàn bộ ảnh giữa các dải đen. Thông minh phóng to các ảnh có tỷ lệ gần với màn hình và đóng khung phần còn lại trên nền mờ. Luôn luôn phóng to mọi ảnh và cắt bỏ phần không vừa.';

  @override
  String get settingScreensaverLocalEdgeTapsTitle =>
      'Chạm vào cạnh để đổi trang chiếu';

  @override
  String get settingScreensaverLocalEdgeTapsDescription =>
      'Chạm vào một phần năm bên trái hoặc bên phải màn hình sẽ hiển thị trang chiếu trước hoặc tiếp theo thay vì tắt trình bảo vệ màn hình.';

  @override
  String get settingScreensaverLocalMetadataTitle => 'Hiển thị siêu dữ liệu';

  @override
  String get settingScreensaverLocalMetadataDescription =>
      'Ngày tháng và chi tiết máy ảnh phía trên ảnh.';

  @override
  String get settingScreensaverLocalMetadataDateTitle => 'Ngày chụp';

  @override
  String get settingScreensaverLocalMetadataDateDescription =>
      'Hiển thị thời điểm chụp ảnh.';

  @override
  String get settingScreensaverLocalMetadataCameraTitle => 'Chi tiết máy ảnh';

  @override
  String get settingScreensaverLocalMetadataCameraDescription =>
      'Hiển thị tiêu cự, khẩu độ và ISO.';

  @override
  String get settingScreensaverLocalMetadataPositionTitle =>
      'Vị trí siêu dữ liệu';

  @override
  String get settingScreensaverLocalMetadataPositionDescription =>
      'Góc màn hình nơi thông tin chi tiết hiển thị.';

  @override
  String get settingScreensaverLocalMetadataTextShadowTitle => 'Đổ bóng chữ';

  @override
  String get settingScreensaverLocalMetadataTextShadowDescription =>
      'Thêm bóng đổ cho văn bản siêu dữ liệu để dễ đọc trên ảnh.';

  @override
  String get settingScreensaverLocalMetadataScaleTitle => 'Tỷ lệ văn bản';

  @override
  String get settingScreensaverLocalMetadataScaleDescription =>
      'Thu phóng chi tiết ảnh để phù hợp hơn với kích thước màn hình của bạn.';

  @override
  String get settingScreensaverLocalVignetteStrengthTitle =>
      'Độ tối viền (Vignette)';

  @override
  String get settingScreensaverLocalVignetteStrengthDescription =>
      'Độ tối của vùng phủ mờ phía sau thông tin chi tiết để dễ đọc trên ảnh sáng. Nhập 0 để tắt.';

  @override
  String get screensaverMediaLocalMetadata => 'Siêu dữ liệu Phương tiện cục bộ';

  @override
  String get screensaverMediaLocalPage =>
      'Trình bảo vệ màn hình Phương tiện cục bộ';

  @override
  String get screensaverMediaLocalPageHint =>
      'Thư mục, thời gian, phát ngẫu nhiên, hiệu ứng chuyển cảnh, siêu dữ liệu';

  @override
  String get settingScreensaverUrlImageDescription =>
      'Địa chỉ hình ảnh mà thiết bị tải lại cho mỗi trang chiếu.';

  @override
  String get settingScreensaverUrlIntervalDescription =>
      'Thời gian mỗi ảnh hiển thị trước lần tải tiếp theo.';

  @override
  String get screensaverMediaUrlPage => 'Trình bảo vệ màn hình URL hình ảnh';

  @override
  String get screensaverMediaUrlPageHint =>
      'URL, thời gian, hiệu ứng chuyển cảnh, siêu dữ liệu';

  @override
  String get screensaverMediaUrlMetadata => 'Siêu dữ liệu URL hình ảnh';

  @override
  String get settingScreensaverDismissOnMotionTitle => 'Tắt khi có chuyển động';

  @override
  String get settingScreensaverDismissOnMotionDescription =>
      'Theo dõi camera trong lúc trình bảo vệ màn hình đang bật và đánh thức màn hình khi có người tiến lại gần. Camera chỉ chạy trong lúc trình bảo vệ màn hình hoạt động.';

  @override
  String get settingScreensaverDismissOnMotionScreenOffOnlyTitle =>
      'Chỉ khi màn hình tắt';

  @override
  String get settingScreensaverDismissOnMotionScreenOffOnlyDescription =>
      'Giữ trình bảo vệ màn hình hiển thị khi phát hiện chuyển động lúc màn hình đang bật. Sau khi màn hình tắt, tính năng phát hiện sẽ đánh thức bảng điều khiển. Thao tác chạm vẫn tắt trình bảo vệ màn hình.';

  @override
  String get settingScreensaverPostponeOnMotionTitle =>
      'Hoãn trình bảo vệ màn hình khi có chuyển động';

  @override
  String get settingScreensaverPostponeOnMotionDescription =>
      'Trì hoãn kích hoạt trình bảo vệ màn hình khi phát hiện chuyển động. CẢNH BÁO: Giữ camera chạy liên tục.';

  @override
  String get screensaverDetectionMotionPage => 'Phát hiện chuyển động';

  @override
  String get screensaverDetectionMotionHint =>
      'Tắt hoặc hoãn trình bảo vệ màn hình khi có chuyển động';

  @override
  String get screensaverDetectionMotionTuning =>
      'Phát hiện chuyển động được điều chỉnh trong cài đặt Camera.';

  @override
  String get settingMotionUseEntityTitle => 'Sử dụng thực thể Home Assistant';

  @override
  String get settingMotionUseEntityDescription =>
      'Phát hiện chuyển động bằng cảm biến Home Assistant thay vì camera.';

  @override
  String get settingMotionEntityTitle => 'Thực thể cảm biến chuyển động';

  @override
  String get settingMotionEntityDescription =>
      'Cảm biến chiếm dụng, chuyển động hoặc hiện diện của Home Assistant cần theo dõi.';

  @override
  String get screensaverDetectionExternalMotionHeading =>
      'Cảm biến chuyển động ngoài';

  @override
  String get settingScreensaverDismissOnPersonTitle =>
      'Tắt khi phát hiện người';

  @override
  String get settingScreensaverDismissOnPersonDescription =>
      'Đọc cảm biến người của thiết bị trong lúc trình bảo vệ màn hình đang bật và đánh thức màn hình khi có người đứng trước thiết bị. Cần cấp quyền truy cập nhật ký bên dưới.';

  @override
  String get settingScreensaverDismissOnPersonScreenOffOnlyTitle =>
      'Chỉ khi màn hình tắt';

  @override
  String get settingScreensaverDismissOnPersonScreenOffOnlyDescription =>
      'Giữ trình bảo vệ màn hình hiển thị khi có người đến lúc màn hình đang bật. Sau khi màn hình tắt, tính năng phát hiện sẽ đánh thức bảng điều khiển. Thao tác chạm vẫn tắt trình bảo vệ màn hình.';

  @override
  String get settingScreensaverPostponeOnPersonTitle =>
      'Hoãn trình bảo vệ màn hình khi có người';

  @override
  String get settingScreensaverPostponeOnPersonDescription =>
      'Trì hoãn kích hoạt trình bảo vệ màn hình khi có người đứng trước thiết bị.';

  @override
  String get screensaverDetectionPersonPage => 'Phát hiện người';

  @override
  String get screensaverDetectionPersonHint =>
      'Tắt hoặc hoãn trình bảo vệ màn hình bằng cảm biến người của thiết bị';

  @override
  String get screensaverDetectionOccupancy => 'Chiếm dụng';

  @override
  String get screensaverDetectionStatusUnavailable =>
      'Trạng thái không khả dụng.';

  @override
  String get screensaverDetectionOff => 'Tắt.';

  @override
  String get screensaverDetectionStarting => 'Đang khởi động...';

  @override
  String get screensaverDetectionWaiting =>
      'Đang chờ tín hiệu nhịp tim đầu tiên. Cảm biến báo cáo mỗi 30 giây khi có người trong khung hình.';

  @override
  String screensaverDetectionLastHeartbeat(String ago) {
    return 'Tín hiệu nhịp tim gần nhất $ago.';
  }

  @override
  String screensaverDetectionSecondsAgo(String count) {
    return '$count giây trước';
  }

  @override
  String screensaverDetectionMinutesAgo(String count) {
    return '$count phút trước';
  }

  @override
  String screensaverDetectionHoursAgo(String count) {
    return '$count giờ trước';
  }

  @override
  String get screensaverDetectionDetected => 'Đã phát hiện';

  @override
  String get screensaverDetectionClear => 'Không có người';

  @override
  String get screensaverDetectionPermissions => 'Các quyền hệ thống bắt buộc';

  @override
  String get screensaverDetectionLogAccess => 'Quyền truy cập nhật ký';

  @override
  String get screensaverDetectionChecking => 'Đang kiểm tra...';

  @override
  String get screensaverDetectionReadable =>
      'Có thể đọc cảm biến người của thiết bị.';

  @override
  String get screensaverDetectionRestartRequired =>
      'Đã cấp quyền. Hãy khởi động lại Kiosk Satellite để áp dụng.';

  @override
  String get screensaverDetectionGrantHelp =>
      'Quyền này chỉ có thể cấp qua ADB. Tài liệu Meta Portal có đầy đủ lệnh. Khởi động lại Kiosk Satellite sau đó.';

  @override
  String get screensaverDetectionGrantRemoteHelp =>
      'Quyền này chỉ có thể cấp qua ADB. Bên dưới là lệnh đầy đủ, sẵn sàng để sao chép. Khởi động lại Kiosk Satellite sau đó.';

  @override
  String get screensaverDetectionGranted => 'Đã cấp quyền';

  @override
  String get screensaverDetectionMissing => 'Thiếu';

  @override
  String get screensaverDetectionRestart => 'Khởi động lại';

  @override
  String get screensaverDetectionRestartRemote => 'Khởi động lại trên thiết bị';

  @override
  String get screensaverDetectionLogRestart =>
      'Quyền truy cập nhật ký đã được cấp nhưng sẽ có hiệu lực sau khi Kiosk Satellite khởi động lại.';

  @override
  String get screensaverDetectionLogMissing =>
      'Chưa cấp quyền truy cập nhật ký.';

  @override
  String get settingScreensaverDismissOnProximityTitle =>
      'Tắt khi cảm biến tiệm cận kích hoạt';

  @override
  String get settingScreensaverDismissOnProximityDescription =>
      'Theo dõi cảm biến tiệm cận trong lúc trình bảo vệ màn hình đang bật và đánh thức màn hình khi có vật thể lại gần thiết bị. Thiết bị chỉ có cảm biến dành cho cuộc gọi (\"palm\", \"touch\") sẽ không hoạt động.';

  @override
  String get settingScreensaverDismissOnProximityScreenOffOnlyTitle =>
      'Chỉ khi màn hình tắt';

  @override
  String get settingScreensaverDismissOnProximityScreenOffOnlyDescription =>
      'Giữ trình bảo vệ màn hình hiển thị khi có vật thể lại gần lúc màn hình đang bật. Sau khi màn hình tắt, tính năng phát hiện sẽ đánh thức bảng điều khiển. Thao tác chạm vẫn tắt trình bảo vệ màn hình.';

  @override
  String get settingScreensaverPostponeOnProximityTitle =>
      'Hoãn trình bảo vệ màn hình khi có tiệm cận';

  @override
  String get settingScreensaverPostponeOnProximityDescription =>
      'Trì hoãn kích hoạt trình bảo vệ màn hình khi có vật thể ở gần cảm biến.';

  @override
  String get screensaverDetectionProximityPage => 'Phát hiện tiệm cận';

  @override
  String get screensaverDetectionProximityHint =>
      'Tắt hoặc hoãn trình bảo vệ màn hình bằng cảm biến tiệm cận';

  @override
  String get screensaverDetectionNoProximity =>
      'Không khả dụng trên thiết bị này: thiết bị không có cảm biến tiệm cận.';

  @override
  String get screensaverDetectionSensor => 'Cảm biến';

  @override
  String get screensaverDetectionSensorHelp =>
      'Cảm biến mà thiết bị báo cáo là cảm biến tiệm cận. Cảm biến dành cho cuộc gọi có tên \"palm\" hoặc \"touch\" sẽ không hoạt động.';

  @override
  String get settingScreensaverScheduleEnabledTitle =>
      'Bật trình bảo vệ màn hình theo lịch';

  @override
  String get settingScreensaverScheduleEnabledDescription =>
      'Chuyển sang trình bảo vệ màn hình khác vào các thời điểm đã đặt trong ngày.';

  @override
  String get settingScreensaverScheduleTitle => 'Thời điểm';

  @override
  String get settingScreensaverScheduleDescription =>
      'Mỗi thời điểm sẽ chuyển đổi trình bảo vệ màn hình từ lúc đó trở đi.';

  @override
  String get screensaverScheduleSection => 'Trình bảo vệ màn hình theo lịch';

  @override
  String get screensaverTime => 'Thời gian';

  @override
  String get screensaverAddTime => 'Thêm thời điểm';

  @override
  String get screensaverRemoveTime => 'Xóa thời điểm';

  @override
  String get screensaverNoTimes => 'Chưa có thời điểm nào';

  @override
  String get screensaverTimeHelp =>
      'Trình bảo vệ màn hình áp dụng từ thời điểm đó trở đi.';

  @override
  String get screensaverPickTime => 'Chọn một thời điểm.';

  @override
  String get screensaverDefault => 'Mặc định';

  @override
  String get screensaverOn => 'Bật';

  @override
  String get screensaverOff => 'Tắt';

  @override
  String get screensaverBrightness => 'Độ sáng';

  @override
  String get screensaverBrightnessFollow =>
      'Tuân theo cài đặt Độ sáng trình bảo vệ màn hình.';

  @override
  String get screensaverBrightnessExceptBlack =>
      'Áp dụng cho mọi chế độ ngoại trừ Đen.';

  @override
  String get screensaverScreenOffFollow =>
      'Tuân theo cài đặt Tắt màn hình sau.';

  @override
  String get screensaverScreenOnHours =>
      'Giữ màn hình bật trong khung giờ này.';

  @override
  String get screensaverScreenOffHelp =>
      'Tắt nguồn màn hình sau khi trình bảo vệ màn hình chạy đủ thời gian này. Yêu cầu quyền Quản trị viên thiết bị.';

  @override
  String get screensaverScreenOffNever => 'Không bao giờ tắt màn hình';

  @override
  String get screensaverMotion => 'Tắt khi có chuyển động';

  @override
  String get screensaverFace => 'Tắt khi phát hiện khuôn mặt';

  @override
  String get screensaverProximity => 'Tắt khi cảm biến tiệm cận kích hoạt';

  @override
  String get screensaverPerson => 'Tắt khi phát hiện người';

  @override
  String get screensaverWidgets => 'Tiện ích';

  @override
  String get screensaverGlance => 'Xem nhanh';

  @override
  String get screensaverNowPlaying =>
      'Hiển thị Đang phát bên cạnh trình bảo vệ màn hình';

  @override
  String get screensaverNowPlayingHelp =>
      'Mặc định tuân theo bố cục chung. Bật sử dụng bố cục chia sẻ khi Đang phát được bật. Tắt ẩn Đang phát trong khung giờ này.';

  @override
  String get screensaverCameraRequired =>
      'Yêu cầu camera. Hãy bật camera trong cài đặt Camera trước.';

  @override
  String get screensaverNotAvailable => 'Không khả dụng trên thiết bị này.';

  @override
  String get screensaverSummaryMotionOn => 'Bật chuyển động';

  @override
  String get screensaverSummaryMotionOff => 'Tắt chuyển động';

  @override
  String get screensaverSummaryFaceOn => 'Bật khuôn mặt';

  @override
  String get screensaverSummaryFaceOff => 'Tắt khuôn mặt';

  @override
  String get screensaverSummaryProximityOn => 'Bật tiệm cận';

  @override
  String get screensaverSummaryProximityOff => 'Tắt tiệm cận';

  @override
  String get screensaverSummaryPersonOn => 'Bật phát hiện người';

  @override
  String get screensaverSummaryPersonOff => 'Tắt phát hiện người';

  @override
  String get screensaverSummaryWidgetsOn => 'Bật tiện ích';

  @override
  String get screensaverSummaryWidgetsOff => 'Tắt tiện ích';

  @override
  String get screensaverSummaryGlanceOn => 'Bật Xem nhanh';

  @override
  String get screensaverSummaryGlanceOff => 'Tắt Xem nhanh';

  @override
  String get screensaverSummaryNowPlayingOn => 'Bật Đang phát';

  @override
  String get screensaverSummaryNowPlayingOff => 'Tắt Đang phát';

  @override
  String screensaverBrightnessPercent(String percent) {
    return 'Độ sáng $percent%';
  }

  @override
  String screensaverScreenOffAfter(String minutes) {
    return 'Tắt màn hình sau $minutes phút';
  }

  @override
  String get screensaverWeatherMood => 'Tâm trạng thời tiết';

  @override
  String get screensaverWeatherMoodPage =>
      'Trình bảo vệ màn hình Tâm trạng thời tiết';

  @override
  String get screensaverWeatherMoodSummary =>
      'Thực thể thời tiết, tia chớp, xem trước';

  @override
  String get settingScreensaverWeatherEntityTitle => 'Thực thể thời tiết';

  @override
  String get settingScreensaverWeatherEntityDescription =>
      'Thực thể thời tiết Home Assistant điều khiển cảnh động. Ban ngày, bình minh/hoàng hôn và ban đêm tuân theo sun.sun, dùng giờ địa phương làm dự phòng.';

  @override
  String get settingScreensaverWeatherLightningTitle => 'Tia chớp';

  @override
  String get settingScreensaverWeatherLightningDescription =>
      'Hiển thị tia sét đánh và chớp mây khi có giông bão.';

  @override
  String get screensaverWeatherMoodSelectEntity =>
      'Chọn một thực thể thời tiết trong Cài đặt > Trình bảo vệ màn hình > Tâm trạng thời tiết.';

  @override
  String get screensaverWeatherPreviewGroup => 'Xem trước thời tiết';

  @override
  String get settingScreensaverWeatherPreviewTitle => 'Bật xem trước thời tiết';

  @override
  String get settingScreensaverWeatherPreviewDescription =>
      'Hiển thị cảnh đã chọn thay vì thời tiết trực tiếp. Tắt để theo dõi lại Home Assistant.';

  @override
  String get settingScreensaverWeatherPreviewConditionTitle => 'Loại thời tiết';

  @override
  String get settingScreensaverWeatherPreviewConditionDescription =>
      'Cảnh thời tiết động để xem trước.';

  @override
  String get settingScreensaverWeatherPreviewPeriodTitle =>
      'Thời điểm trong ngày';

  @override
  String get settingScreensaverWeatherPreviewPeriodDescription =>
      'Chọn phiên bản ban ngày, bình minh/hoàng hôn hoặc ban đêm của cảnh.';

  @override
  String get screensaverWeatherPreviewSunny => 'Trời quang';

  @override
  String get screensaverWeatherPreviewPartlycloudy => 'Có mây rải rác';

  @override
  String get screensaverWeatherPreviewCloudy => 'Nhiều mây';

  @override
  String get screensaverWeatherPreviewRainy => 'Mưa';

  @override
  String get screensaverWeatherPreviewPouring => 'Mưa lớn';

  @override
  String get screensaverWeatherPreviewSnowy => 'Tuyết';

  @override
  String get screensaverWeatherPreviewSnowyRainy => 'Mưa tuyết';

  @override
  String get screensaverWeatherPreviewFog => 'Sương mù';

  @override
  String get screensaverWeatherPreviewHail => 'Mưa đá';

  @override
  String get screensaverWeatherPreviewLightning => 'Sấm chớp';

  @override
  String get screensaverWeatherPreviewLightningRainy => 'Mưa giông có sấm chớp';

  @override
  String get screensaverWeatherPreviewWindy => 'Có gió';

  @override
  String get screensaverWeatherPreviewWindyVariant => 'Có gió và mây';

  @override
  String get screensaverWeatherPreviewExceptional => 'Thời tiết đặc biệt';

  @override
  String get screensaverWeatherPreviewDay => 'Ban ngày';

  @override
  String get screensaverWeatherPreviewNight => 'Ban đêm';

  @override
  String get settingScreensaverWeatherClockTitle => 'Bật đồng hồ';

  @override
  String get settingScreensaverWeatherClockDescription =>
      'Hiển thị đồng hồ kỹ thuật số phía trên cảnh thời tiết.';

  @override
  String get screensaverWeatherTextShadowDescription =>
      'Thêm bóng đổ cho văn bản để dễ đọc trên nền cảnh thời tiết.';

  @override
  String get screensaverWeatherBarGroup => 'Thông tin thời tiết';

  @override
  String get settingScreensaverWeatherBarTitle => 'Bật thanh thời tiết';

  @override
  String get settingScreensaverWeatherBarDescription =>
      'Hiển thị thông tin thời tiết trực tiếp dọc theo cạnh dưới màn hình.';

  @override
  String get settingScreensaverWeatherBarScaleTitle => 'Tỷ lệ văn bản';

  @override
  String get settingScreensaverWeatherBarScaleDescription =>
      'Thu phóng thông tin thời tiết từ 50 đến 200 phần trăm.';

  @override
  String get settingScreensaverWeatherBarColorTitle => 'Màu văn bản';

  @override
  String get settingScreensaverWeatherBarColorDescription =>
      'Màu sắc của thông tin thời tiết.';

  @override
  String get settingScreensaverWeatherBarOpacityTitle => 'Độ mờ nền';

  @override
  String get settingScreensaverWeatherBarOpacityDescription =>
      'Làm tối thanh dưới cùng để thông tin thời tiết dễ đọc hơn.';

  @override
  String get settingScreensaverWeatherBarTitlesTitle => 'Hiển thị tiêu đề';

  @override
  String get settingScreensaverWeatherBarTitlesDescription =>
      'Hiển thị tên của từng chỉ số phía trên giá trị. Khi tắt, giá trị sẽ có cùng kích thước với nhiệt độ.';

  @override
  String get screensaverWeatherBarHighLowDescription =>
      'Hiển thị nhiệt độ cao nhất và thấp nhất hôm nay khi thực thể thời tiết có dự báo theo ngày.';

  @override
  String get screensaverWeatherBarHumidityDescription =>
      'Hiển thị độ ẩm khi thực thể thời tiết có báo cáo.';

  @override
  String get screensaverWeatherBarWindDescription =>
      'Hiển thị tốc độ gió khi thực thể thời tiết có báo cáo.';

  @override
  String get screensaverWeatherBarVisibilityDescription =>
      'Hiển thị tầm nhìn khi thực thể thời tiết có báo cáo.';

  @override
  String get settingScreensaverWeatherBlurTitle => 'Làm mờ cảnh';

  @override
  String get settingScreensaverWeatherBlurDescription =>
      'Làm dịu cảnh thời tiết động trong khi vẫn giữ đồng hồ, thanh thời tiết và các tiện ích sắc nét.';

  @override
  String get screensaverWeatherPreviewTwilight => 'Bình minh/Hoàng hôn';

  @override
  String get screensaverWeatherBarFeelsLikeDescription =>
      'Hiển thị nhiệt độ cảm nhận thay cho nhiệt độ thực tế khi khả dụng.';

  @override
  String get settingScreensaverWebsiteUrlTitle => 'URL trang web';

  @override
  String get settingScreensaverWebsiteUrlDescription =>
      'Trang hiển thị toàn màn hình. Trang này phải cho phép nhúng.';

  @override
  String get settingScreensaverWebsiteZoomTitle => 'Mức thu phóng';

  @override
  String get settingScreensaverWebsiteZoomDescription =>
      'Thu phóng toàn bộ khung web của trình bảo vệ màn hình bên ngoài.';

  @override
  String get settingScreensaverWebsiteDoubleTapTitle => 'Chạm hai lần để đóng';

  @override
  String get settingScreensaverWebsiteDoubleTapDescription =>
      'Chạm một lần sẽ tương tác với trang web thay vì đóng.';

  @override
  String get screensaverWebsiteSection => 'Trình bảo vệ màn hình trang web';

  @override
  String get screensaverOverlaySmallClock => 'Đồng hồ nhỏ';

  @override
  String get screensaverOverlayWeather => 'Thời tiết';

  @override
  String get screensaverOverlayBattery => 'Pin';

  @override
  String get screensaverOverlayClockNote =>
      'Ẩn trong chế độ trình bảo vệ màn hình Đồng hồ kỹ thuật số và Luồng camera.';

  @override
  String get screensaverOverlayCameraNote =>
      'Ẩn trong chế độ trình bảo vệ màn hình Luồng camera.';

  @override
  String get screensaverOverlayScale => 'Tỷ lệ';

  @override
  String get screensaverOverlayScaleHelp =>
      'Thu phóng kích thước tiện ích này để phù hợp hơn với màn hình của bạn.';

  @override
  String get screensaverOverlayFont => 'Phông chữ';

  @override
  String get screensaverOverlayCorner => 'Góc';

  @override
  String get screensaverOverlayWidget => 'Tiện ích';

  @override
  String get screensaverOverlayClock24 => 'Đồng hồ 24 giờ';

  @override
  String get screensaverOverlayClock24Help =>
      'Hiển thị định dạng 24 giờ thay vì SA/CH.';

  @override
  String get screensaverOverlayShowDate => 'Hiển thị ngày';

  @override
  String get screensaverOverlayShowDateHelp =>
      'Thêm ngày ngắn gọn bên dưới đồng hồ.';

  @override
  String get screensaverOverlayPercentage => 'Hiển thị phần trăm';

  @override
  String get screensaverOverlayPercentageHelp => 'Mức pin bên cạnh biểu tượng.';

  @override
  String get screensaverOverlayLow => 'Chỉ khi pin yếu';

  @override
  String get screensaverOverlayLowHelp =>
      'Giữ ẩn cho đến khi mức pin giảm xuống còn 20 phần trăm.';

  @override
  String get screensaverOverlayShowName => 'Hiển thị tên';

  @override
  String get screensaverOverlayShowNameHelp => 'Tên bên dưới giá trị.';

  @override
  String get screensaverOverlayShowIcon => 'Hiển thị biểu tượng';

  @override
  String get screensaverOverlayShowIconHelp => 'Biểu tượng bên cạnh giá trị.';

  @override
  String get screensaverOverlayVisibleStates => 'Trạng thái hiển thị';

  @override
  String get screensaverOverlayVisibleStatesHelp =>
      'Chỉ hiển thị tiện ích khi giá trị của nó là một trong các trạng thái này, phân tách bằng dấu phẩy. Để trống để luôn hiển thị.';

  @override
  String get screensaverOverlayFontSystem => 'Hệ thống';

  @override
  String get screensaverOverlayFontSerif => 'Có chân (Serif)';

  @override
  String get screensaverOverlayFontCondensed => 'Chữ hẹp (Condensed)';

  @override
  String get screensaverOverlayFontMonospace => 'Đơn cách (Monospace)';

  @override
  String get screensaverOverlayFontCasual => 'Thông thường (Casual)';

  @override
  String get screensaverOverlayFontCursive => 'Chữ viết tay (Cursive)';

  @override
  String get screensaverOverlayColor => 'Màu sắc';

  @override
  String get screensaverOverlayWeatherEntity => 'Thực thể thời tiết';

  @override
  String get screensaverOverlayWeatherRequired =>
      'Chọn một thực thể thời tiết.';

  @override
  String get screensaverOverlayLocationName => 'Tên địa điểm';

  @override
  String get screensaverOverlayLocationHelp => 'Để trống để ẩn dòng địa điểm.';

  @override
  String get screensaverOverlayLocation => 'Địa điểm';

  @override
  String get screensaverOverlayLocationDetail =>
      'Tên địa điểm phía trên nhiệt độ.';

  @override
  String get screensaverOverlayFeelsLike => 'Cảm giác như';

  @override
  String get screensaverOverlayFeelsLikeHelp =>
      'Hiển thị nhiệt độ cảm nhận trên một dòng có nhãn bên dưới nhiệt độ thực tế.';

  @override
  String get screensaverOverlayFeelsLikeOnly => 'Chỉ nhiệt độ cảm nhận';

  @override
  String get screensaverOverlayFeelsLikeOnlyHelp =>
      'Hiển thị nhiệt độ cảm nhận kèm nhãn Cảm giác như thay cho nhiệt độ thực tế.';

  @override
  String get screensaverOverlayForecast => 'Dự báo';

  @override
  String get screensaverOverlayForecastHelp =>
      'Tình trạng thời tiết kèm biểu tượng tương ứng.';

  @override
  String get screensaverOverlayHighLow => 'Cao nhất và thấp nhất';

  @override
  String get screensaverOverlayHighLowHelp =>
      'Nhiệt độ cao nhất và thấp nhất hôm nay.';

  @override
  String get screensaverOverlayForecastWidget => 'Dự báo thời tiết';

  @override
  String get screensaverOverlayForecastDays => 'Số ngày hiển thị';

  @override
  String get screensaverOverlayForecastToday => 'Bao gồm hôm nay';

  @override
  String get screensaverOverlayForecastTodayHelp =>
      'Bắt đầu danh sách bằng dự báo của hôm nay.';

  @override
  String get screensaverOverlayForecastColored => 'Biểu tượng màu';

  @override
  String get screensaverOverlayForecastColoredHelp =>
      'Hiển thị các biểu tượng thời tiết bằng màu riêng của chúng.';

  @override
  String get screensaverOverlayHumidity => 'Độ ẩm';

  @override
  String get screensaverOverlayWind => 'Tốc độ gió';

  @override
  String get screensaverOverlayVisibility => 'Tầm nhìn';

  @override
  String screensaverWeatherFeelsLikeValue(String temperature) {
    return 'Cảm giác như $temperature';
  }

  @override
  String get settingScreensaverWidgetsEnabledTitle =>
      'Bật tiện ích trình bảo vệ màn hình';

  @override
  String get settingScreensaverWidgetsEnabledDescription =>
      'Các lớp phủ nhỏ ở các góc của trình bảo vệ màn hình.';

  @override
  String get settingScreensaverWidgetsTitle => 'Tiện ích';

  @override
  String get settingScreensaverWidgetsDescription =>
      'Các lớp phủ nhỏ ở các góc của trình bảo vệ màn hình.';

  @override
  String get settingScreensaverWidgetScaleTitle => 'Tỷ lệ tiện ích chung';

  @override
  String get settingScreensaverWidgetScaleDescription =>
      'Thu phóng tất cả tiện ích cùng lúc để phù hợp hơn với kích thước màn hình của bạn. Mỗi tiện ích vẫn giữ tỷ lệ tương đối so với các tiện ích khác.';

  @override
  String get settingScreensaverWidgetFontTitle => 'Phông chữ chung';

  @override
  String get settingScreensaverWidgetFontDescription =>
      'Kiểu chữ dùng để vẽ mọi tiện ích. Mỗi tiện ích có thể chọn phông chữ riêng.';

  @override
  String get settingScreensaverWidgetFontWeightTitle =>
      'Độ đậm phông chữ chung';

  @override
  String get settingScreensaverWidgetFontWeightDescription =>
      'Độ đậm của văn bản trên mọi tiện ích. Mặc định là độ đậm riêng của từng dòng. Mỗi tiện ích có thể chọn độ đậm riêng.';

  @override
  String get settingScreensaverWidgetTextShadowTitle => 'Đổ bóng chữ';

  @override
  String get settingScreensaverWidgetTextShadowDescription =>
      'Thêm bóng đổ cho văn bản tiện ích để dễ đọc trên ảnh.';

  @override
  String get settingScreensaverVignetteStrengthTitle =>
      'Độ tối viền (Vignette)';

  @override
  String get settingScreensaverVignetteStrengthDescription =>
      'Độ tối của vùng phủ mờ phía sau các tiện ích để dễ đọc trên ảnh sáng. Nhập 0 để tắt.';

  @override
  String get screensaverOverlayWidgetsEmpty => 'Chưa có tiện ích nào';

  @override
  String get screensaverOverlayShow => 'Hiển thị tiện ích này';

  @override
  String get screensaverOverlayRemove => 'Xóa tiện ích';

  @override
  String get screensaverOverlayAdd => 'Thêm tiện ích';

  @override
  String get screensaverOverlayAddHelp =>
      'Đồng hồ nhỏ, thời tiết, pin hoặc một thực thể ở góc màn hình.';

  @override
  String get screensaverOverlayWidgetsHint =>
      'Các lớp phủ ở góc và tỷ lệ của chúng';

  @override
  String get settingsSearchHint => 'Tìm kiếm cài đặt';

  @override
  String get settingsSearchClear => 'Làm trống tìm kiếm';

  @override
  String get settingsSearchResults => 'Kết quả tìm kiếm';

  @override
  String settingsSearchEmpty(String query) {
    return 'Không có cài đặt nào khớp với \"$query\".';
  }

  @override
  String get searchInstallApk =>
      'Tải lên tập tin APK của Kiosk Satellite thông qua quản trị từ xa và cài đặt.';

  @override
  String get searchPermissionsHelp =>
      'Mọi quyền Android mà ứng dụng có thể sử dụng kèm trạng thái: micrô, camera, thông báo, pin không hạn chế, hiển thị trên các ứng dụng khác, sửa đổi cài đặt hệ thống, bảo vệ giao diện hệ thống, quản trị viên thiết bị, truy cập tất cả tập tin, quyền truy cập mức sử dụng và vị trí.';

  @override
  String get searchServiceStatus => 'Trạng thái dịch vụ';

  @override
  String get searchServiceHelp =>
      'Dịch vụ Kiosk Satellite có đang chạy hay không và đang duy trì hoạt động cho những tính năng nào.';

  @override
  String get searchServicePermissions =>
      'Các quyền mà Dịch vụ Kiosk Satellite cần.';

  @override
  String get searchIntercomKiosks =>
      'Các kiosk đã biết và khả năng nhận cuộc gọi của từng thiết bị.';

  @override
  String get searchHaValidate =>
      'Kiểm tra URL và mã thông báo với Home Assistant của bạn.';

  @override
  String get searchHaProxy =>
      'Cung cấp Home Assistant dùng http thuần túy thông qua một proxy bảo mật bên trong ứng dụng.';

  @override
  String get searchHaDashboard =>
      'Chọn bảng điều khiển và chế độ xem mà kiosk hiển thị.';

  @override
  String get searchKioskPermissions =>
      'Các quyền mà lớp bảo vệ kiosk và khóa chặt dựa vào.';

  @override
  String get searchHomeStatus => 'Trạng thái màn hình chính';

  @override
  String get searchHomeHelp =>
      'Kiosk Satellite có đang là màn hình chính của thiết bị hay không và nơi hoàn tất thiết lập làm mặc định.';

  @override
  String get searchMasterVolume =>
      'Âm lượng thiết bị làm chuẩn để điều chỉnh tỷ lệ âm lượng đa phương tiện và trợ lý.';

  @override
  String get searchSmallClock =>
      'Tiện ích đồng hồ ở một góc của trình bảo vệ màn hình.';

  @override
  String get searchBattery =>
      'Tiện ích pin ở một góc của trình bảo vệ màn hình: mức pin của chính thiết bị này.';

  @override
  String get searchWeatherForecast =>
      'Tiện ích dự báo ở một góc của trình bảo vệ màn hình: những ngày tới kèm nhiệt độ cao nhất và thấp nhất.';

  @override
  String get searchPersonPermission =>
      'Quyền truy cập nhật ký mà cảm biến người của thiết bị cần.';

  @override
  String get searchSonosSpeakers =>
      'Các loa Sonos mà thiết bị này biết, tìm kiếm trên mạng và trường nhập địa chỉ.';

  @override
  String get voiceAppearanceHint =>
      'Giao diện trang trí lớp phủ, chủ đề, thanh hoạt động, kích thước chữ';

  @override
  String get voiceSkin => 'Giao diện trang trí';

  @override
  String get voiceSkinHelp => 'Giao diện của lớp phủ trợ lý giọng nói.';

  @override
  String get voiceSkin1 => 'Giao diện trang trí Trợ lý 1';

  @override
  String get voiceSkin1Help => 'Giao diện của lớp phủ khi Trợ lý 1 trả lời.';

  @override
  String get voiceSkin2 => 'Giao diện trang trí Trợ lý 2';

  @override
  String get voiceSkin2Help => 'Giao diện của lớp phủ khi Trợ lý 2 trả lời.';

  @override
  String get voiceTheme => 'Chế độ chủ đề';

  @override
  String get voiceThemeHelp => 'Hiển thị lớp phủ theo giao diện sáng hoặc tối.';

  @override
  String get voiceReactive => 'Thanh hoạt động phản hồi âm thanh';

  @override
  String get voiceReactiveHelp =>
      'Thanh hoạt động phản ứng theo âm thanh. KHÔNG KHUYẾN NGHỊ cho các thiết bị cấu hình yếu như Echo Show.';

  @override
  String get voiceRate => 'Tốc độ cập nhật thanh phản hồi';

  @override
  String get voiceRateHelp =>
      'Tần suất vẽ lại thanh hoạt động. Mức cao hơn sẽ mượt hơn nhưng tốn nhiều CPU hơn.';

  @override
  String get voiceScaleHelp => 'Kích thước văn bản của lớp phủ.';

  @override
  String get voiceUpdateIntegration =>
      'Cập nhật tích hợp Voice Satellite trong Home Assistant để điều khiển các cài đặt này từ kiosk.';

  @override
  String get voiceDashboardRequired =>
      'Khả dụng khi kiosk đang hiển thị bảng điều khiển Home Assistant của bạn.';

  @override
  String get voiceSkinUnavailablePlugin =>
      'Giao diện trang trí plugin không khả dụng';

  @override
  String get voiceSkinDefault => 'Mặc định của giao diện';

  @override
  String get voiceBackground => 'Nền';

  @override
  String get voiceBackgroundHelp =>
      'Mức độ hiển thị xuyên thấu của bảng điều khiển.';

  @override
  String get voicePreview => 'Xem trước';

  @override
  String get voicePreviewHelp =>
      'Hiển thị lớp phủ trên màn hình này trong năm giây.';

  @override
  String get voicePreviewRemoteHelp =>
      'Hiển thị lớp phủ trên màn hình kiosk trong năm giây.';

  @override
  String get settingVoiceThemeTitle => 'Chủ đề';

  @override
  String get settingVoiceThemeDescription =>
      'Tự động tuân theo chủ đề của Home Assistant.';

  @override
  String get settingVoiceBackgroundDescription =>
      'Mức độ hiển thị xuyên thấu của bảng điều khiển. Mặc định của giao diện ở mức -1.';

  @override
  String get settingVoiceTextScaleTitle => 'Kích thước chữ';

  @override
  String get settingVoiceReactiveBarTitle =>
      'Thanh hoạt động phản hồi âm thanh';

  @override
  String get settingVoiceReactiveBarDescription =>
      'Thanh này chuyển động theo giọng nói của bạn và câu trả lời.';

  @override
  String get voicePreviewCommand => 'Thời tiết thế nào?';

  @override
  String get voicePreviewAnswer => 'Hiện tại trời nắng và 22°C, có gió nhẹ.';

  @override
  String get settingVoiceOverlayModeTitle => 'Chế độ lớp phủ';

  @override
  String get settingVoiceOverlayModeDescription =>
      'Thu gọn hiển thị một bong bóng nhỏ phía trên bảng điều khiển. Chế độ này không hiển thị kết quả phong phú như hình ảnh, thời tiết hoặc video.';

  @override
  String get voiceOverlayFullScreen => 'Toàn màn hình';

  @override
  String get voiceOverlayDocked => 'Thu gọn';

  @override
  String get voiceListeningEllipsis => 'Đang lắng nghe…';

  @override
  String get voiceSkinVoiceOnly => 'Chỉ giọng nói';

  @override
  String get voiceAssistant1 => 'Trợ lý 1';

  @override
  String get voiceAssistant1Help => 'Phản hồi từ đánh thức 1.';

  @override
  String get voiceAssistant2 => 'Trợ lý 2';

  @override
  String get voiceAssistant2Help => 'Phản hồi từ đánh thức 2.';

  @override
  String get voicePipelines => 'Quy trình xử lý';

  @override
  String get voicePreferred => 'Ưu tiên';

  @override
  String get voiceNone => 'Không có';

  @override
  String get voiceThisKiosk => 'Kiosk này';

  @override
  String get voiceSelectFailed => 'Không thể thay đổi trong Home Assistant.';

  @override
  String get settingVoiceSeamlessWakeTitle => 'Nói ngay sau từ đánh thức';

  @override
  String get settingVoiceSeamlessWakeAssistDescription =>
      'Bỏ qua âm báo đánh thức và giữ lại câu nói của bạn ngay sau từ đánh thức. Chỉ dành cho quy trình Assist, không dùng cho hội thoại thời gian thực.';

  @override
  String get settingVoiceFollowupDelayTitle => 'Độ trễ hỏi tiếp';

  @override
  String get settingVoiceFollowupDelayDescription =>
      'Khoảng dừng trước khi lắng nghe câu trả lời cho một câu hỏi.';

  @override
  String get settingVoiceFollowupChimeTitle => 'Phát chuông trước khi hỏi tiếp';

  @override
  String get settingVoiceFollowupChimeDescription =>
      'Phát âm báo đánh thức khi bắt đầu lắng nghe lại.';

  @override
  String get settingVoiceTtsOutputTitle => 'Phát âm thanh trên';

  @override
  String get settingVoiceTtsOutputDescription =>
      'Âm báo, câu trả lời, thông báo và cảnh báo bộ hẹn giờ sẽ phát trên loa này.';

  @override
  String get settingVoiceTtsOutputModeTitle => 'Phát dưới dạng';

  @override
  String get settingVoiceTtsOutputModeDescription =>
      'Thông báo cho phép loa tạm dừng nhạc và tiếp tục phát lại sau đó. Phát bình thường sẽ bắt đầu phát lại nhạc sau khi kết thúc, dành cho các loa bỏ qua thông báo.';

  @override
  String get settingVoiceTtsOutputVolumeTitle => 'Âm lượng thông báo';

  @override
  String get settingVoiceTtsOutputVolumeDescription =>
      'Loa Sonos và Music Assistant phát âm thanh ở mức âm lượng này rồi trở về âm lượng của chúng. Đặt 0 để giữ âm lượng của loa.';

  @override
  String get voiceOptionAnnouncement => 'Thông báo';

  @override
  String get voiceOptionNormalPlayback => 'Phát bình thường';

  @override
  String get voiceChimesPage => 'Âm báo';

  @override
  String get voiceChimesPreview => 'Nghe thử trên kiosk';

  @override
  String get voiceChimesPreviewFailed => 'Không thể phát âm thanh.';

  @override
  String get voiceChimesHelp =>
      'Chọn âm thanh cho kiosk này. Tải lên tập tin tùy chỉnh tại đây. Âm thanh lưu trong Home Assistant không được dùng làm âm báo cục bộ.';

  @override
  String get voiceChimeWakeTitle => 'Âm thanh đánh thức';

  @override
  String get voiceChimeWakeDescription =>
      'Phát khi Voice Satellite bắt đầu lắng nghe.';

  @override
  String get voiceChimeDoneTitle => 'Âm thanh hoàn tất';

  @override
  String get voiceChimeDoneDescription =>
      'Phát khi một tương tác giọng nói kết thúc.';

  @override
  String get voiceChimeErrorTitle => 'Âm thanh lỗi';

  @override
  String get voiceChimeErrorDescription =>
      'Phát khi một tương tác giọng nói thất bại.';

  @override
  String get voiceChimeTimerTitle => 'Âm thanh bộ hẹn giờ';

  @override
  String get voiceChimeTimerDescription =>
      'Lặp lại khi bộ hẹn giờ kết thúc cho đến khi bạn tắt.';

  @override
  String get voiceChimeAnnounceTitle => 'Âm thanh thông báo';

  @override
  String get voiceChimeAnnounceDescription =>
      'Phát trước thông báo của Voice Satellite trừ khi thông báo đó có âm thanh riêng.';

  @override
  String get settingVoiceWakeSoundTitle => 'Phát âm báo';

  @override
  String get settingVoiceWakeSoundDescription =>
      'Các âm thanh đánh thức, hoàn tất và lỗi.';

  @override
  String get voiceChimeWakeVolumeTitle => 'Âm lượng âm thanh đánh thức';

  @override
  String get voiceChimeDoneVolumeTitle => 'Âm lượng âm thanh hoàn tất';

  @override
  String get voiceChimeErrorVolumeTitle => 'Âm lượng âm thanh lỗi';

  @override
  String get voiceChimeTimerVolumeTitle => 'Âm lượng âm thanh bộ hẹn giờ';

  @override
  String get voiceChimeAnnounceVolumeTitle => 'Âm lượng âm thanh thông báo';

  @override
  String get voiceChimeVolumeDescription =>
      'Một phần tỷ lệ của âm lượng trợ lý.';

  @override
  String get voiceChimesSoundsHint =>
      'Âm thanh đánh thức, hoàn tất, lỗi và thông báo';

  @override
  String get voiceCompanionScreens => 'Màn hình phụ trợ';

  @override
  String get voiceCompanionScreensHint =>
      'Hiển thị phiên thoại trên các kiosk khác hoặc hiển thị phiên thoại của kiosk khác tại đây';

  @override
  String get voiceCompanionPairedScreens => 'Màn hình phụ trợ đã ghép đôi';

  @override
  String get voiceCompanionRemoved => 'Đã xóa';

  @override
  String get voiceCompanionNotConnected => 'Chưa kết nối';

  @override
  String get voiceCompanionInvitation => 'Lời mời';

  @override
  String get voiceCompanionInvitationRow =>
      'Lời mời hiển thị các phiên thoại của thiết bị đó trên màn hình này.';

  @override
  String get voiceCompanionDecline => 'Từ chối';

  @override
  String get voiceCompanionAccept => 'Chấp nhận';

  @override
  String get voiceCompanionShows => 'Kiosk đã ghép đôi';

  @override
  String get voiceCompanionRefused =>
      'Kiosk đó không còn màn hình này trong danh sách của nó.';

  @override
  String get voiceCompanionShowsHere =>
      'Các phiên Voice Satellite của thiết bị đó được hiển thị trên màn hình này.';

  @override
  String get voiceCompanionWaiting =>
      'Đang chờ lời mời. Trên kiosk mà màn hình này sẽ hiển thị phiên thoại, hãy mở Voice Satellite, Màn hình phụ trợ và thêm thiết bị này.';

  @override
  String get voiceCompanionStopTitle => 'Ngừng hiển thị kiosk này?';

  @override
  String get voiceCompanionStopMessage =>
      'Các phiên thoại của thiết bị đó sẽ không còn hiển thị tại đây. Thiết bị đó có thể mời lại màn hình này.';

  @override
  String get voiceCompanionRemove => 'Xóa';

  @override
  String get voiceCompanionAdd => 'Thêm màn hình phụ trợ';

  @override
  String get voiceCompanionAddHelp =>
      'Màn hình phụ trợ hiển thị các phiên Voice Satellite của kiosk này. Hãy bật chế độ màn hình phụ trợ trên kiosk đó trước.';

  @override
  String get voiceCompanionPending => 'Đang chờ xác nhận';

  @override
  String get voiceCompanionDeclined => 'Đã từ chối lời mời';

  @override
  String get voiceCompanionLeft => 'Đã ngừng hiển thị kiosk này';

  @override
  String get voiceCompanionShowsThis =>
      'Hiển thị các phiên Voice Satellite của thiết bị này.';

  @override
  String get voiceCompanionRemoveMessage =>
      'Các phiên thoại của kiosk này sẽ không còn hiển thị trên màn hình đó.';

  @override
  String get voiceCompanionUnsupported =>
      'Cần phiên bản Kiosk Satellite mới hơn';

  @override
  String get voiceCompanionModeOffThere =>
      'Chế độ màn hình phụ trợ đang tắt ở thiết bị đó';

  @override
  String get voiceCompanionShowsAnother => 'Đang hiển thị kiosk khác';

  @override
  String get voiceCompanionNoKiosks =>
      'Không tìm thấy kiosk nào khác trên mạng này.';

  @override
  String get voiceCompanionInviteTitle => 'Lời mời làm màn hình phụ trợ';

  @override
  String get voiceCompanionInviteMessage =>
      'Từ giờ trở đi, các phiên thoại của thiết bị đó sẽ hiển thị trên màn hình này. Bạn có thể dừng bất cứ lúc nào trong Cài đặt, Voice Satellite, Màn hình phụ trợ.';

  @override
  String get voiceCompanionStatusWaiting =>
      'Màn hình phụ trợ. Đang chờ lời mời.';

  @override
  String get voiceCompanionNotPaired => 'Chưa ghép đôi';

  @override
  String get voiceCompanionScreen => 'Màn hình phụ trợ';

  @override
  String get voiceCompanionErrorVoiceOff =>
      'Voice Satellite đang tắt trên kiosk này';

  @override
  String get voiceCompanionErrorOffline => 'Kiosk đó không trực tuyến';

  @override
  String get voiceCompanionErrorListed => 'Kiosk đó đã có trong danh sách';

  @override
  String get voiceCompanionErrorNoAnswer => 'Kiosk đó không phản hồi';

  @override
  String get voiceCompanionErrorRefused => 'Kiosk đó đã từ chối lời mời';

  @override
  String get voiceCompanionErrorNoScreen => 'Không có màn hình phụ trợ như vậy';

  @override
  String get voiceCompanionErrorNoInvite => 'Không có lời mời nào đang chờ';

  @override
  String get voiceCompanionErrorNotCompanion =>
      'Không phải là màn hình phụ trợ';

  @override
  String get settingVoiceCompanionModeTitle => 'Bật chế độ màn hình phụ trợ';

  @override
  String get settingVoiceCompanionModeDescription =>
      'Hiển thị các phiên Voice Satellite của một kiosk khác trên màn hình này thay vì chạy Voice Satellite tại đây.';

  @override
  String voiceCompanionShowsSessionsOf(String name) {
    return 'Hiển thị các phiên thoại của $name.';
  }

  @override
  String get settingVoiceShowCommandTitle => 'Hiển thị câu nói của bạn';

  @override
  String get settingVoiceShowCommandDescription =>
      'Câu lệnh của bạn nằm phía trên câu trả lời.';

  @override
  String get settingVoiceShowAnswerTitle => 'Hiển thị câu trả lời';

  @override
  String get settingVoiceShowAnswerDescription =>
      'Câu trả lời hiển thị khi được đọc.';

  @override
  String get settingVoiceShowToolsTitle => 'Hiển thị việc sử dụng công cụ';

  @override
  String get settingVoiceShowToolsDescription =>
      'Một dòng cho mỗi hành động mà trợ lý thực hiện.';

  @override
  String get settingVoiceHideSentimentTagsTitle => 'Ẩn thẻ cảm xúc';

  @override
  String get settingVoiceHideSentimentTagsDescription =>
      'Loại bỏ các thẻ như [happy] mà một số trợ lý thêm vào.';

  @override
  String get settingVoiceAnswerLingerTitle => 'Giữ câu trả lời trên màn hình';

  @override
  String get settingVoiceAnswerLingerDescription =>
      'Sau khi câu trả lời được đọc xong.';

  @override
  String get settingVoiceResultsLingerTitle => 'Giữ kết quả trên màn hình';

  @override
  String get settingVoiceResultsLingerDescription =>
      'Hình ảnh, thời tiết và các kết quả khác. Đặt 0 để giữ cho đến khi bạn đóng.';

  @override
  String get settingVoiceAnnouncementLingerTitle =>
      'Thời gian hiển thị thông báo';

  @override
  String get settingVoiceAnnouncementLingerDescription =>
      'Sau khi thông báo được đọc xong.';

  @override
  String get voiceEngine => 'Bộ máy';

  @override
  String get voiceEngineHelp => 'Khởi động hoặc dừng bộ máy Voice Satellite.';

  @override
  String get voiceAssigned => 'Satellite được gán';

  @override
  String get voiceAssignedHelp =>
      'Thực thể assist_satellite mà kiosk này tự nhận diện trong Home Assistant. Thay đổi sẽ tải lại bảng điều khiển.';

  @override
  String get voiceAssignedSearch =>
      'Thực thể assist_satellite mà kiosk này tự nhận diện trong Home Assistant.';

  @override
  String get voiceNoneAssigned => 'Chưa gán';

  @override
  String get voiceAutoStart => 'Tự động khởi chạy';

  @override
  String get voiceAutoStartHelp =>
      'Tự động khởi chạy Voice Satellite khi tải bảng điều khiển.';

  @override
  String get voiceMuteHelp => 'Ngừng lắng nghe từ đánh thức.';

  @override
  String get voicePipeline1 => 'Quy trình Assist 1';

  @override
  String get voicePipeline1Help =>
      'Quy trình Assist dùng để xử lý các lệnh thoại.';

  @override
  String get voicePipeline2 => 'Quy trình Assist 2';

  @override
  String get voicePipeline2Help =>
      'Quy trình được sử dụng khi từ đánh thức thứ hai kích hoạt.';

  @override
  String get voiceVad => 'Phát hiện nói xong';

  @override
  String get voiceVadHelp => 'Khoảng dừng bao lâu thì kết thúc một lệnh thoại.';

  @override
  String get voiceMutedWarning => 'Tắt cảnh báo tắt tiếng micrô';

  @override
  String get voiceMutedWarningHelp =>
      'Ẩn cảnh báo tắt tiếng micrô khi khởi động và bất cứ khi nào micrô của satellite bị tắt tiếng.';

  @override
  String get voiceDebug => 'Ghi nhật ký gỡ lỗi';

  @override
  String get voiceDebugHelp =>
      'Hiển thị thông tin gỡ lỗi Voice Satellite trong bảng điều khiển trình duyệt.';

  @override
  String get voiceVersion => 'Phiên bản Voice Satellite';

  @override
  String get voiceVersionHelp =>
      'Phiên bản tích hợp được cài đặt trong Home Assistant.';

  @override
  String get voiceVadDefault => 'Mặc định';

  @override
  String get voiceVadRelaxed => 'Thoải mái';

  @override
  String get voiceVadAggressive => 'Nhạy cao';

  @override
  String get voiceGeneral => 'Chung';

  @override
  String get voiceStart => 'Khởi chạy';

  @override
  String get voiceNotavailable => 'Không khả dụng';

  @override
  String get voiceDisabled => 'Đã tắt';

  @override
  String get settingWakeWordBackgroundTitle =>
      'Tiếp tục lắng nghe ở chế độ nền';

  @override
  String get settingWakeWordBackgroundDescription =>
      'Tiếp tục nghe từ đánh thức khi ứng dụng khác đang ở phía trước và quay lại ứng dụng này khi phát hiện. Cần có thông báo cố định và quyền hiển thị trên các ứng dụng khác.';

  @override
  String get settingWakeWordReturnToBackgroundTitle =>
      'Quay lại ứng dụng trước đó';

  @override
  String get settingWakeWordReturnToBackgroundDescription =>
      'Quay lại ứng dụng trước đó hoặc màn hình chính sau khi tương tác giọng nói đưa Kiosk Satellite lên phía trước và kết thúc.';

  @override
  String get voiceAssistant => 'Trợ lý';

  @override
  String get voiceConversation => 'Hội thoại';

  @override
  String get voiceTimers => 'Bộ hẹn giờ';

  @override
  String get voiceAssistantHint => 'Quy trình xử lý, hỏi tiếp';

  @override
  String get voiceConversationHint =>
      'Nội dung lớp phủ hiển thị và thời gian duy trì';

  @override
  String get voiceSectionFollowUp => 'Hỏi tiếp';

  @override
  String get voiceSectionLinger => 'Thời gian duy trì';

  @override
  String get voiceSectionOnScreen => 'Trên màn hình';

  @override
  String get voiceSectionPills => 'Thẻ nổi';

  @override
  String get voiceSectionSpeaker => 'Loa';

  @override
  String get voiceSectionRecognition => 'Recognition';

  @override
  String get voiceSectionTrimming => 'Trimming';

  @override
  String get voiceSectionWakeWordVerifier => 'Wake Word Verifier';

  @override
  String get voiceSectionWakeWordAligner => 'Wake Word Aligner';

  @override
  String get voiceSectionIsolation => 'Isolation';

  @override
  String get voiceSectionWakeCommand => 'Từ đánh thức và lệnh';

  @override
  String get voiceSectionTimerEnds => 'Khi bộ hẹn giờ kết thúc';

  @override
  String get voiceSectionSharedTimers => 'Bộ hẹn giờ dùng chung';

  @override
  String get voiceStatusEsphomeOff => 'Máy chủ ESPHome đang tắt.';

  @override
  String get voiceStatusNotAdded =>
      'Kiosk này chưa được thêm vào Home Assistant.';

  @override
  String get voiceStatusMuted => 'Micrô đang tắt tiếng.';

  @override
  String get voiceStatusNotListening => 'Từ đánh thức không lắng nghe.';

  @override
  String get voiceStatusListening => 'Đang lắng nghe từ đánh thức.';

  @override
  String get voiceWordNotAdded => 'Chưa thêm';

  @override
  String get voiceWordMuted => 'Đã tắt tiếng';

  @override
  String get voiceWordBusy => 'Đang bận';

  @override
  String get voiceWordListening => 'Đang lắng nghe';

  @override
  String get voiceWordNotListening => 'Không lắng nghe';

  @override
  String get voiceWordAdded => 'Đã thêm';

  @override
  String get voiceHaAddAgainHint =>
      'Thêm kiosk này trong Cài đặt, Thiết bị & dịch vụ trong Home Assistant, nơi thiết bị hiển thị ở mục đã phát hiện. Nếu Home Assistant đã từng thêm thiết bị trước đó, hệ thống sẽ yêu cầu Khóa mã hóa mới từ trang ESPHome.';

  @override
  String get voiceHaEsphomeOff =>
      'Bật máy chủ ESPHome để Home Assistant có thể thêm kiosk này làm satellite.';

  @override
  String get voiceWordReloadNeeded => 'Cần tải lại';

  @override
  String get voiceHaSelectsReloadHint =>
      'Home Assistant chưa tải các lựa chọn Trợ lý và Từ đánh thức. Hãy tải lại mục ESPHome của kiosk này trong Cài đặt, Thiết bị & dịch vụ. Khởi động lại Home Assistant cũng có tác dụng.';

  @override
  String get voiceTurnOn => 'Bật';

  @override
  String get voiceRollbackTitle => 'Chạy lại từ bảng điều khiển';

  @override
  String get voiceRollbackDescription =>
      'Quay lại tích hợp Voice Satellite. Mọi cài đặt tại đây đều không bị mất.';

  @override
  String get voiceRollbackConfirm => 'Chạy lại từ bảng điều khiển?';

  @override
  String get voiceRollbackBody =>
      'Bảng điều khiển sẽ chạy lại Voice Satellite thông qua tích hợp với các cài đặt trước đó. Những gì bạn đặt tại đây vẫn được giữ lại cho lần sau.';

  @override
  String get voiceRollbackSwitch => 'Chuyển lại';

  @override
  String get voiceMigrateNotice =>
      'Voice Satellite hiện đang được cài đặt dưới dạng tích hợp trong Home Assistant. Hãy chuyển đổi sang trải nghiệm gốc bên trong Kiosk Satellite.';

  @override
  String get voiceMigrate => 'Chuyển đổi';

  @override
  String get settingVoiceEnabledTitle => 'Bật Voice Satellite';

  @override
  String get settingVoiceEnabledDescription =>
      'Biến kiosk này thành trợ lý giọng nói cho Home Assistant thông qua máy chủ ESPHome.';

  @override
  String get settingVoiceMuteTitle => 'Tắt tiếng micrô';

  @override
  String get settingVoiceMuteDescription => 'Ngừng lắng nghe từ đánh thức.';

  @override
  String get voiceMigrationTitle => 'Chuyển đổi Voice Satellite';

  @override
  String get voiceMigrationPick =>
      'Chọn satellite của tích hợp Voice Satellite mà kiosk này sẽ tiếp quản. Các cài đặt của nó sẽ được chuyển sang kiosk này.';

  @override
  String get voiceMigrationNoSatellites =>
      'Tích hợp Voice Satellite không có satellite nào.';

  @override
  String get voiceMigrationIntro =>
      'Kiosk này sẽ trực tiếp trở thành voice satellite. Sau bước này sẽ không cần tích hợp Voice Satellite nữa.';

  @override
  String get voiceMigrationCheckAgain => 'Kiểm tra lại';

  @override
  String get voiceCheckHaBad =>
      'Chưa kết nối. Hãy kiểm tra Thiết lập Home Assistant.';

  @override
  String get voiceCheckEsphome => 'Kiosk này trong Home Assistant';

  @override
  String get voiceCheckEsphomeOk => 'Đã thêm qua ESPHome.';

  @override
  String get voiceCheckEsphomeBad =>
      'Chưa được thêm. Home Assistant liệt kê kiosk này ở mục đã phát hiện trong Cài đặt, Thiết bị & dịch vụ. Hãy thêm tại đó rồi quay lại.';

  @override
  String get voiceCheckEsphomeOff =>
      'Máy chủ ESPHome đang tắt. Hãy bật lên rồi thêm kiosk này trong Home Assistant.';

  @override
  String get voiceCheckAdmin => 'Mã thông báo quản trị viên';

  @override
  String get voiceCheckAdminOk =>
      'Việc sử dụng công cụ và kết quả sẽ hiển thị.';

  @override
  String get voiceCheckAdminBad =>
      'Mã thông báo này thuộc người dùng thông thường. Voice Satellite vẫn hoạt động, nhưng việc sử dụng công cụ và kết quả sẽ không hiển thị.';

  @override
  String get voiceCheckAdminUnknown =>
      'Không thể kiểm tra mã thông báo. Việc sử dụng công cụ và kết quả cần mã thông báo của quản trị viên.';

  @override
  String get voiceCheckMicOk => 'Đã cho phép.';

  @override
  String get voiceCheckMicBad =>
      'Chưa cho phép. Hãy cấp quyền trong mục Các quyền hệ thống bắt buộc.';

  @override
  String get voiceTurnOnEsphome => 'Bật ESPHome';

  @override
  String get voiceMigrationPlan => 'Cài đặt cần chuyển sang';

  @override
  String get voiceGroupVoice => 'Giọng nói';

  @override
  String get voiceMigrationNotCarried =>
      'Không chuyển sang: CSS tùy chỉnh, xử lý micrô trên trình duyệt và độ dài bộ nhớ hội thoại. Các mô hình microWakeWord tùy chỉnh hoạt động từ thư mục config/custom_wake_words trong Home Assistant.';

  @override
  String get voiceMigrationAutomations => 'Tự động hóa và tập lệnh';

  @override
  String get voiceMigrationNoAutomations =>
      'Không có thành phần nào trong Home Assistant trỏ tới satellite cũ.';

  @override
  String get voiceKindAutomation => 'Tự động hóa';

  @override
  String get voiceKindScript => 'Tập lệnh';

  @override
  String get voiceMigrationReady => 'Sẵn sàng chuyển đổi';

  @override
  String get voiceMigrationReady1 =>
      'Kiosk này sẽ trực tiếp lắng nghe, trả lời và vẽ lớp phủ.';

  @override
  String get voiceMigrationReadyOnboarding =>
      'Trợ lý và từ đánh thức của thiết bị sẽ được thiết lập sau khi Home Assistant thêm kiosk này.';

  @override
  String get voiceMigrationReady2 =>
      'Bảng điều khiển sẽ ngừng chạy Voice Satellite trên kiosk này.';

  @override
  String get voiceMigrationReady3 =>
      'Satellite cũ vẫn giữ nguyên trong Home Assistant nhưng không còn sử dụng.';

  @override
  String get voiceMigrationSwitch => 'Chuyển đổi ngay';

  @override
  String get voiceMigrationSwitching => 'Đang chuyển đổi…';

  @override
  String get voiceMigrationDone => 'Voice Satellite hiện đang chạy tại đây';

  @override
  String get voiceCouldNotSwitch => 'Không thể chuyển đổi';

  @override
  String get voiceMigrationDoneOnboarding =>
      'Hoàn tất thiết lập, sau đó thêm kiosk này trong Home Assistant. Khi không còn thiết bị nào sử dụng tích hợp Voice Satellite, hãy gỡ cài đặt nó khỏi HACS.';

  @override
  String get voiceMigrationDoneHelp =>
      'Hãy nói từ đánh thức để dùng thử. Khi không còn thiết bị nào sử dụng tích hợp Voice Satellite, hãy gỡ cài đặt nó khỏi HACS.';

  @override
  String get voiceMigrationRolledBack =>
      'Voice Satellite đã chạy lại từ bảng điều khiển.';

  @override
  String get voiceDone => 'Xong';

  @override
  String get voiceTryAgain => 'Thử lại';

  @override
  String get voiceStepSave => 'Lưu cài đặt';

  @override
  String get voiceStepStop => 'Dừng bộ máy bảng điều khiển';

  @override
  String get voiceStepStart => 'Bắt đầu lắng nghe tại đây';

  @override
  String get voiceStepTurnOn => 'Bật Voice Satellite trên kiosk này';

  @override
  String get voiceStepEntities =>
      'Đặt các thực thể của kiosk trong Home Assistant';

  @override
  String get voiceStepCheck => 'Kiểm tra satellite trong Home Assistant';

  @override
  String voiceMigrationStep(String n, String total) {
    return 'Bước $n / $total';
  }

  @override
  String voiceMigrationStillPoint(String satellite) {
    return 'Các mục này vẫn đang trỏ tới $satellite. Hãy sửa chúng trong Home Assistant để dùng satellite của kiosk này. Trình hướng dẫn không tự thay đổi chúng.';
  }

  @override
  String get voiceMigrationNotUp => 'Satellite không khởi động kịp thời.';

  @override
  String get voiceMigrationNotReported =>
      'Home Assistant không báo cáo satellite.';

  @override
  String get voiceMigrationBusy => 'Một quá trình chuyển đổi đang chạy.';

  @override
  String get voiceMicHeld =>
      'Tính năng nhận diện từ đánh thức có thể nghe thấy bạn.';

  @override
  String get voiceMicBlocked =>
      'Đã bị chặn. Android sẽ không hỏi lại, vì vậy hãy cho phép trong cài đặt ứng dụng.';

  @override
  String get voiceMicMissing =>
      'Nếu không có quyền này, không có gì lắng nghe từ đánh thức.';

  @override
  String get voiceForegroundHeld =>
      'Kiosk Satellite có thể tự đưa mình lên phía trước khi nghe thấy bạn.';

  @override
  String get voiceForegroundMissing =>
      'Nếu không có quyền này, từ đánh thức vẫn được nghe nhưng không có hành động nào xảy ra.';

  @override
  String get voiceNotificationHeld =>
      'Thông báo liên tục giúp duy trì tính năng lắng nghe nền.';

  @override
  String get voiceNotificationMissing =>
      'Cần thiết để tính năng lắng nghe nền hoạt động ổn định.';

  @override
  String get voiceBatteryHeld =>
      'Android sẽ giữ trình lắng nghe tiếp tục chạy.';

  @override
  String get voiceBatteryMissing =>
      'Nếu không có quyền này, trình lắng nghe sẽ bị dừng sau vài giờ.';

  @override
  String get voicePermissionDirections =>
      'Cấp các quyền này trực tiếp trên thiết bị: vuốt từ cạnh trái → Cài đặt → Voice Satellite → Các quyền hệ thống bắt buộc.';

  @override
  String get voicePermissionsSearch =>
      'Micrô và các quyền khác mà tính năng nhận diện từ đánh thức cần.';

  @override
  String get voiceRealtime => 'Thời gian thực';

  @override
  String get voiceRealtimeProvidersHint =>
      'OpenAI, xAI Grok, Gemini, công cụ, nói đè lên câu trả lời';

  @override
  String get voiceRealtimeToolsSection => 'Công cụ Home Assistant';

  @override
  String get voiceRealtimeProviderDefault => 'Mặc định của nhà cung cấp';

  @override
  String get voiceRealtimeToolsCustom => 'Máy chủ MCP tùy chỉnh';

  @override
  String get settingVoiceRealtimeEndpointTitle => 'Điểm cuối (Endpoint)';

  @override
  String get settingVoiceRealtimeEndpointDescription =>
      'Để trống để dùng nhà cung cấp. Dùng máy chủ chuyển tiếp trên mạng của bạn để giữ kiosk ngoại tuyến.';

  @override
  String get settingVoiceRealtimeApiKeyTitle => 'Khóa API';

  @override
  String get settingVoiceRealtimeApiKeyDescription =>
      'Để trống khi máy chủ chuyển tiếp tự thêm khóa.';

  @override
  String get settingVoiceRealtimeModelTitle => 'Mô hình';

  @override
  String get settingVoiceRealtimeVoiceTitle => 'Giọng đọc';

  @override
  String get settingVoiceRealtimeInstructionsTitle => 'Hướng dẫn';

  @override
  String get settingVoiceRealtimeInstructionsDescription =>
      'Cách trợ lý hành xử. Để trống để dùng mặc định ngắn gọn.';

  @override
  String get settingVoiceRealtimeIdleSecondsTitle => 'Kết thúc sau khi im lặng';

  @override
  String get settingVoiceRealtimeIdleSecondsDescription =>
      'Cuộc hội thoại kết thúc sau khoảng thời gian này nếu không có ai nói.';

  @override
  String get settingVoiceRealtimeReasoningTitle => 'Mức độ suy luận';

  @override
  String get settingVoiceRealtimeReasoningDescription =>
      'Mức cao hơn giúp trả lời các câu hỏi khó tốt hơn. Cần mô hình gpt-realtime-2.';

  @override
  String get settingVoiceRealtimeGeminiReasoningDescription =>
      'Mức cao hơn giúp trả lời các câu hỏi khó tốt hơn. Cần mô hình có khả năng suy luận, chẳng hạn như gemini-3.8-live-extended-thinking.';

  @override
  String get settingVoiceRealtimeVercelReasoningDescription =>
      'Mức cao hơn giúp trả lời các câu hỏi khó tốt hơn. Chỉ dành cho các mô hình openai/gpt-realtime-2.';

  @override
  String get settingVoiceRealtimeGeminiSearchTitle => 'Google Tìm kiếm';

  @override
  String get settingVoiceRealtimeGeminiSearchBillingDescription =>
      'Cho phép mô hình tra cứu thông tin trên web. Cần bật thanh toán cho khóa API.';

  @override
  String get settingVoiceRealtimeGeminiProactiveTitle =>
      'Bỏ qua lời nói không dành cho trợ lý';

  @override
  String get settingVoiceRealtimeGeminiProactiveDescription =>
      'Mô hình sẽ giữ im lặng khi những gì nghe được không hướng tới nó. Tính năng thử nghiệm của Google.';

  @override
  String get settingVoiceRealtimeXaiWebSearchTitle => 'Tìm kiếm web';

  @override
  String get settingVoiceRealtimeXaiWebSearchDescription =>
      'Cho phép mô hình tra cứu thông tin trên web.';

  @override
  String get settingVoiceRealtimeXaiXSearchTitle => 'Tìm kiếm trên X';

  @override
  String get settingVoiceRealtimeXaiXSearchDescription =>
      'Cho phép mô hình tìm kiếm bài đăng trên X.';

  @override
  String get voiceRealtimeReasoningDefault => 'Mặc định của mô hình';

  @override
  String get voiceRealtimeReasoningMinimal => 'Tối thiểu';

  @override
  String get voiceRealtimeReasoningLow => 'Thấp';

  @override
  String get voiceRealtimeReasoningMedium => 'Trung bình';

  @override
  String get voiceRealtimeReasoningHigh => 'Cao';

  @override
  String get voiceRealtimeReasoningExtraHigh => 'Cực cao';

  @override
  String get settingVoiceRealtimeSpeedTitle => 'Tốc độ nói';

  @override
  String get settingVoiceRealtimeSpeedDescription => 'Tốc độ nói của trợ lý.';

  @override
  String get settingVoiceRealtimeHistoryHoursTitle => 'Thời lượng phiên';

  @override
  String get settingVoiceRealtimeHistoryHoursDescription =>
      'Những gì đã nói trong khoảng thời gian này sẽ được lưu sang cuộc hội thoại tiếp theo.';

  @override
  String get settingVoiceRealtimeTalkOverTitle => 'Nói đè lên câu trả lời';

  @override
  String get settingVoiceRealtimeTalkOverDescription =>
      'Ngắt lời câu trả lời bằng cách lên tiếng. Tắt nếu trợ lý tự ngắt lời chính mình.';

  @override
  String get settingVoiceRealtimeTalkOverSensitivityTitle => 'Độ nhạy nói đè';

  @override
  String get settingVoiceRealtimeTalkOverSensitivityDescription =>
      'Mức độ dễ ngắt lời câu trả lời khi bạn nói. Tăng mức này nếu việc ngắt lời không hoạt động trên micrô thu nhỏ. Giá trị quá cao có thể khiến trợ lý tự ngắt lời chính mình.';

  @override
  String get settingVoiceRealtimeToolsTitle => 'Công cụ';

  @override
  String get settingVoiceRealtimeToolsDescription =>
      'Những gì trợ lý có thể điều khiển. Home Assistant sử dụng tích hợp MCP Server và các thực thể được hiển thị cho Assist.';

  @override
  String get settingVoiceRealtimeMcpUrlTitle => 'URL máy chủ MCP';

  @override
  String get settingVoiceRealtimeMcpUrlDescription =>
      'Địa chỉ Streamable HTTP của máy chủ.';

  @override
  String get settingVoiceRealtimeMcpTokenTitle => 'Mã thông báo MCP';

  @override
  String get settingVoiceRealtimeMcpTokenDescription =>
      'Được gửi dưới dạng bearer token. Để trống khi máy chủ không yêu cầu.';

  @override
  String get voiceRealtimeMcpMissing =>
      'Thêm tích hợp MCP Server trong Home Assistant để điều khiển ngôi nhà của bạn.';

  @override
  String get voiceRealtimeNotValidated => 'Chưa xác thực';

  @override
  String voiceRealtimeOption(String provider) {
    return '$provider Thời gian thực';
  }

  @override
  String voiceRealtimeConnectFailed(String error) {
    return 'Không thể kết nối: $error';
  }

  @override
  String voiceRealtimeToolsUnavailable(String problem) {
    return 'Đã kết nối, nhưng các công cụ Home Assistant không khả dụng: $problem';
  }

  @override
  String get settingVoiceRealtimeModelDescription =>
      'Mô hình giọng nói sang giọng nói dùng để trả lời.';

  @override
  String get settingVoiceRealtimeVoiceDescription => 'Giọng nói của trợ lý.';

  @override
  String get voiceRealtimeProviders => 'Nhà cung cấp';

  @override
  String get voiceRealtimeConfigure => 'Cấu hình';

  @override
  String get voiceRealtimeSaveValidate => 'Lưu & Xác thực';

  @override
  String get voiceRealtimeNotConfigured => 'Chưa cấu hình';

  @override
  String get voiceRealtimeValidated => 'Đã xác thực kết nối';

  @override
  String get voiceDisconnected => 'Chưa kết nối Home Assistant';

  @override
  String get voiceValidate =>
      'Hãy xác thực kết nối trong mục Thiết lập Home Assistant trước.';

  @override
  String get voiceChecking => 'Đang kiểm tra Voice Satellite…';

  @override
  String get voiceMissing =>
      'Voice Satellite chưa được cài đặt trong Home Assistant';

  @override
  String get voiceInstallHelp =>
      'Voice Satellite biến kiosk này thành trợ lý giọng nói rảnh tay hoàn chỉnh cho Home Assistant: nhận diện từ đánh thức, hội thoại, bộ hẹn giờ và thông báo ngay trên bảng điều khiển.\n\nTích hợp này có sẵn trong kho lưu trữ HACS mặc định. Hãy cài đặt trên phiên bản Home Assistant của bạn rồi quay lại đây.';

  @override
  String get voiceLearnMore => 'Tìm hiểu thêm về ';

  @override
  String get voiceGithub => 'Voice Satellite trên Github';

  @override
  String get voiceHacs => 'Mở kho lưu trữ HACS';

  @override
  String get voiceLoading => 'Đang tải các nút điều khiển Voice Satellite…';

  @override
  String get voiceTester => 'Trình kiểm tra từ đánh thức';

  @override
  String get voiceTesterHelp =>
      'Quan sát những gì bộ máy nghe được và chấm điểm theo thời gian thực để biết lý do từ đánh thức có kích hoạt hay không.';

  @override
  String get voiceTesterSearch =>
      'Xem trực tiếp những gì bộ máy nghe được và chấm điểm.';

  @override
  String get voiceTesterWaiting => 'Đang chờ Voice Satellite';

  @override
  String voiceStopWordNamed(String word) {
    return '$word (từ dừng)';
  }

  @override
  String get voiceScore => 'Điểm số';

  @override
  String get voiceThreshold => 'Ngưỡng';

  @override
  String get voiceHits => 'Lần khớp';

  @override
  String get voiceNearMisses => 'Suýt khớp';

  @override
  String get voicePeak => 'Đỉnh';

  @override
  String get voiceMicLevel => 'Mức micrô';

  @override
  String get voiceChunkProcessing =>
      'Xử lý đoạn âm thanh (tối thiểu / trung bình / tối đa)';

  @override
  String get voiceLog => 'Nhật ký';

  @override
  String get voiceLogEmpty =>
      'Các lần phát hiện và suýt khớp sẽ hiển thị tại đây.';

  @override
  String get voiceLogHit => 'KHỚP';

  @override
  String get voiceLogNear => 'suýt khớp';

  @override
  String get voiceLogScore => 'điểm';

  @override
  String get voiceLogDecoded => 'giải mã';

  @override
  String get voiceLogDistance => 'ed';

  @override
  String get voiceLogConfidence => 'conf';

  @override
  String get voiceTesterPlayRecent => 'Phát 10 giây gần nhất';

  @override
  String get settingTimersDisplayTitle => 'Hiển thị bộ hẹn giờ dạng';

  @override
  String get settingTimersDisplayDescription =>
      'Cách bộ hẹn giờ hiển thị trên màn hình. Với Chỉ âm thanh, bộ hẹn giờ đổ chuông và không hiển thị gì.';

  @override
  String get timersDisplayFullScreen => 'Chế độ xem toàn màn hình';

  @override
  String get timersDisplayAudioOnly => 'Chỉ âm thanh';

  @override
  String get timersPageFullScreenHint =>
      'Khi nào chế độ xem Bộ hẹn giờ mở, trình bảo vệ màn hình';

  @override
  String get timersPagePillsHint =>
      'Tên bộ hẹn giờ, kích thước, bộ hẹn giờ đã kết thúc';

  @override
  String get timersPageSharedHint =>
      'Bộ hẹn giờ trên kiosk khác, bộ hẹn giờ chúng chia sẻ';

  @override
  String get timersPageEndsHint => 'Âm thanh, tắt tiếng và đóng, câu thông báo';

  @override
  String get settingVoiceTimerNameInPillTitle => 'Hiển thị tên bộ hẹn giờ';

  @override
  String get settingVoiceTimerNameInPillDescription =>
      'Tên nằm bên cạnh thời gian trong thẻ nổi.';

  @override
  String get settingVoiceTimerPillScaleTitle => 'Tỷ lệ thẻ nổi bộ hẹn giờ';

  @override
  String get settingVoiceTimerPillScaleDescription =>
      'Kích thước của các thẻ nổi bộ hẹn giờ.';

  @override
  String get settingVoiceTimerAlertPillTitle =>
      'Hiển thị thẻ nổi khi bộ hẹn giờ kết thúc';

  @override
  String get settingVoiceTimerAlertPillDescription =>
      'Chạm vào thẻ nổi để tắt chuông báo.';

  @override
  String get settingVoiceMuteTimersTitle => 'Tắt tiếng chuông báo bộ hẹn giờ';

  @override
  String get settingVoiceMuteTimersDescription =>
      'Hiển thị thông báo mà không phát âm thanh.';

  @override
  String get settingVoiceTimerNameOnAlertTitle => 'Hiển thị tên trên thông báo';

  @override
  String get settingVoiceTimerNameOnAlertDescription =>
      'Tên bộ hẹn giờ nằm bên dưới thông báo.';

  @override
  String get settingVoiceTimerSpeakTitle =>
      'Đọc thông báo khi bộ hẹn giờ kết thúc';

  @override
  String get settingVoiceTimerSpeakDescription =>
      'Đọc một câu thoại xen giữa các tiếng chuông báo.';

  @override
  String get settingVoiceTimerPhraseTitle => 'Câu thoại';

  @override
  String get settingVoiceTimerPhraseDescription =>
      'Được đọc cho bộ hẹn giờ không có tên.';

  @override
  String get settingVoiceTimerNamedPhraseTitle =>
      'Câu thoại cho bộ hẹn giờ có tên';

  @override
  String settingVoiceTimerNamedPhraseDescription(String name) {
    return '$name sẽ được thay thế bằng tên bộ hẹn giờ.';
  }

  @override
  String get settingVoiceTimersShareTitle => 'Chia sẻ bộ hẹn giờ';

  @override
  String get settingVoiceTimersShareDescription =>
      'Bộ hẹn giờ bắt đầu trên kiosk này cũng chạy trên các kiosk bạn chọn.';

  @override
  String get settingVoiceTimersShareWithTitle => 'Chia sẻ với';

  @override
  String get settingVoiceTimersShareWithDescription =>
      'Các kiosk hiển thị và đổ chuông bộ hẹn giờ của kiosk này.';

  @override
  String get settingVoiceTimersReceiveTitle => 'Hiển thị bộ hẹn giờ dùng chung';

  @override
  String get settingVoiceTimersReceiveDescription =>
      'Bộ hẹn giờ được chia sẻ từ các kiosk khác sẽ hiển thị và đổ chuông tại đây.';

  @override
  String get settingKioskAllowTimersTitle => 'Bộ hẹn giờ';

  @override
  String get settingKioskAllowTimersDescription =>
      'Mở chế độ xem bộ hẹn giờ từ menu kiosk.';

  @override
  String get settingsMenuTimersSummary =>
      'Chế độ xem toàn màn hình, thẻ nổi, bộ hẹn giờ dùng chung';

  @override
  String get fleetTheKiosksPickedInShareWithTheTimerSound =>
      'các kiosk được chọn trong Chia sẻ với, âm thanh bộ hẹn giờ';

  @override
  String get settingTimersTtsEngineDescription =>
      'Thực thể chuyển văn bản thành giọng nói của Home Assistant dùng để đọc bộ hẹn giờ.';

  @override
  String get settingTimersTtsLanguageDescription =>
      'Ngôn ngữ dùng để đọc bộ hẹn giờ.';

  @override
  String get settingTimersTtsVoiceDescription =>
      'Giọng đọc dùng để đọc bộ hẹn giờ.';

  @override
  String get settingTimersShowBeforeEndTitle =>
      'Hiển thị chế độ xem Bộ hẹn giờ khi sắp kết thúc';

  @override
  String get settingTimersShowBeforeEndDescription =>
      'Khoảng thời gian trước khi bộ hẹn giờ kết thúc mà chế độ xem Bộ hẹn giờ sẽ mở ra.';

  @override
  String get settingTimersEnabledTitle => 'Bật bộ hẹn giờ';

  @override
  String get settingTimersEnabledDescription =>
      'Đặt bộ hẹn giờ trên kiosk này bằng giọng nói và thủ công.';

  @override
  String get settingTimersShowOnStartTitle =>
      'Hiển thị chế độ xem Bộ hẹn giờ khi bắt đầu';

  @override
  String get settingTimersShowOnStartDescription =>
      'Mở chế độ xem Bộ hẹn giờ mỗi khi bắt đầu một bộ hẹn giờ.';

  @override
  String get settingTimersPauseScreensaverTitle =>
      'Tạm dừng trình bảo vệ màn hình khi bộ hẹn giờ đang chạy';

  @override
  String get settingTimersPauseScreensaverDescription =>
      'Giữ cho trình bảo vệ màn hình không khởi chạy khi chế độ xem Bộ hẹn giờ đang hiển thị một bộ hẹn giờ đang chạy.';

  @override
  String get settingTimersViewScaleTitle => 'Tỷ lệ chế độ xem Bộ hẹn giờ';

  @override
  String get settingTimersViewScaleDescription =>
      'Kích thước tên bộ hẹn giờ và các nút trong chế độ xem Bộ hẹn giờ.';

  @override
  String get settingTimersSilenceAfterTitle => 'Tắt tiếng sau';

  @override
  String get settingTimersSilenceAfterDescription =>
      'Bộ hẹn giờ đã kết thúc vẫn hiển thị trên màn hình cho đến khi bạn tắt.';

  @override
  String get settingTimersDismissAfterTitle => 'Tự động đóng sau';

  @override
  String get settingTimersDismissAfterDescription =>
      'Xóa bộ hẹn giờ đã kết thúc như khi nhấn nút Đóng.';

  @override
  String get settingVoiceMatchPolicyDescriptionChosen =>
      'Người được chọn sẽ bỏ qua TV, khách và tất cả những người khác.';

  @override
  String get voiceMatchOptionPeople => 'Người được chọn';

  @override
  String get settingVoiceMatchPeopleTitle => 'Mọi người';

  @override
  String get settingVoiceMatchPeopleDescription =>
      'Những người mà kiosk này phản hồi. Nếu không chọn ai, kiosk sẽ phản hồi bất kỳ ai đã đăng ký.';

  @override
  String get voiceMatchPeopleNone => 'Bất kỳ ai đã đăng ký';

  @override
  String get voiceMatchPeopleSearch => 'Tìm kiếm người';

  @override
  String get voiceMatchPeopleEmpty =>
      'Chưa có ai đăng ký trong Ground Control.';

  @override
  String get voiceMatchPeopleGone => 'Không còn trong Ground Control';

  @override
  String voiceMatchPeopleMissing(String names) {
    return 'Không có trên Ground Control này: $names. Hãy chọn lại.';
  }

  @override
  String get settingVoiceMatchRejectedTitleChosen => 'Giọng nói chưa được chọn';

  @override
  String get voiceMatchFeaturesHint => 'Recognition, Trimming và Isolation';

  @override
  String get settingVoiceMatchEnabledTitle => 'Bật Voice Match';

  @override
  String get settingVoiceMatchPolicyTitle => 'Phản hồi';

  @override
  String get settingVoiceMatchRejectedDescription =>
      'Điều gì xảy ra khi người khác nói từ đánh thức.';

  @override
  String get settingVoiceMatchSpeakerSensorTitle => 'Cảm biến người nói';

  @override
  String get settingVoiceMatchSpeakerSensorDescription =>
      'Thêm cảm biến Speaker vào kiosk này trong Home Assistant, dùng cho tự động hóa và hướng dẫn tác nhân.';

  @override
  String get voiceMatchOptionAnyone => 'Bất kỳ ai';

  @override
  String get voiceMatchOptionQuiet => 'Giữ im lặng';

  @override
  String get voiceMatchOptionChime => 'Phát âm báo lỗi';

  @override
  String get voiceMatchConnecting => 'Đang kết nối';

  @override
  String get voiceMatchSearching => 'Đang tìm kiếm';

  @override
  String get voiceMatchNotReachable => 'Không thể kết nối';

  @override
  String get voiceMatchSignInRefused => 'Đăng nhập bị từ chối';

  @override
  String get voiceMatchNobodyEnrolled => 'Chưa có ai đăng ký.';

  @override
  String get voiceMatchTokenRefused =>
      'Home Assistant đã từ chối mã thông báo của kiosk này.';

  @override
  String get settingVoiceMatchShowSpeakerTitle => 'Hiển thị người đang nói';

  @override
  String get settingVoiceMatchShowSpeakerDescription =>
      'Tên người nói hiển thị trước câu lệnh trên lớp phủ giọng nói, bằng màu riêng của họ. Trên thiết bị có vòng đèn, vòng cung lắng nghe sẽ chuyển sang màu đó.';

  @override
  String get settingVoiceMatchAllowEnrollTitle => 'Cho phép đăng ký tại đây';

  @override
  String get voiceMatchAppHint =>
      'Mọi người, đăng ký, phiên làm việc và cài đặt.';

  @override
  String get voiceMatchOpen => 'Mở';

  @override
  String get settingVoiceMatchEnabledDescriptionCommand =>
      'Xác định ai đang nói và chỉ giữ lại giọng nói của họ trong câu lệnh. Cần có Ground Control.';

  @override
  String get settingVoiceMatchAllowEnrollDescriptionGroundControl =>
      'Cho phép ứng dụng Ground Control ghi âm giọng nói của một người bằng micrô của kiosk này. Kiosk sẽ hiển thị văn bản cần đọc hoặc vòng đèn hiển thị tiến trình.';

  @override
  String get settingVoiceMatchTrimmingTitle => 'Bật Trimming';

  @override
  String get settingVoiceMatchTrimmingDescription =>
      'Các giọng nói khác, như TV hoặc người khác, sẽ bị cắt bỏ giữa các từ của người đã nói từ đánh thức và câu lệnh sẽ kết thúc khi họ ngừng nói.';

  @override
  String get settingVoiceMatchWakeWordVerifierTitle => 'Bật Wake Word Verifier';

  @override
  String get settingVoiceMatchWakeWordVerifierDescription =>
      'Từ đánh thức được kiểm tra ngay sau khi kiosk thức dậy. Nếu thứ khác đã đánh thức kiosk, như giọng nói trên TV hoặc một cụm từ nghe giống từ đánh thức, kiosk sẽ ngừng nghe mà không phát ra âm thanh nào. Cần bật Wake Word Verifier trong Ground Control.';

  @override
  String get settingVoiceMatchVerifierTrustEnrolledTitle =>
      'Tin tưởng giọng nói đã đăng ký';

  @override
  String get settingVoiceMatchVerifierTrustEnrolledDescription =>
      'Từ đánh thức được nói bằng giọng của người đã đăng ký luôn vượt qua bước kiểm tra, dù nói không rõ đến đâu. Nhờ đó giữ lại được nhiều từ đánh thức hơn khi nói trong lúc TV đang mở to. Một cụm từ chỉ nghe giống từ đánh thức cũng sẽ vượt qua khi người đã đăng ký nói ra.';

  @override
  String get settingVoiceMatchVerifierStrictnessTitle => 'Mức độ nghiêm ngặt';

  @override
  String get settingVoiceMatchVerifierStrictnessDescription =>
      'Một cụm từ phải nghe giống từ đánh thức đến mức nào. Cài đặt nghiêm ngặt hơn sẽ chặn nhiều cụm từ chỉ nghe giống từ đánh thức hơn và cũng chặn nhiều từ đánh thức thật được nói không rõ hoặc trong tiếng ồn hơn. Cài đặt của Ground Control sẽ dùng mức độ nghiêm ngặt đã đặt trong Ground Control.';

  @override
  String get voiceMatchOptionStrictnessGroundControl =>
      'Cài đặt của Ground Control';

  @override
  String get voiceMatchOptionStrictnessLenient => 'Dễ';

  @override
  String get voiceMatchOptionStrictnessFairlyLenient => 'Khá dễ';

  @override
  String get voiceMatchOptionStrictnessMedium => 'Trung bình';

  @override
  String get voiceMatchOptionStrictnessFairlyStrict => 'Khá nghiêm ngặt';

  @override
  String get voiceMatchOptionStrictnessStrict => 'Nghiêm ngặt';

  @override
  String get settingVoiceMatchVerifierWaitTitle => 'Chờ xác minh từ đánh thức';

  @override
  String get settingVoiceMatchVerifierWaitDescription =>
      'Từ đánh thức được xác minh trước khi âm báo phát và phiên giọng nói hiển thị trên màn hình. Điều này giảm kích hoạt nhầm từ đánh thức nhưng có thể thêm một chút độ trễ trước khi phiên giọng nói bắt đầu.';

  @override
  String get settingVoiceMatchWakeWordAlignerTitle => 'Bật Wake Word Aligner';

  @override
  String get settingVoiceMatchWakeWordAlignerDescription =>
      'Phần cuối của từ đánh thức, như âm \"xa\" trong \"Alexa\", sẽ được loại bỏ khỏi câu lệnh. Cần bật Wake Word Aligner trong Ground Control.';

  @override
  String get settingVoiceMatchIsolationTitle => 'Bật Isolation';

  @override
  String get settingVoiceMatchIsolationDescription =>
      'Các giọng nói khác nói đè lên lời của người đã nói từ đánh thức cũng sẽ bị loại bỏ. Câu lệnh sẽ chờ hoàn tất sau khi họ ngừng nói. Cần bật Isolation trong Ground Control.';

  @override
  String get voiceWakePage => 'Từ đánh thức';

  @override
  String get voiceWakeHint =>
      'Bộ máy, từ đánh thức, độ nhạy, mô hình đã lưu đệm';

  @override
  String get voiceWakeLabel => 'Từ đánh thức';

  @override
  String get voiceWakeEngine => 'Bộ máy từ đánh thức';

  @override
  String get voiceWakeEngineHelp =>
      'Nơi chạy tính năng nhận diện và bộ máy nào đang lắng nghe.';

  @override
  String get voiceWake1 => 'Từ đánh thức 1';

  @override
  String get voiceWake1Help => 'Từ dùng để bắt đầu một lệnh thoại.';

  @override
  String get voiceWake2 => 'Từ đánh thức 2';

  @override
  String get voiceWake2Help =>
      'Từ đánh thức thứ hai, được phản hồi bởi quy trình Assist 2.';

  @override
  String get voiceSensitivity => 'Độ nhạy từ đánh thức';

  @override
  String get voiceSensitivityHelp => 'Mức độ dễ kích hoạt của từ đánh thức.';

  @override
  String get voiceNoiseGate => 'Cổng chống ồn từ đánh thức';

  @override
  String get voiceNoiseGateHelp =>
      'Bỏ qua suy luận từ đánh thức cục bộ khi phòng yên tĩnh, giúp tiết kiệm CPU.';

  @override
  String get voiceStopInterruption => 'Ngắt lời bằng từ dừng';

  @override
  String get voiceStopInterruptionHelp => 'Nói từ dừng để ngắt câu trả lời.';

  @override
  String get voiceAssignFirst =>
      'Hãy gán một satellite để điều khiển các cài đặt này.';

  @override
  String get voiceCachedModels => 'Mô hình đã lưu đệm';

  @override
  String get voiceCachedModelsHelp =>
      'Tải lại từ Home Assistant. Sử dụng sau khi xuất bản lại mô hình.';

  @override
  String get voiceClearCache => 'Xóa bộ nhớ đệm';

  @override
  String get voiceClearing => 'Đang xóa…';

  @override
  String voiceCacheCleared(String count) {
    return 'Đã xóa $count tập tin. Đang tải xuống lại.';
  }

  @override
  String voiceCacheCount(String count) {
    return 'Đã xóa $count';
  }

  @override
  String get voiceVerySensitive => 'Rất nhạy';

  @override
  String get voiceWakeWordPreferFp32Title => 'Ưu tiên mô hình vsWakeWord fp32';

  @override
  String get voiceWakeWordPreferFp32Description =>
      'Sử dụng mô hình fp32 thay vì phiên bản int8 nhỏ hơn. Tăng thêm 10-30% mức sử dụng CPU khi lắng nghe để tránh sai lệch độ tin cậy khoảng 2%.';

  @override
  String get voiceWakeWordResumeTimeoutSecondsTitle =>
      'Thời gian chờ tiếp tục lắng nghe (giây)';

  @override
  String get voiceWakeWordResumeTimeoutSecondsDescription =>
      'Tự phục hồi: tiếp tục lắng nghe nếu trang không bao giờ gọi setWakeWordActive(true) sau khi chuyển giao. Sẽ chờ trong khi lượt thoại vẫn đang truyền phát âm thanh nên một lượt nói dài không bao giờ bị cắt ngang.';

  @override
  String get voiceSlightlySensitive => 'Hơi nhạy';

  @override
  String get voiceModeratelySensitive => 'Nhạy vừa phải';

  @override
  String get voiceOnDevice => 'Trên thiết bị';

  @override
  String voiceOnDeviceEngine(String engine) {
    return 'Trên thiết bị ($engine)';
  }

  @override
  String get voiceDiagnosticsPage => 'Chẩn đoán từ đánh thức';

  @override
  String get voiceDiagnosticsHint =>
      'Các lần kích hoạt và suýt khớp gần đây kèm đoạn âm thanh';

  @override
  String get voiceDiagnosticsTitle => 'Bật chẩn đoán từ đánh thức';

  @override
  String get voiceDiagnosticsDescription =>
      'Ghi lại 10 lần kích hoạt từ đánh thức và suýt khớp gần nhất kèm điểm số và đoạn âm thanh dài 3 giây cho mỗi lần. Tắt tùy chọn này sẽ xóa toàn bộ dữ liệu đó.';

  @override
  String get voiceDiagnosticsEmpty =>
      'Chưa ghi nhận lần kích hoạt từ đánh thức nào.';

  @override
  String get voiceDiagnosticsActivations => 'Lần kích hoạt';

  @override
  String get voiceDiagnosticsNoNearMisses => 'Chưa ghi nhận lần suýt khớp nào.';

  @override
  String get voiceDiagnosticsPeakLevel => 'Mức đỉnh';

  @override
  String get voiceDiagnosticsAverageLevel => 'Mức trung bình';

  @override
  String get voiceDiagnosticsClipped => 'Bị xén đỉnh (Clipped)';

  @override
  String get voiceDiagnosticsHeard => 'Đã nghe';

  @override
  String get voiceWake2HelpNative =>
      'Từ đánh thức thứ hai, được phản hồi bởi Trợ lý 2.';

  @override
  String get voiceCustomModels => 'Mô hình tùy chỉnh';

  @override
  String get voiceCustomNone => 'Chưa có mô hình tùy chỉnh nào.';

  @override
  String get voiceCustomManaged =>
      'Thiết bị dẫn đầu đội thiết bị quản lý các mô hình tùy chỉnh trên kiosk này.';

  @override
  String get voiceCustomAdd => 'Thêm mô hình';

  @override
  String get voiceCustomAddHelp =>
      'Chọn các tập tin của một hoặc nhiều mô hình. Chúng sẽ hiển thị trong Từ đánh thức 1 và 2 ở trên.';

  @override
  String get voiceCustomDocs => 'Cách thêm mô hình tùy chỉnh';

  @override
  String get voiceCustomDocsHelp =>
      'Các tập tin mà mỗi bộ máy cần và nguồn lấy mô hình.';

  @override
  String get voiceCustomNotAdded => 'Chưa thêm được mô hình.';

  @override
  String get voiceCustomSomeNotAdded => 'Một số tập tin chưa được thêm.';

  @override
  String get voiceCustomAdded => 'Đã thêm mô hình.';

  @override
  String get voiceCustomDeleteConfirm => 'Xóa mô hình này?';

  @override
  String get voiceCustomNotDeleted => 'Chưa xóa được mô hình.';

  @override
  String get voiceCustomOtherEngine => 'không phải bộ máy đang sử dụng';

  @override
  String get settingVoiceWakeWordEngineDescription =>
      'Bộ máy nào sẽ lắng nghe. Tất cả mô hình đều đi kèm sẵn trong ứng dụng.';

  @override
  String get settingVoiceWakeWordSensitivityTitle => 'Độ nhạy từ đánh thức';

  @override
  String get settingVoiceWakeWordSensitivityDescription =>
      'Mức độ dễ kích hoạt của từ đánh thức.';

  @override
  String get settingVoiceWakeWordFineTuneTitle => 'Tinh chỉnh độ nhạy';

  @override
  String get settingVoiceWakeWordFineTuneDescription =>
      'Điều chỉnh độ nhạy từ đánh thức theo các bước nhỏ hơn. Tăng mức này nếu bạn thường phải lặp lại từ đánh thức, giảm nếu thiết bị tự đánh thức nhầm.';

  @override
  String get settingVoiceNoiseGateTitle => 'Cổng chống ồn từ đánh thức';

  @override
  String get settingVoiceNoiseGateDescription =>
      'Bỏ qua suy luận từ đánh thức khi phòng yên tĩnh, giúp tiết kiệm CPU.';

  @override
  String get settingVoiceStopWordTitle => 'Ngắt lời bằng từ dừng';

  @override
  String get settingVoiceStopWordDescription =>
      'Nói \"stop\" để ngắt câu trả lời, chuông báo hẹn giờ hoặc thông báo.';

  @override
  String get settingVoiceStopWordFineTuneTitle => 'Tinh chỉnh độ nhạy từ dừng';

  @override
  String get settingVoiceStopWordFineTuneDescription =>
      'Điều chỉnh độ nhạy từ dừng theo các bước nhỏ hơn. Tăng mức này nếu bạn thường phải lặp lại \"stop\", giảm nếu câu trả lời bị dừng nhầm.';

  @override
  String get settingVoiceWakeArbitrationTitle => 'Bật phân xử từ đánh thức';

  @override
  String get settingVoiceWakeArbitrationDescription =>
      'Khi nhiều kiosk cùng nghe thấy từ đánh thức, thiết bị ở gần nhất sẽ trả lời. Làm tăng độ trễ nhận diện.';

  @override
  String get settingVoiceWakeArbitrationWindowTitle => 'Cửa sổ phân xử';

  @override
  String get settingVoiceWakeArbitrationWindowDescription =>
      'Thời gian chờ các kiosk khác. Tăng mức này nếu một kiosk chậm hơn bị thua dù ở gần hơn.';

  @override
  String get settingVoiceWakeArbitrationOffsetTitle => 'Bù trừ phân xử';

  @override
  String get settingVoiceWakeArbitrationOffsetDescription =>
      'Cộng thêm vào mức độ lớn âm thanh từ đánh thức mà kiosk này nghe được. Tăng mức này nếu kiosk bị thua dù ở gần hơn, giảm nếu kiosk trả lời từ khoảng cách quá xa.';

  @override
  String get voiceSectionWakeArbitration => 'Phân xử từ đánh thức';

  @override
  String get voiceOptionSlightly => 'Hơi nhạy';

  @override
  String get voiceOptionModerately => 'Nhạy vừa phải';

  @override
  String get voiceOptionVery => 'Rất nhạy';

  @override
  String get voiceModelNotFileName => 'Không phải tên tập tin.';

  @override
  String get voiceModelBadExtension =>
      'Chỉ các tập tin .json, .tflite và .onnx mới là mô hình.';

  @override
  String voiceModelTooLarge(String name) {
    return '$name lớn hơn 64 MB.';
  }

  @override
  String voiceModelIncomplete(String name) {
    return '$name được tải tới không đầy đủ.';
  }

  @override
  String voiceModelBadJson(String file) {
    return '$file không phải là JSON hợp lệ.';
  }

  @override
  String voiceModelNotManifest(String file) {
    return '$file không phải là tập tin kê khai.';
  }

  @override
  String voiceModelMwwNeedsTflite(String file) {
    return 'Mô hình microWakeWord cũng cần có $file.';
  }

  @override
  String voiceModelMwwBadManifest(String file) {
    return '$file không phải là tập tin kê khai microWakeWord hợp lệ.';
  }

  @override
  String voiceModelVswwNeedsOnnx(String file) {
    return 'Mô hình vsWakeWord cũng cần có $file.';
  }

  @override
  String voiceModelVswwBadManifest(String file) {
    return '$file không phải là tập tin kê khai vsWakeWord hợp lệ.';
  }

  @override
  String voiceModelUnknownManifest(String file) {
    return '$file không phải là tập tin kê khai microWakeWord hay vsWakeWord.';
  }

  @override
  String voiceModelNoModelFile(String name) {
    return 'Không có tập tin mô hình cho $name.';
  }

  @override
  String voiceModelBothFormats(String onnx, String tflite) {
    return 'Chỉ thêm $onnx hoặc $tflite, không thêm cả hai.';
  }

  @override
  String voiceModelNotOwwTflite(String file, String json) {
    return '$file không phải là mô hình openWakeWord. Mô hình microWakeWord cũng cần có tập tin $json của nó.';
  }

  @override
  String get voiceModelNotTflite => 'Không phải mô hình TFLite.';

  @override
  String get voiceModelNotOnnx => 'Không phải mô hình ONNX.';

  @override
  String get voiceModelNotOww => 'Không phải mô hình openWakeWord.';

  @override
  String get voiceModelOwwWindow =>
      'Không phải mô hình openWakeWord: mô hình không nhận cửa sổ nhúng 16 x 96.';

  @override
  String voiceModelNoLoad(String error) {
    return 'Không thể nạp mô hình: $error';
  }

  @override
  String get settingVoiceAmazonLocaleTitle => 'Ngôn ngữ từ đánh thức';

  @override
  String get settingVoiceAmazonLocaleDescription =>
      'Ngôn ngữ của các mô hình từ đánh thức Amazon. Các mục chọn từ đánh thức sẽ hiển thị những từ mà ngôn ngữ đó hỗ trợ.';

  @override
  String get settingDisableCacheTitle => 'Tắt bộ nhớ đệm';

  @override
  String get settingDisableCacheDescription =>
      'Luôn tải từ mạng và xóa dữ liệu trang đã lưu đệm khi tải, giúp bảng điều khiển mới triển khai luôn hiển thị bản mới nhất. Tốc độ sẽ chậm hơn; chỉ nên dùng để hỗ trợ phát triển.';

  @override
  String get settingAllowMixedContentTitle => 'Cho phép nội dung hỗn hợp';

  @override
  String get settingAllowMixedContentDescription =>
      'Cho phép các trang HTTPS tải tài nguyên HTTP không bảo mật. Hữu ích khi Home Assistant nhúng nội dung http:// vào giao diện https:// của bảng điều khiển.';

  @override
  String get settingIgnoreSslErrorsTitle => 'Bỏ qua lỗi SSL';

  @override
  String get settingIgnoreSslErrorsDescription =>
      'Chấp nhận chứng chỉ không đáng tin cậy hoặc tự ký. Chỉ sử dụng trên mạng nội bộ của bạn vì tùy chọn này sẽ tắt xác minh chứng chỉ.';

  @override
  String get settingBrowserUserAgentTitle => 'Tác nhân người dùng tùy chỉnh';

  @override
  String get settingBrowserUserAgentDescription =>
      'Gửi tới các trang web thay cho tác nhân người dùng mặc định. Để trống để dùng mặc định.';

  @override
  String get webGeolocationSection => 'HTML5 Geolocation';

  @override
  String get settingWebGeolocationTitle => 'Bật quyền truy cập vị trí địa lý';

  @override
  String get settingWebGeolocationDescription =>
      'Cho phép các trang web đọc vị trí thiết bị, chẳng hạn như radar thời tiết hoặc bản đồ. Chỉ các trang tải qua HTTPS mới có thể yêu cầu quyền này.';

  @override
  String get webGeolocationPermissionHeld =>
      'Các trang web có thể đọc vị trí của thiết bị.';

  @override
  String get webGeolocationPermissionMissing =>
      'Nếu không có quyền này, các trang web không thể đọc vị trí của thiết bị.';

  @override
  String get settingAutoReloadOnErrorTitle => 'Tự động tải lại khi gặp lỗi';

  @override
  String get settingAutoReloadOnErrorDescription =>
      'Tự động khôi phục sau lỗi tải trang và sự cố ứng dụng.';

  @override
  String get settingPullToRefreshTitle => 'Bật kéo để làm mới';

  @override
  String get settingPullToRefreshDescription =>
      'Kéo xuống từ đầu trang để tải lại trang. Tắt theo mặc định: trên bảng điều khiển có thể cuộn, thao tác kéo nhầm rất dễ xảy ra.';

  @override
  String get settingPullToRefreshClearCacheTitle =>
      'Xóa bộ nhớ đệm khi kéo để làm mới';

  @override
  String get settingPullToRefreshClearCacheDescription =>
      'Thao tác kéo cũng sẽ xóa bộ nhớ đệm web và các mô hình từ đánh thức trước khi tải lại, giúp mọi thứ tải mới hoàn toàn. Dữ liệu đăng nhập và dữ liệu trang đã lưu vẫn được giữ lại.';

  @override
  String get settingBrowserRenderScaleTitle => 'Tỷ lệ kết xuất';

  @override
  String get settingBrowserRenderScaleDescription =>
      'Vẽ bảng điều khiển và trang web ở độ phân giải thấp hơn rồi phóng to cho vừa màn hình. Giá trị thấp hơn giúp giảm tải GPU và nhiệt trên màn hình độ phân giải cao, đồng thời làm chữ kém sắc nét hơn. Thay đổi giá trị sẽ tải lại trang.';

  @override
  String get settingBrowserZoomTitle => 'Mức thu phóng';

  @override
  String get settingBrowserZoomDescription =>
      'Thu phóng toàn bộ trang. Lớn hơn 1x dành cho máy tính bảng treo tường nhìn từ xa; nhỏ hơn 1x giúp hiển thị nhiều nội dung bảng điều khiển hơn trên màn hình nhỏ.';

  @override
  String get settingPinchToZoomTitle => 'Bật chụm ngón tay để thu phóng';

  @override
  String get settingPinchToZoomDescription =>
      'Thu phóng trang bằng thao tác chụm hai ngón tay. Tắt theo mặc định để bảng điều khiển kiosk không bị xê dịch khi chạm nhầm.';

  @override
  String get settingDisableScrollingTitle => 'Vô hiệu hóa cuộn trang';

  @override
  String get settingDisableScrollingDescription =>
      'Khóa cố định trang để không thể cuộn theo bất kỳ hướng nào. Các thao tác chạm và nút bấm vẫn hoạt động bình thường.';

  @override
  String get browserCrashPermissionHelp =>
      'Nếu không có quyền này, kiosk không thể tự quay lại sau sự cố.';

  @override
  String get browserCrashPermissionMissing =>
      'Thiếu quyền \"Hiển thị trên các ứng dụng khác\"';

  @override
  String get browserCrashPermissionRemoteHelp =>
      'Nếu không có quyền này, kiosk không thể tự đưa mình trở lại sau sự cố. Màn hình cấp quyền sẽ xuất hiện trên máy tính bảng.';

  @override
  String get settingBrowserInjectJsTitle =>
      'Chèn JavaScript trên bảng điều khiển HA';

  @override
  String get settingBrowserInjectJsDescription =>
      'Chạy mã JavaScript này sau mỗi lần tải trang bảng điều khiển. Hữu ích để ẩn các thành phần gây xao nhãng hoặc tinh chỉnh bảng điều khiển mà bạn không trực tiếp quản lý.';

  @override
  String get settingBrowserInjectJsExternalTitle =>
      'Chèn JavaScript trên trang bên ngoài';

  @override
  String get settingBrowserInjectJsExternalDescription =>
      'Chạy mã JavaScript này sau khi tải mỗi trang bên ngoài: các trang mở từ liên kết bảng điều khiển, trang xoay vòng bảng điều khiển và trình bảo vệ màn hình trang web. Trang Music Assistant không bị tác động.';

  @override
  String get browserInjectJsPlaceholder =>
      '// Ví dụ: ẩn một thành phần gây xao nhãng\ndocument.querySelector(\'#banner\').style.display = \'none\';';

  @override
  String get browserInjectJsExternalPlaceholder =>
      '// Ví dụ: thu phóng một trang web bỏ qua mức thu phóng của bảng điều khiển\ndocument.documentElement.style.zoom = \'1.25\';';

  @override
  String get urlFilterTitle => 'Bộ lọc URL';

  @override
  String get urlFilterHint =>
      'Chặn hoặc cho phép trang theo mẫu địa chỉ hoặc biểu thức chính quy';

  @override
  String get urlFilterIntroTitle => 'Kiểm soát các trang được mở';

  @override
  String get urlFilterIntroSub =>
      'Các liên kết hoặc trang khớp với quy tắc Chặn sẽ không tải. Thêm quy tắc Chỉ cho phép để chỉ tải những trang khớp với quy tắc đó.';

  @override
  String get urlFilterAdd => 'Thêm quy tắc';

  @override
  String get urlFilterAddTitle => 'Thêm quy tắc lọc';

  @override
  String get urlFilterEditTitle => 'Sửa quy tắc lọc';

  @override
  String get urlFilterName => 'Tên';

  @override
  String get urlFilterPattern => 'Mẫu';

  @override
  String get urlFilterPatternWildcardHint =>
      'Dùng * để khớp với bất kỳ nội dung nào. Mẫu bắt đầu bằng / sẽ khớp với đường dẫn trên mọi máy chủ, chẳng hạn như /history*.';

  @override
  String get urlFilterPatternRegexHint =>
      'Biểu thức chính quy khớp ở bất kỳ đâu trong địa chỉ, không phân biệt chữ hoa chữ thường.';

  @override
  String get urlFilterType => 'Loại mẫu';

  @override
  String get urlFilterTypeWildcard => 'Ký tự đại diện';

  @override
  String get urlFilterTypeRegex => 'Biểu thức chính quy';

  @override
  String get urlFilterAction => 'Hành động';

  @override
  String get urlFilterActionBlock => 'Chặn';

  @override
  String get urlFilterActionAllow => 'Chỉ cho phép';

  @override
  String get urlFilterActionAllowHint =>
      'Tại nơi quy tắc này áp dụng, chỉ những trang khớp với quy tắc Chỉ cho phép mới được tải. Trang đăng nhập Home Assistant và bảng điều khiển bắt đầu luôn được tải.';

  @override
  String get urlFilterScope => 'Áp dụng cho';

  @override
  String get urlFilterScopeAll => 'Bảng điều khiển và trang bên ngoài';

  @override
  String get urlFilterScopeDashboard => 'Bảng điều khiển';

  @override
  String get urlFilterScopeExternal => 'Trang bên ngoài';

  @override
  String get urlFilterScopeHint =>
      'Trang bên ngoài là các liên kết được mở từ bảng điều khiển và các trang xoay vòng bảng điều khiển.';

  @override
  String get urlFilterErrorName => 'Nhập tên.';

  @override
  String get urlFilterErrorPattern => 'Nhập mẫu.';

  @override
  String get urlFilterErrorRegex => 'Biểu thức chính quy này không hợp lệ.';

  @override
  String get urlFilterBlocked => 'Trang bị chặn';

  @override
  String get urlFilterNotAllowed => 'Không nằm trong danh sách trang được phép';

  @override
  String get settingBrowserUrlFilterNoticeTitle =>
      'Hiển thị thông báo trang bị chặn';

  @override
  String get settingBrowserUrlFilterNoticeDescription =>
      'Hiển thị thông báo ngắn kèm tên quy tắc khi một trang bị chặn.';

  @override
  String get setupConnectHeading => 'Kết nối tới Home Assistant';

  @override
  String get setupConnectLead =>
      'URL cơ sở của phiên bản Home Assistant và mã thông báo truy cập dài hạn, được tạo trong hồ sơ HA của bạn → Bảo mật → Mã thông báo truy cập dài hạn.';

  @override
  String get setupBaseUrl => 'URL cơ sở Home Assistant';

  @override
  String get setupToken => 'Mã thông báo truy cập dài hạn';

  @override
  String get setupScanQr => 'Quét mã QR';

  @override
  String get setupInvalidToken => 'Mã thông báo truy cập không hợp lệ';

  @override
  String get setupInvalidTokenHelp =>
      'Home Assistant đã từ chối mã thông báo này. Trong Home Assistant, hãy mở hồ sơ của bạn → Bảo mật → Mã thông báo truy cập dài hạn, tạo mã thông báo mới và sao chép toàn bộ giá trị.';

  @override
  String get setupUnreachable => 'Không thể kết nối tới Home Assistant';

  @override
  String get setupUnreachableHelp =>
      'Không có phản hồi từ địa chỉ này. Hãy kiểm tra xem URL có chính xác không và thiết bị này có đang ở cùng mạng với máy chủ Home Assistant của bạn không.';

  @override
  String get setupUnexpectedResponseHelp =>
      'Một máy chủ đã phản hồi nhưng có vẻ không phải là Home Assistant. Hãy kiểm tra xem URL có phải là địa chỉ cơ sở Home Assistant của bạn không, ví dụ https://homeassistant.local:8123.';

  @override
  String get setupCannotConnect => 'Không thể kết nối';

  @override
  String get setupCameraPermission => 'Cần quyền camera';

  @override
  String get setupCameraBlocked =>
      'Cho phép quyền camera cho Kiosk Satellite trong cài đặt Android để quét mã QR.';

  @override
  String get setupCameraAllow => 'Cho phép camera để quét mã QR.';

  @override
  String get setupEnterBaseUrl => 'Nhập URL cơ sở Home Assistant của bạn';

  @override
  String get setupInvalidBaseUrl => 'URL cơ sở không hợp lệ';

  @override
  String get setupBaseUrlHelp =>
      'Đây là địa chỉ bạn dùng để mở Home Assistant, ví dụ https://homeassistant.local:8123.';

  @override
  String get setupEnterToken => 'Nhập mã thông báo truy cập dài hạn';

  @override
  String get setupEnterTokenHelp =>
      'Trong Home Assistant, hãy mở hồ sơ của bạn → Bảo mật → Mã thông báo truy cập dài hạn để tạo mã mới.';

  @override
  String get setupValidateContinue => 'Xác thực & tiếp tục';

  @override
  String setupUnexpectedResponse(String error) {
    return 'Phản hồi không mong muốn ($error)';
  }

  @override
  String get baseUrlInvalid =>
      'Nhập URL hợp lệ, ví dụ https://homeassistant.local:8123';

  @override
  String get baseUrlPath =>
      'Chỉ nhập URL cơ sở, không kèm đường dẫn bảng điều khiển. Ví dụ: https://homeassistant.local:8123';

  @override
  String get baseUrlQuery =>
      'Chỉ nhập URL cơ sở, không kèm nội dung nào sau cổng. Ví dụ: https://homeassistant.local:8123';

  @override
  String get setupChooseDashboard => 'Chọn bảng điều khiển';

  @override
  String get setupDashboardHelp =>
      'Đây là nội dung kiosk sẽ hiển thị khi khởi động.';

  @override
  String get setupSelectDashboard => 'Chọn một bảng điều khiển';

  @override
  String get setupSelectDashboardHelp =>
      'Chọn bảng điều khiển mà kiosk sẽ hiển thị. Bạn có thể thay đổi sau trong Cài đặt.';

  @override
  String get setupHeadlessGrants =>
      'Thiết bị này không có màn hình nên Android không thể yêu cầu các quyền này trên thiết bị. Hãy cấp từng quyền qua adb, sau đó hoàn tất tại đây.';

  @override
  String get setupWelcome => 'Chào mừng';

  @override
  String get setupConnect => 'Kết nối';

  @override
  String get setupConnectSummary => 'URL & mã thông báo Home Assistant';

  @override
  String get setupDashboard => 'Bảng điều khiển';

  @override
  String get setupDashboardSummary => 'Nội dung kiosk hiển thị';

  @override
  String get setupRecommendedSummary => 'Cài đặt được đề xuất';

  @override
  String get setupPermissions => 'Quyền';

  @override
  String get setupPermissionsSummary => 'Những gì quá trình thiết lập cần';

  @override
  String get setupPermissionLead =>
      'Android sẽ yêu cầu các quyền này. Mọi quyền đều được yêu cầu ngay từ đầu để kiosk không bao giờ làm gián đoạn bạn về sau.';

  @override
  String get setupRemotePermissionLead =>
      'Android yêu cầu các quyền này trực tiếp trên máy tính bảng. Hãy đến thiết bị và chấp nhận các lời nhắc, sau đó hoàn tất tại đây.';

  @override
  String get setupMicrophoneHelp =>
      'Voice Satellite và liên lạc nội bộ cần quyền truy cập micrô';

  @override
  String get setupNotificationListening =>
      'Cho phép thông báo liên tục của Dịch vụ Kiosk Satellite, cho biết các tính năng đang được duy trì hoạt động và khi nào kiosk đang lắng nghe.';

  @override
  String get setupBatteryService =>
      'Cho phép Dịch vụ Kiosk Satellite chạy nền mà không bị tạm dừng hoặc tắt.';

  @override
  String get setupOverlayBoot =>
      'Cho phép Kiosk Satellite tự quay lại sau sự cố và khởi chạy khi thiết bị khởi động.';

  @override
  String get setupOverlayCrash =>
      'Cho phép Kiosk Satellite tự quay lại màn hình sau sự cố.';

  @override
  String get setupBrightnessHelp =>
      'Cho phép Kiosk Satellite đặt độ sáng thực tế của tấm nền màn hình (sửa đổi cài đặt hệ thống).';

  @override
  String get setupScreenControl => 'Điều khiển màn hình';

  @override
  String get setupScreenControlHelp =>
      'Cho phép Kiosk Satellite tắt màn hình theo yêu cầu (quản trị viên thiết bị).';

  @override
  String get setupGrantPermissions => 'Cấp quyền trên thiết bị';

  @override
  String get setupRequestingPermissions => 'Đang yêu cầu trên thiết bị…';

  @override
  String get setupPermissionsRequested => 'Đã yêu cầu quyền trên thiết bị';

  @override
  String get setupQrFlipCamera => 'Đổi camera';

  @override
  String get setupQrCameraFailed => 'Không thể khởi động camera.';

  @override
  String get setupQrTitle => 'Quét mã QR của mã thông báo';

  @override
  String get setupQrHelp =>
      'Mã này xuất hiện bên cạnh mã thông báo mới tạo trong hồ sơ Home Assistant của bạn.';

  @override
  String get setupQrFlashOff => 'Tắt đèn pin';

  @override
  String get setupQrFlashOn => 'Bật đèn pin';

  @override
  String get setupQrScreenLightOff => 'Tắt đèn màn hình';

  @override
  String get setupQrScreenLightOn => 'Bật đèn màn hình';

  @override
  String get setupPasswordFirst => 'Đặt mật khẩu quản trị trước';

  @override
  String get setupPasswordBeforeImport =>
      'Nhập mật khẩu quản trị ở trên (ít nhất 4 ký tự), sau đó nhập bản sao lưu.';

  @override
  String get setupPasswordFailed => 'Không thể đặt mật khẩu';

  @override
  String get setupPasswordExists => 'Mật khẩu đã được đặt';

  @override
  String get setupPasswordExistsHelp =>
      'Đăng nhập bằng mật khẩu đã đặt trên máy tính bảng để tiếp tục tại đây. Đang tải lại…';

  @override
  String get setupNotBackup => 'Không phải tập tin sao lưu';

  @override
  String get setupInvalidBackupHelp =>
      'Tập tin đó không phải là JSON hợp lệ. Hãy xuất cấu hình từ mục Cài đặt trên một Kiosk Satellite đã thiết lập, hoặc từ trang quản trị từ xa của thiết bị đó.';

  @override
  String get setupWrongBackupKind =>
      'Xuất cấu hình từ thẻ Cài đặt của một Kiosk Satellite đã thiết lập.';

  @override
  String get setupImportFailedHelp => 'Không thể áp dụng tập tin.';

  @override
  String get setupBackupNoDashboard => 'Bản sao lưu không có bảng điều khiển';

  @override
  String get setupBackupNoDashboardHelp =>
      'Các cài đặt đã được áp dụng, nhưng bản sao lưu này được tạo trước khi thiết bị đó được thiết lập nên không có bảng điều khiển để hiển thị. Hãy tiếp tục trình hướng dẫn để chọn một bảng điều khiển.';

  @override
  String get setupImporting => 'Đang nhập…';

  @override
  String get setupRemoteRestoreHelp =>
      'Nhập cấu hình đã xuất từ Kiosk Satellite và bỏ qua phần còn lại của trình hướng dẫn này.';

  @override
  String get setupFinishOnDevice => 'Hoàn tất trên thiết bị';

  @override
  String get setupFinishOnDeviceHelp =>
      'Cấu hình đã được nhập. Hãy trả lời các lời nhắc cấp quyền trên màn hình máy tính bảng - trang này sẽ tự động tiếp tục khi bảng điều khiển tải xong.';

  @override
  String get setupBackupObject => 'Bản sao lưu phải chứa một đối tượng JSON.';

  @override
  String get setupBackupKind =>
      'Đây không phải là tập tin cấu hình của Kiosk Satellite.';

  @override
  String get setupBackupSettings => 'Bản sao lưu không chứa cài đặt nào.';

  @override
  String get setupServiceHelp =>
      'Giữ ứng dụng hoạt động khi tắt màn hình hoặc khi có ứng dụng khác ở phía trước, giúp duy trì kết nối Home Assistant và các tính năng khác như phát hiện chuyển động và proxy Bluetooth. Các quyền bên dưới là tùy chọn nhưng được khuyến nghị: mỗi quyền giúp ứng dụng duy trì hoạt động khi màn hình tắt.';

  @override
  String get setupBatteryMissing =>
      'Android có thể tạm dừng ứng dụng khi tắt màn hình, làm ngắt kết nối Home Assistant theo.';

  @override
  String get setupOverlayMissing =>
      'Nếu không có quyền này, dịch vụ không thể khởi chạy lại kiosk sau sự cố.';

  @override
  String get setupVoiceDetected => 'Đã phát hiện Voice Satellite';

  @override
  String get setupVoiceHelp =>
      'Phiên bản Home Assistant này đang chạy tích hợp Voice Satellite. Hãy chọn satellite tương ứng với kiosk này, sau đó xem lại các cài đặt của nó. Mọi thứ đều có thể thay đổi sau.';

  @override
  String get setupNoSatellites => 'Không tìm thấy satellite nào';

  @override
  String get setupNoSatellitesHelp =>
      'Thêm một assist satellite trong tích hợp Voice Satellite, hoặc tiếp tục mà không cần chọn và chọn trên bảng điều khiển sau.';

  @override
  String get setupNewSatelliteHelp =>
      'Nếu đây là thiết bị mới, hãy tạo một thực thể satellite mới trong Home Assistant trước: Cài đặt → Thiết bị & Dịch vụ → Voice Satellite → Thêm mục nhập. QUAN TRỌNG: Hai thiết bị không được dùng chung một thực thể.';

  @override
  String get setupApplyRecommended => 'Áp dụng tất cả cài đặt được đề xuất';

  @override
  String get setupRecommendedHelp =>
      'Các cài đặt tối ưu cho chức năng và tích hợp Voice Satellite đầy đủ.';

  @override
  String get setupVoiceRequired => 'Bắt buộc bởi Voice Satellite';

  @override
  String get setupMicrophoneAccess => 'Quyền truy cập micrô';

  @override
  String get setupNativeWakeWord => 'Nhận diện từ đánh thức gốc';

  @override
  String get setupPullRefresh => 'Kéo để làm mới';

  @override
  String get setupAutoplay => 'Tự động phát âm thanh và video';

  @override
  String get setupVoiceSkipped => 'Chưa cài đặt, đã bỏ qua';

  @override
  String get setupVoiceLead =>
      'Biến kiosk này thành trợ lý giọng nói cho Home Assistant. Mọi thứ đều có thể thay đổi sau.';

  @override
  String get setupVoiceAddAgainHint =>
      'Sau khi thiết lập, hãy thêm kiosk này trong Home Assistant tại mục Cài đặt, Thiết bị & dịch vụ, nơi thiết bị hiển thị ở mục đã phát hiện. Nếu Home Assistant đã từng thêm thiết bị trước đó, hệ thống sẽ yêu cầu Khóa mã hóa mới từ trang ESPHome.';

  @override
  String get setupRecommendedWall =>
      'Các cài đặt phù hợp cho kiosk treo tường.';

  @override
  String get setupVoiceFound => 'Đã tìm thấy tích hợp Voice Satellite';

  @override
  String get setupVoiceFoundHelp =>
      'Voice Satellite hiện chạy trực tiếp bên trong Kiosk Satellite. Hãy chuyển đổi để giữ lại từ đánh thức, trợ lý và giao diện của một trong các satellite thuộc tích hợp thay vì thiết lập lại từ đầu.';

  @override
  String get setupVoiceMigrated => 'Đã chuyển đổi từ tích hợp Voice Satellite';

  @override
  String get setupVoiceMigratedHelp =>
      'Kiosk này tiếp quản các cài đặt của satellite cũ.';

  @override
  String get setupVoicePipelineHelp =>
      'Quy trình Assist phản hồi từ đánh thức.';

  @override
  String get setupVoiceEngineHelp => 'Bộ máy lắng nghe từ đánh thức.';

  @override
  String get setupRemoteHeading => 'Quản trị từ xa';

  @override
  String get setupTitle => 'Thiết lập\nKiosk Satellite';

  @override
  String get setupWelcomeLead =>
      'Biến máy tính bảng này thành kiosk Home Assistant. Quá trình thiết lập chỉ mất vài phút và trình hướng dẫn này sẽ đồng hành cùng bạn.';

  @override
  String get setupDeviceName => 'Tên thiết bị';

  @override
  String get setupDeviceNameHelp =>
      'Tên gọi của kiosk này trong Home Assistant, trong trang quản trị từ xa và trên mạng. Bạn có thể thay đổi bất cứ lúc nào trong Cài đặt, Thiết bị.';

  @override
  String get setupEnableRemote => 'Bật quản trị từ xa';

  @override
  String get setupEnableRemoteHelp =>
      'Tiếp tục quản lý kiosk này từ trình duyệt web sau khi thiết lập, giúp việc dán mã thông báo truy cập Home Assistant dễ dàng hơn nhiều.';

  @override
  String get setupRemotePassword => 'Mật khẩu quản trị từ xa';

  @override
  String get setupRestoreHeading => 'Khôi phục bản sao lưu';

  @override
  String get setupRestore => 'Khôi phục từ tập tin cấu hình';

  @override
  String get setupRestoreHelp =>
      'Nhập cấu hình đã xuất từ Kiosk Satellite và bỏ qua phần còn lại của trình hướng dẫn này. Cài đặt, bảng điều khiển và phiên đăng nhập đều được khôi phục.';

  @override
  String get setupServicePermissions => 'Các quyền dịch vụ được khuyến nghị';

  @override
  String get setupPasswordShort => 'Mật khẩu quá ngắn';

  @override
  String get setupPasswordMinimum => 'Sử dụng ít nhất 4 ký tự.';

  @override
  String setupRemoteAddress(String address) {
    return 'Bạn có thể tiếp tục thiết lập từ xa bằng trình duyệt web tại $address, bất kể công tắc phía trên có bật hay không.';
  }

  @override
  String get remoteWelcomeTitle => 'Chào mừng đến với Kiosk Satellite';

  @override
  String get remoteWelcomePassword =>
      'Máy tính bảng này đang chờ thiết lập. Trước tiên, hãy bảo vệ trang quản trị từ xa này bằng mật khẩu.';

  @override
  String get remoteWelcomeReady =>
      'Máy tính bảng này đang chờ thiết lập. Mật khẩu quản trị từ xa đã được đặt; hãy nhập mật khẩu mới tại đây nếu muốn thay đổi.';

  @override
  String get remoteInitialPassword => 'Mật khẩu quản trị (tối thiểu 4 ký tự)';

  @override
  String get remoteNewPassword =>
      'Mật khẩu quản trị mới (để trống nếu giữ nguyên mật khẩu hiện tại)';

  @override
  String get intercomBuiltinRing => 'Chuông tích hợp sẵn';

  @override
  String get intercomBuiltinChime => 'Âm báo tích hợp sẵn';

  @override
  String intercomMissingFile(String file) {
    return '$file (bị thiếu)';
  }

  @override
  String get intercomAddSound => 'Thêm âm thanh';

  @override
  String get intercomCopySoundHelp =>
      'Sao chép tập tin âm thanh từ thiết bị này vào thư mục âm thanh.';

  @override
  String get intercomUploadSoundHelp =>
      'Tải lên tập tin âm thanh từ máy tính này vào thư mục âm thanh.';

  @override
  String get intercomUpload => 'Tải lên';

  @override
  String get intercomUploading => 'Đang tải lên…';

  @override
  String get intercomUnsupportedSound => 'Âm thanh không được hỗ trợ';

  @override
  String get intercomChooseSound =>
      'Âm thanh không được hỗ trợ: hãy chọn tập tin MP3, OGG, WAV, FLAC, M4A hoặc AAC.';

  @override
  String get intercomCopyFailed => 'Không thể sao chép tập tin';

  @override
  String intercomUploadFailed(String error) {
    return 'Tải lên thất bại: $error';
  }

  @override
  String intercomSaveFailed(String error) {
    return 'Chưa lưu: $error';
  }

  @override
  String get intercomSoundFilename => 'Nhập tên tập tin, không nhập đường dẫn.';

  @override
  String get intercomSoundFormats =>
      'Chọn tập tin MP3, OGG, WAV, FLAC, M4A hoặc AAC.';

  @override
  String voiceMatchEnrollTitle(String name) {
    return 'Đang đăng ký giọng nói cho $name';
  }

  @override
  String get voiceMatchEnrollStarting => 'Đang chuẩn bị…';

  @override
  String get voiceMatchEnrollReading => 'Hãy đọc to đoạn văn này';

  @override
  String voiceMatchEnrollSeconds(String seconds, String target) {
    return '$seconds / $target giây';
  }

  @override
  String get voiceMatchEnrollOtherVoice =>
      'Có giọng nói khác đang nói. Phần đó sẽ được bỏ qua.';

  @override
  String get voiceMatchEnrollSaving => 'Đang lưu…';

  @override
  String get voiceMatchEnrollStop => 'Dừng';

  @override
  String get voiceMatchEnrollTipWalk => 'Đi bộ chậm rãi quanh phòng';

  @override
  String get voiceMatchEnrollTipTurn => 'Thỉnh thoảng quay mặt đi khỏi kiosk';

  @override
  String get voiceMatchEnrollTipTalk => 'Nói theo cách bạn thường ra lệnh';

  @override
  String voiceMatchEnrollDone(String name) {
    return 'Đã đăng ký giọng nói cho $name';
  }

  @override
  String voiceMatchEnrollDoneDetail(String seconds) {
    return 'Đã thêm $seconds giây giọng nói.';
  }

  @override
  String get voiceMatchEnrollFailed => 'Chưa lưu dữ liệu nào';

  @override
  String get voiceMatchEnrollTooShort =>
      'Thời lượng giọng nói quá ngắn để lưu. Hãy đọc ít nhất 10 giây.';

  @override
  String get voiceMatchEnrollLost => 'Đã mất kết nối tới Voice Match.';

  @override
  String get voiceMatchEnrollNoMic => 'Micrô không khả dụng.';

  @override
  String get voiceMatchEnrollStopped =>
      'Đã dừng trước khi ghi âm được nội dung nào.';

  @override
  String get voiceMatchEnrollPassage1 => 'Bật đèn phòng bếp lên.';

  @override
  String get voiceMatchEnrollPassage2 => 'Đặt hẹn giờ mười phút.';

  @override
  String get voiceMatchEnrollPassage3 => 'Thời tiết ngày mai thế nào?';

  @override
  String get voiceMatchEnrollPassage4 =>
      'Thêm sữa và trứng vào danh sách mua sắm.';

  @override
  String get voiceMatchEnrollPassage5 =>
      'Mở một bản nhạc nhẹ nhàng ở phòng khách.';

  @override
  String get voiceMatchEnrollPassage6 =>
      'Buổi sáng trời lạnh nên chúng tôi ở trong nhà và làm bánh kếp.';

  @override
  String get voiceMatchEnrollPassage7 =>
      'Sau đó chúng tôi đi dạo ra công viên và ngắm lũ chó đuổi nhau trên bãi cỏ.';

  @override
  String get voiceMatchEnrollPassage8 =>
      'Vào buổi tối, gió bắt đầu thổi mạnh và chúng tôi nhóm lửa sưởi ấm.';

  @override
  String get voiceMatchEnrollPassage9 => 'Tắt hết đèn ở tầng dưới đi.';

  @override
  String get voiceMatchEnrollPassage10 => 'Bây giờ ở Tokyo là mấy giờ?';

  @override
  String get voiceMatchEnrollPassage11 =>
      'Nhắc tôi gọi cho nha sĩ vào thứ Hai.';

  @override
  String get voiceMatchEnrollPassage12 => 'Lái xe ra sân bay mất bao lâu?';

  @override
  String get voiceMatchEnrollPassage13 => 'Tạm dừng nhạc.';

  @override
  String get voiceMatchEnrollPassage14 => 'Chúc ngủ ngon.';

  @override
  String get voiceNoticeError => 'Lỗi Voice Satellite';

  @override
  String get voiceNoticeWarning => 'Cảnh báo Voice Satellite';

  @override
  String get voiceNoticeNotice => 'Thông báo Voice Satellite';

  @override
  String get voiceNoticeTts => 'Chuyển văn bản thành giọng nói';

  @override
  String get voiceNoticeAssistPipeline => 'Quy trình Assist';

  @override
  String voiceNoticePipeline(String name) {
    return 'Quy trình \"$name\"';
  }

  @override
  String get voiceNoticeMicUnavailable => 'Micrô không khả dụng.';

  @override
  String get voiceNoticeNotConnected =>
      'Home Assistant chưa được kết nối với kiosk này.';

  @override
  String get voiceNoticeConnectionLost =>
      'Đã mất kết nối tới Home Assistant. Đang tự động kết nối lại.';

  @override
  String get voiceNoticePlayback => 'Không thể phát âm thanh trên thiết bị.';

  @override
  String get voiceNoticeWatchdog =>
      'Không có phản hồi từ Home Assistant sau khi bạn nói xong. Quy trình xử lý có thể đang bị treo.';

  @override
  String get voiceNoticeRefused => 'Home Assistant không thể khởi động trợ lý.';

  @override
  String get voiceNoticeUnexpected =>
      'Đã xảy ra lỗi quy trình không mong muốn.';

  @override
  String get voiceNoticeMicBlocked =>
      'Quyền truy cập micrô bị chặn. Hãy cho phép quyền này cho Kiosk Satellite trong cài đặt Android.';

  @override
  String get voiceNoticeMicDeclined =>
      'Quyền truy cập micrô bị từ chối nên không thể nghe từ đánh thức.';

  @override
  String get voiceNoticeMicLost => 'Micrô đã ngừng hoạt động.';

  @override
  String get voiceNoticeModels => 'Không thể tải các mô hình từ đánh thức.';

  @override
  String get voiceNoticeCrashed =>
      'Trình phát hiện từ đánh thức liên tục gặp sự cố trên thiết bị này nên đã bị dừng.';

  @override
  String voiceFinancialOpen(String value) {
    return 'Mở cửa: $value';
  }

  @override
  String voiceFinancialHigh(String value) {
    return 'Cao nhất: $value';
  }

  @override
  String voiceFinancialLow(String value) {
    return 'Thấp nhất: $value';
  }

  @override
  String voiceFinancialHigh24h(String value) {
    return 'Cao nhất 24 giờ: $value';
  }

  @override
  String voiceFinancialLow24h(String value) {
    return 'Thấp nhất 24 giờ: $value';
  }

  @override
  String voiceFinancialMarketCap(String value) {
    return 'Vốn hóa: $value';
  }

  @override
  String get voiceTimerDefaultName => 'Hẹn giờ';

  @override
  String get voiceTimerDrag => 'Kéo để di chuyển các bộ hẹn giờ';

  @override
  String get voiceTimerPauseHint =>
      'Chạm để tạm dừng. Chạm hai lần để hủy. Kéo để di chuyển.';

  @override
  String get voiceTimerResumeHint =>
      'Chạm để tiếp tục. Chạm hai lần để hủy. Kéo để di chuyển.';

  @override
  String get voiceTimerCancel => 'Hủy hẹn giờ';

  @override
  String get voiceTimerActionError =>
      'Không thể thay đổi bộ hẹn giờ. Hãy kiểm tra kết nối và cập nhật Voice Satellite nếu cần.';

  @override
  String get voiceTimerFinished => 'Đã hết giờ';

  @override
  String get voiceTimerDismissHint => 'Chạm để tắt cảnh báo hẹn giờ.';

  @override
  String get voiceTimersViewTitle => 'Hẹn giờ';

  @override
  String get voiceTimersEmpty => 'Không có bộ hẹn giờ nào';

  @override
  String get voiceTimerPause => 'Tạm dừng';

  @override
  String get voiceTimerResume => 'Tiếp tục';

  @override
  String get voiceTimerDismiss => 'Bỏ qua';

  @override
  String get voiceTimerTimesUp => 'Hết giờ';

  @override
  String get voiceTimerPaused => 'Đã tạm dừng';

  @override
  String get voiceTimersShareNone => 'Chưa chọn kiosk nào';

  @override
  String get voiceTimersShareEmpty =>
      'Không tìm thấy kiosk nào khác. Hãy bật quản trị từ xa và Tìm kiosk khác trên từng thiết bị.';

  @override
  String get voiceTimersShareOffline => 'Ngoại tuyến';

  @override
  String get timersVoiceSection => 'Hẹn giờ bằng giọng nói';

  @override
  String get timersVoiceManage => 'Quản lý hẹn giờ bằng Voice Satellite';

  @override
  String get timersVoiceHint =>
      'Hoạt động mà không cần bản thiết kế hoặc tác nhân hội thoại LLM.';

  @override
  String get voiceTimersShareSearch => 'Tìm kiếm kiosk';

  @override
  String get voiceTimerSetATimer => 'Đặt hẹn giờ';

  @override
  String get voiceTimerEditTimer => 'Sửa hẹn giờ';

  @override
  String get voiceTimerName => 'Tên';

  @override
  String get voiceTimerHours => 'Giờ';

  @override
  String get voiceTimerMinutes => 'Phút';

  @override
  String get voiceTimerSeconds => 'Giây';

  @override
  String get voiceTimerStartFailed => 'Không thể bắt đầu hẹn giờ.';

  @override
  String get timersManage => 'Quản lý hẹn giờ';

  @override
  String get voiceTimerStartUnavailable =>
      'Bật Voice Satellite trên kiosk này để đặt hẹn giờ tại đây.';
}
