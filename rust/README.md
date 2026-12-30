# Tiny Assets — Rust

Phiên bản này thay thư viện Blood bằng Rust staticlib. Code Rust xử lý queue, history, cấu hình nén, resize, quy tắc ghi file, preset, form Settings, màu, vị trí vùng thả và CLI. Hai bản native dùng chung AppKit, code tích hợp macOS, bridge C và libvips. App Rust không cần cài Blood để build hoặc chạy.

## Chạy local

Dùng macOS Apple Silicon, Xcode Command Line Tools, Rust hỗ trợ edition 2024, Node và pnpm theo phiên bản của repo. Từ thư mục gốc chạy các lệnh sau.

```sh
pnpm install --frozen-lockfile
cargo test --locked --manifest-path rust/Cargo.toml
node --import tsx prototype/build.ts --rust
node prototype/qa.ts --rust
TINY_ASSETS_DATA="$(mktemp -d)" "prototype/bin/rust/Tiny Assets.app/Contents/MacOS/tiny-assets"
```

Profile tạm giữ dữ liệu thử tách khỏi bản Homebrew. Mở trực tiếp bundle dùng cùng bundle ID và thư mục dữ liệu với Tiny Assets. Thoát các bản khác trước khi dùng chung dữ liệu. Bản này ký ad-hoc, chỉ dùng local.

## Benchmark ba GUI

Cài thêm Blood để build bản đối chiếu. Từng app mở cửa sổ chính với profile riêng, nhận cùng bốn ảnh 960 × 640 qua queue, sau đó thoát. Hai lệnh cuối kiểm tra và dọn các app QA.

```sh
pnpm build:source
node --import tsx prototype/build.ts --qa
node --import tsx prototype/build.ts --qa --rust
node --import tsx prototype/benchmark-gui.ts --rust
node --import tsx prototype/qa-ui.ts
node --import tsx prototype/qa-ui.ts --rust
```

Mỗi vòng xoay thứ tự chạy và so từng byte đầu ra với Electron. Bảng báo trung vị ba lượt. RSS cộng các tiến trình con có thể đếm trùng bộ nhớ dùng chung. Mẫu cách nhau khoảng 100 ms nên có thể bỏ qua đỉnh ngắn. AppKit đo khi cửa sổ đã cập nhật, Electron chờ thêm hai frame. Chênh lệch nhỏ giữa các lượt chưa đủ để kết luận ngôn ngữ nào nhanh hơn.
