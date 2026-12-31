# 网课功能需求文档（PRD）

> 版本：v1.1  
> 定位：底部第 3 个独立 Tab **`网课`**（`消息 | 通讯录 | 网课 | 我`），不绑定 `groupID`，不往任何群聊发送 `904`/`905` 消息或横幅。同一页面展示两类课程，点击右上角 **`开课`** 时再选择类型：
> - **小班课**（`kind: "course"`）：LiveKit 双向互动，**控制人数上限**（默认 30 人，范围 2～50 人）。
> - **大班课**（`kind: "live_course"`）：单向直播观看（HLS/FLV `playUrl`），**不限人数**，适合接阿里云/腾讯云直播 CDN。

---

## 1. 两个类型的对比

| 维度 | 小班课（`course`） | 大班课（`live_course`） |
| --- | --- | --- |
| 入口 | 底部 **`网课`** Tab → 统一列表（开课时选「小班课」） | 底部 **`网课`** Tab → 统一列表（开课时选「大班课」） |
| 通道 | LiveKit SFU（低延迟双向互动） | CDN 直播流 `playUrl`（`video_player` 单向观看） |
| 人数控制 | **默认 30 人 / 上限 50 人**（满员显示 `已满`） | **不限人数**（展示 `N 人在看`） |
| 开课权限 | 管理员或 `COURSE_CREATOR_USER_IDS` 白名单 | 管理员或 `COURSE_CREATOR_USER_IDS` 白名单 |
| 开课表单 | 课程标题 + 最大人数（2～50） | 课程标题 + 直播流地址（可留空用环境变量默认） |
| 房间页面 | 复用 `MeetingRoomPage` | `LiveCoursePlayerPage` |

---

## 2. 服务端接口契约（`chat-api`）

| 接口 | 说明 |
| --- | --- |
| `POST /meeting/course_permission` | 返回 `{ canCreateCourse, defaultMaxParticipants, maxParticipantsLimit }` |
| `POST /meeting/create` | `course` 校验白名单与人数范围（2～50）；`live_course` 校验白名单、不占 LiveKit token，支持 `playUrl` 或 `LIVE_COURSE_DEFAULT_PLAY_URL` |
| `POST /meeting/list` | 按 `kind: "course"` / `kind: "live_course"` 分别查询（均返回 `participantCount`，`course` 额外返回 `maxParticipants`，`live_course` 返回 `playUrl`） |
| `POST /meeting/join` | `course` 锁内硬校验人数上限（重连不重复占位）；`live_course` 直接计入观看人数并返回 `playUrl` |
| `POST /meeting/leave` / `/meeting/end` | 正常离开/讲师结束，释放名额；最后一人离开自动置 `ended` |
| `POST /meeting/livekit/webhook` | `course` 异常掉线时自动释放名额与结束空房 |

---

## 3. 环境变量

- `COURSE_CREATOR_USER_IDS`：允许发起小班网课/大班课的讲师白名单（逗号分隔 `userID`）。
- `LIVE_COURSE_DEFAULT_PLAY_URL`：大班课未填流地址时的默认 HLS/FLV 播放地址。

---

## 4. 后续演进备忘（非当前 MVP）

- 大班课接入 LiveKit Egress 自动转推阿里云/腾讯云直播并开启自动录制回放。
- 大班课叠加公屏提问区（可复用独立弹幕通道或 OpenIM 群消息）。
- `meetingStore` 迁移至 Redis 支持多实例与重启持久化。
