import Combine
import SwiftUI

// 从 `EmergencyContactsView.swift` 拆出来（#756）：那个文件超了 SwiftLint 的 400 行上限。

// MARK: - Emergency Contacts ViewModel

/// 紧急联系人集合的唯一可变入口。
///
/// 契约要点（后端 `/api/users/{userId}/emergency-contacts`）：
/// - `DELETE` 与 `PUT .../set-primary` 都只返回空对象，**不返回列表**，
///   所以任何一次变更之后都必须重新 `GET` 整份列表再写回 `AppState`。
/// - 后端把「超过 5 个 / 少于 1 个 / 字段为空」全部抛成同一个 `BAD_REQUEST`，
///   只能靠中文 message 区分。因此客户端**先本地拦**（数量、必填、主联系人不变量），
///   本地拦不住时直接原样展示后端 message，不去解析 message 猜类型。
/// - 后端 `PUT .../{contactId}` 传 `isPrimary: false` 是无条件赋值，会把唯一主联系人变成 0 个。
///   所以更新请求一律原样回传当前 `isPrimary`，改主联系人只走 `set-primary` 端点。
@MainActor
final class EmergencyContactsViewModel: ObservableObject {
    /// 读列表的状态（#866）。读到过之后刷新失败停在 `.loaded`（页面规则），见 `failLoad`。
    @Published private(set) var listState: AsyncLoadState<[EmergencyContactResponse]> = .idle
    /// 进页时 `AppState` 里的缓存，服务端列表到手前先显示它。
    @Published private(set) var cachedContacts: [EmergencyContactResponse] = []
    private var listGeneration = 0
    @Published var isMutating = false
    @Published var errorMessage: String?
    @Published private(set) var statusMessage: String?
    var contacts: [EmergencyContactResponse] { listState.value ?? cachedContacts }
    var isLoading: Bool { listState.isLoading }
    /// 这一页从服务端拿到过列表没有。没拿到时 `contacts` 为空不代表真的一位都没有（弱网 load 失败、缓存为空）。
    var hasLoadedFromServer: Bool { listState.value != nil }

    /// 失败反馈的弹窗开关。
    ///
    /// 失败**必须自己弹出来**。它此前唯一的展示面是列表最末尾的一个 `Section`，而联系人到 4 位时
    /// 「新增」入口就已经被顶出屏幕（`blindRunUITests.swift` 的 `addContact` 注释记的就是这件事），
    /// 排在它后面的失败行只会更靠下 —— SwiftUI 的 `List` 压根不渲染屏幕外的行，于是「删除主联系人
    /// 被拦下」在屏幕上一个字都不多，只有 `speakError` 那一声。明眼志愿者与低视力用户拿到的
    /// 就是「点了没反应」。同形状的缺陷在账号删除预检那里已经修过一次
    /// （`AccountDeletionViewModel.isShowingPreflightBlock`，`AppState.swift`）。
    ///
    /// 成功的 `statusMessage` **刻意不弹**：那条只是补充确认，列表本身已经变了、`announce`
    /// 也播过，每次保存成功都弹一次等于给盲人多加一次「知道了」。它改成排在页首的概览行旁边。
    var isShowingFailure: Bool {
        get { errorMessage != nil }
        set { if !newValue { errorMessage = nil } }
    }

    private weak var appState: AppState?
    private var speechService: SpeechService?

    // MARK: Configuration

    func configure(with appState: AppState, speechService: SpeechService) {
        self.appState = appState
        self.speechService = speechService
        if cachedContacts.isEmpty {
            cachedContacts = appState.emergencyContacts
        }
    }

    // MARK: Derived state

    var contactCount: Int { contacts.count }

    var canAddContact: Bool { contacts.count < EmergencyContactRules.maxCount }

    /// 到达上限时「新增」按钮禁用的原因，同时用于展示和朗读。
    var addBlockedReason: String? {
        canAddContact
            ? nil
            : "已保存 \(EmergencyContactRules.maxCount) 位紧急联系人，达到上限。如需新增，请先删除一位。"
    }

    /// 确认过一位联系人都没有：新增的这位会是主联系人。只看本地 `contacts.isEmpty` 会在列表没加载到时误判，
    /// 发出 `isPrimary: true` 把服务端原来的主联系人顶掉（#807 审查）。
    var isKnownToHaveNoContacts: Bool { hasLoadedFromServer && contacts.isEmpty }

    var primaryContact: EmergencyContactResponse? {
        EmergencyContactResponse.singlePrimary(in: contacts)
    }

    /// 「重复当前状态」朗读内容。
    var listSummary: String {
        guard !contacts.isEmpty else {
            return "当前没有紧急联系人。至少需要 \(EmergencyContactRules.minCount) 位，最多 \(EmergencyContactRules.maxCount) 位。"
        }
        let primaryText = primaryContact.map { "主联系人是\($0.name?.nilIfBlank ?? "未命名联系人")。" }
            ?? "当前没有唯一的主联系人，请先设置一位主联系人。"
        return "共 \(contacts.count) 位紧急联系人，最多 \(EmergencyContactRules.maxCount) 位。\(primaryText)"
    }

    func accessibilityLabel(for contact: EmergencyContactResponse) -> String {
        var parts = [contact.name?.nilIfBlank ?? "未命名联系人"]
        if let relationship = contact.relationship?.nilIfBlank {
            parts.append("关系\(relationship)")
        }
        parts.append("电话\(contact.maskedPhone ?? "未填写")")
        parts.append(contact.isPrimary == true ? "主联系人" : "非主联系人")
        return parts.joined(separator: "，")
    }

    /// 删除前置守卫：本地先拦，服务端错误再兜底。
    func deletionBlockedReason(for contact: EmergencyContactResponse) -> String? {
        if contacts.count <= EmergencyContactRules.minCount {
            return "至少需要保留 \(EmergencyContactRules.minCount) 位紧急联系人，不能删除最后一位。"
        }
        if contact.isPrimary == true {
            return "这是当前主联系人。请先把另一位设为主联系人，再删除这一位。"
        }
        return nil
    }

    /// 删除被本地守卫拦下时只展示 + 朗读原因，不发请求。
    func reportDeletionBlocked(_ contact: EmergencyContactResponse) {
        guard let reason = deletionBlockedReason(for: contact) else { return }
        fail(with: reason)
    }

    // MARK: Actions

    func load() async {
        guard let appState, let userId = appState.userId else {
            // 会话未就绪时必须显式失败并朗读，否则盲人用户面对的是一个毫无反馈的空页面。
            failLoad("用户未登录，请重新登录后再试。")
            return
        }
        let previous = listState
        if previous.value == nil { listState = .loading(requestID: UUID()) }
        errorMessage = nil
        do {
            try await refreshContacts(appState: appState, userId: userId)
        } catch let error as APIError {
            if error.endsSession { listState = previous; return }
            failLoad(Self.displayMessage(for: error))
        } catch {
            failLoad(Self.loadFailure)
        }
    }

    static let loadFailure = "加载紧急联系人失败，请重试。"

    /// 屏幕上一位都没有时失败由 `RemoteContent` 显示并朗读，不弹窗（免得念两遍）；有内容时保留内容，弹窗 + 朗读。
    private func failLoad(_ message: String) {
        if listState.value == nil { listState = .failed(message: message) }
        if contacts.isEmpty { errorMessage = nil; statusMessage = nil } else { fail(with: message) }
    }

    func create(
        name: String,
        phone: String,
        relationship: String,
        makePrimary: Bool
    ) async -> Bool {
        if let addBlockedReason {
            fail(with: addBlockedReason)
            return false
        }
        if let validationMessage = Self.validationMessage(name: name, phone: phone, relationship: relationship) {
            fail(with: validationMessage)
            return false
        }
        // 第一位联系人必定是主联系人，后端也会强制。列表没从服务端拿到时不替它判，交给后端。
        let isPrimary = makePrimary || isKnownToHaveNoContacts
        let request = EmergencyContactRequest(
            name: name.trimmed,
            phone: phone.trimmed,
            relationship: relationship.trimmed.nilIfBlank,
            isPrimary: isPrimary
        )
        return await mutate(successMessage: "已添加紧急联系人\(name.trimmed)。") { appState, userId in
            _ = try await appState.profile.createEmergencyContact(userId: userId, request)
        }
    }

    func update(
        contact: EmergencyContactResponse,
        name: String,
        phone: String,
        relationship: String
    ) async -> Bool {
        if let validationMessage = Self.validationMessage(name: name, phone: phone, relationship: relationship) {
            fail(with: validationMessage)
            return false
        }
        // isPrimary 原样回传：后端对 false 是无条件赋值，改主联系人只走 set-primary。
        let request = EmergencyContactRequest(
            name: name.trimmed,
            phone: phone.trimmed,
            relationship: relationship.trimmed.nilIfBlank,
            isPrimary: contact.isPrimary ?? false
        )
        return await mutate(successMessage: "已更新紧急联系人\(name.trimmed)。") { appState, userId in
            _ = try await appState.profile.updateEmergencyContact(
                userId: userId,
                contactId: contact.id,
                request
            )
        }
    }

    @discardableResult
    func delete(_ contact: EmergencyContactResponse) async -> Bool {
        if let reason = deletionBlockedReason(for: contact) {
            fail(with: reason)
            return false
        }
        let name = contact.name?.nilIfBlank ?? "该联系人"
        return await mutate(successMessage: "已删除紧急联系人\(name)。") { appState, userId in
            try await appState.profile.deleteEmergencyContact(userId: userId, contactId: contact.id)
        }
    }

    @discardableResult
    func setPrimary(_ contact: EmergencyContactResponse) async -> Bool {
        guard contact.isPrimary != true else { return true }
        let name = contact.name?.nilIfBlank ?? "该联系人"
        return await mutate(successMessage: "已把\(name)设为主联系人。") { appState, userId in
            try await appState.profile.setPrimaryEmergencyContact(userId: userId, contactId: contact.id)
        }
    }

    func repeatStatus() {
        speechService?.speak(listSummary)
    }

    // MARK: Private

    /// 所有变更走同一条路径：本地已放行 -> 调用端点 -> 重新 GET 整份列表 -> 写回 AppState。
    /// 失败（含可恢复冲突）时保留当前列表，不清空、不局部改写。
    private func mutate(
        successMessage: String,
        operation: @escaping @MainActor (AppState, Int64) async throws -> Void
    ) async -> Bool {
        guard let appState, let userId = appState.userId else {
            fail(with: "用户未登录，请重新登录后再试。")
            return false
        }
        guard !isMutating else { return false }
        isMutating = true
        errorMessage = nil
        defer { isMutating = false }

        do {
            try await operation(appState, userId)
        } catch let error as APIError {
            handle(error)
            return false
        } catch {
            fail(with: "操作失败，请重试。")
            return false
        }

        do {
            try await refreshContacts(appState: appState, userId: userId)
        } catch {
            // 变更已生效但列表没刷新到：保留旧列表，明确告诉用户需要重新加载。
            fail(with: "操作已提交，但联系人列表刷新失败，请下拉重新加载。")
            return true
        }

        announce(successMessage, summary: listSummary)
        return true
    }

    /// 后发的读取为准：首次读取还没回来时又做了变更，变更后刷新到的新列表不能被慢的那次旧结果盖掉。
    private func refreshContacts(appState: AppState, userId: Int64) async throws {
        listGeneration += 1
        let generation = listGeneration
        let latest = try await appState.profile.emergencyContacts(userId: userId)
        guard generation == listGeneration || listState.value == nil else { return }
        listState = .loaded(latest)
        appState.updateEmergencyContacts(latest)
    }

    private func handle(_ error: APIError) {
        if error.endsSession { return }
        fail(with: Self.displayMessage(for: error))
    }

    /// 后端把「超过 5 个 / 少于 1 个 / 字段为空」全部抛成同一个 `BAD_REQUEST`，
    /// `ErrorCode` 的通用文案会把它们抹平成同一句话，而上限和下限需要完全不同的后续动作。
    /// 所以这里优先原样展示后端 message，并且不去解析 message 猜类型。
    nonisolated static func displayMessage(for error: APIError) -> String {
        if case .serverError(let response) = error, !response.message.trimmed.isEmpty {
            return response.message
        }
        return error.localizedMessage
    }

    private func fail(with message: String) {
        errorMessage = message
        statusMessage = nil
        speechService?.speakError(message)
    }

    /// 屏幕上只留结果那一句：概览行就在它正上方，再显示一遍概览就是同一段话印两次（#746 改版前的样子）。
    /// 朗读仍是「结果 + 概览」，读屏用户听不到上一行。
    private func announce(_ message: String, summary: String) {
        errorMessage = nil
        statusMessage = message
        speechService?.announce("\(message)\(summary)")
    }

    // MARK: Validation

    nonisolated static func normalizedPhoneInput(_ value: String) -> String {
        String(value.filter(\.isNumber).prefix(11))
    }

    static func validationMessage(
        name: String,
        phone: String,
        relationship: String
    ) -> String? {
        let name = name.trimmed
        if name.isEmpty { return "请填写联系人姓名。" }
        if name.count > EmergencyContactRules.maxNameLength {
            return "联系人姓名不能超过 \(EmergencyContactRules.maxNameLength) 个字。"
        }
        if !AppState.isValidMainlandPhone(phone.trimmed) { return "请输入正确的 11 位手机号。" }
        if relationship.trimmed.count > EmergencyContactRules.maxRelationshipLength {
            return "关系不能超过 \(EmergencyContactRules.maxRelationshipLength) 个字。"
        }
        return nil
    }
}
