import SwiftUI

// 志愿者首页的徽章卡。主体与排序在 `VolunteerProfileFirstScreenView.swift`。

extension VolunteerProfileFirstScreen {
    // MARK: - 徽章

    /// 一排 + 「全部 N 枚 ›」。徽章铺满首屏会变成一片图标噪音，前几枚的意义随之被稀释
    /// （Strava Overview 的 Trophies 行 + `View more`，调研 §1.2 S8）。
    @ViewBuilder
    var badgesSection: some View {
        // 🔴 同 `loadedAchievements`：读不到成就数据时**整块不画**，不要拿 `?? []` 顶上。
        // 空数组会渲染成「完成第一次陪跑就会解锁第一枚徽章。」—— 对一个已经解锁 7 枚的人
        // 那是一句假话，而失败信号已经由上面的影响力区给过了，这里再画一遍只会互相矛盾。
        if let achievements = incentive.summary?.achievements {
            let unlocked = achievements.unlockedBadges
            let cells = VolunteerProfileBadgeRow.cells(
                unlocked: unlocked,
                next: achievements.nextBadge
            )

            sectionHeader(VolunteerProfileCopy.badgesSectionTitle) {
                // 🚩 这个链接必须在任何 `.combine` 的**外面**才点得到
                // （同作业区那张培训卡为什么不套 `.combine` 的那条判据）。
                NavigationLink {
                    VolunteerServiceRecognitionView()
                } label: {
                    linkLabel(VolunteerProfileBadgeRow.allLinkTitle(unlockedCount: unlocked.count))
                }
                .accessibilityLabel(VolunteerHomeIncentiveCopy.achievementsLinkTitle)
                .accessibilityHint(VolunteerProfileCopy.badgesLinkHint)
                .accessibilityIdentifier("volunteerHomeIncentiveAchievementsLink")
            }

            // 卡里不画箭头：卡本身不可点（每枚徽章各自是一个读屏元素），去处是标题右边的「全部 N 枚」。
            VolunteerSecondaryCard(padding: EdgeInsets(top: 12, leading: 16, bottom: 12, trailing: 16)) {
                if cells.isEmpty {
                    Text(VolunteerProfileCopy.badgesEmpty)
                        .font(AppFonts.body())
                        .foregroundColor(AppColors.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else if dynamicTypeSize.isAccessibilitySize {
                    // 无障碍字号下一排四格每格不到 80pt，名字被截成一个字（真机 AX5，2026-11-04）。改成一枚一行。
                    VStack(alignment: .leading, spacing: 14) {
                        ForEach(cells) { cell in
                            badgeCell(cell)
                        }
                    }
                } else {
                    HStack(alignment: .top, spacing: 11) {
                        ForEach(cells) { cell in
                            badgeCell(cell)
                        }
                        // 不足四格时补空位，让每格宽度稳定 —— 否则两枚徽章会被拉成半屏宽。
                        if cells.count < VolunteerProfileBadgeRow.cellCount {
                            ForEach(cells.count..<VolunteerProfileBadgeRow.cellCount, id: \.self) { _ in
                                Color.clear
                                    .frame(maxWidth: .infinity)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func badgeCell(_ cell: VolunteerProfileBadgeRow.Cell) -> some View {
        switch cell {
        case .unlocked(let badge):
            VolunteerHomeBadgeCell(
                face: VolunteerBadgeFace(code: badge.code),
                caption: VolunteerProfileBadgeRow.caption(name: badge.displayName),
                isEarned: true,
                spoken: VolunteerAchievementsCopy.badgeAccessibilityLabel(badge)
            )

        case .next(let next):
            // 🔴 形状和刻字按 `code` 查徽章页同一份目录，不写死一枚 —— 形状是这一栏
            // **区分档位的非颜色手段**（WCAG 1.4.1）。未知 code 落「其他」的圆章刻奖花。
            VolunteerHomeBadgeCell(
                face: VolunteerBadgeFace(code: next.code),
                caption: VolunteerProfileBadgeRow.nextBadgeCaption(next),
                isEarned: false,
                spoken: VolunteerAchievementsCopy.nextBadgeAccessibilityLabel(next)
            )
        }
    }
}

/// 首页「徽章」一排里的一格：奖章 + 名称（+ 可选的一行进度）。
///
/// 奖章与徽章页同一个 `VolunteerBadgeMedal`（#701，负责人 2026-11-05 真机发现首页还是旧的圆形图标）：
/// 已获得画金属奖章，下一枚画同形状的灰线框。形状 + 名称共同区分徽章，**颜色不是唯一指示**（WCAG 1.4.1）。
/// 奖章对读屏隐藏，一格一个焦点，念 `spoken`。
private struct VolunteerHomeBadgeCell: View {
    let face: VolunteerBadgeFace
    let caption: VolunteerProfileBadgeRow.Caption
    let isEarned: Bool
    let spoken: String

    /// 改版前的圆形图标是 48pt；跟字号走，同徽章页格子的写法。
    @ScaledMetric(relativeTo: .body) private var medalSize: CGFloat = 48

    var body: some View {
        VStack(spacing: 6) {
            VolunteerBadgeMedal(face: face, isEarned: isEarned, size: medalSize)

            Text(caption.title)
                .font(AppFonts.caption())
                .foregroundColor(isEarned ? AppColors.textPrimary : AppColors.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = caption.detail {
                Text(detail)
                    .font(AppFonts.caption())
                    .foregroundColor(AppColors.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .top)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(spoken)
    }
}
