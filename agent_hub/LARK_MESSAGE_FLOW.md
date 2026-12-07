# Agent Hub gọi Lark như thế nào

Tài liệu này mô tả **mã đang chạy**, tập trung vào lấy tin nhắn, phát hiện `@me` và gửi tin. Agent Hub có hai connector Lark. Launcher local bật `lark_personal` mặc định; connector `lark` dùng bot chỉ bật khi có cấu hình riêng.

## 1. Sơ đồ đường đi

```text
Flutter web /agentHub
  → HTTP Bearer token → Node agent_hub/server.mjs
    → lark_personal → tiến trình lark-cli --profile huynh-quoc → Lark OpenAPI (user_access_token)
    → lark bot (nếu cấu hình) → fetch HTTPS Lark OpenAPI (tenant_access_token)
```

Flutter không gọi Lark trực tiếp. Backend Node không import Lark SDK. Với tài khoản cá nhân, backend chạy **Lark CLI** bằng `spawn`, truyền tham số dạng mảng, đọc JSON từ stdout và dùng phiên đăng nhập của profile CLI. Với bot, backend tự gọi HTTPS OpenAPI bằng `fetch`.

Các file chính: `connectors/lark_personal.mjs` (CLI cá nhân), `server.mjs` (vòng quét, HTTP API, bot), `start_local.mjs` (launcher), `auto_reply.mjs` (tag và tránh phản hồi trùng), `direct_message.mjs` (tin riêng và Markdown).

## 2. Danh tính và quyền

`lark_personal` gọi `lark-cli --profile <profile> auth status --json`, lấy `identities.user.openId` làm ID của chính mình. Mọi lệnh đọc/gửi đều ghi rõ `--as user`, tức gửi bằng tài khoản Lark cá nhân đã đăng nhập, không phải bằng bot.

Connector kiểm tra quyền đọc `search:message` và `im:message.reactions:read`, quyền gửi `im:message.send_as_user` và `im:message`. Các lệnh đọc thread/chat còn cần quyền IM tương ứng trên ứng dụng và token user, như `im:message:readonly` và `im:chat:read`. Danh sách scope cài đặt hiện có trong `README.md`. Tìm người theo tên cần thêm `contact:user:search`; khi thiếu, connector thử tìm trong các chat riêng đã có bằng `im:chat:read`.

`lark` bot là đường khác: lấy `tenant_access_token` bằng app ID/secret từ biến môi trường và gọi `https://open.larksuite.com/open-apis/im/v1/...`. Bot chỉ đọc các chat đã khai báo trong `lark.targets`, không đại diện cho tài khoản cá nhân.

## 3. Lấy tin và phát hiện `@me`

Host dùng **polling**, không đăng ký webhook hay stream sự kiện Lark. `pollMinutes` mặc định là 5 phút, giới hạn 1–60 phút. `server.mjs` đặt timer kể cả khi dashboard đóng; nút **Quét ngay** gọi `POST /api/scan`.

Trong mỗi lần đọc inbox, `lark_personal` làm theo thứ tự:

1. Kiểm tra `auth status` và quyền đọc.
2. Gọi `im +messages-search --as user --query "" --is-at-me --start <7 ngày trước> --page-size 50 --no-reactions --format json`. Số ngày nhìn lại cấu hình bằng `lookbackDays` (1–30, mặc định 7).
3. Với mỗi kết quả `@me`, đối chiếu `mentions[].id` với `openId` của chính mình hoặc `all`. Đây là bước xác nhận tag sau khi Lark trả kết quả tìm kiếm.
4. Gọi lại `im +messages-search` cho tối đa 5 `bugKeywords`, mặc định `bug`, `lỗi`, `crash`. Các tin này có thể không tag bạn; `looksLikeBug()` đánh dấu để phân tích. Kết quả được gộp theo `message_id`.
5. Bỏ tin do app gửi (trừ khi bật `includeAppMessages`); tin do chính bạn gửi được đưa vào **Kiểm tra Lark**, không tự động coi là việc được giao. Inbox giữ tối đa 100 tin của người khác, sắp theo thời gian; snapshot chung trả tối đa 60 tin và ưu tiên tin tag bạn.

`--page-limit 2` hiện được truyền vào lệnh tìm, nhưng không có `--page-all`; theo CLI, nó không bảo đảm quét toàn bộ các trang kết quả. Vì vậy đây là tìm kiếm theo chu kỳ trong cửa sổ thời gian, **không phải listener sự kiện realtime hoặc bảo đảm bắt đủ mọi tin** khi lưu lượng cao.

Lần quét thành công đầu tiên của mỗi nguồn chỉ ghi mốc tin đã thấy, không tự xử lý tin cũ. Từ lần sau, tin mới có `mentionsMe` hoặc `isBug` mới được tạo job phân tích nếu bật `autoAnalyze`. Mốc tin đã thấy được lưu trong `data/scan.json`. Khi nguồn đọc lỗi, nguồn đó không được coi là đã quét thành công và không lấy tin rỗng làm bằng chứng rằng không có việc.

Nếu Lark trả `99991403`, connector dừng thử tìm kiếm thêm trong 30 phút để tránh lặp lỗi. Đây là **mã lỗi API nhận được**, không phải số lượt quota đã đo từ trang Admin. Trong trường hợp hiện tại, trang Admin từng hiển thị 337/10.000, nên nguyên nhân chênh lệch vẫn cần đối chiếu tổ chức/ứng dụng và log API.

## 4. Đọc thread trước khi trả lời

Mỗi tin được chuẩn hóa với `message_id`, `chat_id`, `thread_id`, người gửi, thời gian và link mở trong Lark. Khi chọn tin hoặc khi agent chuẩn bị reply, backend gọi `im +threads-messages-list --thread <thread_id> --as user --page-size 50 --no-reactions --format json` qua `getThread()`.

Nếu không đọc được thread mới nhất, backend báo lỗi, không dựa vào nội dung cũ để gửi. Trước khi tự reply, backend kiểm tra bạn đã trả lời chưa. Nếu đồng nghiệp đã trả lời, agent chỉ thêm phản hồi khi có điểm mới quan trọng và đã kiểm chứng; nếu chưa chắc, job chuyển sang theo dõi. Backend đọc thread **lần nữa ngay trước lúc gửi** để tránh gửi trùng khi có phản hồi mới.

## 5. Gửi message

### Trả lời trong thread

Sau phân tích và các vòng kiểm chứng đã bật, backend tạo bản nháp. `formatAutomatedReply()` tag người báo bằng `open_id` và có thể CC tối đa ba người đã được nhắc trong tin gốc. Khi được phép gửi, connector gọi:

```text
lark-cli --profile <profile> im +messages-reply --as user \
  --message-id <message_id_gốc> --text <nội_dung> \
  --reply-in-thread --idempotency-key <khóa_job> --format json
```

`autoReply` điều khiển việc gửi tự động; tin thử do chính bạn gửi không được tự reply. Gửi thủ công qua `POST /api/send` có hộp xác nhận trong UI, yêu cầu target đã được phát hiện trong lần đọc và nội dung 1–4.000 ký tự.

### Tin mới vào chat đã biết

Với target đã được phát hiện, `sendMessage()` không có `replyTo` dùng `im +messages-send --as user --chat-id <chat_id> --text <nội_dung>`. UI yêu cầu xác nhận nội dung và người nhận.

### Tin riêng theo tên người nhận

Tab **Soạn tin riêng** nhận yêu cầu như “gởi tài liệu markdown cho Quốc Huỳnh”. Backend thử `contact +search-user --query <tên> --as user`; nếu thiếu `contact:user:search`, dùng `im +chat-list --types p2p --as user` rồi lọc các chat riêng đã có. Nó loại `openId` của chính bạn, trả danh sách ứng viên và yêu cầu chọn đúng người. Khi có chat cũ, `im +chat-messages-list --chat-id <p2p_chat_id> --as user` đọc tối đa 20 tin gần đây để AI chọn giọng văn theo bằng chứng trao đổi, không suy đoán tính cách.

Sau khi bạn chọn nội dung Markdown, AI soạn lời dẫn; tài liệu được giữ nguyên. UI hiển thị toàn bộ nội dung và yêu cầu xác nhận. Backend chỉ gửi một lần cho bản nháp đã kiểm chứng, tới `--user-id <open_id>` bằng `im +messages-send --as user --markdown <lời_dẫn_và_tài_liệu> --idempotency-key <job_id>`. Đây là **tin Markdown**, không phải file đính kèm. File `.md` trên host phải nằm trong thư mục source đã cho phép; file đổi sau khi soạn thì phải soạn lại.

## 6. API của dashboard và giới hạn

- `GET /api/snapshot`: inbox, kết nối, quota quan sát được, lượt quét.
- `POST /api/scan`: kích hoạt một lượt quét; `GET /api/scan`: trạng thái và lượt tiếp theo.
- `GET /api/thread`: đọc thread được chọn.
- `POST /api/analyze`, `/api/draft`, `/api/send`: phân tích, soạn và gửi trong thread/chat.
- `GET /api/direct/people`, `POST /api/direct/preview`, `/api/direct/draft`, `/api/direct/send`: luồng tin riêng.

Tất cả route ngoài local pairing dùng Bearer token của host. Dashboard không lưu app secret của Lark; profile CLI và token user nằm trong cơ chế lưu trữ của Lark CLI trên máy host. Nếu host tắt thì polling dừng. Nếu CLI/token/quyền/quota lỗi, dashboard hiển thị lỗi và không thể lấy tin mới cho nguồn đó.
