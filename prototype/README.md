# Tiny Assets thử nghiệm với Blood

Bản thử local trên macOS Apple Silicon, Blood 0.0.27, Xcode Command Line Tools và dependencies của repo. Từ thư mục gốc chạy `pnpm install --frozen-lockfile` khi chưa cài dependencies.

```sh
node prototype/build.ts
./prototype/bin/tiny-assets
```

Thả file vào cửa sổ hoặc chọn bằng ⌘O. Truyền một hoặc nhiều đường dẫn cho binary để dùng CLI. Chỉ nhận file ảnh tĩnh PNG, JPEG, WebP và AVIF có đuôi khớp với header. AVIF cần major brand avif. Quality cố định 80. Ảnh nhỏ hơn sau nén được lưu cạnh file gốc, ví dụ `anh.jpg.tiny.jpg`, rồi `anh.jpg.tiny-1.jpg` khi trùng tên. CLI trả 2 khi có lỗi, 0 nếu lưu thành công hoặc bỏ qua vì không giảm dung lượng.

- Blood chọn encoder, kiểm tra header, quyết định bỏ qua, xác minh qua libvips và chọn tên file.
- C nối ABI của libvips, xử lý file và gọi thư viện tĩnh Blood. AppKit dùng Objective-C cho cửa sổ, kéo thả và file picker.
- Build sao chép dylib từ Sharp và logo hiện tại vào bin. Giữ các file đó cạnh binary. Chỉ dùng local, chưa đóng gói để phát hành.
- Chưa có resize, đổi format, Settings, watcher, S3, menu bar hoặc vùng thả nổi. Chưa kiểm tra toàn bộ profile màu hay các biến thể codec.

## Kiểm tra

```sh
(cd prototype && blood check && blood lint && blood test)
node prototype/qa.ts
node prototype/benchmark.ts --electron
node prototype/benchmark.ts --electron --blood-first
```

QA dùng pasteboard riêng, gọi handler nhận file trong AppKit. Benchmark tạo bốn ảnh RGB 960 × 640 trong thư mục tạm, so sánh từng byte và tính RMSE trên RGBA đã decode. Đo thời gian từ khi khởi động đến lúc thoát và peak RSS bằng /usr/bin/time. Với --electron, chạy compressFile hiện tại trong Electron main process, không mở renderer. Mặc định chạy bằng Node. Phía Blood dùng CLI. Kết quả gồm chi phí khởi động, không đại diện cho RAM toàn bộ GUI.
