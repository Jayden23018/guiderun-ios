## ADDED Requirements

### Requirement: The Xinghuo tab shows real presence numbers in three scopes
Both ends SHALL show the Xinghuo tab in every build. The page SHALL read `GET /api/xinghuo/snapshot`, sending `lat` / `lng` only when the device has a real GCJ-02 fix. It SHALL offer exactly three scopes, 附近 / 本市 / 全国, in one segmented control. Nearby SHALL draw soft glows at the server grid centers and placeholder ropes for `activity.pairsRunning`; city SHALL fill each district outline and nation SHALL fill each province outline in four tiers by the selected metric (tier = ceil(count / max × 4)), with outlines from AMap only. All three scopes SHALL use the AMap base map; city and nation fills SHALL be opaque and every district and province SHALL be filled. Regions with nobody SHALL be gray and show only their name. When first shown, the nation scope SHALL frame only the cities that have people of the selected metric and the user's position, and a 「看全国」 control SHALL show all of China. On city and nation, two capsules 「陪跑员 N」 / 「跑者 N」 SHALL switch the metric for the map and the ranking.

#### Scenario: Ranking card
- **WHEN** the city scope is shown and the user's district is known
- **THEN** the card SHALL list the top 4 districts with bars, mark the user's district with 「你」, and each row SHALL be its own VoiceOver element

#### Scenario: User's province outside the top three
- **WHEN** the nation scope is shown and the user's province is not in the top 3
- **THEN** it SHALL replace row 3 and keep its real rank

#### Scenario: Nation scope opens on the populated area
- **WHEN** the nation scope is shown and only cities in eastern China have people
- **THEN** every such city SHALL be inside the visible map area, the western provinces MAY be off screen, and 「看全国」 SHALL bring all of China into view

#### Scenario: Request fails
- **WHEN** the request fails, including 404 before the backend ships the endpoint
- **THEN** the page SHALL show 「暂时看不到身边的情况」 with a 「重新加载」 button and SHALL NOT show any number

#### Scenario: No coordinates
- **WHEN** the request is sent without coordinates and `nearby` and `city` are null
- **THEN** the nearby scope SHALL show 「还不知道你在哪」 and the city scope SHALL explain that the city needs location, while the nation scope works normally

#### Scenario: Few volunteers nearby
- **WHEN** `nearby.radiusKm` is greater than 3
- **THEN** the card SHALL say 「3 公里内人还不多，已经帮你看到 N 公里」 and no sentence SHALL say 「0 位」

### Requirement: The Xinghuo page is fully readable without the map
The map layer SHALL be hidden from VoiceOver. The first VoiceOver element SHALL be one complete summary sentence for the current scope that makes sense without the screen. The scope buttons and the card SHALL be reachable. On the blind side every scope button SHALL have a touch target of at least 64 pt. Text SHALL NOT cap Dynamic Type.

#### Scenario: Runner and volunteer wording
- **WHEN** the nearby scope is shown
- **THEN** the volunteer summary SHALL use 「N 位陪跑员……还有 N 位跑者」 and the runner summary SHALL use 「N 位陪跑员愿意陪你跑，还有 N 位和你一样的跑者」

### Requirement: Xinghuo motion respects Reduce Motion and visibility
Looping motion SHALL stop when Reduce Motion is on, when the App is not active, or when the page is not visible. With Reduce Motion on, scope changes SHALL only cross-fade.

#### Scenario: Reduce Motion on
- **WHEN** Reduce Motion is on and the user switches scope
- **THEN** the layers SHALL cross-fade without scaling, tilting or rising, and every number SHALL still be shown
