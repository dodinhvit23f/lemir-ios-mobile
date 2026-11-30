import Foundation
import LemirCore
import LemirFeatures

extension Messages {
    static func title(_ gender: Gender) -> String {
        switch gender {
        case .male: String(localized: "Nam")
        case .female: String(localized: "Nữ")
        case .other: String(localized: "Khác")
        }
    }

    static func title(_ role: Role) -> String {
        switch role {
        case .admin: String(localized: "Quản trị")
        case .manager: String(localized: "Quản lý")
        case .user: String(localized: "Nhân viên")
        case .florist: String(localized: "Thợ hoa")
        case .sale: String(localized: "Kinh doanh")
        }
    }

    static func text(_ issue: CustomerIssue) -> String {
        switch issue {
        case .missingName: String(localized: "Vui lòng nhập tên khách hàng")
        case .missingPhone: String(localized: "Vui lòng nhập ít nhất một số điện thoại")
        case .missingGender: String(localized: "Vui lòng chọn giới tính")
        case .incompleteSpecialDay: String(localized: "Ngày đặc biệt cần có cả ngày và nội dung")
        }
    }

    static func text(_ issue: ProductIssue) -> String {
        switch issue {
        case .missingName: String(localized: "Vui lòng nhập tên sản phẩm")
        case .missingPrice: String(localized: "Vui lòng nhập giá lớn hơn 0")
        case .missingCeremonyPrice: String(localized: "Vui lòng nhập giá ngày lễ lớn hơn 0")
        case .missingCategory: String(localized: "Chọn ít nhất một danh mục")
        case .missingImage: String(localized: "Thêm ít nhất một ảnh")
        }
    }

    static func text(_ message: SaveMessage) -> String {
        switch message {
        case .conflict:
            String(localized: "Dữ liệu đã được người khác thay đổi. Thay đổi của bạn chưa được lưu.")
        case .uploadFailed: String(localized: "Một số ảnh tải lên thất bại. Bấm lưu để thử lại.")
        case .outcomeUnknown:
            String(localized: "Không rõ dữ liệu đã được lưu chưa. Hãy kiểm tra danh sách trước khi thử lại.")
        case let .failure(error): text(error)
        }
    }

    static func text(_ issue: EmployeeIssue) -> String {
        switch issue {
        case .missingFullName: String(localized: "Vui lòng nhập họ và tên")
        case .missingEmail: String(localized: "Vui lòng nhập email")
        case .invalidEmail: String(localized: "Email không hợp lệ")
        case .missingFacility: String(localized: "Chọn ít nhất một chi nhánh")
        case .missingUserName: String(localized: "Vui lòng nhập tên tài khoản")
        case let .password(problem): text(problem)
        }
    }

    static func text(_ issue: CredentialResetIssue) -> String {
        switch issue {
        case let .password(problem): text(problem)
        case .incompleteCode: String(localized: "Mã OTP gồm 6 chữ số")
        case .wrongCode: String(localized: "Sai mã OTP")
        case let .failure(error): text(error)
        }
    }

    static func text(_ issue: AdminAttendanceIssue) -> String {
        switch issue {
        case .missingEmployee: String(localized: "Vui lòng chọn nhân viên")
        case .missingShift: String(localized: "Chọn ca làm việc")
        case .missingFacility: String(localized: "Vui lòng chọn cơ sở")
        case .missingCheckIn: String(localized: "Vui lòng nhập giờ vào")
        case .dayInFuture: String(localized: "Ngày chấm công không được ở tương lai")
        case .checkOutNotAfterCheckIn: String(localized: "Giờ ra phải sau giờ vào")
        case .missingReason: String(localized: "Vui lòng nhập lý do")
        case let .reasonTooLong(maximum): String(localized: "Lý do quá dài (tối đa \(maximum) ký tự)")
        case .nothingChanged: String(localized: "Chưa có thay đổi nào")
        case .missingShiftName: String(localized: "Tên ca làm việc không được để trống")
        case .rangeNotInFuture: String(localized: "Khoảng ngày phân ca phải bắt đầu từ ngày mai")
        case let .rangeTooLong(days): String(localized: "Chỉ phân ca tối đa \(days) ngày")
        case .noAssignments: String(localized: "Chọn ca cho ít nhất một nhân viên")
        }
    }

    static func toast(_ message: AdminAttendanceMessage) -> (String, Toast.Kind) {
        switch message {
        case let .invalid(issue): (text(issue), .error)
        case .saved: (String(localized: "Đã lưu"), .success)
        case .queued: (String(localized: "Đã gửi. Dữ liệu sẽ cập nhật sau ít phút."), .info)
        case let .failure(error): (text(error), .error)
        }
    }

    /// Names of the fields in the order change log.
    static func changeLogField(_ field: String) -> String {
        switch field {
        case "actualPrice": String(localized: "Giá niêm yết")
        case "bannerContent": String(localized: "Nội dung banner")
        case "clientName": String(localized: "Tên người đặt")
        case "clientPhone": String(localized: "Số điện thoại người đặt")
        case "clientSocialLink": String(localized: "Đường dẫn mạng xã hội")
        case "clientSource": String(localized: "Nguồn khách hàng")
        case "deliveryAddress": String(localized: "Địa chỉ giao")
        case "deliveryFee": String(localized: "Phí giao hàng")
        case "deliveryDate": String(localized: "Ngày giao")
        case "depositAmount": String(localized: "Số tiền đặt cọc")
        case "discount": String(localized: "Chiết khấu")
        case "orderDescription": String(localized: "Mô tả đơn hàng")
        case "receiver": String(localized: "Tên người nhận")
        case "receiverPhone": String(localized: "Số điện thoại người nhận")
        case "remainingAmount": String(localized: "Số tiền còn lại")
        case "remark": String(localized: "Ghi chú")
        case "salePrice": String(localized: "Giá bán ra")
        case "samplePictureLink": String(localized: "Ảnh mẫu")
        case "vatFee": String(localized: "Phí VAT")
        case "totalAmount": String(localized: "Tổng giá trị đơn hàng")
        case "deliveryStartRange": String(localized: "Thời gian giao sớm nhất")
        case "deliveryEndRange": String(localized: "Thời gian giao muộn nhất")
        case "deliveryFeeOption": String(localized: "Bên trả phí vận chuyển")
        case "vatFeeOption": String(localized: "Phần trăm VAT")
        default: field
        }
    }
}
