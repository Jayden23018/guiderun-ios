//
//  VolunteerRunRecordTests.swift
//  blindRunTests
//
//  陪跑员跑后详情（OpenSpec `add-volunteer-run-record-detail`）：配速着色、路线几何、文案、状态。
//

import CoreLocation
import XCTest
@testable import blindRun

@MainActor
final class VolunteerRunRecordTests: XCTestCase {

    // MARK: - 数字文案

    func testPaceIsWrittenWithPrimesOnScreenAndInWordsForVoiceOver() {
        XCTAssertEqual(RunRecordText.pace(375), "6'15\"")
        XCTAssertEqual(RunRecordText.pace(365), "6'05\"")
        XCTAssertEqual(RunRecordText.spokenPace(375), "每公里6分15秒")
        XCTAssertEqual(RunRecordText.spokenPace(360), "每公里6分", "整分不念「0秒」")
        XCTAssertEqual(RunRecordText.clock(2530), "42:10")
        XCTAssertEqual(RunRecordText.clock(3723), "1:02:03")
        XCTAssertEqual(RunRecordText.spokenDuration(3723), "1小时2分3秒")
        XCTAssertEqual(RunRecordText.spokenDuration(0), "0秒")
    }

    // MARK: - 配速着色

    /// 两端是第 5 / 第 95 百分位，不是最小 / 最大值。306 这个点能分开两种实现：
    /// 百分位口径下它几乎就是「最快」（≈0），按最小值算会得到 0.05。
    func testPaceScaleUsesTheFifthAndNinetyFifthPercentiles() throws {
        let samples = (301...400).map { RunPaceSample(distanceM: $0 * 10, paceSecPerKm: $0) }
        let scale = try XCTUnwrap(RunPaceScale(samples: samples))

        XCTAssertEqual(scale.fastEnd, 305.95, accuracy: 0.001)
        XCTAssertEqual(scale.slowEnd, 395.05, accuracy: 0.001)
        XCTAssertEqual(scale.fraction(306), 0, accuracy: 0.01)
        XCTAssertEqual(scale.fraction(395), 1, accuracy: 0.01)
        XCTAssertEqual(scale.fraction(301), 0, "比第 5 百分位还快的截到 0")
        XCTAssertEqual(scale.fraction(400), 1)
        XCTAssertEqual(scale.fraction(350), 44.05 / 89.1, accuracy: 0.0001)
    }

    func testPaceScaleWithOneRepeatedPaceSitsInTheMiddle() throws {
        let scale = try XCTUnwrap(RunPaceScale(samples: [RunPaceSample(distanceM: 0, paceSecPerKm: 360), RunPaceSample(distanceM: 50, paceSecPerKm: 360)]))
        XCTAssertEqual(scale.fraction(360), 0.5)
        XCTAssertNil(RunPaceScale(samples: []))
    }

    func testPacePaletteRunsFastMidSlowWithoutRedOrGreen() {
        XCTAssertEqual(RunPacePalette.rgb(fraction: 0, isDark: false), AppColors.paceFastTone.light)
        XCTAssertEqual(RunPacePalette.rgb(fraction: 0.5, isDark: false), AppColors.paceMidTone.light)
        XCTAssertEqual(RunPacePalette.rgb(fraction: 1, isDark: false), AppColors.paceSlowTone.light)
        XCTAssertEqual(RunPacePalette.rgb(fraction: 0, isDark: true), AppColors.paceFastTone.dark, "深色要用换过值的那一档")
    }

    // MARK: - 路线几何

    func testRouteDropsConsecutiveDuplicatePointsAndNeedsTwo() throws {
        let geometry = try XCTUnwrap(RunRouteGeometry(track: track([(0, 0), (0, 0), (100, 100), (200, 200)])))
        XCTAssertEqual(geometry.coordinates.count, 3, "SDK：连续重复点必须去掉")
        XCTAssertEqual(geometry.distances, [0, 100, 200])
        XCTAssertNil(RunRouteGeometry(track: track([(0, 0), (0, 0)])))
    }

    /// 阈值 50 米：45 米合并、55 米不合并。
    func testStartAndEndMergeOnlyWithinFiftyMetres() throws {
        let metresPerDegree = 111_195.0
        let near = try XCTUnwrap(RunRouteGeometry(track: track([(0, 0), (500, 500), (45 / metresPerDegree * 1e5, 1000)])))
        let far = try XCTUnwrap(RunRouteGeometry(track: track([(0, 0), (500, 500), (55 / metresPerDegree * 1e5, 1000)])))
        XCTAssertTrue(near.startEndCoincide)
        XCTAssertFalse(far.startEndCoincide)
    }

    func testKilometreMarkersAndSplitSegmentsAreInterpolatedAlongTheRoute() throws {
        // 纬度每步 1e-5 度，累计米数给 0 / 1500 / 3000。
        let geometry = try XCTUnwrap(RunRouteGeometry(track: track([(0, 0), (100, 1500), (200, 3000)])))
        XCTAssertEqual(geometry.kilometreMarkers.map(\.km), [1, 2, 3])
        XCTAssertEqual(geometry.kilometreMarkers[0].coordinate.latitude, 0.001 * 1000 / 1500, accuracy: 1e-12)

        let second = geometry.segment(index: 2)
        XCTAssertEqual(second.first!.latitude, geometry.coordinate(atMetres: 1000).latitude, accuracy: 1e-12)
        XCTAssertEqual(second.last!.latitude, geometry.coordinate(atMetres: 2000).latitude, accuracy: 1e-12)
        XCTAssertEqual(second.count, 3, "两端插值点 + 中间 1500 米那个原始点")
        XCTAssertTrue(geometry.segment(index: 4).isEmpty, "3 公里的路线没有第 4 段")
    }

    /// 索引点只放在颜色档位变化处（SDK：索引点不抽稀，要少放）。
    func testPaceLineOnlyPlacesStyleIndexesWhereTheColourLevelChanges() throws {
        let geometry = try XCTUnwrap(RunRouteGeometry(track: track((0..<6).map { (Double($0 * 10), $0 * 100) })))
        let samples = [300, 300, 300, 420, 420, 420].enumerated().map { RunPaceSample(distanceM: $0.offset * 100, paceSecPerKm: $0.element) }
        let scale = try XCTUnwrap(RunPaceScale(samples: samples))
        let style = geometry.paceStyle(samples: samples, scale: scale)
        XCTAssertEqual(style.indexes, [3])
        XCTAssertEqual(style.fractions, [0, 1])
    }

    // MARK: - 文案

    func testMissingPhoneDataHidesItsCellsInsteadOfShowingZero() {
        let content = VolunteerRunRecordContent(record: record(summary: RunSummary(
            distanceM: 5210, movingSec: 1950, elapsedSec: 2050, restSec: 100,
            avgPaceSecPerKm: 375, steps: nil, avgCadence: nil, elevationGainM: nil
        )))
        XCTAssertEqual(content.metrics.map(\.label), ["运动时间", "距离", "平均配速", "总时长（含休息）", "中途休息"])
        XCTAssertEqual(content.distanceText, "5.2")
        XCTAssertEqual(content.metrics[2].value, "6'15\"", "陪跑员端屏幕上仍用撇号写法")
        XCTAssertEqual(content.metrics[2].spoken, "平均配速，每公里6分15秒")
        XCTAssertFalse(content.metrics.contains { $0.spoken.contains("'") }, "读屏不念 6'15\" 这种写法")
    }

    func testServiceRowNeverCarriesAConfirmationStatus() {
        let content = VolunteerRunRecordContent(record: record())
        XCTAssertEqual(content.serviceText, "志愿服务 45 分钟")
        XCTAssertEqual(content.serviceRange, "8:00–8:45")
        let everything = [content.serviceText, content.serviceRange, content.title, content.sosLine].compactMap { $0 }.joined()
        XCTAssertFalse(everything.contains("确认"), "D5：不出现「待确认」")
    }

    func testTimelineMarksInferredTimesAndEndsWithTheSOSLine() {
        let content = VolunteerRunRecordContent(record: record(events: [
            RunEvent(type: .runStarted, at: "2026-09-20T08:00:00", inferred: false, durationSec: nil, lat: nil, lng: nil),
            RunEvent(type: .rest, at: "2026-09-20T08:10:00", inferred: true, durationSec: 100, lat: nil, lng: nil)
        ]))
        XCTAssertEqual(content.timeline.map(\.text), ["开始服务", "休息 1:40"])
        XCTAssertEqual(content.timeline.map(\.time), ["8:00", "约8:10"])
        XCTAssertEqual(content.timeline[1].accessibilityLabel, "约8:10，休息1分40秒")
        XCTAssertEqual(content.sosLine, "全程没有触发紧急求助")
        XCTAssertEqual(VolunteerRunRecordContent(record: record(sosTriggered: true)).sosLine, "此订单触发过紧急求助")
    }

    func testSplitsCarryPaceAsTextAndMarkTheFastest() {
        let content = VolunteerRunRecordContent(record: record(splits: [
            RunSplit(index: 1, distanceM: 1000, durationSec: 372, paceSecPerKm: 372, avgCadence: 160),
            RunSplit(index: 2, distanceM: 1000, durationSec: 348, paceSecPerKm: 348, avgCadence: nil),
            RunSplit(index: 3, distanceM: 200, durationSec: 82, paceSecPerKm: 410, avgCadence: nil)
        ], fastest: 2))
        XCTAssertEqual(content.splits.map(\.paceText), ["6'12\"", "5'48\"", "6'50\""])
        XCTAssertEqual(content.splits.map(\.isFastest), [false, true, false])
        XCTAssertEqual(content.splits[1].barFraction, 1)
        XCTAssertEqual(content.splits[0].accessibilityLabel, "第1公里，每公里6分12秒，步频每分钟160步，累计用时6分12秒")
        XCTAssertEqual(content.splits[1].accessibilityLabel, "第2公里，每公里5分48秒，最快，累计用时12分")
        XCTAssertEqual(content.splits[2].accessibilityLabel, "最后 0.2 公里，每公里6分50秒，累计用时13分22秒")
        XCTAssertEqual(content.splits[2].bubbleText, "最后0.2公里 6'50\"")
        XCTAssertTrue(content.showsCadenceColumn)
        // 单段表：时间列是累计（6:12 + 5:48 = 12:00），不是这一段自己的 5:48。
        XCTAssertEqual(content.splits.map(\.table.elapsedText), ["06:12", "12:00", "13:22"])
        XCTAssertEqual(content.splits.map(\.table.identifier), ["runRecordSplit-1", "runRecordSplit-2", "runRecordSplit-3"])
    }

    /// 负责人 11-07：标题「户外跑步」，不写和谁一起跑；跑者的名字只在留言里出现。
    func testTitleIsOutdoorRunWithoutThePartnerName() {
        let content = VolunteerRunRecordContent(record: record())
        XCTAssertEqual(content.title, "户外跑步")
        XCTAssertEqual(content.spokenTitle, "户外跑步")
        var shown: [String] = [content.title, content.place ?? "", content.dateRange ?? ""]
        shown += content.metrics.flatMap { [$0.label, $0.value, $0.spoken] }
        XCTAssertFalse(shown.contains { $0.contains("陈") }, "出现了跑者姓名：\(shown)")
    }

    /// 真实生产响应（订单 #131，陪跑员视角）：步数/步频/爬升都是 null、触发过求助。
    func testProductionFixtureRendersHonestly() throws {
        let data = try fixture("RunRecordResponse__volunteer-ready")
        let record = try APIPayloadDecoder.decodePayload(RunRecordResponse.self, from: data, decoder: JSONDecoder())
        let geometry = record.track.flatMap(RunRouteGeometry.init(track:))
        let content = VolunteerRunRecordContent(record: record, geometry: geometry)

        let labels = content.metrics.map(\.label)
        XCTAssertTrue(labels.contains("运动时间") && labels.contains("平均配速"), "\(labels)")
        XCTAssertFalse(labels.contains("步数") || labels.contains("平均步频") || labels.contains("累计爬升"), "null 的格不出现：\(labels)")
        XCTAssertEqual(content.sosLine, "此订单触发过紧急求助")
        XCTAssertEqual(content.splits.count, record.splits.count)
        XCTAssertEqual(content.timeline.count, record.events.count)
        XCTAssertTrue(content.mapDescription.contains("途中休息2次"))
    }

    // MARK: - 状态

    func testGeneratingIsReReadUntilTheRecordIsReady() async {
        let (viewModel, service) = makeViewModel()
        service.results = [.success(record(status: .generating)), .success(record(status: .generating)), .success(record())]

        await viewModel.loadUntilSettled()

        XCTAssertEqual(service.calls, 3)
        XCTAssertEqual(viewModel.phase, .loaded(record()))
    }

    func testFailedStatusStopsPollingAndRetryReadsAgain() async {
        let (viewModel, service) = makeViewModel()
        service.results = [.success(record(status: .failed)), .success(record())]

        await viewModel.loadUntilSettled()
        XCTAssertEqual(service.calls, 1, "FAILED 不自动重读，给「重试」")
        await viewModel.retry()
        XCTAssertEqual(service.calls, 2)
        XCTAssertEqual(viewModel.phase, .loaded(record()))
    }

    func testNetworkErrorBecomesARetryableMessage() async {
        let (viewModel, service) = makeViewModel()
        service.results = [.failure(URLError(.notConnectedToInternet))]

        await viewModel.loadUntilSettled()

        guard case .failed(let message) = viewModel.phase else {
            return XCTFail("应当落到 failed，实际 \(viewModel.phase)")
        }
        XCTAssertTrue(message.contains("重试"))
    }

    // MARK: - 留言（阶段 6）

    /// 与后端 `@Size(max = 200)` 同口径：先去首尾空白，再按 UTF-16 码元数。
    /// 101 个 emoji 是 101 个字形但 202 个码元 —— 按字形数就会放行一条后端必拒的留言。
    func testDraftIsTrimmedAndCountedInUTF16UnitsLikeTheBackend() {
        XCTAssertEqual(RunRecordViewModel.draftProblem("  \n "), "先写一句话再发送。")
        XCTAssertNil(RunRecordViewModel.draftProblem(String(repeating: "好", count: 200)))
        XCTAssertNotNil(RunRecordViewModel.draftProblem(String(repeating: "好", count: 201)))
        XCTAssertNil(RunRecordViewModel.draftProblem(String(repeating: "😀", count: 100)))
        XCTAssertNotNil(RunRecordViewModel.draftProblem(String(repeating: "😀", count: 101)))
        XCTAssertNil(RunRecordViewModel.draftProblem("   " + String(repeating: "好", count: 200) + "  "), "首尾空白不计数")
    }

    func testBlankDraftIsNeverSent() async {
        let (viewModel, service) = makeViewModel()
        let sent = await viewModel.send("   ")
        XCTAssertFalse(sent)
        XCTAssertEqual(service.postedTexts, [])
        XCTAssertEqual(viewModel.sendState, .failed("先写一句话再发送。"))
    }

    /// 发的是去过空白的；发出去的留言并进列表，记录重读后带回同一条也不会出现两遍。
    func testSentMessageIsTrimmedAndMergedOnce() async {
        let (viewModel, service) = makeViewModel()
        let reply = RunRecordMessageResponse(id: 9, fromRole: .volunteer, type: .text, text: "节奏很稳。", createdAt: "2026-09-20T09:00:00")
        service.postResults = [.success(reply)]
        let sent = await viewModel.send("  节奏很稳。 \n")
        XCTAssertTrue(sent)
        XCTAssertEqual(service.postedTexts, ["节奏很稳。"])
        XCTAssertEqual(viewModel.sendState, .sent)
        XCTAssertEqual(viewModel.messages(of: record()).map(\.id), [9])
        XCTAssertEqual(viewModel.messages(of: record(messages: [reply])).map(\.id), [9], "重读带回来的不再追加")

        // 同一单可以发多条（负责人 2026-09-25）。
        service.postResults.append(.success(RunRecordMessageResponse(id: 10, fromRole: .volunteer, type: .text, text: "下周见。", createdAt: "2026-09-20T09:01:00")))
        let second = await viewModel.send("下周见。")
        XCTAssertTrue(second)
        XCTAssertEqual(viewModel.messages(of: record(messages: [reply])).map(\.id), [9, 10])
    }

    func testSendFailureSaysItWasNotSentAndWhy() async {
        let cases: [(Error, String)] = [
            (APIError.networkError(URLError(.notConnectedToInternet)), "留言没有发出。请检查网络后再发一次。"),
            (APIError.serverError(ErrorResponse(code: "ORDER_STATUS_NOT_ALLOWED", message: "订单完成后才能留言")), "留言没有发出。此订单还没完成，暂时不能留言。"),
            (APIError.serverError(ErrorResponse(code: "NOT_ORDER_PARTICIPANT", message: "x")), "留言没有发出。你不是此订单的参与者。"),
            (APIError.serverError(ErrorResponse(code: "ORDER_NOT_FOUND", message: "x")), "留言没有发出。此订单已经不存在了。")
        ]
        for (error, expected) in cases {
            let (viewModel, service) = makeViewModel()
            service.postResults = [.failure(error)]
            let sent = await viewModel.send("节奏很稳。")
            XCTAssertFalse(sent)
            XCTAssertEqual(viewModel.sendState, .failed(expected))
            XCTAssertTrue(viewModel.sentMessages.isEmpty)
        }
    }

    /// 跑者注销（`blindName` 为 null）就不给输入框；确认句不承诺自动念、不承诺保存多久。
    func testComposerCopyAndDeregisteredPartner() {
        let content = VolunteerRunRecordContent(record: record())
        XCTAssertEqual(content.composerTitle, "给陈*留句话")
        XCTAssertEqual(content.spokenComposerTitle, "给陈留句话")
        XCTAssertEqual(content.sentConfirmation, "已发送。陈*在这条跑步记录里可以听到这句话。")
        XCTAssertEqual(content.spokenSentConfirmation, "已发送。陈在这条跑步记录里可以听到这句话。")
        for banned in ["打开这条记录时", "永久", "保存", "已通知", "已送达"] {
            XCTAssertFalse(content.sentConfirmation.contains(banned), banned)
        }
        let gone = VolunteerRunRecordContent(record: record(blindName: nil))
        XCTAssertNil(gone.composerTitle)
        XCTAssertNil(gone.spokenComposerTitle)
    }

    // MARK: - Helpers

    /// 依赖在构造时传齐（#894），不再要 `AppState`。订单详情没打桩：读不到就没有举报入口，这里的用例不看它。
    private func makeViewModel() -> (RunRecordViewModel, FakeRecordService) {
        let service = FakeRecordService()
        let viewModel = RunRecordViewModel(
            orderId: 7,
            dependencies: .fixed(runRecord: service, orders: FakeOrderService()),
            retryNanoseconds: 1_000_000
        )
        return (viewModel, service)
    }

    /// `(纬度 ×1e-5 度, 累计米数)`，经度恒 0。
    private func track(_ points: [(Double, Int)]) -> RunTrack {
        RunTrack(
            coordSystem: "GCJ02",
            startedAt: "2026-09-20T08:00:00",
            points: points.enumerated().map { RunTrackPoint(t: Double($0.offset), lat: $0.element.0 * 1e-5, lng: 0, d: $0.element.1) }
        )
    }

    private func fixture(_ name: String) throws -> Data {
        let bundle = Bundle(for: Self.self)
        let url = bundle.url(forResource: name, withExtension: "json")
            ?? bundle.url(forResource: name, withExtension: "json", subdirectory: "Fixtures")
        return try Data(contentsOf: XCTUnwrap(url, "测试包里没有 \(name).json"))
    }
}

/// 记录构造器放在扩展里：类本身已超过长度上限（SwiftLint 棘轮只许变小），`+Spoken` 那个文件的用例也用它。
extension VolunteerRunRecordTests {
    func record(
        status: RunRecordStatus = .ready,
        summary: RunSummary? = RunSummary(distanceM: 3200, movingSec: 1197, elapsedSec: 1297, restSec: 100, avgPaceSecPerKm: 374, steps: 3180, avgCadence: 162, elevationGainM: 12),
        splits: [RunSplit] = [],
        fastest: Int? = nil,
        paceSamples: [RunPaceSample] = [],
        stops: [RunStop] = [],
        events: [RunEvent] = [],
        sosTriggered: Bool = false,
        blindName: String? = "陈*",
        messages: [RunRecordMessageResponse] = []
    ) -> RunRecordResponse {
        RunRecordResponse(
            orderId: 7, status: status, viewerRole: .volunteer, place: "深圳湾公园",
            blindName: blindName, volunteerName: "林*",
            runStartedAt: "2026-09-20T08:00:00", runEndedAt: "2026-09-20T08:40:00",
            summary: summary, splits: splits, fastestSplitIndex: fastest, paceSamples: paceSamples, stops: stops,
            events: events, sosTriggered: sosTriggered,
            service: RunService(startedAt: "2026-09-20T08:00:00", completedAt: "2026-09-20T08:45:00", durationMin: 45, volunteerTotalServiceMinutes: 300),
            comparison: nil, messages: messages, track: nil
        )
    }
}

/// 按顺序吐结果；吐完再调就抛，用例会红在「多调了一次」上。
private final class FakeRecordService: RunRecordServing, @unchecked Sendable {
    struct Exhausted: Error {}
    var results: [Result<RunRecordResponse, Error>] = []
    private(set) var calls = 0

    func record(orderId: Int64) async throws -> RunRecordResponse {
        defer { calls += 1 }
        guard calls < results.count else { throw Exhausted() }
        return try results[calls].get()
    }

    func monthlyRecords(year: Int, month: Int) async throws -> RunRecordHistoryResponse { throw Exhausted() }
    var postResults: [Result<RunRecordMessageResponse, Error>] = []
    private(set) var postedTexts: [String] = []

    func postMessage(orderId: Int64, text: String) async throws -> RunRecordMessageResponse {
        defer { postedTexts.append(text) }
        guard postedTexts.count < postResults.count else { throw Exhausted() }
        return try postResults[postedTexts.count].get()
    }
}
