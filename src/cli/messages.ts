import type { Language } from '../shared/contracts.ts';

export const messages: Record<Language, Record<string, string>> = {
  en: {
    'cli.usage': 'Usage: pnpm compress [options] <images or folders>\n\n--file <path>              Add an image or folder; repeat for several paths\n--quality <1..100>         Compression quality\n--overwrite | --no-overwrite\n--output <folder>          Save copies here; disables overwrite\n--format <original|png|jpeg|webp|avif>\n--webp                    Convert to WebP\n--resize <fit|cover|scale|thumb> --width <px> --height <px>\n--resize-percent <1..100>   Resize proportionally by percentage\n--no-resize                Disable saved resize settings\n--language <en|vi|ja>\n--s3                      Also upload using GUI bucket/region/prefix and AWS environment credentials\n--help, -h                Show help\n--                        Treat remaining arguments as paths\n\nUses saved GUI compression settings unless overridden. Overwrite replaces source files.\nS3 is off unless --s3 is provided. Set AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY and optional AWS_SESSION_TOKEN.\nExit: 0 success, 1 processing/no images, 2 invalid arguments.',
    'cli.unknownOption': 'Unknown option: {value}', 'cli.missingValue': 'Missing value for {value}',
    'cli.flagValue': 'This option does not accept a value: {value}', 'cli.language': 'Language must be en, vi or ja.',
    'cli.inputRequired': 'Provide an image or folder. Use --help for options.',
    'cli.s3Failed': 'Saved locally; S3 upload failed.',
  },
  vi: {
    'cli.usage': 'Cách dùng: pnpm compress [tùy chọn] <ảnh hoặc thư mục>\n\n--file <đường dẫn>         Thêm ảnh hoặc thư mục; có thể lặp lại\n--quality <1..100>         Chất lượng nén\n--overwrite | --no-overwrite\n--output <thư mục>         Lưu bản sao tại đây; tắt ghi đè\n--format <original|png|jpeg|webp|avif>\n--webp                    Chuyển sang WebP\n--resize <fit|cover|scale|thumb> --width <px> --height <px>\n--resize-percent <1..100>   Resize theo phần trăm\n--no-resize                Tắt resize đã lưu\n--language <en|vi|ja>\n--s3                      Lưu thêm lên S3 bằng bucket/region/prefix của GUI và AWS credentials trong env\n--help, -h                Xem hướng dẫn\n--                        Xem các đối số còn lại là đường dẫn\n\nDùng cài đặt nén của GUI nếu không có tùy chọn ghi đè. Overwrite thay thế file gốc.\nS3 chỉ bật khi có --s3. Đặt AWS_ACCESS_KEY_ID, AWS_SECRET_ACCESS_KEY và AWS_SESSION_TOKEN nếu cần.\nMã thoát: 0 thành công, 1 lỗi xử lý/không có ảnh, 2 đối số không hợp lệ.',
    'cli.unknownOption': 'Tùy chọn không được hỗ trợ: {value}', 'cli.missingValue': 'Thiếu giá trị cho {value}',
    'cli.flagValue': 'Tùy chọn này không nhận giá trị: {value}', 'cli.language': 'Ngôn ngữ phải là en, vi hoặc ja.',
    'cli.inputRequired': 'Chọn ảnh hoặc thư mục. Dùng --help để xem tùy chọn.',
    'cli.s3Failed': 'Đã lưu cục bộ; tải lên S3 thất bại.',
  },
  ja: {
    'cli.usage': '使い方: pnpm compress [オプション] <画像またはフォルダ>\n\n--file <パス>              画像やフォルダを追加。複数指定可能\n--quality <1..100>         圧縮品質\n--overwrite | --no-overwrite\n--output <フォルダ>        コピーの保存先。上書きを無効化\n--format <original|png|jpeg|webp|avif>\n--webp                    WebPに変換\n--resize <fit|cover|scale|thumb> --width <px> --height <px>\n--resize-percent <1..100>   比率を維持してパーセントで変更\n--no-resize                保存済みのサイズ変更を無効化\n--language <en|vi|ja>\n--s3                      GUIのbucket/region/prefixとAWS環境変数でS3にも保存\n--help, -h                ヘルプを表示\n--                        残りの引数をパスとして扱う\n\n指定がなければGUIの圧縮設定を使用します。Overwriteは元のファイルを置き換えます。\nS3は--s3指定時のみ有効。AWS_ACCESS_KEY_ID、AWS_SECRET_ACCESS_KEY、必要ならAWS_SESSION_TOKENを設定します。\n終了コード: 0 成功、1 処理エラーまたは画像なし、2 引数エラー。',
    'cli.unknownOption': '未対応のオプション: {value}', 'cli.missingValue': '{value}の値がありません。',
    'cli.flagValue': 'このオプションは値を受け付けません: {value}', 'cli.language': '言語はen、vi、jaから選択してください。',
    'cli.inputRequired': '画像またはフォルダを指定してください。--helpでオプションを確認できます。',
    'cli.s3Failed': 'ローカルに保存済みですが、S3へのアップロードに失敗しました。',
  },
};
