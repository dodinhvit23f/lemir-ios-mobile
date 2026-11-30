import Foundation
import LemirCore
import LemirFeatures

/// All wording for values produced by the package. Vietnamese is the source
/// language of the String Catalog.
enum Messages {

    // MARK: Errors

    static func text(_ error: AppError) -> String {
        switch error {
        case .offline: String(localized: "Không có kết nối mạng. Vui lòng thử lại.")
        case .unauthorized: String(localized: "Phiên đăng nhập đã hết hạn.")
        case .forbidden: String(localized: "Bạn không có quyền thực hiện thao tác này.")
        case .conflict: String(localized: "Dữ liệu đã được người khác thay đổi. Vui lòng tải lại.")
        case let .notFound(code): code.flatMap(codeText) ?? String(localized: "Không tìm thấy dữ liệu.")
        case let .rejected(codes, fields): rejection(codes: codes, fields: fields)
        case let .server(status): String(localized: "Máy chủ đang gặp sự cố (mã \(status)).")
        case .invalidResponse: String(localized: "Phản hồi từ máy chủ không hợp lệ.")
        case .outcomeUnknown:
            String(localized: "Mất kết nối khi đang gửi. Hãy kiểm tra lại trước khi thử lại.")
        case .cancelled: String(localized: "Đã hủy.")
        case let .configuration(name): String(localized: "Ứng dụng thiếu cấu hình \(name).")
        }
    }

    private static func rejection(codes: [String], fields: [String: String]) -> String {
        for code in codes + fields.values.sorted() {
            if let text = codeText(code) { return text }
        }
        if !fields.isEmpty {
            let names = fields.keys.sorted().joined(separator: ", ")
            return String(localized: "Dữ liệu không hợp lệ: \(names)")
        }
        if let code = codes.first {
            return String(localized: "Yêu cầu không thành công (\(code)).")
        }
        return String(localized: "Yêu cầu không thành công.")
    }

    private static func codeText(_ code: String) -> String? {
        errorTexts[code]
    }

    private static let errorTexts: [String: String] = [
        "ERROR_AUTH_007": String(localized: "Sai tên đăng nhập hoặc mật khẩu"),
        "ERROR_AUTH_009": String(localized: "Không tìm thấy nhân viên"),
        "ERROR_AUTH_010": String(localized: "Tài khoản đã bị khóa"),
        "ERROR_AUTH_015": String(localized: "Sai mã OTP"),
        "ERROR_AUTH_017": String(localized: "Mật khẩu cũ không đúng"),
        "ERROR_AUTH_025": String(localized: "Mật khẩu quá ngắn"),
        "ERROR_AUTH_027": String(localized: "Bạn đã thử quá nhiều lần. Vui lòng thử lại sau."),
        "ERROR_ATTENDANCE_001": String(localized: "Không tìm thấy bản ghi chấm công"),
        "ERROR_ATTENDANCE_002": String(localized: "Không nằm trong khoảng cách cho phép"),
        "ERROR_ATTENDANCE_006": String(localized: "Cơ sở chưa được phân công cho bạn"),
        "ERROR_ATTENDANCE_007": String(localized: "Vui lòng chọn cơ sở"),
        "ERROR_ATTENDANCE_014": String(localized: "Vui lòng chọn ngày chấm công"),
        "ERROR_ATTENDANCE_015": String(localized: "Vui lòng nhập giờ vào"),
        "ERROR_ATTENDANCE_016": String(localized: "Ngày chấm công không được ở tương lai"),
        "ERROR_ATTENDANCE_017": String(localized: "Giờ ra phải sau giờ vào"),
        "ERROR_ATTENDANCE_018": String(localized: "Vui lòng nhập lý do"),
        "ERROR_ATTENDANCE_019": String(localized: "Lý do quá dài (tối đa 500 ký tự)"),
        "ERROR_ATTENDANCE_020": String(localized: "Vui lòng nhập lý do chấm công vào sớm"),
        "ERROR_ATTENDANCE_021": String(localized: "Vui lòng nhập lý do chấm công ra muộn"),
        "ERROR_ATTENDANCE_022": String(localized: "Tài khoản không thuộc LEMIR"),
        "ERROR_ATTENDANCE_024": String(localized: "Giờ bắt đầu phải trước giờ kết thúc"),
        "ERROR_ATTENDANCE_025": String(localized: "Làm thêm chỉ được ghi trong một ngày"),
        "ERROR_ATTENDANCE_026": String(localized: "Giờ kết thúc không được ở tương lai"),
        "ERROR_ATTENDANCE_027": String(localized: "Ngày này chưa có ca làm việc"),
        "ERROR_ATTENDANCE_028": String(localized: "Ngày này chưa chấm công ra, chưa thể ghi làm thêm"),
        "ERROR_ATTENDANCE_029": String(localized: "Giờ kết thúc phải trước hoặc bằng giờ chấm công ra"),
        "ERROR_ATTENDANCE_030": String(localized: "Giờ làm thêm không được trùng với ca làm việc"),
        "ERROR_ATTENDANCE_031": String(localized: "Giờ làm thêm bị trùng với một lần làm thêm khác"),
        "ERROR_ATTENDANCE_032": String(localized: "Không tìm thấy bản ghi làm thêm"),
        "ERROR_ATTENDANCE_033": String(localized: "Vui lòng nhập giờ bắt đầu"),
        "ERROR_ATTENDANCE_034": String(localized: "Vui lòng nhập giờ kết thúc"),
        "ERROR_ATTENDANCE_035": String(localized: "Giờ vào phải nằm trong ngày của bản ghi"),
        "ERROR_FACILITY_001": String(localized: "Không tìm thấy cơ sở"),
        "ERROR_FACILITY_004": String(localized: "Không xác định được vị trí"),
        "ERROR_FACILITY_005": String(localized: "Không xác định được vị trí"),
        "ERROR_FACILITY_008": String(localized: "Vui lòng chọn cơ sở"),
        "ERROR_FACILITY_009": String(localized: "Cơ sở đã ngừng hoạt động"),
        "ERROR_EMPLOYEE_002": String(localized: "Mã nhân viên đã tồn tại"),
        "ERROR_EMPLOYEE_003": String(localized: "Email đã tồn tại"),
        "ERROR_EMPLOYEE_013": String(localized: "Tên tài khoản đã tồn tại"),
        "ERROR_EMPLOYEE_015": String(localized: "Vui lòng chọn nhân viên"),
        "ERROR_SHIFT_001": String(localized: "Không tìm thấy ca làm việc"),
        "ERROR_SHIFT_002": String(localized: "Tên ca làm việc không được để trống"),
        "ERROR_SHIFT_003": String(localized: "Thời gian bắt đầu ca làm việc là bắt buộc"),
        "ERROR_SHIFT_004": String(localized: "Thời gian kết thúc ca làm việc là bắt buộc"),
        "ERROR_SHIFT_006": String(localized: "Tên ca làm việc đã tồn tại"),
        "ERROR_SHIFT_007": String(localized: "Ca làm việc không còn hoạt động"),
        "ERROR_SHIFT_008": String(localized: "Ngày phân ca phải ở tương lai"),
        "order_not_exist": String(localized: "Đơn hàng không tồn tại"),
        "order_status_not_exist": String(localized: "Trạng thái đơn không tồn tại"),
        "order_status_not_valid": String(localized: "Không thể chuyển đơn sang trạng thái này"),
        "order_delivery_date_not_valid": String(localized: "Thời gian giao hàng không hợp lệ"),
        "order_florist_not_assigned": String(localized: "Đơn chưa có thợ hoa"),
        "phone_duplicate": String(localized: "Số điện thoại đã tồn tại"),
        "customer_not_exist": String(localized: "Khách hàng không tồn tại"),
        "category_exist": String(localized: "Danh mục đã tồn tại"),
        "category_not_empty": String(localized: "Danh mục vẫn còn sản phẩm"),
        "product_not_found": String(localized: "Không tìm thấy sản phẩm"),
        "file_upload_not_valid_type": String(localized: "Định dạng ảnh không được hỗ trợ"),
        "file_upload_fail": String(localized: "Tải ảnh lên thất bại"),
    ]

    // MARK: Orders

    static func title(_ status: OrderStatus) -> String {
        switch status {
        case .pending: String(localized: "Chưa xử lý")
        case .preliminary: String(localized: "Sơ chế")
        case .inProcess: String(localized: "Đang xử lý")
        case .doneProcess: String(localized: "Đã xử lý")
        case .inDelivery: String(localized: "Khách duyệt")
        case .doneDelivery: String(localized: "Đã giao")
        case .cancel: String(localized: "Huỷ")
        case .inDebit: String(localized: "Nợ")
        case .done: String(localized: "Hoàn Thành")
        default: status.rawValue
        }
    }

    static func title(_ source: CustomerSource) -> String {
        switch source {
        case .facebook: "Facebook"
        case .instagram: "Instagram"
        case .zalo: "Zalo"
        case .tiktok: "TikTok"
        case .telegram: "Telegram"
        case .hotline: "Hotline"
        case .regularCustomer: String(localized: "Cửa Hàng")
        case .staff: String(localized: "Nhân Viên")
        case .email: String(localized: "Bắn Đơn")
        case .other: String(localized: "Khác")
        default: source.rawValue
        }
    }

    static func title(_ sort: OrderSort) -> String {
        switch sort {
        case .deliveryEarliest: String(localized: "Giờ giao hàng – sớm nhất trước")
        case .deliveryLatest: String(localized: "Giờ giao hàng – muộn nhất trước")
        case .deliveryDayDescending: String(localized: "Ngày giao")
        case .newestCreated: String(localized: "Ngày tạo")
        }
    }

    static func title(_ range: QuickRange) -> String {
        switch range {
        case .today: String(localized: "Hôm nay")
        case .tomorrow: String(localized: "Ngày mai")
        case .dayAfterTomorrow: String(localized: "Ngày kia")
        case .thisWeek: String(localized: "Tuần này")
        case .thisMonth: String(localized: "Tháng này")
        }
    }

    static func title(_ action: FloristAction) -> String {
        switch action {
        case .take: String(localized: "Nhận đơn")
        case .drop: String(localized: "Huỷ nhận đơn")
        case .done: String(localized: "Hoàn thiện đơn")
        case .support: String(localized: "Cộng tác")
        }
    }

    static func text(_ issue: OrderValidationIssue) -> String {
        switch issue {
        case .missingCustomerName: String(localized: "Chưa nhập tên khách hàng")
        case .missingCustomerPhone: String(localized: "Chưa nhập số điện thoại khách hàng")
        case .missingListPrice: String(localized: "Chưa nhập giá niêm yết")
        case .missingAddress: String(localized: "Chưa nhập địa chỉ giao hàng")
        case .missingImage: String(localized: "Thiếu file ảnh mẫu")
        case .missingSaleAccount: String(localized: "Nhân viên sale không được để rỗng")
        case .deliveryEndsBeforeStart: String(localized: "Ngày bắt đầu không thể muộn hơn ngày kết thúc")
        case let .tooManyImages(maximum): String(localized: "Tối đa \(maximum) ảnh")
        case let .addressTooLong(maximum): String(localized: "Địa chỉ dài quá \(maximum) ký tự")
        case let .bannerTooLong(maximum): String(localized: "Banner dài quá \(maximum) ký tự")
        case let .descriptionTooLong(maximum): String(localized: "Mô tả dài quá \(maximum) ký tự")
        case .negativeAmount: String(localized: "Số tiền không được âm")
        case .imagesNotUploaded: String(localized: "Ảnh chưa được tải lên")
        }
    }

    static func toast(_ message: OrderListMessage) -> (String, Toast.Kind) {
        switch message {
        case let .conflict(code):
            (String(localized: "Đơn \(code) vừa được người khác thay đổi. Đã tải lại."), .warning)
        case .zaloSent: (String(localized: "Đã gửi thông báo Zalo"), .success)
        case .zaloMissingFlorist: (String(localized: "Đơn chưa có thợ hoa để gửi thông báo"), .error)
        case let .failure(error): (text(error), .error)
        }
    }

    static func toast(_ message: OrderFormMessage) -> (String, Toast.Kind) {
        switch message {
        case let .invalid(issue): (text(issue), .error)
        case let .imagesSkipped(count):
            (String(localized: "Đã bỏ qua \(count) ảnh (quá giới hạn số lượng hoặc dung lượng)"), .warning)
        case .uploadFailed:
            (String(localized: "Một số ảnh tải lên thất bại. Bấm lưu để thử lại."), .error)
        case .conflict:
            (String(localized: "Đơn đã được người khác thay đổi. Thay đổi của bạn chưa được lưu."), .warning)
        case .outcomeUnknown:
            (String(localized: "Không rõ đơn đã được lưu chưa. Hãy kiểm tra danh sách đơn trước khi thử lại."), .warning)
        case .zaloSent: (String(localized: "Đã gửi thông báo Zalo"), .success)
        case .zaloMissingFlorist: (String(localized: "Đơn chưa có thợ hoa để gửi thông báo"), .error)
        case let .failure(error): (text(error), .error)
        }
    }

    // MARK: Notifications

    static func title(_ type: OrderEventType) -> String {
        switch type {
        case .created: String(localized: "Đơn hàng mới")
        case .cancelled: String(localized: "Đơn hàng đã hủy")
        case .paid: String(localized: "Đơn hàng đã thanh toán")
        case .taskedByFlorist: String(localized: "Thợ nhận đơn")
        case .supportedByFlorist: String(localized: "Thợ hỗ trợ đơn")
        case .preliminaryTaken: String(localized: "Thợ nhận làm sơ bộ")
        case .preliminaryDropped: String(localized: "Thợ bỏ làm sơ bộ")
        case .doneProcess: String(localized: "Đơn hàng hoàn thành")
        case .updated: String(localized: "Đơn hàng cập nhật")
        }
    }

    static func body(_ notification: OrderNotification) -> String {
        let code = notification.orderCode
        let actor = notification.actor
        let by = actor.isEmpty ? "" : String(localized: " bởi \(actor)")
        let who = actor.isEmpty ? String(localized: "Thợ") : actor
        return switch notification.type {
        case .created: String(localized: "Đơn \(code) được tạo\(by)")
        case .cancelled: String(localized: "Đơn \(code) đã bị hủy\(by)")
        case .paid: String(localized: "Đơn \(code) đã thanh toán\(by)")
        case .taskedByFlorist: String(localized: "\(who) nhận đơn \(code)")
        case .supportedByFlorist: String(localized: "\(who) hỗ trợ đơn \(code)")
        case .preliminaryTaken: String(localized: "\(who) nhận làm sơ bộ đơn \(code)")
        case .preliminaryDropped: String(localized: "\(who) bỏ làm sơ bộ đơn \(code)")
        case .doneProcess: String(localized: "Đơn \(code) đã hoàn thành\(by)")
        case .updated: String(localized: "Đơn \(code) được cập nhật\(by)")
        }
    }

    static func text(_ alert: OrderAlert) -> String {
        switch alert {
        case let .single(notification):
            body(notification)
        case let .summary(_, created, updated, cancelled):
            String(localized: "\(created) đơn hàng mới, \(updated) đơn hàng vừa cập nhật, \(cancelled) đơn hàng đã hủy")
        }
    }

    // MARK: Sign-in

    static func text(_ issue: SignInIssue) -> String {
        switch issue {
        case .missingUsername: String(localized: "Vui lòng nhập tên đăng nhập")
        case .missingPassword: String(localized: "Vui lòng nhập mật khẩu")
        case let .passwordTooShort(minimum): String(localized: "Mật khẩu phải có ít nhất \(minimum) ký tự")
        case .incompleteCode: String(localized: "Mã OTP gồm 6 chữ số")
        case .wrongCode: String(localized: "Sai mã OTP")
        case .challengeExpired: String(localized: "Phiên xác thực đã hết hạn. Vui lòng đăng nhập lại.")
        case .tooManyAttempts: String(localized: "Bạn đã thử quá nhiều lần. Vui lòng thử lại sau.")
        case let .failure(error): text(error)
        }
    }

    static func text(_ issue: PasswordIssue) -> String {
        switch issue {
        case .required: String(localized: "Vui lòng nhập mật khẩu")
        case let .tooShort(minimum): String(localized: "Mật khẩu phải có ít nhất \(minimum) ký tự")
        case let .tooLong(maximum): String(localized: "Mật khẩu tối đa \(maximum) ký tự")
        case .mustStartUppercase: String(localized: "Mật khẩu phải bắt đầu bằng chữ hoa")
        case .needsLowercase: String(localized: "Mật khẩu cần có chữ thường")
        case .needsDigit: String(localized: "Mật khẩu cần có chữ số")
        case .needsSymbol: String(localized: "Mật khẩu cần có ký tự đặc biệt")
        case .mismatch: String(localized: "Mật khẩu xác nhận không khớp")
        }
    }

    static func text(_ issue: ForgotPasswordIssue) -> String {
        switch issue {
        case .missingUsername: String(localized: "Vui lòng nhập tên đăng nhập")
        case let .password(problem): text(problem)
        case .incompleteCode: String(localized: "Mã OTP gồm 6 chữ số")
        case .wrongCode: String(localized: "Sai mã OTP")
        case let .failure(error): text(error)
        }
    }

    // MARK: Attendance

    static func text(_ block: CheckInBlock) -> String {
        switch block {
        case .waitingForLocation: String(localized: "Đang chờ quyền truy cập vị trí...")
        case .impreciseLocation: String(localized: "Hãy bật \"Vị trí chính xác\" cho Lemir trong Cài đặt")
        case .noFacility: String(localized: "Bạn chưa được phân công cơ sở nào")
        case .selectFacility: String(localized: "Chọn cơ sở")
        case .outOfRange: String(localized: "Bạn đang ở ngoài phạm vi cơ sở")
        case .noShift: String(localized: "Chưa có ca làm việc")
        case .selectShift: String(localized: "Chọn ca làm việc")
        }
    }

    static func text(_ problem: CheckInProblem) -> String {
        switch problem {
        case .invalidQR: String(localized: "Mã QR không hợp lệ")
        case .expiredQR: String(localized: "Mã QR đã hết hạn")
        case .facilityNotAssigned: String(localized: "Cơ sở trong mã QR chưa được phân công cho bạn")
        case .wrongFacility: String(localized: "Mã QR không khớp với cơ sở đã chọn")
        case let .tooFar(metres): String(localized: "Bạn đang cách cơ sở \(metres) m, ngoài phạm vi cho phép")
        case .reasonRequired: String(localized: "Vui lòng nhập lý do")
        case let .reasonTooLong(maximum): String(localized: "Lý do quá dài (tối đa \(maximum) ký tự)")
        case let .server(error): text(error)
        }
    }

    static func text(_ issue: OvertimeIssue) -> String {
        switch issue {
        case let .outsideWindow(days):
            String(localized: "Chỉ được ghi làm thêm trong \(days) ngày gần nhất")
        case .noRecord: String(localized: "Ngày này chưa có chấm công")
        case .noShift: String(localized: "Ngày này chưa có ca làm việc")
        case .noCheckOut: String(localized: "Ngày này chưa chấm công ra, chưa thể ghi làm thêm")
        case .missingTimes: String(localized: "Vui lòng nhập giờ bắt đầu và kết thúc")
        case .endNotAfterStart: String(localized: "Giờ kết thúc phải sau giờ bắt đầu")
        case .overlapsNextShift: String(localized: "Giờ kết thúc không được lấn sang ca kế tiếp")
        case .inFuture: String(localized: "Giờ kết thúc không được ở tương lai")
        case .slotTaken(.early): String(localized: "Ngày này đã có làm thêm đầu ca")
        case .slotTaken(.late): String(localized: "Ngày này đã có làm thêm cuối ca")
        case let .reasonTooLong(maximum): String(localized: "Lý do quá dài (tối đa \(maximum) ký tự)")
        }
    }

    static func toast(_ notice: AttendanceNotice) -> (String, Toast.Kind) {
        switch notice {
        case .checkedIn: (String(localized: "Chấm công thành công"), .success)
        case .checkedOut: (String(localized: "Chấm công ra thành công"), .success)
        case .stillProcessing:
            (String(localized: "Máy chủ đang xử lý. Kéo xuống để tải lại sau ít phút."), .info)
        case .unconfirmed:
            (String(localized: "Không rõ đã chấm công chưa. Hãy kiểm tra lịch sử trước khi chấm lại."), .warning)
        case .overtimeDeleted: (String(localized: "Đã xóa giờ làm thêm"), .success)
        case let .failure(error): (text(error), .error)
        case let .overtime(followUp):
            switch followUp {
            case .remembered:
                (String(localized: "Giờ làm thêm sẽ được ghi sau khi bạn chấm công ra"), .info)
            case let .logged(crossesMidnight):
                crossesMidnight
                    ? (String(localized: "Đã ghi làm thêm đến 24:00. Hãy ghi phần sau nửa đêm cho ngày hôm sau."), .warning)
                    : (String(localized: "Đã ghi giờ làm thêm"), .success)
            case .slotAlreadyTaken:
                (String(localized: "Ngày này đã có giờ làm thêm ở khung đó"), .warning)
            case .checkOutNotVisible:
                (String(localized: "Chưa ghi được làm thêm. Hãy ghi thủ công ở mục Làm Thêm."), .warning)
            case let .failed(error, _): (text(error), .error)
            }
        }
    }
}
