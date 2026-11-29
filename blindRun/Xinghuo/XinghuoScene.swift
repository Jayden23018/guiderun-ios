import CoreLocation
import SwiftUI

/// 星火页地图上自己画的那一层：附近的柔光、绳、半径圈、「你」，本市 / 全国的底板和光柱。
///
/// 只用 SwiftUI（`GraphicsContext`），不碰 UIKit 和高德：同一份代码在 UI 测试的占位图构建里照样画得出来。
/// 对读屏隐藏（`XinghuoMapView`）：同样的数字全在摘要句和卡片里。
///
/// 动效照设计稿 v2 右侧「动效」表：进页面光团由近到远浮现（约 0.8 秒）；常驻起伏 6–8 秒一个来回、幅度约 10%；
/// 绳沿轨道慢慢走、轻轻晃；光柱顶端极轻浮动。`loops == false`（减弱动态效果 / 不在前台 / 页面不可见）时全部静止，
/// 信息一条不少。
struct XinghuoScene {
    /// 三层的不透明度与过渡进度。由 `XinghuoMapView` 按范围切换的时间算好传进来。
    struct Layers {
        var nearby: Double
        var city: Double
        var nation: Double
        /// 0…1：附近层收拢（缩小、压扁）的程度。减弱动态效果时恒为 0。
        var nearbyCollapse: Double
        /// 本市层的缩放（从附近推进来时略大，往全国拉远时略小）。
        var cityZoom: Double
        /// 本市柱子升起的进度。
        var cityGrow: Double
        /// 全国层的缩放与升起进度（由近到远依次升起）。
        var nationZoom: Double
        var nationGrow: Double
    }

    let snapshot: XinghuoSnapshot?
    let projection: XinghuoNearbyProjection?
    let layers: Layers
    let cityPillars: [XinghuoPillar]
    let nationPillars: [XinghuoPillar]
    /// 本市底板与全国视图缩放的中心。
    let cityFocus: CGPoint
    let nationFocus: CGPoint
    let selected: XinghuoSnapshot.Region?
    let isDark: Bool
    /// 秒。只用来算循环动效的相位。
    let time: Double
    /// 进页面（或换了一份数据）之后过了几秒；`nil` = 不做浮现，直接全显示。
    let sinceEntry: Double?
    let loops: Bool

    /// 进页面光团浮现：离「你」最远的那一片在这个时刻开始（秒），每片再用 `appearFade` 淡入。
    static let appearSpread = 0.5
    static let appearFade = 0.3
    /// 本市与全国的地图倾斜（纵向压扁的比例）。
    static let tilt: CGFloat = 0.62

    func draw(in context: inout GraphicsContext, size: CGSize) {
        if layers.nearby > 0.01 { drawNearby(in: context) }
        if layers.city > 0.01 { drawCity(in: context, size: size) }
        if layers.nation > 0.01 { drawNation(in: context) }
    }

    // MARK: - 附近

    private func drawNearby(in base: GraphicsContext) {
        guard let projection, let nearby = snapshot?.nearby else { return }
        var context = base
        context.opacity = layers.nearby
        let collapse = Self.ease(layers.nearbyCollapse)
        let center = projection.center
        context.translateBy(x: center.x, y: center.y)
        context.scaleBy(x: 1 - 0.32 * collapse, y: 1 - 0.5 * collapse)
        context.translateBy(x: -center.x, y: -center.y)

        let ringRadius = nearby.radiusKm * 1000 / projection.metersPerPoint
        drawGlows(nearby.areas, projection: projection, ringRadius: ringRadius, collapse: collapse, in: context)
        if let activity = snapshot?.activity {
            drawTrails(count: activity.completedToday, center: center, ringRadius: ringRadius, in: context)
            drawPairs(count: activity.pairsRunning, center: center, ringRadius: ringRadius, in: context)
        }
        drawRing(radius: ringRadius, km: nearby.radiusKm, center: center, in: context)
        drawSelf(at: center, in: context)
    }

    private func drawGlows(_ areas: [XinghuoSnapshot.Area], projection: XinghuoNearbyProjection, ringRadius: Double,
                           collapse: Double, in base: GraphicsContext) {
        var context = base
        // 浅色底上叠加（multiply）才看得出深浅，深色底上相加（screen）才发光 —— 设计稿 `TH().mode`。
        context.blendMode = isDark ? .screen : .multiply
        for (index, area) in areas.enumerated() {
            let rgb: UInt32
            switch area.kind {
            case .volunteer: rgb = pick(AppColors.Xinghuo.volunteerGlowTone)
            case .runner: rgb = pick(AppColors.Xinghuo.runnerGlowTone)
            case .unknown: continue
            }
            let point = projection.point(for: area.coordinate)
            let distance = hypot(point.x - projection.center.x, point.y - projection.center.y) / max(ringRadius, 1)
            let appear = sinceEntry.map { Self.clamp(($0 - min(distance, 1) * Self.appearSpread) / Self.appearFade) } ?? 1
            // 每片自己的起伏周期（6–8 秒）与相位，由序号定，刷新不变。
            let period = 6 + Double(index % 5) * 0.5
            let breathe = loops ? 1 + 0.1 * sin(time * 2 * .pi / period + Double(index) * 1.7) : 1
            let radius = (28 + 10 * Double(area.clampedLevel)) * breathe * appear * (1 - 0.55 * collapse)
            guard radius > 0.5 else { continue }
            let peak = (isDark ? 0.7 : 0.55) * (0.55 + 0.15 * Double(area.clampedLevel))
            let gradient = Gradient(stops: [
                .init(color: Self.color(rgb).opacity(peak), location: 0),
                .init(color: Self.color(rgb).opacity(peak * 0.4), location: 0.55),
                .init(color: Self.color(rgb).opacity(0), location: 1),
            ])
            let rect = CGRect(x: point.x - radius, y: point.y - radius, width: radius * 2, height: radius * 2)
            context.fill(Path(ellipseIn: rect), with: .radialGradient(gradient, center: point, startRadius: 0, endRadius: radius))
        }
    }

    /// 今天跑完的：一段淡淡的弧，当天有效（设计稿「绳」那一行）。
    private func drawTrails(count: Int, center: CGPoint, ringRadius: Double, in context: GraphicsContext) {
        let teal = Self.color(pick(AppColors.Xinghuo.ropeTextTone))
        for orbit in XinghuoRopes.trails(count: count) {
            var path = Path()
            let steps = 24
            for step in 0...steps {
                let angle = orbit.phase + orbit.arcLength * Double(step) / Double(steps)
                let point = Self.screen(orbit.point(at: angle), center: center, ringRadius: ringRadius)
                step == 0 ? path.move(to: point) : path.addLine(to: point)
            }
            context.stroke(path, with: .color(teal.opacity(0.28)), style: StrokeStyle(lineWidth: 3, lineCap: .round))
        }
    }

    /// 正在同行的一对：橙点陪跑员、蓝点跑者、中间一根下垂的绳（和订单页引导绳同一个符号），身后拖一小段走过的路。
    private func drawPairs(count: Int, center: CGPoint, ringRadius: Double, in context: GraphicsContext) {
        let teal = Self.color(pick(AppColors.Xinghuo.ropeTextTone))
        let rope = Self.color(pick(AppColors.Xinghuo.ropeLineTone))
        for (index, orbit) in XinghuoRopes.pairs(count: count).enumerated() {
            let direction: Double = orbit.speed >= 0 ? 1 : -1
            let angle = orbit.phase + (loops ? time * orbit.speed : 0)
            // 两个点在屏幕上隔约 22pt（两颗点各 8pt 半径，再留一点绳）。
            let orbitPoints = max(orbit.radiusX, orbit.radiusY) * ringRadius
            let gap = min(1.2, 22 / max(orbitPoints, 1))
            let lead = Self.screen(orbit.point(at: angle), center: center, ringRadius: ringRadius)
            let follow = Self.screen(orbit.point(at: angle - gap * direction), center: center, ringRadius: ringRadius)

            var tail = Path()
            for step in 0...16 {
                let point = Self.screen(orbit.point(at: angle - (gap + 1.6 * Double(step) / 16) * direction),
                                        center: center, ringRadius: ringRadius)
                step == 0 ? tail.move(to: point) : tail.addLine(to: point)
            }
            context.stroke(tail, with: .color(teal.opacity(0.45)), style: StrokeStyle(lineWidth: 3, lineCap: .round))

            let sway = loops ? 2 * sin(time * 2 * .pi / 1.6 + Double(index)) : 0
            var line = Path()
            line.move(to: lead)
            line.addQuadCurve(to: follow, control: CGPoint(x: (lead.x + follow.x) / 2, y: (lead.y + follow.y) / 2 + 9 + sway))
            context.stroke(line, with: .color(rope), lineWidth: 2)
            for (point, tone) in [(lead, AppColors.Xinghuo.volunteerGlowTone), (follow, AppColors.Xinghuo.runnerGlowTone)] {
                context.fill(Self.circle(point, 8), with: .color(.white))
                context.fill(Self.circle(point, 5.6), with: .color(Self.color(pick(tone))))
            }
        }
    }

    private func drawRing(radius: Double, km: Double, center: CGPoint, in context: GraphicsContext) {
        let ink = isDark ? Color.white : Self.color(AppColors.Flow.navyTone.light)
        context.stroke(Self.circle(center, radius), with: .color(ink.opacity(isDark ? 0.4 : 0.38)),
                       style: StrokeStyle(lineWidth: 1.5, dash: [4, 6]))
        let label = context.resolve(
            Text("\(XinghuoCopy.km(km)) 公里").font(.caption.weight(.semibold)).foregroundColor(ink.opacity(0.8))
        )
        context.draw(label, at: CGPoint(x: center.x + radius * 0.72, y: center.y - radius * 0.72), anchor: .bottomLeading)
    }

    /// 「你」：白底藏青芯，外面一圈 2.8 秒一次的扩散。
    private func drawSelf(at center: CGPoint, in context: GraphicsContext) {
        let core = Self.color(isDark ? AppColors.Flow.accentTone.dark : AppColors.Flow.navyTone.light)
        if loops {
            let progress = time.truncatingRemainder(dividingBy: 2.8) / 2.8
            context.fill(Self.circle(center, 11 + progress * 18), with: .color(core.opacity((isDark ? 0.3 : 0.2) * (1 - progress))))
        }
        context.fill(Self.circle(center, 10), with: .color(.white))
        context.fill(Self.circle(center, 6.5), with: .color(core))
    }

    // MARK: - 本市

    private func drawCity(in base: GraphicsContext, size: CGSize) {
        var context = base
        context.opacity = layers.city
        context.translateBy(x: cityFocus.x, y: cityFocus.y)
        context.scaleBy(x: layers.cityZoom, y: layers.cityZoom)
        context.translateBy(x: -cityFocus.x, y: -cityFocus.y)
        // 底板：每个区一团柔和的圆叠在一起，形状只来自各区的位置 —— 不是行政边界。
        var plate = Path()
        for pillar in cityPillars {
            plate.addEllipse(in: CGRect(x: pillar.base.x - 52, y: pillar.base.y - 52 * Self.tilt,
                                        width: 104, height: 104 * Self.tilt))
        }
        context.fill(plate, with: .color(Self.color(pick(AppColors.Xinghuo.plateTone))))
        let labelled = Set(cityPillars.filter { $0.height > 0 }.map(\.region.adcode))
        drawPillars(cityPillars, grow: { _ in Self.ease(layers.cityGrow) }, labelled: labelled, mine: nil, in: context)
    }

    // MARK: - 全国

    private func drawNation(in base: GraphicsContext) {
        var context = base
        context.opacity = layers.nation
        context.translateBy(x: nationFocus.x, y: nationFocus.y)
        context.scaleBy(x: layers.nationZoom, y: layers.nationZoom)
        context.translateBy(x: -nationFocus.x, y: -nationFocus.y)
        let mine = snapshot?.city?.adcode
        // 标名字的：陪跑员最多的四座、你所在的城市、点中的那座。其余只立柱，免得字挤成一团。
        let top = nationPillars.filter { $0.height > 0 }.sorted { $0.region.volunteers > $1.region.volunteers }.prefix(4)
        var labelled = Set(top.map(\.region.adcode))
        if let mine { labelled.insert(mine) }
        if let selected { labelled.insert(selected.adcode) }
        let grow = Self.ease(layers.nationGrow)
        drawPillars(nationPillars, grow: { pillar in
            // 由近到远依次升起：离你所在城市越远越晚。
            let distance = hypot(pillar.base.x - nationFocus.x, pillar.base.y - nationFocus.y) / 330
            return Self.clamp((grow - distance * 0.5) / 0.5)
        }, labelled: labelled, mine: mine, in: context)
    }

    // MARK: - 光柱

    private func drawPillars(_ pillars: [XinghuoPillar], grow: (XinghuoPillar) -> Double, labelled: Set<String>,
                             mine: String?, in context: GraphicsContext) {
        let baseInk = isDark ? Color.white.opacity(0.1) : Self.color(AppColors.Flow.navyTone.light).opacity(0.1)
        let runner = Self.color(pick(AppColors.Xinghuo.runnerGlowTone))
        let navy = Self.color(pick(AppColors.Xinghuo.pillarSelectedTone))
        let label = Self.color(pick(AppColors.Xinghuo.pillarLabelTone))
        let grown = pillars.enumerated().map { index, pillar -> CGFloat in
            let float = loops ? 1 + 0.025 * sin(time / 0.9 + Double(index)) : 1
            return pillar.height * CGFloat(grow(pillar) * float)
        }
        for (index, pillar) in pillars.enumerated() {
            let base = pillar.base
            let footprint = CGRect(x: base.x - 10, y: base.y - 4.5, width: 20, height: 9)
            context.fill(Path(ellipseIn: footprint), with: .color(baseInk))
            if pillar.region.runners > 0 {
                context.stroke(Path(ellipseIn: footprint), with: .color(runner.opacity(0.8)), lineWidth: 1.8)
            }
            let height = grown[index]
            guard height > 1 else { continue }
            let isEmphasized = selected == pillar.region || (selected == nil && pillar.region.adcode == mine)
            let color = isEmphasized ? navy : Self.color(pick(AppColors.Xinghuo.volunteerGlowTone))
            let bar = Path(roundedRect: CGRect(x: base.x - 4, y: base.y - height, width: 8, height: height), cornerRadius: 4)
            context.fill(bar, with: .linearGradient(
                Gradient(colors: [color.opacity(0.95), color.opacity(0.25)]),
                startPoint: base, endPoint: CGPoint(x: base.x, y: base.y - height)
            ))
            context.fill(Self.circle(CGPoint(x: base.x, y: base.y - height), 4.4), with: .color(color))
        }
        drawLabels(pillars, heights: grown, labelled: labelled, mine: mine, navy: navy, ink: label, in: context)
    }

    // MARK: - 共用

    private func pick(_ tone: AppColors.Tone) -> UInt32 { isDark ? tone.dark : tone.light }

    static func color(_ rgb: UInt32) -> Color {
        Color(red: Double((rgb >> 16) & 0xFF) / 255, green: Double((rgb >> 8) & 0xFF) / 255, blue: Double(rgb & 0xFF) / 255)
    }

    static func circle(_ center: CGPoint, _ radius: Double) -> Path {
        Path(ellipseIn: CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2))
    }

    private static func screen(_ unit: CGPoint, center: CGPoint, ringRadius: Double) -> CGPoint {
        CGPoint(x: center.x + unit.x * ringRadius, y: center.y + unit.y * ringRadius)
    }

    static func clamp(_ value: Double) -> Double { min(max(value, 0), 1) }

    /// smoothstep，设计稿 `ease`。
    static func ease(_ value: Double) -> Double {
        let x = clamp(value)
        return x * x * (3 - 2 * x)
    }
}

// MARK: - 柱顶的名字

extension XinghuoScene {
    /// 柱顶的名字。全部在柱子之后画；点中的、「你在 X」那一个最先占位、最后画，浮在最上层。
    /// 每个名字先放柱子右边，压到别的名字就换到左边，两边都压住就不写（点中的和「你在 X」照写）。
    /// 字外面描一圈底色（亮色白、暗色页面底），叠在橙色柱子上也读得出 —— 低视力用户靠「你在 X」认出自己的城市。
    fileprivate func drawLabels(_ pillars: [XinghuoPillar], heights: [CGFloat], labelled: Set<String>, mine: String?,
                            navy: Color, ink: Color, in context: GraphicsContext) {
        struct Label {
            let name: String
            let top: CGPoint
            let isEmphasized: Bool
        }
        let candidates = pillars.indices.compactMap { index -> Label? in
            let pillar = pillars[index]
            let isSelected = selected == pillar.region
            let isMine = selected == nil && pillar.region.adcode == mine
            guard heights[index] > 1, labelled.contains(pillar.region.adcode) || isSelected else { return nil }
            return Label(name: isMine ? "你在\(pillar.region.name)" : pillar.region.name,
                         top: CGPoint(x: pillar.base.x, y: pillar.base.y - heights[index]),
                         isEmphasized: isSelected || isMine)
        }
        // 占位顺序：强调的先，其余近处（屏幕靠下）的先。
        let ordered = candidates.filter(\.isEmphasized) + candidates.filter { !$0.isEmphasized }.sorted { $0.top.y > $1.top.y }
        var taken: [CGRect] = []
        var placed: [(label: Label, at: CGPoint, anchor: UnitPoint)] = []
        for label in ordered {
            let size = context.resolve(Self.labelText(label.name, emphasized: label.isEmphasized, color: ink)).measure(in: CGSize(width: 400, height: 100))
            let right = CGRect(x: label.top.x + 9, y: label.top.y + 4 - size.height / 2, width: size.width, height: size.height)
            let left = right.offsetBy(dx: -size.width - 18, dy: 0)
            if label.isEmphasized || !taken.contains(where: { $0.intersects(right) }) {
                taken.append(right)
                placed.append((label, CGPoint(x: right.minX, y: right.midY), .leading))
            } else if !taken.contains(where: { $0.intersects(left) }) {
                taken.append(left)
                placed.append((label, CGPoint(x: left.maxX, y: left.midY), .trailing))
            }
        }
        let halo = Self.color(isDark ? AppColors.Flow.pageTone.dark : AppColors.Flow.surfaceTone.light)
        // 先画普通的，强调的最后画。
        for item in placed.filter({ !$0.label.isEmphasized }) + placed.filter(\.label.isEmphasized) {
            let color = item.label.isEmphasized ? navy : ink
            let haloText = context.resolve(Self.labelText(item.label.name, emphasized: item.label.isEmphasized, color: halo))
            for dx in [-1.5, 0, 1.5] {
                for dy in [-1.5, 0, 1.5] where dx != 0 || dy != 0 {
                    context.draw(haloText, at: CGPoint(x: item.at.x + dx, y: item.at.y + dy), anchor: item.anchor)
                }
            }
            context.draw(context.resolve(Self.labelText(item.label.name, emphasized: item.label.isEmphasized, color: color)),
                         at: item.at, anchor: item.anchor)
        }
    }

    private static func labelText(_ name: String, emphasized: Bool, color: Color) -> Text {
        Text(name).font(.caption.weight(emphasized ? .bold : .medium)).foregroundColor(color)
    }
}
