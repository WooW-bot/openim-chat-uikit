# 群语音房与群视频会议需求文档（PRD）

> 版本：v1.0  
> 范围：群专属实时音视频房间（`voice_room` 语音房 / `meeting` 视频会议），基于 OpenIM 群关系与 LiveKit SFU。

---

## 1. 产品定位与边界

- **群专属**：视频会议与语音房仅挂在群聊下，不提供首页全局大厅、不提供跨群分享、不设房间密码。
- **首页入口收敛**：消息页右上角 `+` 菜单仅保留 `创建群聊`、`添加好友/群`、`扫一扫`；通讯录「添加」页不展示会议/语音房入口。
- **1 步直达开房**：点击群内「发起群语音房」或「发起群视频会议」后，直接使用**群名称**、`password: ""` 直接创建并进房，不弹主题/密码表单。
- **不自动发大卡片**：创建房间时不在群聊流自动发送 `903` 大卡片；仅在房间**发起（`start`）/结束（`end`）**时发送居中灰字提示（`customType: 905`，`unreadCount: false`），不发加入/离开提示，保持聊天流干净。

---

## 2. 入口与状态展示

| 位置 | 展示规则 | 交互 |
|---|---|---|
| 群聊顶部（标题栏下方） | 存在进行中房间时展示吸顶横幅：`正在进行语音房 · N 人` / `正在进行视频会议 · N 人` + `加入` | 点击直接加入；通过 `904`（纯在线信令，携带 `participantCount`）+ `905`（`start`/`end` 灰字消息）实时同步，房间结束自动隐藏 |
| 会话列表群行 | 群标题右侧展示胶囊角标：语音房（绿色 `#07C160` `语音房 N`）、视频会议（蓝色 `#10AEFF` `会议中 N`） | 点击角标**一键直接进房**；点击行其余区域打开群聊；通过 `904`（`onlineOnlyMessages`）+ `905`（`newMessages`）实时同步，结束后自动消失 |
| 群聊 `+` 操作菜单 | 固定展示「发起群语音房」「发起群视频会议」 | 按第 3 节权限与第 4 节互斥规则执行 |
| 房间右上角 | 不提供跨群分享按钮 | 避免 B 群出现 A 群卡片、破坏群边界 |

---

## 3. 权限矩阵（前后端双层校验）

OpenIM 群角色：`100` = 群主，`60` = 管理员，`20` = 普通成员。

| 操作 | 非群成员 | 普通成员（`memberCount ≤ 50`） | 普通成员（`memberCount > 50`） | 群主 / 管理员 |
|---|---|---|---|---|
| 发起群语音房 | ❌ | ❌（提示：仅群主或管理员可发起语音房） | ❌ | ✅ |
| 发起群视频会议 | ❌ | ✅ | ❌（提示：超过 50 人的群仅群主或管理员可发起会议） | ✅ |
| 加入本群房间 | ❌（服务端校验拒绝） | ✅ | ✅ | ✅ |
| 替换进行中房间（`forceReplace`） | ❌ | ❌ | ❌ | ✅（弹窗确认「结束并开启」） |
| 结束自己创建的房间 | ❌ | ✅ | ✅ | ✅ |
| 结束他人创建的本群房间 | ❌ | ❌ | ❌ | ✅（离开菜单可选「结束会议/结束语音房」） |

> 常量：`_largeGroupMeetingThreshold = 50`（客户端 `example/lib/main.dart`）、`largeGroupMeetingThreshold = 50`（服务端 `chat/internal/api/chat/meeting.go`）。

---

## 4. 同群互斥与生命周期

1. **单群单房**：同一群同一时间最多保留 **1 个** `status == "ongoing"` 的房间（语音房与视频会议互斥）。
2. **冲突处理**：
   - 普通成员发起时若群内已有房间，提示 `当前群正在进行语音房/视频会议，请直接加入`。
   - 群主/管理员发起时若群内已有房间，弹窗确认 **`结束并开启`**，携带 `forceReplace: true` 接管替换。
3. **原子替换顺序**：服务端 `CreateMeeting` 先完成权限与非替换冲突校验 → 调用 LiveKit 获取新房间 token → **仅在 token 成功后**加锁将旧房间置 `ended` 并写入新房间，避免 token 失败误关旧房间。
4. **被结束/替换自动退出**：收到 `customType: 905`（`event == "end"`）消息时立刻提示「该语音房已结束」/「该会议已结束」、断开 LiveKit 并精确移除当前路由；另保留 `904` 兼容及 60 秒低频 `/meeting/info` 兜底。
5. **未读数策略**：遵循官方 OpenIM 机制（`905` 标记 `unreadCount: false`，实时接收不加红点、无提示音；全量同步校准按服务端 `maxSeq - hasReadSeq` 计算）。
6. **1v1 通话互锁**：用户当前处于 1v1 通话中（`_callCtrl.isBusy`）时，禁止进入群语音房或群视频会议，提示 `当前正在通话中，请先结束通话`。

---

## 5. 房间 UI 与体验规范

### 5.1 群语音房（`VoiceRoomPage`）
- **昵称与头像**：通过 OpenIM 资料（本地 `userInfo` + 远端 `getUsersInfo` 缓存）展示真实昵称和圆形 `WeChatAvatar`（无头像时回退首字母占位），不直接展示 userID。
- **麦位区**：按内容自适应高度（上限屏幕高度 `42%`，超出内部滚动），4 列网格（`childAspectRatio: 0.62`，头像半径 `24.0`），避免窄屏溢出。
- **听众区**：无听众时不占位；有听众时在「麦上发言 (N)」右侧展示 `听众 N ›` 胶囊，点击弹出底部听众列表抽屉（展示举手中角标与房主操作）。
- **公屏区**：`Expanded` 铺满剩余高度，去掉外层灰框，顶部加 `ShaderMask` 渐隐遮罩；每条消息使用贴合内容宽度的轻量半透明胶囊气泡。

### 5.2 群视频会议（`MeetingRoomPage`）与大房间保护
- **LiveKit 参数**：启用 `adaptiveStream: true`、`dynacast: true`、`simulcast: true`、`h540_169`。
- **自动静音与关摄像头**：进房时若远端已在会人数 `≥ 6`（`_autoMuteThreshold`），默认静音并关闭摄像头，并提示用户。
- **摄像头并发上限**：点击开摄像头时，若远端已有 `≥ 16`（`_maxVideoPublishers`）人发布摄像头画面，拦截并提示上限。
- **9 宫格分页**：使用 `PageView.builder`（`_tilesPerPage = 9`），超过 1 页底部展示圆点指示器；配合 `adaptiveStream` 自动暂停翻页外的视频拉流。

---

## 6. 服务端接口契约（`chat-api`）

| 接口 | 关键字段与校验 |
|---|---|
| `POST /meeting/create` | 入参：`title`、`kind`（`meeting`/`voice_room`）、`groupID`、`password`、`accessType`、`forceReplace`；校验群成员身份、角色权限、50 人门槛、同群互斥；先取 token 再原子写库，写入初始 `participants` 并发送 `904`（`participantCount: 1`）+ `905`（`start`） |
| `POST /meeting/join` | 入参：`meetingID`、`password`；校验群成员身份，将用户加入 `participants` 并发送 `904`（最新 `participantCount`，不发 `join` 灰字） |
| `POST /meeting/leave` | 入参：`meetingID`；校验群成员身份，从 `participants` 移除并发送 `904`（若最后一人离开则自动置 `ended` 并补发 `905` `end`） |
| `POST /meeting/info` | 入参：`meetingID`；返回房间信息、`participantCount` 与 `status`（`ongoing`/`ended`） |
| `POST /meeting/list` | 入参：可选 `kind`、`groupID`；返回进行中的房间列表（含 `participantCount`，倒序） |
| `POST /meeting/end` | 入参：`meetingID`；仅主持人或该群群主/管理员可结束，清空 `participants` 并发送 `904`（`ended`）+ `905`（`end`） |

---

## 7. 后续演进备忘（非当前阻塞）

- 将 `meetingStore`（当前单机内存 Map）替换为 Redis，支持多实例部署与重启持久化。
- 服务端结束/替换房间时联动 LiveKit `DeleteRoom` API，实现毫秒级踢出而非 5 秒轮询。
- 如需彻底双向互锁，可补充「群房中禁止拨出 1v1 通话」。
- 若未来需要跨群公开会议/临时链接入会，可重新给 `ConversationListPage` 接入 `onMeetingTap` / `onVoiceRoomTap`。
