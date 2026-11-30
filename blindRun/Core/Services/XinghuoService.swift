//
//  XinghuoService.swift
//  blindRun
//
//  星火页的快照（Jayden23018/blind-run-backend#378，契约 2026-11-29）。照 `RunRecordService.swift` 的写法。
//

import Foundation

// MARK: - Endpoints

/// 一个 case 一条完整字面量路径，理由见 `IncentiveEndpoint`（`validate-spec-coverage.mjs` 只认字面量）。
enum XinghuoEndpoint {
    case snapshot

    var request: EndpointRequest {
        switch self {
        case .snapshot:
            return EndpointRequest(.get, "/api/xinghuo/snapshot")
        }
    }
}

// MARK: - Protocol

/// 调用点只有星火页（`XinghuoViewModel.load`）。错误一律 `throws`，这一层不吞：
/// 页面要分清「加载失败」和「没网」，吞掉就只剩一种说法。
protocol XinghuoServing: Sendable {
    /// `coordinate` 为 `nil` 时不带 `lat` / `lng`，后端返回的 `nearby` 与 `city` 都是 `null`。
    /// 坐标是 GCJ-02；后端先把它对齐到网格中心再算附近人数（契约「仍然守住的三条」）。
    func snapshot(latitude: Double?, longitude: Double?) async throws -> XinghuoSnapshot
}

// MARK: - Implementation

struct XinghuoService: XinghuoServing {
    let transport: any APIClientProtocol

    func snapshot(latitude: Double?, longitude: Double?) async throws -> XinghuoSnapshot {
        guard let latitude, let longitude else {
            return try await transport.send(XinghuoEndpoint.snapshot.request)
        }
        return try await transport.send(
            XinghuoEndpoint.snapshot.request,
            query: ["lat": String(latitude), "lng": String(longitude)]
        )
    }
}
