# Tiny Assets cho macOS

Nén PNG, JPEG, WebP và AVIF trên máy bằng libvips. Bản 0.2.5 dùng Blood và AppKit, chạy độc lập với Electron và Node. Không cần tài khoản hoặc API key để nén. Upload S3 là tùy chọn.

## Cài đặt và nâng cấp

Yêu cầu Apple Silicon, macOS 15 Sequoia trở lên. Dùng [bản 0.1.10](https://github.com/anhdd-kuro/tiny-assets/releases/tag/v0.1.10) nếu máy chạy macOS 13 hoặc 14.

```sh
brew install --cask anhdd-kuro/tap/tiny-assets
```

Để cập nhật, thoát Tiny Assets bằng ⌘Q rồi chạy `brew update` và `brew upgrade --cask anhdd-kuro/tap/tiny-assets`. Nếu Homebrew yêu cầu xác nhận nguồn, chạy `brew trust --cask anhdd-kuro/tap/tiny-assets`.

- App giữ bundle ID `dev.kuro.tinypng` và thư mục `~/Library/Application Support/Tiny PNG` để tiếp tục dùng thiết lập, watcher và lịch sử cũ.
- Nếu đã dùng S3, nhập lại credentials trong Cài đặt. Bản native dùng mục riêng trong macOS Keychain và không đọc credentials của bản Electron.
- App ký ad-hoc, chưa có Developer ID hoặc notarization. macOS có thể yêu cầu xác nhận mở app và cấp lại quyền sau khi nâng cấp.

## Nén ảnh

Thả ảnh hoặc thư mục vào cửa sổ chính, hoặc nhấn ⌘O. Mở Cài đặt bằng ⌘, rồi chọn **Ảnh**. Cài đặt hiển thị ngay trong cửa sổ chính. Nhấn Escape hoặc ⌘W để quay lại.

- **Tự động nén song song** bật mặc định. Khi đủ CPU và RAM, app nén tối đa hai ảnh cùng lúc. Ảnh từ 8 megapixel, file trên 16 MiB hoặc không đọc được kích thước sẽ chạy riêng. Ghi đè và upload S3 cũng chạy tuần tự. Tắt tùy chọn để luôn xử lý từng ảnh. Tạm dừng chờ các ảnh đang chạy hoàn tất.
- **Ưu tiên chất lượng** dùng mức 95 và giữ màu PNG không qua giảm bảng màu. **Cân bằng** mặc định ở mức 80. **Ưu tiên giảm dung lượng** dùng mức 60 và nén kỹ hơn. **Ưu tiên tốc độ** dùng mức 80 với cấu hình mã hóa nhanh hơn, có thể tăng dung lượng hoặc giảm độ chi tiết.
- Khi đổi số chất lượng thủ công, app tắt ưu tiên tốc độ. Chế độ này độc lập với Auto, tính năng xử lý song song nhiều ảnh.
- Lưu preset để dùng lại mức nén, ưu tiên tốc độ, định dạng và resize. Preset không thay đổi quyền ghi đè, nơi lưu, Auto hoặc S3.
- Resize theo phần trăm hoặc kích thước bằng Fit, Cover, Scale và Thumb. App không phóng to ảnh. JPEG dùng nền trắng cho vùng trong suốt. Ảnh động bị từ chối để tránh mất frame. Giới hạn đầu vào là 500 MB và 256 megapixel.
- Mặc định giữ bản gốc, thêm hậu tố `-tinified` hoặc `-resized-tinified` và đánh số khi trùng tên. Nếu giữ định dạng, kích thước và không giảm dung lượng, app giữ file gốc. Ghi đè yêu cầu bật riêng, định dạng khớp và file nguồn chưa thay đổi. Xóa hàng khỏi queue không xóa ảnh.

## Cửa sổ và tự động hóa

- **Chung** cho chọn English, Tiếng Việt, 日本語, và Glass. Giao diện Blood nền đen, điểm nhấn đỏ áp dụng cho mọi cấu hình. Glass mặc định tắt.
- **Tự động hóa** cho chọn thư mục theo dõi, vùng thả và thông báo. Watcher chờ file ổn định, bỏ qua file có sẵn, symlink và ảnh xuất. Vùng thả mặc định hiện khi kéo ảnh hoặc thư mục gần góc trên bên phải. Có thể đổi góc, chọn giữa phía trên dưới notch, luôn hiện hoặc tắt.
- **Lịch sử** mở 50 hoạt động gần nhất. Chọn **Tải thêm** để xem tiếp mỗi lần 50 mục, tối đa 500 hoạt động đã lưu. Log chẩn đoán thông báo nằm trong `diagnostics/notifications.json` của thư mục dữ liệu. macOS không xác nhận người dùng đã nhìn thấy banner.
- Thanh menu tuân theo cài đặt của macOS. Cửa sổ mặc định 1140 × 1020 pt, tự thu nhỏ theo vùng hiển thị khả dụng. Cửa sổ ẩn tiêu đề và giữ ba nút điều khiển ở góc trái. Ứng dụng chỉ nằm trên thanh menu, không hiện trong Dock hay ⌘Tab. Đóng cửa sổ vẫn giữ biểu tượng trên thanh menu và watcher. Nhấn ⌘Q để thoát.

## S3 tùy chọn

S3 mặc định tắt. Cấu hình region, bucket, prefix và credentials rồi bật upload. App gửi trực tiếp lên AWS sau khi lưu local, dùng libcurl với AWS SigV4. Chỉ cấp quyền `s3:PutObject` cho đích cần dùng. App không tạo public ACL và không ghi đè object có sẵn. Khi upload lỗi, bản local vẫn còn. Thử lại kiểm tra nội dung file trước khi upload lại.

## CLI

```sh
"/Applications/Tiny Assets.app/Contents/MacOS/tiny-assets" --help
"/Applications/Tiny Assets.app/Contents/MacOS/tiny-assets" --no-overwrite --quality 80 --format webp ./photos
```

CLI kế thừa thiết lập nén từ GUI. Dùng `--no-overwrite` để giữ bản gốc. CLI chỉ upload khi có `--s3`, dùng biến môi trường `AWS_ACCESS_KEY_ID`, `AWS_SECRET_ACCESS_KEY` và tùy chọn `AWS_SESSION_TOKEN`. Exit code 0 là thành công, 1 là lỗi xử lý hoặc không có ảnh, 2 là sai đối số.

## Build và kiểm tra

Dùng [Blood 0.0.27](https://github.com/anomalyco/blood/releases/tag/v0.0.27), Xcode Command Line Tools, Node và pnpm theo phiên bản được pin trong repo.

```sh
pnpm install --frozen-lockfile
pnpm test
pnpm build
pnpm qa:ui
```

Bundle chính thức ở `dist/Tiny Assets.app`. Xem [hướng dẫn native](prototype/README.md) để chạy với profile riêng. Thư mục `prototype/` chứa source Blood, AppKit và bridge libvips. Bản Electron trong `src/` được giữ để đối chiếu.
