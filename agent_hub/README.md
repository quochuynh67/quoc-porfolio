# Agent Hub

[Chi tiết cách Agent Hub lấy tin `@me`, đọc thread và gửi message qua Lark](LARK_MESSAGE_FLOW.md).

Dashboard tại `/agentHub` đọc tin từ các connector công việc (hiện có Lark cá nhân, Lark bot và Slack), dùng repo local hoặc GitLab cùng các nguồn log CLI để phân tích, trả lời và chuẩn bị bản vá bằng Claude/Codex trên máy host luôn bật. Backend chạy **trên máy host**; Firebase Hosting chỉ phục vụ giao diện Flutter.

Trang web có thể mở từ bất kỳ máy nào. Tại màn hình đầu, bấm **Mở Agent Hub trên máy này** nếu Agent Hub chạy trên chính máy đang mở Chrome; trang chuyển sang `http://127.0.0.1:8788/agentHub` và tự ghép nối với backend trên `127.0.0.1:8787`, không cần nhập token. Máy đó phải chạy `node agent_hub/start_local.mjs` hoặc LaunchAgent đã cài. Nếu host ở máy khác, mở **Agent Hub chạy trên máy khác** và nhập URL HTTPS cùng access token. Sau khi kết nối, mục **Máy này cần gì để chạy 24/7** kiểm tra Node.js, Git, AI CLI đã đăng nhập, nguồn tin công việc, repo và các công cụ tùy chọn ngay trên **máy host đang kết nối**. Nếu chưa kết nối, trang không thể kiểm tra CLI của thiết bị qua trình duyệt. Host trên máy khác cần URL HTTPS (reverse proxy hoặc mạng riêng/VPN); `127.0.0.1` chỉ trỏ tới chính thiết bị đang mở trang. Local pairing chỉ chấp nhận origin đã cho phép và kết nối loopback.

Slack có thể nhận `app_mention` và tin mới qua Socket Mode, không cần public webhook. Bật `slack.socketMode: true`, đặt bot token vào `AGENT_HUB_SLACK_TOKEN`, app-level token có `connections:write` vào `AGENT_HUB_SLACK_APP_TOKEN`, đăng ký các event cần nghe trong Slack app và thêm bot vào channel. Để nhận tin tag **tài khoản cá nhân** thay vì tag bot, cấu hình `slack.selfUserId` và quyền đọc lịch sử channel; Socket Mode cần subscription `message.channels`/`message.groups`/`message.im` tương ứng. Với channel đã cấu hình, polling vẫn đọc các thread gần đây để phát hiện tag khi socket mất kết nối. Token và quyền phải thuộc đúng Slack workspace.

Để xem giao diện khi chưa có máy host, mở `/agentHub` và bấm **Xem demo**. Dữ liệu demo được gắn nhãn rõ ràng; các nút gửi tin nhắn và giao bug bị khóa trong chế độ này.

Để chạy trên chính máy đang mở Chrome, sau khi `flutter build web`, chạy `node agent_hub/start_local.mjs` và mở `http://127.0.0.1:8788/agentHub`. Bấm **Kết nối host trên máy này**. Launcher tạo token ngẫu nhiên tạm thời và chạy cả web lẫn backend trên loopback; nút chỉ hoạt động từ trang local này. Nếu chưa đăng nhập Lark hoặc GitHub, dùng **Xem demo** để xem dữ liệu minh họa. Trình duyệt không tự khởi động được tiến trình host; launcher cần chạy trước.

### Mở từ Windows khi Mac đang chạy Agent Hub

`127.0.0.1` trên Windows là chính Windows. Nếu hai máy cùng mạng nội bộ, trên Mac bật **System Settings → General → Sharing → Remote Login** và chỉ cho phép tài khoản macOS của bạn. Trong PowerShell trên Windows, chạy (thay tên tài khoản và IP của Mac):

```powershell
ssh -N -L 8787:127.0.0.1:8787 -L 8788:127.0.0.1:8788 <mac-user>@<mac-ip>
```

Giữ cửa sổ PowerShell chạy, mở `http://127.0.0.1:8788/agentHub?connectLocal=1` trên Windows. SSH chuyển cả trang web và API qua kết nối riêng tới Mac; nút ghép nối local hoạt động và không cần chuyển token thủ công. Khi đóng SSH, Windows mất kết nối. Nếu hai máy không cùng mạng, dùng VPN riêng hỗ trợ SSH hoặc một host HTTPS có xác thực bổ sung. Cloudflare Quick Tunnel không phù hợp cho Agent Hub công việc vì URL công khai và thay đổi mỗi lần khởi động. [Cloudflare Quick Tunnel documentation](https://developers.cloudflare.com/tunnel/get-started/quick-tunnels/).

Trên macOS, sau khi build, chạy `node agent_hub/host_service.mjs install` để cài LaunchAgent. Nó tự khởi động khi **tài khoản macOS đăng nhập**, giữ tiến trình chạy và khởi động lại nếu backend dừng. Kiểm tra bằng `node agent_hub/host_service.mjs status`, gỡ bằng `node agent_hub/host_service.mjs uninstall`. Log nằm trong `agent_hub/data/local/service-logs`. Máy phải bật, có mạng và không đăng xuất tài khoản; để chạy cả khi không có phiên đăng nhập, cần dịch vụ hệ thống riêng. Dashboard local yêu cầu bấm kết nối lại sau khi service khởi động lại vì token được tạo ngẫu nhiên mỗi phiên.

### Trả lời bằng Lark bot

Trong **Tự động hóa**, chọn **Người trả lời Lark → Bot ứng dụng**. Agent Hub vẫn đọc tin và thread bằng profile Lark cá nhân đã cấu hình, sau đó gọi `lark-cli im +messages-reply --as bot --message-id ... --reply-in-thread` bằng **cùng profile**. Nút gửi bản nháp trong một thread Lark cũng dùng lựa chọn này; tin nhắn riêng chủ động vẫn dùng tài khoản cá nhân.

Bot của ứng dụng Lark trong profile CLI phải sẵn sàng, có quyền gửi tin và được thêm vào từng nhóm cần phản hồi. Dashboard báo trạng thái bot từ `lark-cli auth status`. Nếu bot chưa sẵn sàng hoặc Lark từ chối gửi, job báo lỗi; Agent Hub không tự gửi lại bằng tài khoản cá nhân. Kiểm tra profile bằng `lark-cli --profile <profile> auth status --json` trong Terminal có quyền truy cập keychain. Bot không thể xuất hiện thay người dùng trong cuộc trò chuyện riêng hiện có; người nhận cần mở chat với bot nếu muốn bot nhắn riêng.

### Lark cá nhân trên máy local

Launcher local bật connector `lark_personal`. Cài [Lark CLI chính thức](https://github.com/larksuite/cli) và đăng nhập **danh tính user** trên cùng tài khoản hệ điều hành chạy host:

```bash
npx @larksuite/cli@latest install
lark-cli config init --new --brand lark
lark-cli auth login --scope "search:message im:message.reactions:read im:message.group_msg:get_as_user im:message.p2p_msg:get_as_user im:message:readonly im:chat:read im:message.send_as_user im:message"
lark-cli auth status --json
```

Lark sẽ yêu cầu bạn hoàn tất tạo ứng dụng và cấp quyền trong trình duyệt. Dashboard tìm tin nhắn `@me` và các từ khóa bug trong 7 ngày gần nhất, đưa tin do chính bạn gửi vào mục **Kiểm tra Lark** riêng và ẩn thông báo ứng dụng. Mỗi tin có nút **Mở tin trong Lark** dùng `message_app_link` từ CLI để mở đúng vị trí tin; nếu nguồn không cung cấp vị trí, nút ghi rõ **Mở chat Lark**. Vòng quét trên host chạy cả khi đóng dashboard; UI hiển thị lần quét trước và đồng hồ đến lượt kế tiếp. Lần quét đầu chỉ ghi mốc các tin cũ. Từ lượt tiếp theo, tin mới có tag hoặc dấu hiệu bug được phân tích nếu bật **Tự phân tích tin mới**.

Khi bật `larkPersonal.eventsEnabled`, host còn chạy `lark-cli event consume im.message.receive_v1 --as bot`. Sự kiện bot nhìn thấy được đưa thẳng vào inbox và kích hoạt xử lý ngay. Khi stream hoạt động, search API Lark được lưu đệm và quét lại sau `larkPersonal.searchIntervalMinutes` (mặc định 30 phút); nút **Quét ngay** vẫn chạy vòng quét, nhưng trong khoảng này dùng inbox Lark đã lưu đệm. Event cần ứng dụng bật `im.message.receive_v1`, đủ quyền nhận tin và bot ở trong nhóm. Bot **không nhận mọi tin tag tài khoản cá nhân** ở các nhóm khác, nên search định kỳ vẫn cần để không bỏ sót. Khi stream ngắt, dashboard báo trạng thái, host trở lại search ở mỗi lượt quét và thử kết nối stream sau 5 phút.

Tin riêng gửi tới bot được coi là yêu cầu. Trong nhóm, host xử lý tin tag tài khoản đang đăng nhập hoặc tag bot khi cấu hình `larkPersonal.botOpenId`; tin có dấu hiệu bug cũng được xử lý. Không nhập `botOpenId` nếu chưa xác minh ID của bot trong đúng ứng dụng và tổ chức.

Khi tin nhắn Lark có ảnh, lần phân tích sẽ tải tối đa ba ảnh của chính tin nhắn đó vào thư mục tạm được bảo vệ, đính kèm cho agent và xóa ảnh tạm sau khi phân tích. Nếu tải ảnh thất bại, job ghi rõ lỗi và phân tích phần văn bản còn lại.

### Soạn tin riêng theo ngữ cảnh

Trong tab **Soạn tin riêng**, nhập yêu cầu tự nhiên như “gởi tài liệu markdown cho Quốc Huỳnh”. Agent Hub tách tên người nhận, tìm trong danh bạ Lark, loại chính tài khoản đang đăng nhập và **luôn yêu cầu bạn chọn kết quả** để tránh gửi nhầm người trùng tên. Nếu Lark CLI thiếu scope `contact:user:search`, host thử tìm trong các chat riêng đã có bằng `im:chat:read`; người chưa từng chat sẽ cần quyền danh bạ. Nếu cả hai nguồn lỗi, UI hiển thị lỗi và không gửi.

Dán Markdown hoặc nhập đường dẫn file `.md` / `.markdown` trên máy host trong thư mục source đã cấp quyền (tối đa 20 KB). Host chỉ đọc file sau khi kiểm tra đường dẫn thực, nên symlink ra ngoài thư mục bị từ chối. Ảnh nhúng trong Markdown chưa hỗ trợ. Nội dung tài liệu được giữ nguyên và gửi **dưới dạng tin Markdown**, không phải file đính kèm.

Host đọc tối đa 20 tin gần đây trong chat riêng nếu có quyền và dùng chúng để chọn ngôn ngữ, mức trang trọng và độ dài lời dẫn. Agent được yêu cầu không suy đoán tính cách hay tự bịa thông tin về người nhận; nếu lịch sử không đọc được thì dùng lời dẫn trung tính. Bản nháp đi qua cấu hình kiểm chứng của tab AI. Bạn có thể sửa lời dẫn, xem toàn bộ nội dung, rồi xác nhận gửi bằng tài khoản Lark cá nhân. Một bản nháp chỉ được gửi một lần; khi file đổi, phải soạn lại.

Để trả lời bằng tài khoản Lark cá nhân, ứng dụng và tài khoản cần quyền `im:message.send_as_user` và `im:message` **cùng với** các quyền đọc ở trên trong một lần cấp quyền. Khi cấp lại quyền, truyền toàn bộ danh sách scope; token mới có thể thay thế token đọc cũ. Khi bật **Tự trả lời sau phân tích**, job hoàn tất sẽ trả lời trong thread, tag người báo bug bằng `open_id`, và CC tối đa ba người khác nếu họ đã được nhắc trong tin gốc. Ngay trước khi gửi, host đọc lại thread. Nếu bạn đã trả lời thì bỏ qua; nếu đồng đội đã trả lời, agent chỉ gửi khi có phát hiện mới quan trọng và đã kiểm chứng. Nếu chưa đủ chắc, job chuyển sang **Đang theo dõi thread** và đánh giá lại khi có phản hồi mới ở lượt quét sau. Tin thử của chính bạn không được tự trả lời. Khi gửi thủ công, dashboard vẫn hiện hộp xác nhận nội dung và người gửi.

Nếu Lark desktop dùng tài khoản thuộc tổ chức khác, ứng dụng CLI cũ có thể không cấp quyền được cho tài khoản đó. Tạo profile mới trong đúng tổ chức và đăng nhập riêng; profile cũ vẫn được giữ:

```bash
lark-cli config init --new --name huynh-quoc-work --brand lark
lark-cli --profile huynh-quoc-work auth login --scope "search:message im:message.reactions:read im:message.group_msg:get_as_user im:message.p2p_msg:get_as_user im:message:readonly im:chat:read im:message.send_as_user im:message"
lark-cli --profile huynh-quoc-work auth status --json
```

Đặt `larkPersonal.profile` trong `config.local.json` thành tên profile mới rồi khởi động lại host. Tên tài khoản xuất hiện trong mục **Tích hợp** phải trùng tài khoản Lark desktop muốn theo dõi.

Nếu muốn cấu hình nhiều repo hoặc từ khóa, tạo `agent_hub/config.local.json` (file này bị ignore):

```json
{
  "defaultWorkspace": "/absolute/path/to/repo",
  "repos": [
    {"name": "app", "path": "/absolute/path/to/repo", "github": "owner/repo"}
  ],
  "larkPersonal": {"profile": "huynh-quoc", "lookbackDays": 7, "bugKeywords": ["bug", "lỗi", "crash"], "includeAppMessages": false}
}
```

Trong dashboard, nhập thư mục chứa repo trên máy host ở **Source code**, bấm **Quét repo**, chọn các repo frontend/backend và **Lưu repo được phép đọc**. Agent chỉ nhận các repo đã chọn và chạy ở chế độ đọc khi phân tích/soạn trả lời. Quyền đọc file thực tế vẫn do tài khoản hệ điều hành chạy host quyết định. Kết nối GitHub issue cần `gh auth login -h github.com` trên cùng tài khoản; repo local vẫn phân tích được nếu chưa đăng nhập GitHub.

Với GitLab, thêm clone URL HTTPS hoặc SSH kết thúc `.git` tại **Repo GitLab khi không có bản local**, không nhập token vào URL. Agent dùng repo local nếu remote trùng; nếu repo local vắng mặt, mỗi job clone bản tạm bằng SSH key hoặc Git credential helper đã đăng nhập trên máy host. Hãy kiểm tra `git ls-remote <clone-url>` bằng cùng tài khoản hệ điều hành trước khi bật tự động. Clone chỉ đọc được xóa sau job; checkout có thay đổi code được giữ để review. Danh sách remote lưu tại `data/gitlab_repos.json`.

Để đọc **GitLab bug issue** trong các repo đã chọn, đặt `gitlabIssues.host` thành hostname GitLab của công ty. Token API chỉ đọc có thể nằm trong biến môi trường tên `gitlabIssues.tokenEnv` (ví dụ `AGENT_HUB_GITLAB_TOKEN`) hoặc được lấy từ `gitlabIssues.tokenCommand` dạng mảng argv. Trên macOS LaunchAgent, dùng lệnh đọc Keychain như ví dụ trong `config.example.json` vì service không tự nhận biến môi trường của Terminal. Không ghi giá trị token trong file cấu hình; command được chạy trực tiếp, không qua shell. Agent Hub gọi API `/api/v4/projects/:path/issues` trên đúng host này, lấy issue đang mở có nhãn `bug`, `defect`, `fix` hoặc `lỗi`, rồi hiển thị cùng GitHub issue trong dashboard. **Giao agent** cho GitLab issue tạo worktree riêng từ repo local đã chọn, đọc lại issue trước khi sửa, kiểm chứng bản vá và giữ diff để review. Repo chỉ có remote dự phòng vẫn dùng để phân tích tin nhắn; nút sửa issue cần repo local đã chọn. Xem [Issues API](https://docs.gitlab.com/api/issues/) và [cách cấp token API](https://docs.gitlab.com/api/rest/authentication/).

Ở **Nguồn phân tích**, thêm CLI hoặc script đã cài trên máy host để truy vấn Grafana, Sentry, hệ thống issue hay tài liệu nội bộ. Nhập đường dẫn lệnh và tham số dạng mảng JSON, ví dụ `["search", "{query}"]`; các biến `{query}`, `{messageId}`, `{chatId}`, `{issue}` được thay bằng ngữ cảnh hiện tại. Nút **Kiểm tra** chạy truy vấn thử và báo trạng thái. Kết quả của các nguồn đang bật được đưa vào phân tích bug và bản nháp trả lời câu hỏi. Lệnh chạy trực tiếp, không qua shell; giữ token và cấu hình đăng nhập của nguồn trên host. Danh sách lưu tại `data/analysis_sources.json`. Có thể khai báo ban đầu qua `analysisSources` trong config như `config.example.json`.

Ở **CLI AI trên host**, dashboard kiểm tra phiên bản và đăng nhập của Claude/Codex, phát hiện Antigravity, Grok, Kiro và các CLI tự khai báo trong `agentClis`. CLI chưa cài có lệnh mẫu và liên kết tài liệu chính thức; có thể sao chép lệnh để cài trên máy host. Claude/Codex có thể làm agent chính. Antigravity, Grok và Kiro có adapter headless để làm người kiểm chứng; CLI tự khai báo có thể làm người kiểm chứng khi thêm `reviewArgs` chứa `{prompt}`.

Ở **Điều phối mô hình**, chọn Claude hoặc Codex làm agent chính và chọn tối đa ba CLI khác để kiểm chứng. Nút thử bên mỗi CLI gửi một prompt nhỏ để kiểm tra khả năng chạy headless. Số vòng là giới hạn tối đa: tất cả người kiểm chứng phải đồng ý trong một vòng; nếu có phát hiện lỗi, agent chính sửa bản nháp/bản vá rồi chạy vòng sau. Người kiểm chứng chạy ở chế độ đọc hoặc lập kế hoạch; kết quả CLI không hợp lệ, hết quota hoặc chưa đăng nhập sẽ chặn tự gửi. Kiểm chứng reply và bản vá có công tắc riêng. Cấu hình lưu tại `data/model_policy.json`, áp dụng cho job mới; mỗi job giữ bản sao cấu hình đã dùng. Nếu người viết phải chuyển sang CLI dự phòng và trùng CLI kiểm chứng, job dừng tự gửi vì không còn kiểm chứng độc lập.

### Quota và hạn mức

Dashboard có khu vực **Quota & hạn mức** cho từng connector tin nhắn, CLI AI, remote GitLab và nguồn log. Lỗi quota quan sát được trong lần quét hoặc job được báo ngay; trạng thái CLI đăng nhập không được coi là số lượt còn lại. Với nguồn không có API quota, UI ghi **Chưa có số liệu**. Nếu công ty có CLI/script xuất JSON quota, thêm `quotaProbes` trong `config.json` hoặc `config.local.json`; `id` trùng với nguồn cần gắn (`claude`, `codex`, `lark_personal`, ID nguồn phân tích, hoặc `gitlab:<remoteKey>`). Script cần in một JSON object như `{"remaining": 42, "limit": 100, "used": 58, "unit": "requests", "resetAt": "2026-12-08T00:00:00Z"}`; cần `remaining` hoặc cả `limit` và `used`. Có `limit` thì UI hiện thanh tiến độ. Lệnh chạy trực tiếp, không qua shell, tối đa mỗi 5 phút hoặc khi bấm **Kiểm tra lại**. Không đưa credential vào JSON hay tham số lệnh; dùng phiên đăng nhập trên host.

Với Lark, mã `99991403` là phản hồi API về quota Basic API theo tháng. Dashboard hiển thị mã lỗi quan sát được và app ID của profile CLI; **không suy ra số lượt đã dùng** từ mã lỗi. Thẻ Lark có nút mở [Lark Admin](https://www.larksuite.com/admin); quản trị viên vào **Billing → My Quota** để xem số lượt đã dùng và đối chiếu tổ chức/ứng dụng với CLI. Nếu My Quota còn lượt nhưng CLI vẫn trả `99991403`, cần kiểm tra đúng tổ chức, ứng dụng và log API trong Developer Console trước khi kết luận nguyên nhân. Nút còn lại mở [tài liệu quota API chính thức](https://open.larksuite.com/document/uAjLw4CM/ukTMukTMukTM/api-call-guide/api-billing).

### Thêm công cụ làm việc

Backend dùng connector contract: `id`, `status()`, `listMessages()`, `listTargets()`, `getThread()`, `sendMessage()`. Các route snapshot/thread/send dùng registry trong `server.mjs`; connector Lark cá nhân nằm ở `connectors/lark_personal.mjs`. Một nguồn mới có thể chỉ đọc (`canSend: false`) và vẫn tham gia inbox, tìm bug, phân tích bằng agent. `customSources` phù hợp với nguồn chỉ xuất task JSON.

## Chạy trên máy host

Yêu cầu Node.js 20+, `git`, `codex` và/hoặc `claude` CLI đã đăng nhập trên cùng tài khoản hệ điều hành chạy dịch vụ. `gh` chỉ cần đăng nhập khi muốn đọc GitHub issue.

1. Sao chép `config.example.json` thành `config.json`. Dùng đường dẫn tuyệt đối cho repo local, thêm `gitlabRepos` nếu cần, và danh sách Slack/Lark target mà connector được phép đọc/gửi. Với launcher local, dùng `config.local.json`.
2. Tạo token dài, ngẫu nhiên và giữ trong biến môi trường. Ví dụ `openssl rand -hex 32`. Đặt `AGENT_HUB_TOKEN`, `AGENT_HUB_SLACK_TOKEN`, `AGENT_HUB_LARK_APP_ID`, `AGENT_HUB_LARK_APP_SECRET` theo các tích hợp cần dùng. Không đưa giá trị thật vào repo hoặc `dart-define`.
3. Chạy `node agent_hub/server.mjs`. Dùng service manager (`systemd`, `launchd`, v.v.) để tự khởi động lại sau reboot.
4. Giữ bind mặc định `127.0.0.1`, xuất bản qua HTTPS reverse proxy hoặc mạng riêng/VPN. Chỉ cho phép người sở hữu truy cập. Cấu hình `allowedOrigins` thành origin chính xác của portfolio (và origin dev nếu cần).
5. Mở `/agentHub` trong portfolio, nhập URL HTTPS của reverse proxy và token. Token chỉ giữ trong `sessionStorage` của tab trình duyệt.

Nếu không dùng Slack hoặc Lark, bỏ toàn bộ mục tương ứng khỏi `config.json`. `gh` cần quyền đọc issue; bot Slack cần quyền đọc lịch sử những kênh cấu hình và `chat:write`; bot Lark cần quyền đọc/gửi tin nhắn và là thành viên của chat cấu hình. Dịch vụ không tự khám phá mọi kênh/DM: `targets` là danh sách cho phép rõ ràng. Để nhắn cho một người, thêm Slack DM channel ID (`kind: "dm"`) hoặc Lark `open_id` (`kind: "open_id"`).

`customSources` cho phép nối công cụ khác trên host qua CLI xuất JSON array. Mỗi phần tử có `title` và tùy chọn `url`, `due`, `detail`. Command chạy trực tiếp, không qua shell; chỉ cấu hình command đáng tin cậy. Bỏ `customSources` nếu chưa dùng.

## Luồng hoạt động

- Dashboard lấy 20 tin nhắn gần nhất từ mỗi target, tối đa 40 issue mở mỗi repo có nhãn chứa `bug`, `defect` hoặc `fix`. Tin trong hàng đợi có trạng thái phân tích, kiểm chứng và trả lời. Claude là agent chính mặc định, Codex dự phòng; có thể đảo lại trong UI. Khi hết quota hoặc xác thực/CLI lỗi, công việc chuyển sang CLI dự phòng. Công việc sửa code chỉ chuyển model khi worktree còn sạch.
- Bấm **Giao agent** ở issue để tạo Git worktree riêng trong thư mục tạm, chạy CLI tại đó và giữ thay đổi để review. Kết quả và đường dẫn worktree nằm trong Hoạt động. Dịch vụ không commit, push hay tạo PR.
- Vòng quét chạy cho mọi connector đã cấu hình. Lượt đầu của mỗi connector chỉ ghi mốc tin cũ. Tin mới có tag hoặc dấu hiệu bug được phân tích theo thread, repo và log. Agent phân loại câu hỏi, bug và yêu cầu tính năng; chỉ sửa/implement khi xác định được repo và thay đổi có thể kiểm chứng. Nếu chưa đủ bằng chứng, agent chỉ trả lời hoặc hỏi lại. Bản vá ở checkout tách biệt; chưa push, tạo merge request hoặc triển khai staging/UAT. `autoImplement: false` tắt bước sửa/implement tự động.
- Nút **Tạm dừng quét** dừng timer quét định kỳ và việc tải lại inbox qua dashboard; trạng thái được lưu qua lần khởi động lại. **Quét ngay** vẫn chủ động quét một lần khi đang tạm dừng. **Tiếp tục quét** lên lịch lượt mới. Luồng realtime Lark/Slack vẫn nghe tin bot nhìn thấy được; dừng quét không tắt realtime hay hủy job đang chạy.
- Đặt `autoSolveBugs: true` để máy tự nhận lần lượt GitHub issue bug chưa từng xử lý, tối đa một phiên sửa đang chạy. `pollMinutes` của vòng quét từ 1–60 phút, mặc định 5 phút. Tùy chọn `autoAnalyze` và `autoReply` được lưu tại `data/automation.json` khi đổi từ UI.
- Lịch sử job được lưu tại `data/jobs.json` trên host. Thư mục này cần sao lưu nếu muốn giữ lịch sử. Job đang chạy khi dịch vụ restart được đánh dấu `interrupted`; worktree vẫn được giữ.

CLI có thể đọc các resource và tool mà tài khoản hệ điều hành của dịch vụ được phép dùng. Chỉ cấp đúng quyền cần thiết cho tài khoản này. `codex exec --full-auto` dùng sandbox mặc định của Codex; Claude dùng `--permission-mode acceptEdits`. Quyền tool cụ thể vẫn phụ thuộc cấu hình CLI trên máy host.

### API

Tất cả route yêu cầu `Authorization: Bearer <AGENT_HUB_TOKEN>`. `GET /api/snapshot`, `/api/scan`, `/api/workspace`, `/api/jobs`, `/api/cli-status`, `/api/model-policy`, `/api/analysis-sources`, `/api/thread?source=...&targetId=...&threadId=...`, `/api/direct/people?query=...`; `POST /api/scan`, `/api/quotas/refresh`, `/api/automation`, `/api/model-policy`, `/api/model-policy/probe`, `/api/workspace/scan`, `/api/workspace`, `/api/gitlab-repos`, `/api/analysis-sources`, `/api/analysis-sources/check`, `/api/draft`, `/api/analyze`, `/api/solve`, `/api/send`, `/api/direct/preview`, `/api/direct/draft`, `/api/direct/send`, `/api/jobs/:id/cancel`. `POST /api/analyze` nhận `autoWork: true` để phân loại và sửa/implement khi đủ bằng chứng. Các route ghi chỉ chấp nhận target/repo đã được chọn hoặc cấu hình.

## Giới hạn hiện tại

Slack và connector Lark bot dùng app API; Lark cá nhân dùng `user_access_token` qua Lark CLI. Slack/Lark bot chỉ hiển thị target đã cấu hình; Lark cá nhân tìm trong chat mà tài khoản đã được cấp quyền. Dashboard chưa phân loại tin đã đọc/chưa đọc. Các công cụ khác hiện nối qua CLI xuất danh sách task; chưa có adapter nhắn tin cho chúng. Việc sửa bug tự động tạo thay đổi source trong worktree nhưng không bảo đảm bản vá đúng; cần xem diff và test trước khi đưa vào branch chính.
