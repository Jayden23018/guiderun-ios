import SwiftUI

/// 改昵称页的文案（#750）。#812 起「给陪跑员的话」「特殊需求」改成核对清单里的常用说法，
/// 这一页只剩昵称。
enum BlindProfileNicknameCopy {
    static let title = BlindProfileCopy.nickname
    static let placeholder = "请输入昵称"
    /// 读屏标签沿用改版前表单输入框的说法（UI 用例与读屏用户都认这句）。
    static let accessibilityLabel = "昵称，必填"
    static let accessibilityHint = "请输入你的昵称"

    static var footnote: String {
        let range = BlindRunnerProfileViewModel.nicknameLengthRange
        return "必填，\(range.lowerBound) 到 \(range.upperBound) 个字。"
    }
}

/// 改昵称页（#750）：一个输入框，底部「保存」。#796 起输入框旁边有语音输入（`VoiceTextField`），
/// 识别走苹果 `SFSpeechRecognizer`、不送后端大模型（同 #815）；识别完念一遍结果，整框替换不接在旧昵称后面。
///
/// 输入框改的是页内草稿；按「保存」才写进资料并整份提交。存上了回查看页，没存上留在本页、草稿不丢，
/// 资料里那一项由 `saveChange` 改回原值。
struct BlindProfileTextEditPage: View {
    @EnvironmentObject private var speechService: SpeechService
    @EnvironmentObject private var speechInputService: SpeechInputService
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var viewModel: BlindRunnerProfileViewModel
    @Binding var text: String
    @State private var draft: String

    init(viewModel: BlindRunnerProfileViewModel, text: Binding<String>) {
        self.viewModel = viewModel
        _text = text
        _draft = State(initialValue: text.wrappedValue)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                GroupedCard {
                    inputField
                        .padding(.horizontal, GroupedCardMetrics.rowHorizontalPadding)
                        .padding(.vertical, 16)
                        .frame(maxWidth: .infinity, minHeight: AppTouchTarget.blindPrimary, alignment: .topLeading)
                }

                if let error = viewModel.errorMessage {
                    Label(error, systemImage: "exclamationmark.circle.fill")
                        .font(AppFonts.body())
                        .foregroundColor(AppColors.destructive)
                        .fixedSize(horizontal: false, vertical: true)
                        .padding(.horizontal, GroupedCardMetrics.rowHorizontalPadding)
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel(error)
                        .accessibilityIdentifier("blindProfileSaveError")
                }

                GroupedCardFootnote(text: BlindProfileNicknameCopy.footnote)
            }
            .padding(.horizontal, 16)
            .padding(.top, 16)
            .padding(.bottom, 24)
            .readableContentColumn()
        }
        .scrollDismissesKeyboard(.interactively)
        .background(AppColors.Flow.page)
        .safeAreaInset(edge: .bottom) {
            saveBar
        }
        .navigationTitle(BlindProfileNicknameCopy.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onAppear {
            viewModel.clearTransientNotices()
            speechService.speak("\(BlindProfileNicknameCopy.title)。改完按页面底部的保存。")
        }
    }

    /// 读屏标签与占位沿用改版前的单行框（UI 用例按「昵称，必填」找它）。回车 = 保存，同改版前。
    private var inputField: some View {
        VoiceTextField(
            title: BlindProfileNicknameCopy.title,
            placeholder: BlindProfileNicknameCopy.placeholder,
            text: $draft,
            speechInputService: speechInputService,
            speechService: speechService,
            speechField: .profileNickname,
            accessibilityLabel: BlindProfileNicknameCopy.accessibilityLabel,
            accessibilityHint: BlindProfileNicknameCopy.accessibilityHint,
            onRecognitionCompleted: { completion in
                // 和 #815 的听写按钮同一句「已填入：…」；没识别到字时 `SpeechInputService` 已念过原因，不顶掉它。
                guard completion.field == .profileNickname,
                      let readBack = VoiceDictationButton.readBack(for: completion) else { return }
                speechService.announce(readBack)
            },
            onSubmit: save
        )
        .textInputAutocapitalization(.never)
        .autocorrectionDisabled()
    }

    private var saveBar: some View {
        PrimaryButton("保存", isLoading: viewModel.isLoading) {
            save()
        }
        .disabled(viewModel.isLoading)
        .accessibilityLabel("保存\(BlindProfileNicknameCopy.title)")
        .accessibilityHint("保存后回到个人资料")
        .accessibilityIdentifier("blindProfileTextEditSave")
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(AppColors.Flow.page)
        // 先 `.contain` 再挂 id，否则会盖掉按钮的 id（记忆 `accessibility-identifier-overwrites-children`）。
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("blindProfileEditSaveBar")
    }

    private func save() {
        guard !viewModel.isLoading else { return }
        // 先停录音再存：不停的话存上去的是半句话，麦克风还开着会继续往框里写。
        VoiceDictationButton.stopRecording(.profileNickname, on: speechInputService)
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        let previous = text
        text = draft
        Task {
            let saved = await viewModel.saveChange(savedLabel: BlindProfileNicknameCopy.title, requiresNickname: true) {
                text = previous
            }
            if saved {
                dismiss()
            }
        }
    }
}
