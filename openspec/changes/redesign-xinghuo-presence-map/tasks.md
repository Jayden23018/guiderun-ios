# Tasks

## 1. Implementation

- [x] 1.1 `XinghuoSnapshot` rewritten to the backend#378 contract (unknown `kind` decodes to `.unknown`, `adcode` accepts string or number); fixed sample for Mock, previews and tests.
- [x] 1.2 `XinghuoService` + `AppState.xinghuo`; Mock route `GET /api/xinghuo/snapshot` (`AIDRUN_MOCK_XINGHUO=sparse|busy|fail|offline`).
- [x] 1.3 `XinghuoViewModel`: phases, scope, pillar selection, overlay rules, summary sentences.
- [x] 1.4 `XinghuoMapView` + `XinghuoScene`: three scopes, transitions, Reduce Motion, loops paused when hidden or inactive.
- [x] 1.5 Remove debug gate in both tab views; remove night-sky code from `AMapContainer`; add `onMetersPerPoint`.
- [x] 1.6 `AppColors.Xinghuo` replaced; `XinghuoColorContrastTests` with two red checks.
- [x] 1.7 Unit tests `XinghuoSnapshotTests` and `XinghuoLayoutAndStateTests`; UI audit cases for both ends (blind side includes AX5) and the failure state.
- [x] 1.8 Docs: design-direction §2, mockups INDEX row, design files archived, old change marked superseded.
- [x] 1.9 City and nation scopes on the AMap base map (owner, 2026-11-30): `XinghuoMercatorProjection`, one map per scope.
- [x] 1.10 Design v3 (owner, 2026-11-30): pillars removed; `XinghuoChoropleth` (tiers, province sums, ranking rows, point in district); `XinghuoBoundaryService` (AMap outlines, simplify, cache); district / province fills, metric capsules, ranking card, staggered fill; `XinghuoChoroplethTests`; mockup archived under `docs/ui/mockups/xinghuo-city-nation-20261130/`.
- [x] 1.11 Device fixes (owner, 2026-11-30): nation without base map; every district and province drawn from the outline set; city camera no longer framed on `city.districts`; outline runs serialized, city first, partial failures kept; initial camera centered in the visible band; pan, pinch, limits and 「回到原位」 (`XinghuoCamera`, `XinghuoMapGestures`, `AMapContainer.isCameraDriven`); `XinghuoCameraTests`.
- [x] 1.12 City initial camera (owner, 2026-11-30): the user's district is centered and takes about half of the visible area; labels stay inside the visible area; legend backdrop. Nation unchanged.
- [x] 1.13 Owner, 2026-11-30 (device): city and nation fills are AMap polygons (`XinghuoRegionMap`), not a Canvas layer, so they move with the base map. Nation has the AMap standard base map with a mask outside China; provinces with people get a translucent fill, provinces without people show the base map. Each province outline is cached on its own; provinces with people are queried first.
- [x] 1.14 Owner, 2026-12-01 (direction A): nation initial camera frames the cities with people (`nationCamera(places:in:)`), 「看全国」 capsule, opaque nation fills with gray empty provinces, province names and counts on the `Canvas`, nation card 3 rows. Checked on the Mac with a standalone script against `XinghuoGeometry.swift`; not run on device.

## 2. Verification (owner, on device)

- [ ] 2.1 Run `XinghuoSnapshotTests`, `XinghuoLayoutAndStateTests`, `XinghuoColorContrastTests`, `LowVisionChannelTests` on iPhone 111.
- [ ] 2.2 Run the three Xinghuo cases in `AccessibilityAuditTests` (blind: light / dark / AX5 light / AX5 dark; volunteer: light / dark; failure).
- [ ] 2.3 Real-key build: check glow and rope alignment on the AMap backdrop, light and dark; 3 km and 10 km radius.
- [ ] 2.4 Check the other maps still behave (booking start point, order pages, track replay, run record).
- [ ] 2.5 After backend#378 ships: real data on production; 404 before that shows "load failed".
- [ ] 2.6 Real-key build: district and province outlines sit on the base map, light and dark; read the `xinghuo-boundary` log line (queries, seconds, points before and after simplification) for one city and for the nation.
- [ ] 2.7 Real-key build: province queries return outlines (AMap guide says outlines are district-level only); a municipality (Beijing) and a city without districts (Dongguan) load.
- [ ] 2.8 Run `XinghuoChoroplethTests` on iPhone 111.
- [ ] 2.9 Real-key build: drag and pinch on city and nation; fills, labels and the 「你」 dot stay on the base map without visible lag; limits hold; 「回到原位」 appears and works (VoiceOver too); a drag never selects a district.
- [ ] 2.10 Real-key build: read the `extent` log lines for 100000, 460000 and 710000 (South China Sea islands, Taiwan) and report them to the owner.
- [ ] 2.11 Run `XinghuoCameraTests` on iPhone 111.
- [ ] 2.12 Real-key build, nation scope: opens on the populated area; no base-map roads or labels show through the fills or at province seams; province names and counts do not overlap 「你在…」; 「看全国」 and 「回到原位」 fly both ways (VoiceOver too); run the five `XinghuoInitialCameraTests` nation cases.
