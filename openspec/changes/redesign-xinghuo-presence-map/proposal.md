## Why

The Xinghuo tab (4th tab on both ends) only exists in debug builds and shows generated demo data. Its look also breaks the App's design language: a fixed night sky, serif numbers, gold buttons, glass cards. The project owner approved a new design on 2026-11-29 (`docs/ui/mockups/xinghuo-presence-20261129/design.html`, v2) and asked for it to ship. The backend agreed to serve real numbers (`Jayden23018/blind-run-backend#378`, contract in the 2026-11-29 comment).

## What Changes

- Replace the page with one continuous map and three scopes: nearby (soft glows for where people are, plus "ropes" for pairs running now), city (one pillar per district), nation (one pillar per city).
- 2026-12-01 (owner): the nation scope draws China in a warm land color with opaque, lightly tinted provinces and its own province names, instead of translucent fills over the AMap base map. See `design.md` decision 2.
- Follow the system light / dark setting. White cards, navy selected state, system fonts, uncapped Dynamic Type.
- Read `GET /api/xinghuo/snapshot?lat=&lng=` (new service `XinghuoService`). Send only a real GCJ-02 fix; without one, send no coordinates.
- Remove the `#if DEBUG` gate and the demo data generator. A failed request (including 404 before the backend ships) shows a "load failed" state, never fake numbers.
- Full state set: loading, failed, offline, no location (blocks only the nearby scope), city not lit.
- Runners also see other runners (owner 2026-11-29, reverses the 2026-10-07 rule).
- Remove the night-sky-only code from the shared map component (`AMapContainer`): night basemap wash, star / self / comet annotation views, footprint polylines.
- Supersedes `add-xinghuo-companion-map` (phase 1, debug-only night sky).

## Impact

- Code: `blindRun/Xinghuo/`, `blindRun/Map/AMapContainer.swift`, `blindRun/Core/DesignSystem/AppColors.swift`, both tab views, `blindRun/Core/Services/XinghuoService.swift`, Mock router.
- Contract: depends on `GET /api/xinghuo/snapshot` landing in the backend `docs/api_spec.yaml`. Until it lands, `validate-spec-coverage` fails and the page shows "load failed" in production.
- Docs: `docs/ui/design-direction.md` §2 (night-sky exception revoked), `docs/ui/mockups/INDEX.md`.
