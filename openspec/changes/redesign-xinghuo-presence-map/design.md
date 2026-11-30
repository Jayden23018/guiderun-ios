## Context

Design v2 draws everything on one HTML canvas and cross-fades three layers (nearby, city, nation) with scale transforms. The iOS App has the AMap SDK, but the UI-test build has no AMap key (map is a placeholder) and the simulator cannot run (no arm64-simulator slice). Device tests are run by the owner.

## Decisions

1. **Nearby uses the real AMap as a backdrop; every drawn shape is a SwiftUI `Canvas` layer on top.** The map is decorative, not draggable, and centered on the request coordinate. The canvas projects grid centers with the map's own `metersPerPointForCurrentZoom` (new `onMetersPerPoint` callback on `AMapContainer`), and falls back to the Web Mercator formula before the first callback and in the placeholder build.
   - Alternative rejected: custom `MAAnnotationView` + `CALayer` for glows and pillars on a pitched camera. It needs camera pitch / zoom changes inside the shared map component (used by booking, order pages, track replay), and nothing of it can be seen without a device and a key.
2. **City and nation are choropleth maps on the AMap base map (design v3, owner approved 2026-11-30, backend#378).** Pillars are removed: on a flat map they hide each other and their heights are hard to compare. The owner decided:
   - City: real district outlines, filled in four orange tiers by volunteer count, with the count written inside the district. A district with nobody is gray and shows only its name.
   - Nation: provinces filled in four tiers. The map shows province names only, no counts. A province with nobody is gray. A small dot marks the user's city with 「你在深圳」. No city dots.
   - Two capsules at the top, 「陪跑员 N」 and 「跑者 N」, are both totals and a switch. 「跑者」 turns the map, legend and ranking blue; the small number at the right of each row becomes the volunteer count.
   - Card: one conclusion sentence and ranking bars. City: 「南山区陪跑员最多，22 位」 and the top 4 districts; the user's district has a background and a 「你」 tag. Nation: 「已点亮 24 座城市 · 20 个省份」 and the top 5 provinces; the user's province takes row 5 when it is not in the top 5. The first line says 「广东排第 1，深圳在城市里排第 3」.

   Implementation rules (dispatch session): tier = `ceil(count / max in scope × 4)`, 0 is gray. Province counts are the sum of their cities, province = first two digits of `adcode`; the contract does not change. The user's district is a point-in-polygon test of the request coordinate against the district outlines, so the old limit "the contract does not say which district" no longer applies. Outlines come **only** from AMap (`AMapDistrictSearchRequest` with `requireExtension`, one query per district or province, because AMap returns only the queried region's outline), are simplified with Douglas-Peucker (0.0008° city, 0.03° nation) and cached in `Caches`. The DataV outlines used by the mockup must not enter the App. `customMapStyleEnabled` stays off, because the approval-number API returns nil when it is on.

   Rendering stays in the SwiftUI `Canvas` over a decorative AMap view, not `MAPolygon`. Reasons: the same code renders on a Mac for design comparison (no simulator, no key in UI-test builds); the staggered fill animation is a per-frame opacity in one draw pass; label collision is handled in one place. Fills are opaque, so the outlines dominate the base map. Alignment uses the scale the map reports (`onMetersPerPoint`), as in decision 1.
3. **Scope transition**: 0.7 s. The nearby layer shrinks and fades. City districts fill one after another from most to fewest people; provinces fill outward from the user's city. Ranking bars grow at the same time. Switching between 陪跑员 and 跑者 replays the fill. The city and nation layers do not zoom, because their outlines must stay on the map; their maps cross-fade. With Reduce Motion: 0.35 s cross-fade only, everything static.
4. **Ropes are placeholders.** The backend sends only `activity.pairsRunning`. Rope orbits are generated from the index only (FNV-1a seed), inside the nearby ring, not on roads, without names. At most 8 ropes and 12 trails are drawn.
5. **Looping motion** (glow breathing, rope movement, the 「你」 pulse; on city and nation only the 「你」 pulse) runs only when the page is visible, the App is active, and Reduce Motion is off. This page is an encouragement page (design-direction §6 "明快"); the owner decided on 2026-11-29 that the blind side keeps the ambient motion too ("盲人也触发动效吧"). This is recorded as part of the Xinghuo exception in design-direction §2.
6. **VoiceOver**: the map layer is hidden. The page title element carries the full summary sentence and is the first element; then the two metric capsules (city and nation only), the three scope buttons, then the card. On city and nation the card is a container: the conclusion is one element and every ranking row is its own element. Tapping a district or province on the map is touch-only.
7. **District claims**: superseded by decision 2. The user's district comes from the district outlines; before they load, the card does not say 「你在……」.

## Risks

- Overlay alignment with the real map depends on the reported meters-per-point; needs a device check with a real key.
- AMap's iOS guide says `AMapDistrict.polylines` is supported "仅支持区县级别". If province queries return no outline on device, the nation map stays uncolored; that needs an owner decision (no other data source is allowed).
- AMap quota (personal developer): district search QPS 3, 150 000 per month. A first visit costs about 45 queries; later visits read the cache. Query timing and raw point counts can only be measured on device (log category `xinghuo-boundary`).
- The backend path is not in the contract yet; CI `specs` job is red until it is.
