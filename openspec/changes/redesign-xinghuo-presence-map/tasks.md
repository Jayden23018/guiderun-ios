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
- [x] 1.9 City and nation scopes on the AMap base map (owner, 2026-11-30): `XinghuoMercatorProjection`, one map per scope, pillars without tilt, city plate removed.

## 2. Verification (owner, on device)

- [ ] 2.1 Run `XinghuoSnapshotTests`, `XinghuoLayoutAndStateTests`, `XinghuoColorContrastTests`, `LowVisionChannelTests` on iPhone 111.
- [ ] 2.2 Run the three Xinghuo cases in `AccessibilityAuditTests` (blind: light / dark / AX5 light / AX5 dark; volunteer: light / dark; failure).
- [ ] 2.3 Real-key build: check glow and rope alignment on the AMap backdrop, light and dark; 3 km and 10 km radius.
- [ ] 2.4 Check the other maps still behave (booking start point, order pages, track replay, run record).
- [ ] 2.5 After backend#378 ships: real data on production; 404 before that shows "load failed".
- [ ] 2.6 Real-key build: city and nation pillar bases sit on their districts / cities on the base map, light and dark.
