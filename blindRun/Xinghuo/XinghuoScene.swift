import CoreLocation
import SwiftUI

/// 星火页地图上自己画的那一层：附近的柔光、绳、半径圈、「你」；本市各区、全国各省的分档色块（设计稿 v3）。
/// 附近和本市的底图是高德，全国不铺底图（`XinghuoMapView`）。
///
/// 只用 SwiftUI（`GraphicsContext`），不碰 UIKit 和高德：同一份代码在 UI 测试的占位图构建里照样画得出来，Mac 上也能渲染截图。
/// 对读屏隐藏（`XinghuoMapView`）：同样的数字全在摘要句和卡片的排行里。
///
/// 动效：附近照设计稿 v2（光团由近到远浮现约 0.8 秒、常驻起伏 6–8 秒一个来回、绳慢慢走）；
/// 本市 / 全国照 v3（切过来时各区按人数从多到少、各省从你所在的省向外依次上色，约 0.7 秒；常驻只留「你」的光点起伏）。
/// `loops == false`（减弱动态效果 / 不在前台 / 页面不可见）时全部静止，信息一条不少。
struct XinghuoScene {
    /// 三层的不透明度与过渡进度。由 `XinghuoMapView` 按范围切换的时间算好传进来。
    struct Layers {
        var nearby: Double
        var city: Double
        var nation: Double
        /// 0…1：附近层收拢（缩小、压扁）的程度。减弱动态效果时恒为 0。
        var nearbyCollapse: Double
        /// 0…1：本市各区依次上色的进度。减弱动态效果时恒为 1。
        var cityFill: Double
        /// 0…1：全国各省依次上色的进度。
        var nationFill: Double
    }

    /// 一个区或一个省，已经投到屏幕上。
    struct Region {
        /// 区是 6 位编码，省是 2 位。
        let code: String
        let name: String
        /// 区里写的人数（只本市写，全国只写省名：写了会叠字，负责人 2026-11-30）。0 不写。
        let count: Int
        /// 0…4，0 是灰色。
        let tier: Int
        let path: Path
        let label: CGPoint
        /// 0…1：上色先后。0 最先。
        let order: Double
    }

    let snapshot: XinghuoSnapshot?
    let projection: XinghuoNearbyProjection?
    let layers: Layers
    let metric: XinghuoMetric
    let cityRegions: [Region]
    let nationRegions: [Region]
    /// 本市：你所在的区（描藏青边）和你在屏幕上的位置。
    let mineDistrict: String?
    let cityMe: CGPoint?
    /// 全国：你所在的省（描藏青边）、你所在城市在屏幕上的位置和名字（「你在深圳」）。
    let mineProvince: String?
    let nationMe: (point: CGPoint, city: String)?
    let selected: String?
    /// 图例放在这块的左下角下面。
    let mapRect: CGRect
    let isDark: Bool
    /// 秒。只用来算循环动效的相位。
    let time: Double
    /// 进页面（或换了一份数据）之后过了几秒；`nil` = 不做浮现，直接全显示。
    let sinceEntry: Double?
    let loops: Bool

    /// 进页面光团浮现：离「你」最远的那一片在这个时刻开始（秒），每片再用 `appearFade` 淡入。
    static let appearSpread = 0.5
    static let appearFade = 0.3
    /// 依次上色：最后一个区 / 省在总进度的这个位置开始，各自用剩下的那段淡入。
    static let fillSpread = 0.6

    func draw(in context: inout GraphicsContext, size: CGSize) {
        if layers.nearby > 0.01 { drawNearby(in: context) }
        if layers.city > 0.01 {
            drawRegions(cityRegions, fill: layers.cityFill, opacity: layers.city, mine: mineDistrict, me: cityMe.map { ($0, nil) },
                        writesCounts: true, lineWidth: 1.4, in: context)
        }
        if layers.nation > 0.01 {
            drawRegions(nationRegions, fill: layers.nationFill, opacity: layers.nation, mine: mineProvince,
                        me: nationMe.map { ($0.point, "你在\($0.city)") }, writesCounts: false, lineWidth: 0.8, in: context)
        }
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
    private func drawSelf(at center: CGPoint, scale: Double = 1, in context: GraphicsContext) {
        let core = Self.color(isDark ? AppColors.Flow.accentTone.dark : AppColors.Flow.navyTone.light)
        if loops {
            let progress = time.truncatingRemainder(dividingBy: 2.8) / 2.8
            context.fill(Self.circle(center, (11 + progress * 18) * scale), with: .color(core.opacity((isDark ? 0.3 : 0.2) * (1 - progress))))
        }
        context.fill(Self.circle(center, 10 * scale), with: .color(.white))
        context.fill(Self.circle(center, 6.5 * scale), with: .color(core))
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

// MARK: - 本市 / 全国：分档色块

extension XinghuoScene {
    private func drawRegions(_ regions: [Region], fill: Double, opacity: Double, mine: String?, me: (CGPoint, String?)?,
                             writesCounts: Bool, lineWidth: Double, in base: GraphicsContext) {
        var context = base
        context.opacity = opacity
        let tones = metric == .volunteers ? AppColors.Xinghuo.volunteerTierTones : AppColors.Xinghuo.runnerTierTones
        let empty = Self.color(pick(AppColors.Xinghuo.emptyTierTone))
        // 区与区之间的白缝：亮色白、暗色页面黑，和设计稿 `stroke="#fff"` 一样把相邻的区分开。
        let seam = Self.color(isDark ? AppColors.Flow.pageTone.dark : AppColors.Flow.surfaceTone.light)
        let fillStyle = FillStyle(eoFill: true)
        for region in regions {
            // 先铺灰，再按上色进度盖上这一档的颜色：色块够实，底图的街道和字透不出来（轮廓是主体）。
            context.fill(region.path, with: .color(empty), style: fillStyle)
            if region.tier > 0 {
                let start = region.order * Self.fillSpread
                let shown = Self.ease((fill - start) / max(1 - start, 0.01))
                context.fill(region.path, with: .color(Self.color(pick(tones[region.tier - 1])).opacity(shown)), style: fillStyle)
            }
            context.stroke(region.path, with: .color(seam), style: StrokeStyle(lineWidth: lineWidth, lineJoin: .round))
        }
        let navy = Self.color(pick(AppColors.Xinghuo.highlightTone))
        // 你所在的区 / 省描一圈藏青；点中的描得更粗。描边最后画，不被相邻的白缝盖住。
        for region in regions where region.code == mine || region.code == selected {
            context.stroke(region.path, with: .color(navy),
                           style: StrokeStyle(lineWidth: region.code == selected ? 3 : 2, lineJoin: .round))
        }
        // 「你」那个点（和「你在深圳」）先占位：名字和人数不压在它上面。
        let avoid = me.map { point, name in
            CGRect(x: point.x - 10, y: point.y - 10, width: name == nil ? 20 : 90, height: name == nil ? 20 : 30)
        }
        drawRegionLabels(regions, writesCounts: writesCounts, avoiding: avoid, in: context)
        if let (point, name) = me {
            drawSelf(at: point, scale: name == nil ? 0.8 : 0.6, in: context)
            if let name {
                drawHaloText({ Text(name).font(.footnote.weight(.heavy)).foregroundColor($0) }, color: navy,
                             at: CGPoint(x: point.x + 9, y: point.y + 10), anchor: .leading, in: context)
            }
        }
        drawLegend(tones: tones, empty: empty, backdrop: writesCounts, in: context)
    }

    /// 区名（和人数）、省名。摆放规则在 `XinghuoLabelLayout.place`（纯计算，单测覆盖）。
    /// 只有本市（`writesCounts`）把字限在可见区域里：本市刚打开就放大到你所在的区，邻区会伸到标题底下；全国照旧。
    private func drawRegionLabels(_ regions: [Region], writesCounts: Bool, avoiding avoid: CGRect?, in context: GraphicsContext) {
        let ink = Self.color(pick(AppColors.Xinghuo.regionLabelTone))
        let faint = Self.color(pick(AppColors.Xinghuo.emptyLabelTone))
        let bound = CGSize(width: 300, height: 100)
        func name(_ region: Region) -> (Color) -> Text {
            { Text(region.name).font(.caption.weight(region.tier == 0 ? .regular : .semibold)).foregroundColor($0) }
        }
        func count(_ region: Region) -> (Color) -> Text {
            { Text(region.count.formatted(.number)).font(.subheadline.weight(.heavy)).foregroundColor($0) }
        }
        let items = regions.map { region in
            XinghuoLabelLayout.Item(
                code: region.code, count: region.count, anchor: region.label,
                isForced: region.code == selected || region.code == mineDistrict || region.code == mineProvince,
                nameSize: context.resolve(name(region)(ink)).measure(in: bound),
                countSize: writesCounts && region.count > 0 ? context.resolve(count(region)(ink)).measure(in: bound) : .zero,
                bounds: region.path.boundingRect
            )
        }
        let byCode = Dictionary(regions.map { ($0.code, $0) }, uniquingKeysWith: { first, _ in first })
        for placed in XinghuoLabelLayout.place(items, avoiding: avoid, within: writesCounts ? mapRect : nil) {
            guard let region = byCode[placed.code] else { continue }
            if let namePoint = placed.namePoint {
                drawHaloText(name(region), color: region.tier == 0 ? faint : ink, at: namePoint, anchor: .center, in: context)
            }
            if let countPoint = placed.countPoint {
                drawHaloText(count(region), color: ink, at: countPoint, anchor: .center, in: context)
            }
        }
    }

    /// 图例：「少 ■■■■ 多 · 颜色越深陪跑员越多」，放在地图块左下角下面。
    /// 本市垫一块页面底色（`backdrop`）：你所在的区放在正中时，邻区的色块会铺到图例这一行，不垫读不出。全国照旧不垫。
    private func drawLegend(tones: [AppColors.Tone], empty: Color, backdrop showsBackdrop: Bool, in context: GraphicsContext) {
        let ink = Self.color(pick(AppColors.Flow.secondaryTextTone))
        let y = mapRect.maxY + 14
        let less = context.resolve(Text("少").font(.caption).foregroundColor(ink))
        let more = context.resolve(Text("多 · 颜色越深\(metric.noun)越多").font(.caption).foregroundColor(ink))
        let bound = CGSize(width: 300, height: 50)
        let lessWidth = less.measure(in: bound).width
        let moreSize = more.measure(in: bound)
        let swatches = CGFloat(tones.count) * 16
        let width = lessWidth + 4 + swatches + 2 + moreSize.width
        let backdrop = CGRect(x: mapRect.minX - 4, y: y - moreSize.height / 2 - 4, width: width + 16, height: moreSize.height + 8)
        if showsBackdrop {
            context.fill(Path(roundedRect: backdrop, cornerRadius: backdrop.height / 2),
                         with: .color(Self.color(pick(AppColors.Flow.pageTone)).opacity(0.92)))
        }
        var x = mapRect.minX + 4
        context.draw(less, at: CGPoint(x: x, y: y), anchor: .leading)
        x += lessWidth + 4
        for tone in tones {
            context.fill(Path(roundedRect: CGRect(x: x, y: y - 5, width: 14, height: 10), cornerRadius: 2), with: .color(Self.color(pick(tone))))
            x += 16
        }
        context.draw(more, at: CGPoint(x: x + 2, y: y), anchor: .leading)
    }

    /// 字外面描一圈底色（亮色白、暗色页面黑），压在任何一档颜色上都读得出。
    private func drawHaloText(_ text: (Color) -> Text, color: Color, at point: CGPoint, anchor: UnitPoint, in context: GraphicsContext) {
        let halo = Self.color(isDark ? AppColors.Flow.pageTone.dark : AppColors.Flow.surfaceTone.light)
        let haloText = context.resolve(text(halo))
        for dx in [-1.2, 0, 1.2] {
            for dy in [-1.2, 0, 1.2] where dx != 0 || dy != 0 {
                context.draw(haloText, at: CGPoint(x: point.x + dx, y: point.y + dy), anchor: anchor)
            }
        }
        context.draw(context.resolve(text(color)), at: point, anchor: anchor)
    }

    /// 本市各区：**区界的全集**投到屏幕上（接口的 `city.districts` 只列有人的区，不在里面的区是 0 人、画灰色只写名字）。
    /// 上色先后按人数从多到少。`me` 是你的坐标：你所在区的名字写在你站的那一块。
    static func cityRegions(_ boundaries: [XinghuoBoundary], city: XinghuoSnapshot.City, metric: XinghuoMetric,
                            projection: XinghuoMercatorProjection, me: CLLocationCoordinate2D? = nil) -> [Region] {
        var totals = Dictionary(XinghuoChoropleth.districts(city).map { ($0.adcode, $0) }, uniquingKeysWith: { first, _ in first })
        // 不设区的城市整块是一个边界，编码就是城市自己的：按全市的数上色。只在区界里真有这一块时才加，
        // 否则全市总数会被当成一个「区」参与取最大值，各区都被压到最浅几档（2026-11-30 调度会话验收发现）。
        if totals[city.adcode] == nil, boundaries.contains(where: { $0.adcode == city.adcode }) {
            totals[city.adcode] = XinghuoAreaTotal(adcode: city.adcode, name: city.name, volunteers: city.volunteers, runners: city.runners)
        }
        return regions(boundaries, code: { $0.adcode }, totals: totals, metric: metric, projection: projection, labelNear: me) { region, _ in
            Double(region.count)
        }
    }

    /// 全国各省：**省界的全集**（`nation.cities` 只列有人的城市，同省相加后分档，没有城市的省画灰色只写简称）。
    /// 上色先后按离你所在城市多远（从你所在的省向外）；不知道你在哪时按人数。
    static func nationRegions(_ boundaries: [XinghuoBoundary], cities: [XinghuoSnapshot.Region], metric: XinghuoMetric,
                              projection: XinghuoMercatorProjection, me: CGPoint?) -> [Region] {
        let totals = Dictionary(XinghuoChoropleth.provinces(cities).map { ($0.adcode, $0) }, uniquingKeysWith: { first, _ in first })
        return regions(boundaries, code: { XinghuoChoropleth.provinceCode($0.adcode) }, totals: totals, metric: metric,
                       projection: projection) { region, label in
            guard let me else { return Double(region.count) }
            return -Double(hypot(label.x - me.x, label.y - me.y))
        }
    }

    /// 区界 / 省界投到屏幕上，按 `metric` 分档；`priority` 越大越先上色（只给有人的排先后，排第一的 `order` = 0）。
    /// 名字：`totals` 里有就用它的（省是简称），没有的省用简称表，再没有用边界自带的名字。
    static func regions(_ boundaries: [XinghuoBoundary], code: (XinghuoBoundary) -> String, totals: [String: XinghuoAreaTotal],
                        metric: XinghuoMetric, projection: XinghuoMercatorProjection, labelNear: CLLocationCoordinate2D? = nil,
                        priority: (Region, CGPoint) -> Double) -> [Region] {
        let maximum = totals.values.map { $0.count(metric) }.max() ?? 0
        let drawn = boundaries.map { boundary -> Region in
            let key = code(boundary)
            let count = totals[key]?.count(metric) ?? 0
            var path = Path()
            for ring in XinghuoRegionLayout.screenRings(boundary, projection: projection) where ring.count > 2 {
                path.addLines(ring)
                path.closeSubpath()
            }
            // 没有人的省也写简称（「新疆」不写「新疆维吾尔自治区」，设计稿 v3）。
            let name = totals[key]?.name ?? XinghuoChoropleth.provinceNames[key] ?? boundary.name
            return Region(code: key, name: name, count: count, tier: XinghuoChoropleth.tier(count, max: maximum), path: path,
                          label: projection.point(for: boundary.labelCoordinate(near: labelNear)), order: 0)
        }
        let ranked = drawn.filter { $0.tier > 0 }.sorted { priority($0, $0.label) > priority($1, $1.label) }
        let step = 1 / Double(max(ranked.count - 1, 1))
        let order = Dictionary(ranked.enumerated().map { ($1.code, Double($0) * step) }, uniquingKeysWith: { first, _ in first })
        return drawn.map { region in
            Region(code: region.code, name: region.name, count: region.count, tier: region.tier,
                   path: region.path, label: region.label, order: order[region.code] ?? 0)
        }
    }
}
