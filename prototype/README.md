# Tiny Assets trên Blood

Bản native cho macOS Apple Silicon chạy bằng Blood 0.0.27, AppKit và libvips. Bundle không cần Electron, WebView hay Node khi chạy. Đây là bản thử local, ký ad-hoc. Bản Electron vẫn dùng quy trình build cũ.

## Chạy từ thư mục gốc

Cài Blood, Xcode Command Line Tools và dependencies của repo với `pnpm install --frozen-lockfile`. Dùng macOS 15 trở lên cho toolchain Blood.

```sh
node --import tsx prototype/build.ts
open "prototype/bin/Tiny Assets.app"
```

Bản này dùng cùng bundle ID và thư mục dữ liệu Tiny PNG với bản Homebrew. Thoát bản đang dùng trước khi chạy để tránh hai tiến trình cùng theo dõi và ghi file. Để thử độc lập, dùng profile tạm từ Terminal.

```sh
TINY_ASSETS_DATA="$(mktemp -d)" "prototype/bin/Tiny Assets.app/Contents/MacOS/tiny-assets"
```

- Mở Cài đặt bằng ⌘, rồi chọn Chung → Chủ đề → Blood. Nền xanh là mặc định.
- Trong Ảnh, chỉnh chất lượng, định dạng và resize rồi chọn Lưu preset. Chọn lại tên để áp dụng. Cần xác nhận khi thay thế hoặc xóa. Preset không lưu quyền ghi đè, đường dẫn hay thông tin S3.
- Thả ảnh, thư mục hoặc nhấn ⌘O. File nhỏ hơn được lưu cùng thư mục với hậu tố -tinified. Đổi định dạng hoặc resize có thể làm tăng dung lượng. Chỉ thay ảnh gốc nếu đã bật ghi đè, định dạng khớp và file chưa đổi.
- Cấu hình upload dùng mục Keychain riêng. Nhập lại credentials khi muốn dùng S3. Bản native không đọc credentials của Electron. CLI chỉ dùng biến môi trường AWS khi có --s3.
- Đóng cửa sổ vẫn giữ menu bar và watcher. ⌘Q thoát app.

## CLI và kiểm tra

```sh
"prototype/bin/Tiny Assets.app/Contents/MacOS/tiny-assets" --help
(cd prototype && blood check && blood lint && blood test)
node prototype/qa.ts
node --import tsx prototype/qa-ui.ts
node prototype/benchmark.ts --electron
```

QA dùng profile và ảnh tạm. Test kéo thả gọi handler với pasteboard riêng. QA UI tạo app riêng, kiểm tra Settings, theme, preset và panel, sau đó xóa app QA. Benchmark so từng byte trên bốn ảnh RGB 960 × 640, đo thời gian gồm khởi động và peak RSS của Electron main và CLI native. Không đo toàn bộ GUI.

## Phạm vi triển khai

Blood xử lý cấu hình codec, kích thước ảnh, quy tắc ghi, queue, lịch sử, CLI, preset, form Settings, màu và vị trí vùng thả. Objective-C dựng cửa sổ và control AppKit, điều phối vòng đời app, file, watcher, Keychain, thông báo và S3 qua libcurl. C nối ABI libvips. TypeScript dùng khi build và test, tái sử dụng tên, bản dịch, cấu hình mặc định và tài nguyên của Tiny Assets.

Chưa xác nhận giao diện khớp từng pixel với 0.1.9, các bản macOS cũ, upload AWS thật, lưu credentials trên Keychain hay hiển thị banner thực tế. Chưa thay thế quy trình phát hành Homebrew.

### Benchmark GUI

```sh
pnpm build:source
node --import tsx prototype/build.ts --qa
node --import tsx prototype/benchmark-gui.ts
node --import tsx prototype/qa-ui.ts
```

Lệnh cuối kiểm tra UI rồi dọn app QA. Benchmark mở từng cửa sổ thật với profile tạm, theme xanh, vùng thả nearby, tắt watcher, thông báo và S3. Mỗi bản chạy ba lượt, đảo thứ tự ở lượt hai. So sánh từng byte của bốn file đầu ra. Dùng trung vị cho từng chỉ số.

Thời gian mở tính từ lúc tạo tiến trình đến khi cửa sổ hiện và UI báo sẵn sàng. AppKit gọi displayIfNeeded, Electron chờ hai frame sau khi có state. Thời gian nén tính từ lúc gửi lệnh đến khi queue cập nhật giao diện. Đo tổng RSS cả cây tiến trình bằng ps, lấy năm mẫu khi chờ và lấy mẫu khoảng 100 ms một lần khi nén. RSS có thể tính trùng vùng nhớ dùng chung và bỏ sót đỉnh ngắn.
