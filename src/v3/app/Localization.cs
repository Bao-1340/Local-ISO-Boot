using System;
using System.Collections.Generic;
using System.Linq;

namespace BaoNMT.BootLocalISO {
    internal static class Language {
        internal static readonly Dictionary<string,string> Vietnamese = new Dictionary<string,string>(StringComparer.Ordinal) {
            {"Overview","Tổng quan"},{"System overview","Tổng quan hệ thống"},{"ISO Library","Thư viện ISO"},{"Firmware","Boot UEFI"},{"Diagnostics","Chẩn đoán"},{"Settings","Cài đặt"},{"Licenses","Giấy phép"},
            {"Activity log","Nhật ký hoạt động"},{"Export details","Xuất log chi tiết"},{"READY","SẴN SÀNG"},{"Not checked","Chưa kiểm tra"},{"Enabled","Đang bật"},{"Disabled","Đã tắt"},{"HEALTHY","Hoạt động tốt"},{"READY FOR INSTALL","Có thể cài đặt"},{"Not installed","Chưa cài đặt"},{"Check required","Cần kiểm tra"},
            {"Boot mode","Chế độ khởi động"},{"Secure Boot","Secure Boot"},{"EFI free space","Dung lượng EFI trống"},{"Boot entry","Mục khởi động"},
            {"Boot to Local ISO Boot Menu","Khởi động vào menu Local ISO Boot"},{"Check EFI","Kiểm tra EFI"},{"Repair EFI","Sửa lỗi EFI"},{"Refresh","Làm mới"},{"Install","Cài đặt"},
            {"Boot engine storage · fixed, decrypted NTFS GPT volume","Ổ lưu bộ khởi động · NTFS, GPT, không mã hóa"},
            {"Select a storage drive and run Check EFI.","Chọn ổ lưu trữ và bấm Kiểm tra EFI."},
            {"Status","Trạng thái"},{"Move engine","Chuyển ổ lưu trữ"},{"Backup EFI","Sao lưu EFI"},{"Restore backup","Khôi phục sao lưu"},{"Full diagnostics","Chẩn đoán đầy đủ"},{"Boot requests","Lịch sử khởi động"},{"Apply boot name","Đổi tên Boot Menu"},{"Check for updates","Kiểm tra cập nhật"},{"View licenses","Xem giấy phép"},
            {"Scan folder","Quét thư mục"},{"Cancel","Hủy"},{"Inspect ISO","Kiểm tra ISO"},{"Open folder","Mở thư mục"},{"Name","Tên file"},{"Size","Dung lượng"},{"Path","Đường dẫn"},
            {"Choose a folder or drive. Inspection is read-only and does not guarantee boot compatibility.","Chọn thư mục hoặc ổ đĩa. Việc kiểm tra chỉ đọc, không đảm bảo ISO khởi động được."},
            {"Manage LocalISO Boot's EFI files and entry. Other boot entries are preserved.","Quản lý file EFI và mục khởi động của LocalISO Boot. Giữ nguyên các mục khởi động khác."},
            {"Move boot engine to another eligible drive. The old image is removed only after verified commit.","Chuyển bộ khởi động sang ổ đủ điều kiện. Chỉ xóa bản cũ sau khi xác minh thành công."},
            {"Inspect UEFI, GPT, encryption eligibility, EFI space and owned firmware variables. Logs are local until you export them.","Kiểm tra UEFI, GPT, mã hóa, dung lượng EFI và mục khởi động quản lý. Nhật ký chỉ lưu trên máy."},
            {"Boot history records one-time boot requests from Windows, not proof that a particular ISO reached its desktop. Export the log to share a fault report.","Lịch sử ghi yêu cầu khởi động một lần từ Windows, không xác nhận ISO đã chạy thành công. Xuất log khi cần báo lỗi."},
            {"Custom Boot Menu name (v2.0 is appended automatically).","Tên tùy chỉnh trong Boot Menu (tự thêm v2.0)."},
            {"Project direction, development and testing: BaoNMT. Technical implementation: Codex 6.2 Sol.","Ý tưởng, phát triển và kiểm thử: BaoNMT. Thực thi: Codex 6.2 Sol."},
            {"Restart this computer now? Save all open work. A one-time UEFI BootNext request will be created; the permanent boot order is not changed.","Khởi động lại máy ngay? Hãy lưu công việc đang mở. Chỉ đặt yêu cầu khởi động UEFI một lần, không đổi thứ tự boot mặc định."},
            {"Repair the verified installation and recover an interrupted operation?","Sửa bản cài đã xác minh và khôi phục thao tác bị gián đoạn?"},
            {"Remove LocalISO Boot's EFI entry and engine files? Other boot entries and ISO files are preserved.","Gỡ mục EFI và bộ khởi động LocalISO Boot? Giữ nguyên các mục khởi động khác và file ISO."},
            {"Install LocalISO Boot on the selected drive? Back up recovery media and BitLocker recovery keys first. No repartitioning.","Cài LocalISO Boot vào ổ đã chọn? Hãy sao lưu phương tiện cứu hộ và khóa khôi phục BitLocker trước. Không chia lại phân vùng."},
            {"Move the boot engine to the selected drive? Do not interrupt the operation.","Chuyển bộ khởi động sang ổ đã chọn? Không làm gián đoạn thao tác."},
            {"Restore the matching v2 recovery backup? The app will never overwrite a foreign boot entry.","Khôi phục bản sao lưu v2 tương ứng? Ứng dụng không ghi đè mục boot khác."},
            {"Rename only the verified v2 firmware entry?","Chỉ đổi tên mục khởi động v2 đã xác minh?"},
            {"Wait for the EFI operation to finish.","Vui lòng đợi thao tác EFI hoàn tất."},{"Select ISO directory or drive","Chọn thư mục ISO hoặc ổ đĩa"},{"Open GitHub releases?","Mở trang phát hành GitHub?"},
            {"Check","Kiểm tra EFI"},{"Upgrade","Nâng cấp"},{"Repair","Sửa lỗi EFI"},{"Uninstall","Gỡ cài đặt"},{"Move","Chuyển ổ lưu trữ"},{"Rename","Đổi tên Boot Menu"},{"BootNext","Khởi động lần tới"},{"Backup","Sao lưu EFI"},{"Restore","Khôi phục"},{"History","Lịch sử khởi động"},
            {"Boot engine storage — fixed, decrypted NTFS GPT volume","Ổ lưu bộ khởi động — NTFS, GPT, không mã hóa"},
            {"Help","Trợ giúp"},{"About","Giới thiệu"},{"How to boot","Cách vào Boot Menu"},{"Setting History","Lịch sử cài đặt"},{"Probe","Kiểm tra trạng thái"},
            {"INSTALLATION STATUS","TRẠNG THÁI CÀI ĐẶT"},{"INSTALLED","ĐÃ CÀI ĐẶT"},{"NOT INSTALLED","CHƯA CÀI ĐẶT"},{"CHECKING INSTALLATION","ĐANG KIỂM TRA"},{"NEEDS ATTENTION","CẦN KIỂM TRA LẠI"},
            {"Boot entry and engine verified.","Đã xác minh mục boot và bộ khởi động."},{"Install LocalISO Boot to enable restart.","Cài LocalISO Boot để bật chức năng khởi động lại."},{"Verifying EFI entry and boot engine...","Đang xác minh mục EFI và bộ khởi động..."},{"Run Check EFI or Repair before rebooting.","Kiểm tra EFI hoặc sửa lỗi trước khi khởi động lại."},
            {"Install LocalISO Boot first","Cần cài đặt LocalISO Boot trước"},{"Checking installation...","Đang kiểm tra cài đặt..."},{"Verify installation first","Cần xác minh cài đặt trước"},
            {"Boot ISO images from your internal drive without a USB stick.","Khởi động ISO từ ổ cứng nội bộ mà không cần USB."},{"Project on GitHub","Dự án trên GitHub"},
            {"Restart and press the boot-menu key when the manufacturer's logo appears. Select LocalISO Boot v2.0 (or your custom name), then choose your ISO.","Khởi động lại, bấm phím Boot Menu khi thấy logo hãng. Chọn LocalISO Boot v2.0 (hoặc tên tùy chỉnh), sau đó chọn ISO."},
            {"Manufacturer","Hãng máy"},{"Boot menu key","Phím Boot Menu"},
            {"Keys vary by model. Acer may require F12 Boot Menu to be enabled; Lenovo may use the Novo button. Use the one-time menu, not a permanent boot-order change.","Phím tùy từng model. Acer có thể cần bật F12 Boot Menu; Lenovo có thể dùng nút Novo. Dùng menu một lần, không đổi thứ tự boot mặc định."},
            {"Do not format the partition containing the ISO you are currently using. Keep independent recovery media available.","Không format phân vùng chứa ISO đang sử dụng. Luôn giữ phương tiện cứu hộ độc lập."},
            {"Details saved locally.","Đã lưu log kỹ thuật trên máy."},{"Details could not be saved.","Không lưu được log kỹ thuật."}
        };
        internal static string Translate(string value, bool vi) {
            if (value==null) return null;
            string translated;
            if (Vietnamese.TryGetValue(value,out translated)) return vi?translated:value;
            if (!vi) foreach(var pair in Vietnamese) if(pair.Value==value) return pair.Key;
            return value;
        }
    }
}
