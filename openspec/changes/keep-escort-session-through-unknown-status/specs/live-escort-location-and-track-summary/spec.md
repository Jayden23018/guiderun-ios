## ADDED Requirements

### Requirement: Unrecognised order status keeps the last known escort decision within a bound
When the backend sends an order status the client does not recognise, the iOS app SHALL decide whether the live escort session runs from the last recognised status of the same order. It SHALL keep a session that was already eligible running, SHALL NOT start a session that was not eligible, and SHALL stop the kept session at a time bound. The app SHALL NOT compare `plannedEnd` with local time while the status is recognised.

#### Scenario: Unrecognised status arrives during an eligible session
- **WHEN** the order was `DRIVER_EN_ROUTE`, `DRIVER_ARRIVED`, or `IN_PROGRESS` and the next status is unrecognised
- **THEN** location reporting, peer-location intake, and separation alerts SHALL continue
- **AND** the session SHALL behave as in the last recognised status, including enhanced run location, step recording, and the lock-screen card when that status was `IN_PROGRESS`
- **AND** no user-visible or spoken notice SHALL be produced for the unrecognised status

#### Scenario: Unrecognised status arrives without an eligible session
- **WHEN** the first status the app sees for an order is unrecognised, or the last recognised status was not eligible
- **THEN** the app SHALL NOT start location capture or reporting for that order

#### Scenario: Unrecognised status lasts past the bound
- **WHEN** the order stays unrecognised until one hour after its `plannedEnd`, or for 360 minutes since the first unrecognised status when `plannedEnd` is missing, whichever comes first
- **THEN** the session SHALL stop and its location capture SHALL be released
- **AND** repeated unrecognised updates SHALL NOT extend the bound

#### Scenario: Unrecognised status is followed by an ending status
- **WHEN** a kept session receives `COMPLETED`, `CANCELLED`, `REMATCHING`, or `NO_VOLUNTEER`, or the owned order changes, or the authenticated session ends
- **THEN** the session SHALL stop as it does for any recognised ending

#### Scenario: Unrecognised status is recorded for drift detection
- **WHEN** an unrecognised status reaches the escort session
- **THEN** the app SHALL record a diagnostic event that states whether the session was kept or not started
- **AND** the event SHALL NOT contain coordinates, phone numbers, or other personal data
