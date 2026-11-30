## Context

Design v2 draws everything on one HTML canvas and cross-fades three layers (nearby, city, nation) with scale transforms. The iOS App has the AMap SDK, but the UI-test build has no AMap key (map is a placeholder) and the simulator cannot run (no arm64-simulator slice). Device tests are run by the owner.

## Decisions

1. **Nearby uses the real AMap as a backdrop; every drawn shape is a SwiftUI `Canvas` layer on top.** The map is decorative, not draggable, and centered on the request coordinate. The canvas projects grid centers with the map's own `metersPerPointForCurrentZoom` (new `onMetersPerPoint` callback on `AMapContainer`), and falls back to the Web Mercator formula before the first callback and in the placeholder build.
   - Alternative rejected: custom `MAAnnotationView` + `CALayer` for glows and pillars on a pitched camera. It needs camera pitch / zoom changes inside the shared map component (used by booking, order pages, track replay), and nothing of it can be seen without a device and a key.
2. **City and nation also use the real AMap as a backdrop (owner decision, 2026-11-30, backend#378).** The first version drew them on the canvas only, without a base map, to avoid showing administrative outlines. The owner asked for a map on both scopes. Each scope gets its own decorative, non-draggable map. The map is fitted to the district bounding box (city) or to 73°–135° E, 18°–53° N (nation) with Web Mercator, which is the projection of the AMap base map. The zoom level is never below 3. Pillars stand flat on the map, without tilt, and their bases use the zoom that the map reports. A city or nation map exists only while its scope is shown or is fading out, so at most two maps and the nearby map exist at a time.
   - Consequence: the nation scope now shows the national border of the AMap base map. Per `docs/research/map-review-exemption-ruling-20260921.md`, a national distribution map aggregated by city needs map review and a review number (审图号) before release. The owner handles the review.
3. **Scope transition** follows the design's own technique: 0.7 s, the nearby layer shrinks and fades, city pillars rise, nation pillars rise from near to far. The city and nation layers do not zoom, because their pillar bases must stay on the map; their maps cross-fade. With Reduce Motion: 0.35 s cross-fade only, no scale, tilt or growth.
4. **Ropes are placeholders.** The backend sends only `activity.pairsRunning`. Rope orbits are generated from the index only (FNV-1a seed), inside the nearby ring, not on roads, without names. At most 8 ropes and 12 trails are drawn.
5. **Looping motion** (glow breathing, rope movement, pillar float, self pulse) runs only when the page is visible, the App is active, and Reduce Motion is off. This page is an encouragement page (design-direction §6 "明快"); the owner decided on 2026-11-29 that the blind side keeps the ambient motion too ("盲人也触发动效吧"). This is recorded as part of the Xinghuo exception in design-direction §2.
6. **VoiceOver**: the map layer is hidden. The page title element carries the full summary sentence and is the first element; then the three scope buttons, then the card as one element. Selecting a pillar is touch-only; the summary already covers the city and nation totals.
7. **District claims**: the contract does not say which district the user is in, so the copy says "南山区陪跑员最多" instead of the design's "你所在的南山区".

## Risks

- Overlay alignment with the real map depends on the reported meters-per-point; needs a device check with a real key.
- The backend path is not in the contract yet; CI `specs` job is red until it is.
