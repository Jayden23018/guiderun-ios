import Foundation

// MARK: - Error Code
enum ErrorCode: String, Codable, Sendable {
    case invalidVerificationCode = "INVALID_VERIFICATION_CODE"
    case orderNotFound = "ORDER_NOT_FOUND"
    case orderAlreadyAccepted = "ORDER_ALREADY_ACCEPTED"
    case invalidOrderStatus = "ORDER_STATUS_NOT_ALLOWED"
    // 后端 `RoleController.setRole` 是**一次性设角色**：角色非 UNSET 直接 409。
    // 后端没有任何角色切换端点，所以这个码只会出现在首次选角色的并发场景，
    // 不要再把它当成「有进行中订单挡住了切换」——那是本仓库历史误映射，已删除对应入口。
    case roleAlreadySet = "ROLE_ALREADY_SET"
    case volunteerNotAvailable = "VOLUNTEER_NOT_AVAILABLE"
    case volunteerNotApproved = "VOLUNTEER_NOT_VERIFIED"
    // 必修线上培训未完成（后端迁移 `0043`，2026-09-09 培训模块重新上线）。
    //
    // ⚠️ **正常路径下客户端见不到它**：未完成必修培训的人不进后端派单候选池
    // （`ScoringService`），根本收不到派单，派单弹窗也就不会出现 —— 按不到「接单」。
    // 它只在**竞态**里出现：推送发出之后培训状态才变，最典型的是管理员刚上线了一门新必修课。
    //
    // 🚩 文案**不能与 `VOLUNTEER_NOT_VERIFIED` 共用**：那条说的是「去完成身份核验」，
    // 共用会让志愿者去做一件根本不需要的事。这条要说「去做培训」，
    // 并且界面上得真有一个去得了培训页的入口（`VolunteerHomeView` 的派单卡片里那个按钮）。
    case trainingNotCompleted = "TRAINING_NOT_COMPLETED"
    case appointmentTooSoon = "APPOINTMENT_TOO_SOON"
    // 下单时间类的另外两条（后端 `ErrorCode.java:174-190`，N134 随 `OrderCreationService` 一起上线）。
    // 校验顺序在 `APPOINTMENT_TOO_SOON` 之后：先时长、再夜间窗口。**两条都命中时后端返回 `APPOINTMENT_TOO_LONG`**（跨多天的超长单必然也跨夜），
    // 所以那句文案不能提夜间，否则用户改完时段还是过不了。
    //
    // ⚠️ `APPOINTMENT_TOO_LONG` 当前**客户端到不了**：表单选择器最大 120 分钟
    // （`BookingDurationOption.oneTwenty`），语音那条被 `VoiceOrderWizard.acceptedDurationMinutes`
    // 夹在 10–300。映射它的理由和 `introCallRequired` 一样 —— 别把一个有确切含义的 422
    // 念成「未知错误 (422)」。契约一放宽（或哪天加了自定义时长输入）它立刻就是活分支。
    // `APPOINTMENT_IN_NIGHT_WINDOW` 相反，**现在就到得了**：客户端没有任何夜间校验，21:00 出发跑两小时是一次完全正常的操作。
    case appointmentTooLong = "APPOINTMENT_TOO_LONG"
    case appointmentInNightWindow = "APPOINTMENT_IN_NIGHT_WINDOW"
    // 跨天预约（后端迁移 `0041`，2026-09-05）。**此前下单只有下限没有上限。**
    // 客户端已经在选择器上封了 7 天（`AppConstants.Timing.maximumBookingLeadDays`），
    // 所以正常路径下见不到 `APPOINTMENT_TOO_FAR`；映射它是因为那个天数是**后端配置**
    // （`app.order.max-lead-days`），后端调小的那一天，选择器上的 7 天就是错的，而这条 422 是当天唯一还能说清「为什么被拒」的东西。
    case appointmentTooFar = "APPOINTMENT_TOO_FAR"
    // 同批新增：同时最多 3 张未完成预约（`app.order.max-concurrent-scheduled`）。
    // 🚩 它与 `DUPLICATE_ORDER` 是一对，别混：那条现在只拦**时段冲突**，这条拦**总数**。客户端**算不出**它（拿不到「我还有几张未走完的单」的总数），只能等后端拒。
    case tooManyScheduledOrders = "TOO_MANY_SCHEDULED_ORDERS"
    case validationFailed = "VALIDATION_ERROR"
    case unauthorized = "UNAUTHORIZED"
    case activeOrderAccountDeletionBlocked = "ACTIVE_ORDER_ACCOUNT_DELETION_BLOCKED"
    case activeEmergencyAccountDeletionBlocked = "ACTIVE_EMERGENCY_ACCOUNT_DELETION_BLOCKED"
    case keepWaitingLimitReached = "KEEP_WAITING_LIMIT_REACHED"
    case orderDispatchMismatch = "ORDER_DISPATCH_MISMATCH"
    case orderConcurrentConflict = "ORDER_CONCURRENT_CONFLICT"
    case tooManyRequests = "TOO_MANY_REQUESTS"
    case notOrderParticipant = "NOT_ORDER_PARTICIPANT"
    case invalidTimestamp = "INVALID_TIMESTAMP"
    case phoneFormatInvalid = "PHONE_FORMAT_INVALID"
    case userNotFound = "USER_NOT_FOUND"
    case notFound = "NOT_FOUND"
    case badRequest = "BAD_REQUEST"
    case securityForbidden = "SECURITY_FORBIDDEN"
    case resourceNotFound = "RESOURCE_NOT_FOUND"
    case duplicateOrder = "DUPLICATE_ORDER"
    // 后端 2026-07-31（`7bce0b3`）把「已评价过此订单」从 `DUPLICATE_ORDER` 拆出来独立成码，
    // 此后 `DUPLICATE_ORDER` 只剩「已有进行中的订单」一种语义，两个码各自有确定文案。
    case reviewAlreadySubmitted = "REVIEW_ALREADY_SUBMITTED"
    case registrationStepInvalid = "REGISTRATION_STEP_INVALID"
    case internalError = "INTERNAL_ERROR"
    case idInfoInvalid = "ID_INFO_INVALID"
    case idCardAlreadyRegistered = "ID_CARD_ALREADY_REGISTERED" // 一证一个志愿者（后端 #924）。证件没问题，别引导去核对
    case orderInProgress = "ORDER_IN_PROGRESS"
    case orderPermissionDenied = "ORDER_PERMISSION_DENIED"
    case smsSendLimitExceeded = "SMS_SEND_LIMIT_EXCEEDED"
    // 盲人下单前置门槛，后端 `ErrorCode.java`「盲人下单前置条件类（403）」小节（2026-07-30 新增）。
    // 2026-11-05 起实名不再是门槛（#767），只剩紧急联系人这一档会拒。
    case identityNotVerified = "IDENTITY_NOT_VERIFIED" // 后端 backend#924 后不再返回；留着与 ErrorCode.java 对撞
    // 取代此前复用的通用 `ORDER_PERMISSION_DENIED`：后者与「非订单参与者」等场景共用一个码，
    // 客户端无法程序化区分，只能猜 message。
    case emergencyContactRequired = "EMERGENCY_CONTACT_REQUIRED"
    // 紧急求助撤销权（后端 `ErrorCode.java:111-115`，2026-07-31 随「受助者 ≠ 触发者」修复一起上线）。
    // 陪同者不得关闭被陪同者的警报 —— 一对一陪跑里志愿者本身可能就是威胁来源，
    // 所以志愿者传 `action=FALSE_ALARM` 恒 403，志愿者端也就不提供「误触」按钮。
    case emergencyVolunteerCannotDismiss = "EMERGENCY_VOLUNTEER_CANNOT_DISMISS"
    case emergencyNotOwner = "EMERGENCY_NOT_OWNER"
    case emergencyAlreadyClosed = "EMERGENCY_ALREADY_CLOSED"
    // 紧急联系人专用码，后端 `ErrorCode.java` 「紧急联系人类（400）」小节的三个值。
    case contactLimitExceeded = "CONTACT_LIMIT_EXCEEDED"
    case contactMinimumRequired = "CONTACT_MINIMUM_REQUIRED"
    case contactFieldRequired = "CONTACT_FIELD_REQUIRED"
    // 行程实时分享（后端 `ErrorCode.java:119`，2026-08-13 随 `POST /api/orders/{id}/share` 上线）。
    // 终态订单不能再开新链接。客户端在终态**隐藏**分享入口而不是禁用后报错，
    // 所以这个码只会在竞态里出现：订单页每 5 秒轮询一次，用户可能正好在订单刚结束的窗口里按下。
    // 映射它不是为了那个窗口好看，是为了别把一个有确切含义的 409 念成「未知错误 (409)」。
    case shareOrderAlreadyFinished = "SHARE_ORDER_ALREADY_FINISHED"
    // 接单前通话磨合（后端 `ErrorCode.java:111` / `:119`，2026-08-21 随迁移 `0031` 上线）。
    //
    // `INTRO_CALL_NOT_ACTIVE` 最常见的成因**不是客户端乱调**，而是这一轮的 20 分钟窗口已经超时、
    // 订单已经换了下一个候选人，用户此刻才把表态发上来。所以文案说「这一轮已经结束」，
    // 不能说成「参数错误」或「操作失败」——后者会让人以为再点一次就好。
    case introCallNotActive = "INTRO_CALL_NOT_ACTIVE"
    // 陌生人试图跳过通话直接接单。客户端按推送里的 `requiresIntroCall` 决定发哪个 action，
    // 所以正常路径下见不到它；它出现意味着**推送发出之后**这一对的磨合记录或后端开关变了。
    // `VolunteerHomeViewModel.respondToDispatch` 对这一种会自动改发 `INTERESTED` 重试一次，
    // 所以这句文案只在重试也失败时才会被念出来 —— 文案因此**不指任何按钮**：
    // 这条路径下界面上的主按钮是「接单」，让他去找一个不存在的「有意向」按钮是在骗人。
    case introCallRequired = "INTRO_CALL_REQUIRED"
    // 反过来的那一头（后端 2026-08-26 新增）：**已经磨合成功过的一对**又发了 `INTERESTED`。
    //
    // 🚨 这个码是本 App 会真撞上的，不是理论分支：派单弹窗只有「有意向」和「拒绝」两个按钮
    // （`VolunteerHomeView.dispatchOverlay`），界面上**没有任何控件能发 `ACCEPT`**。
    // 所以只把它翻成一句文案就等于让志愿者卡在一个本该能接的单上 ——
    // `respondToDispatch` 收到它会自动改发一次 `ACCEPT`，用户无感。
    //
    // 后端刻意不替客户端转：`INTERESTED` 不构成接单、聊崩了没有统计损失，`ACCEPT` 当场把人
    // 绑在这一单上，把不承诺静默转成承诺是后端最不该做的事。所以这一步必须由客户端做。
    case introCallNotRequired = "INTRO_CALL_NOT_REQUIRED"
    // 固定搭档收藏（后端 `ErrorCode.java:169` / `:176`）。
    //
    // 🚨 `FAVORITE_VOLUNTEER_NOT_ELIGIBLE` 是**两种情况同码同文案**：「没一起跑完过」与
    // 「这个 id 根本不是志愿者」。契约点名要求客户端**不要试图区分** ——
    // 区分开就等于确认了这个 id 是个志愿者，那个端点就成了枚举接口。
    // 所以文案只说门槛，不说「这个人不存在」。
    case favoriteVolunteerNotEligible = "FAVORITE_VOLUNTEER_NOT_ELIGIBLE"
    case favoriteVolunteerLimitExceeded = "FAVORITE_VOLUNTEER_LIMIT_EXCEEDED"
    // 陪跑员单方面退出过这一对（后端迁移 `0044`，handoff issue #309）。**不能复用上面那句**：
    // 这一对恰恰一起跑完过，念「需要先一起跑完」是假话；也不引导重试，重试结果一模一样。
    case favoriteVolunteerOptedOut = "FAVORITE_VOLUNTEER_OPTED_OUT"
    // 常用出发地点到顶（后端 `FavoriteAddressService.create`，默认 20 个，#648）。契约要求念「先删一个」，不念「保存失败」。
    // 念本地文案不念后端原文：原文带「20 个」，和 iOS 本机上限 10 个对不上（见 `BlindStartPlaceCopy.full`）。
    case favoriteAddressLimitExceeded = "FAVORITE_ADDRESS_LIMIT_EXCEEDED"
    // 求助没结案时志愿者结束不了服务（`POST /api/orders/{id}/finish` 409，handoff issue #387 ③）。
    // 🔴 文案**不许引导志愿者去点「撤销求助」**—— 那个动作对他恒 403，出口在跑者本人或客服。
    case orderHasActiveEmergency = "ORDER_HAS_ACTIVE_EMERGENCY"
    // 志愿者接单守卫（后端 `ErrorCode.java:109`，2026-09-04 随架构复核 N126 上线）。
    // 在它之前没有任何守卫拦「一个人接两单」—— 接单锁按订单加，拦得住两个人抢一单。
    //
    // 🚨 **文案不能和 `ORDER_ALREADY_ACCEPTED` 共用，两者意思相反**：那个是「这一单被别人抢走了」
    // （该去看别的单），这个是「你自己那个时段有事」（该换个时段的单）。
    //
    // ⚠️ 判据在 2026-09-05 变过一次，文案跟的是**改后**的语义：从「有没有占用中的单」
    // 改成「有没有**时间重叠**的占用中的单」（`DispatchService.hasTimeConflict`，两侧各外扩
    // `app.order.booking-buffer-minutes`）。所以不能说「您还有一单没有完成」——
    // 跨天预约上线后接了后天的单照样能接今天的，照旧文案会让他去找一张根本不冲突的单。
    case volunteerAlreadyEngaged = "VOLUNTEER_ALREADY_ENGAGED"
    // 二要素核验（阿里云 CloudAuth Id2Meta）**服务本身**没跑通：网络/超时/鉴权/配额/返回体残缺。
    // 后端 `AliyunIdVerifyService.verifyIdCard`。iOS 只在志愿者 `POST /api/volunteer/registration/step1` 会遇到
    // （视障跑者实名 2026-11-05 取消，#767）。
    //
    // 🚨 **必须与 `ID_INFO_INVALID`(400) 分开，且绝不引导去核对证件** —— 用户的证件没有任何问题，
    // 让他去核对是在浪费他的时间，重试才有意义。此前这两种情况返的是同一个结果，
    // 而服务故障那次还会把他永久写成 `verifyStatus=FAILED`（只有管理员能改回来）。
    case idVerifyUnavailable = "ID_VERIFY_UNAVAILABLE"
    // 陪跑员订单页 v2（后端 #418 / #362）。两条都是「时间还没到」，阈值由后端配置。
    // 后端 message 带着最早可操作的时刻（`M月d日 HH:mm`，可直接朗读），**念它**（`prefersServerMessage`，#659）。
    // `DEPARTURE_TOO_EARLY`：早于开跑前 `app.order.en-route-earliest-minutes` 调 `en-route`。
    case departureTooEarly = "DEPARTURE_TOO_EARLY"
    // `END_WAIT_TOO_EARLY`：到达后还没等满 `app.order.arrival-wait-timeout-minutes`。
    case endWaitTooEarly = "END_WAIT_TOO_EARLY"
    // 「开始陪跑」的两道 409（后端 #307 ①，迁移 0046），客户端要**分开处理**：
    // `SERVICE_START_TOO_EARLY`：距约定开跑还有超过 `start-service-earliest-minutes`，纯时间问题。
    case serviceStartTooEarly = "SERVICE_START_TOO_EARLY"
    // `BLIND_CONFIRMATION_PENDING`：盲人还没点头。不是死锁（开跑 + 宽限后可单方面开始），**不置灰按钮**。
    case blindConfirmationPending = "BLIND_CONFIRMATION_PENDING"
    case blindSafetyConfirmationPending = "BLIND_SAFETY_CONFIRMATION_PENDING" // 结束这一头的同类码（#902）：跑者还没确认安全
    // 通话后的见面安排单（后端 #755 / #757，2026-10-15）。文案在 `IntroCallMeetupCopy`，取自视觉稿 v2。
    //
    // 🚩 `INTRO_CALL_PLAN_STALE` **不是错误**：盲人确认时陪跑员又改了一版。它在服务层就被接住，
    // `OrderServing.confirmIntroCallPlan` 返回 `.planChanged`，正常路径下不会走到 `localizedMessage`；
    // 映射它只为别处（例如老入口 `submitIntroCallDecision`）碰到时也念对的话，而不是「未知错误 (409)」。
    case introCallPlanStale = "INTRO_CALL_PLAN_STALE"
    case introCallPlanRequired = "INTRO_CALL_PLAN_REQUIRED"
    // 🚨 刻意不说原因：真实原因是跑者在该时段另有一单。
    case introCallPlanTimeUnavailable = "INTRO_CALL_PLAN_TIME_UNAVAILABLE"
    case introCallPlanTooFarFromOriginal = "INTRO_CALL_PLAN_TOO_FAR_FROM_ORIGINAL"
    case introCallPlanTooManySubmissions = "INTRO_CALL_PLAN_TOO_MANY_SUBMISSIONS"
    // 503：改了集合点，后端按新坐标算地址没算出来（backend#1092 / #756）。不改地点重交照常成功；
    // 被拒的这一次也计入每轮提交次数，所以客户端不自动重试，由陪跑员点「不改地点，直接提交」。
    case introCallPlanLocationUnverified = "INTRO_CALL_PLAN_LOCATION_UNVERIFIED"
    // 跑者在汇合态取消得太早（后端 #682，iOS #395）：距「这一次到达」与「计划开跑」中较晚的那个
    // 还不足后端配置的分钟数。后端 `message` 带着可取消的时刻，**念它**（`prefersServerMessage`）——
    // 本地文案说不出时刻。正常路径下按钮到点前是置灰的，走到这里多半是两端时钟有偏差。
    case blindCancelTooEarly = "BLIND_CANCEL_TOO_EARLY"
    // 账号被平台停用后下单或接单（backend#880）。🚨 **不是登录问题**：登录、查看订单、紧急求助都不受影响，
    // 所以它不走会话过期那条路，也不许引导重新登录。
    case accountSuspended = "ACCOUNT_SUSPENDED"
    // 工单或举报数到顶（backend#880）。后端 message 带着具体数量，**念它**。
    case supportTicketLimitExceeded = "SUPPORT_TICKET_LIMIT_EXCEEDED"
    // 受控公开的建单闸门（backend#896，iOS #667）：message 说清开放城市 / 值守时段，**念它**。见 `LaunchScopeCopy`。
    case orderServiceNotOpen = "ORDER_SERVICE_NOT_OPEN"
    case orderOutsideOpenArea = "ORDER_OUTSIDE_OPEN_AREA"
    case appointmentOutsideDutyHours = "APPOINTMENT_OUTSIDE_DUTY_HOURS"
    // 实名时未满 18 周岁（backend#1010，#901 F-5）：判断在调阿里云之前，不扣核验次数、不落库，**重试没有意义**。
    // 🚨 文案不许引导「去核对证件」—— 证件没有错，是年龄不够。后端 message 已写好整句，**念它**。
    case underageNotAllowed = "UNDERAGE_NOT_ALLOWED"

    var localizedMessage: String {
        switch self {
        case .invalidVerificationCode:
            return "验证码错误，请重新输入。"
        case .orderNotFound:
            return "订单不存在。"
        case .orderAlreadyAccepted:
            return "该订单已被其他陪跑员接单。"
        case .invalidOrderStatus:
            return "当前订单状态不允许此操作。"
        case .roleAlreadySet:
            return "身份已设定，不可修改。"
        case .volunteerNotAvailable:
            return "你当前未开启接单状态。"
        case .volunteerNotApproved:
            // 后端接单守卫（403 VOLUNTEER_NOT_VERIFIED）2026-12-09 起只看身份核验，证书选填：
            // 做完实名和人脸认证即可；拒绝人脸的人要等身份材料审核通过。
            // case 名与 rawValue 不一致是历史命名，不要改 rawValue。
            return "请先完成实名和人脸认证；选择人工审核的，请上传身份材料并等审核通过后再接单。"
        case .trainingNotCompleted:
            // 🚩 与上一条**必须说不同的事**：那条要他去传材料，这条要他去做培训。
            //    共用文案会让他传一份根本不需要的东西，而门槛一动不动。
            //
            // 🚩 指路写「设置」而不是「我的」：志愿者端**没有**叫「我的」的页面 ——
            //    入口是 `VolunteerSettingsView`，`navigationTitle` 是「设置」，
            //    首页底部那格图标也标「设置」。全仓志愿者端零处出现「我的」。
            //    在一个无障碍 App 里把人指向一个不存在的页面，比不指路更糟：
            //    他会一直找下去，而屏幕上确实没有那个东西。
            //    （⚠️ 后端 `VOLUNTEER_NOT_AVAILABLE` 的 message 至今写着「请在「我的」中开启」，
            //    那是既有缺陷，已在 review 里记下，本轮不夹带修改别人的文案。）
            //
            // 指路本身不是废话：这个码只在竞态里出现，那一刻派单弹窗已经关掉了，
            // 首页那个「去培训」按钮也可能还没刷新出来。
            return "还有必修培训没有完成，请在「设置 → 陪跑培训」里学完后再接单。"
        case .appointmentTooSoon:
            return "预约时间需要至少30分钟之后。"
        case .appointmentTooLong:
            // 只说时长，不提夜间：两条同时命中时后端返回的就是这一条，
            // 而这种单（跨多天）先要改短，改时段没用。
            return "单次陪跑最长5小时，请缩短时长后再提交。"
        case .appointmentInNightWindow:
            // 🚨 必须说清判据是**整段**。只说「这个时间不能约」的话，21点出发的用户
            // 会认为自己没碰到22点，把开始时间往前挪一点再试一次 —— 而真正越界的是结束时间。
            //
            // 语音那条路**指望不上后端的解析追问兜底**：`/api/orders/voice/parse` 也查夜间窗口
            // （`VoiceOrderService.nightWindowReask`），但那个端点拿不到时长，只能按最短一单
            // （`MIN_DURATION_MINUTES` = 10 分钟）探一次 —— 后端自己在 `:832` 写明了这一点。
            // 于是「21点出发跑两小时」在解析轮照样放行，到提交才被拒，而用户此时已经确认过一遍。
            // 这句话是那种情况下他唯一能听到的解释。
            //
            // 时刻用「晚上10点 / 早上5点」而不是后端那句的 `22:00` / `05:00`：这段要过 TTS，
            // 念数字冒号不如念钟点稳。语义两边一致，措辞刻意不抄。
            return "晚上10点到次日早上5点不安排陪跑，"
                + "请改到白天，或缩短时长在晚上10点前结束。"
        case .appointmentTooFar:
            // 不写死「7 天」：那是后端配置，而这条码恰恰是在**客户端那个 7 天已经不对**时才会到达。
            // 念一个错的天数比不念更糟 —— 用户会照着它改，然后再被拒一次。
            return "这个日期太远了，暂时约不了。请改到近一些的日子。"
        case .tooManyScheduledOrders:
            // 同理不写死「3 个」。说清**出路**（完成或取消一个），否则用户不知道自己该做什么。
            return "你手上没跑完的预约已经到上限了。完成或取消其中一个，再来约新的。"
        case .validationFailed:
            return "提交内容不符合要求，请检查后重试。"
        case .unauthorized:
            return "登录已过期，请重新登录。"
        case .activeOrderAccountDeletionBlocked, .activeEmergencyAccountDeletionBlocked:
            return AccountDeletionBlockCopy.message(for: self)
        case .keepWaitingLimitReached:
            return "延长次数已达上限，无法继续等待。"
        case .orderDispatchMismatch: // 后端 #371 起主要是「邀请已过期，哪怕过期扫描还没跑到它」
            return "这个邀请已失效，回复时间已过。" // 旧文案「未派送给您」读起来像系统出错
        case .orderConcurrentConflict:
            return "操作冲突，请重试一次。"
        case .tooManyRequests:
            return "请求过于频繁，请稍后再试。"
        case .phoneFormatInvalid:
            return "手机号格式不正确。"
        case .userNotFound:
            return "用户不存在。"
        case .notFound:
            return "请求的资源不存在。"
        case .badRequest:
            return "请求参数有误。" // 只在后端 message 为空时才会被念到（`prefersServerMessage`）
        case .securityForbidden:
            return "没有权限执行此操作。"
        case .resourceNotFound:
            return "请求的资源不存在。"
        case .duplicateOrder:
            // 🚩 2026-09-05 改口径（跨天预约上线）：后端判据从「有任何未走完的单」改成
            // **时段冲突**（与任一未走完订单的时间区间相交，两侧各外扩 60 分钟）。
            // 原文案「您有进行中的订单，请完成后再下单」自那天起就是错的 ——
            // 约了后天早上的单之后，今天临时想跑**照样能下单**，说成「有进行中的订单」
            // 会让用户去取消一张完全不冲突的预约。
            return "该时间段已有预约，请换一个时间。"
        case .reviewAlreadySubmitted:
            return "你已评价过此订单。"
        case .registrationStepInvalid:
            return "注册步骤不正确，请重新开始。"
        case .internalError:
            return "服务器内部错误，请稍后重试。"
        case .idInfoInvalid:
            return "身份信息核验未通过，请检查后重试。"
        case .idCardAlreadyRegistered:
            // 2026-12-03 负责人定（backend#1103）：看到它的一定是过了活体的证件本人，客服处理不了，所以不给「联系客服」。
            // 后端 #1098 起只在活体结果接口返回；step1 不再返回，那条分支保留无害。
            return "这张身份证已经注册过志愿者账号，请用原账号登录。"
        case .orderInProgress:
            // 后端只在「取消受阻」这一处抛该码（`OrderLifecycleService`），文案跟着这个唯一场景走。
            return "陪跑员已出发或服务进行中，如需取消请联系陪跑员。"
        case .orderPermissionDenied:
            // 后端确认该码只剩 `OrderQueryService` 一个抛出点，场景是只读查询越权（handoff Q8）。
            return "你无权查看此订单。"
        case .smsSendLimitExceeded:
            return "短信发送已达上限，请稍后重试。"
        case .identityNotVerified:
            return "暂时不能下单，请稍后重试。" // 视障跑者 2026-11-05 取消实名（#767），不再指向已删的实名页
        case .emergencyContactRequired:
            return "还没有设置紧急联系人，暂时不能下单。请先添加至少 1 位紧急联系人，并把其中 1 位设为主联系人。"
        case .notOrderParticipant:
            return "你不是该订单的参与方。"
        case .invalidTimestamp:
            return "时间参数格式错误。"
        case .emergencyVolunteerCannotDismiss:
            // 文案面向志愿者：他不该有撤销权，能做的只有确认对方是否需要帮助。
            return "陪跑员不能撤销求助，请确认对方是否需要帮助。"
        case .emergencyNotOwner:
            return "只能撤销自己发出的紧急求助。"
        case .emergencyAlreadyClosed:
            return "该求助已经结束，无需再操作。"
        case .contactLimitExceeded:
            return "最多添加 5 个紧急联系人，请先删除一个再添加。"
        case .contactMinimumRequired:
            return "至少保留 1 个紧急联系人，请先添加新的再删除。"
        case .contactFieldRequired:
            return "请填写联系人姓名和手机号。"
        case .shareOrderAlreadyFinished:
            return RunPlanLiveShareCopy.alreadyFinished
        case .introCallNotActive:
            return IntroCallCopy.roundAlreadyEnded
        case .introCallRequired:
            // 只有**自动改发 `INTERESTED` 也失败**时才会被念到（正常路径下用户看不到这一句）。
            // 所以文案说的是「再试一次」这个还能做的动作，不是让用户自己去选「有意向」——
            // 客户端已经替他选过了，再叫他选一遍只会让人以为按钮坏了。
            return "此订单需先与跑者通话确认，请再试一次。"
        // 反方向同理：只有**自动改发 `ACCEPT` 也失败**时才会被念到。
        case .introCallNotRequired:
            return "你们已完成通话确认，可直接接单。"
        case .favoriteVolunteerNotEligible:
            return PartnerStreakCopy.favoriteNotEligible
        case .favoriteVolunteerLimitExceeded:
            return PartnerStreakCopy.favoriteLimitExceeded
        case .favoriteVolunteerOptedOut:
            return PartnerStreakCopy.favoriteOptedOut
        case .favoriteAddressLimitExceeded:
            return BlindStartPlaceCopy.full
        case .orderHasActiveEmergency:
            return "此订单还有没结束的求助，现在还不能结束服务。需要跑者本人撤销，或者等客服处理完。"
        case .volunteerAlreadyEngaged:
            return "该时间段你已接受其他预约，请选择其他时间段。"
        case .idVerifyUnavailable:
            return "身份认证服务暂时不可用，请稍后重试。"
        case .departureTooEarly: // 这四条只在后端 message 为空时才会被念到（`prefersServerMessage`）
            return "现在出发还太早。到时间后「我出发了」会亮起来。"
        case .endWaitTooEarly:
            return "还没等满时限。到时间后按钮会换成「结束等待」。"
        case .serviceStartTooEarly:
            // 不说「到点按钮会亮」：后端没有结构化的最早可操作时刻字段，按钮不会自己变。
            return "还没到可以开始跑步的时间，请稍后再按。"
        case .blindConfirmationPending: // 说出跑者那一端的按钮名：两人站在一起，陪跑员可以直接告诉对方按哪个
            return "还需要跑者在手机上按「开始跑步」。可以请对方按一下，或稍等再试。"
        case .blindSafetyConfirmationPending: return FinishSafetyCopy.pendingFallback
        case .introCallPlanStale:
            return IntroCallMeetupCopy.planChangedRelisten
        case .introCallPlanRequired:
            return IntroCallMeetupCopy.planNotSubmittedYet
        case .introCallPlanTimeUnavailable:
            return IntroCallMeetupCopy.planTimeUnavailable
        case .introCallPlanTooFarFromOriginal:
            return IntroCallMeetupCopy.planTooFarFromOriginal
        case .introCallPlanTooManySubmissions:
            return IntroCallMeetupCopy.planTooManySubmissions
        case .introCallPlanLocationUnverified:
            return IntroCallMeetupCopy.planLocationUnverified
        case .blindCancelTooEarly:
            // 只在后端 message 为空时才会被念到（`prefersServerMessage`）。
            return BlindArrivalCancelCopy.tooEarlyFallback
        case .accountSuspended:
            // 只在后端 message 为空时才会被念到（`prefersServerMessage`）。
            return AccountSuspensionCopy.fallback
        case .supportTicketLimitExceeded:
            return "提交次数已到上限，请过段时间再提交。"
        case .orderServiceNotOpen, .orderOutsideOpenArea, .appointmentOutsideDutyHours: return LaunchScopeCopy.rejectionFallback(for: self)
        case .underageNotAllowed: // 只在后端 message 为空时才会被念到（`prefersServerMessage`）
            return "年满 18 周岁才能使用助盲跑，您的身份证显示未满 18 周岁，暂时无法完成实名认证。"
        }
    }

    var ttsMessage: String {
        localizedMessage
    }
}
