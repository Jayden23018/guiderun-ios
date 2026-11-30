## Purpose

规定盲人常用出发地点如何以后端为准、本机作离线缓存：首次迁移、离线显示、写操作失败的告知，以及数量上限。

## ADDED Requirements

### Requirement: The backend list is the source of truth once migrated

For a signed-in blind runner, the app SHALL load the favorite start places from the backend when the home page appears and SHALL keep a local copy. After the account has been migrated on this device, the displayed list SHALL equal the backend list; places deleted on another device SHALL disappear here too. Backend entries without a name or without coordinates SHALL NOT be shown, because they cannot be used as a start place without resolving a place name again.

#### Scenario: Backend list replaces the local copy
- **WHEN** the account has been migrated and the backend returns its list
- **THEN** the favorites list SHALL show exactly the backend entries that have a name and coordinates, newest first

#### Scenario: Offline or failed load
- **WHEN** loading the backend list fails for any reason
- **THEN** the app SHALL keep showing the local copy and SHALL NOT announce the failure

### Requirement: Local favorites are migrated once per account

The first time a signed-in blind runner's list is loaded on a device, every local favorite that is not already on the backend SHALL be uploaded. A local favorite and a backend entry at the same coordinates (rounded to five decimal places) SHALL count as the same place, whatever their names. A favorite whose upload fails SHALL stay in the local list and SHALL be uploaded again on the next load. When every local favorite is on the backend, the device SHALL record that this account has been migrated.

#### Scenario: Local place already on the backend
- **WHEN** a local favorite has the same coordinates as a backend entry
- **THEN** it SHALL NOT be uploaded again, and only one entry SHALL be shown

#### Scenario: Upload fails
- **WHEN** uploading a local favorite fails
- **THEN** that favorite SHALL still be shown, the account SHALL NOT be marked as migrated, and the next load SHALL try again

### Requirement: Writes go to the backend first and failures are seen and heard

Adding or deleting a favorite SHALL first succeed on the backend; only then SHALL the local copy change. When the write fails, the list SHALL stay unchanged, the reason SHALL be spoken, and the same reason SHALL be shown on screen. Deleting a place that the backend no longer has SHALL count as deleted.

#### Scenario: Add fails offline
- **WHEN** the runner saves a place and the request fails
- **THEN** the place SHALL NOT appear in the list, and the app SHALL speak and show that it was not saved and why

#### Scenario: Delete of a place already gone
- **WHEN** the runner deletes a place and the backend answers that it does not exist
- **THEN** the place SHALL be removed from the list as a normal deletion

### Requirement: A full list asks the runner to delete one first

The app SHALL NOT silently remove an existing favorite to make room. When the local list already has ten places, or the backend rejects the save with `FAVORITE_ADDRESS_LIMIT_EXCEEDED`, the app SHALL speak and show that the list is full and that one place must be deleted first, and SHALL NOT use a generic "save failed" message.

#### Scenario: Local limit reached
- **WHEN** the list has ten places and the runner saves another one
- **THEN** no request SHALL be sent, no place SHALL be removed, and the app SHALL say the list is full and to delete one first

#### Scenario: Backend limit reached
- **WHEN** the backend answers 400 `FAVORITE_ADDRESS_LIMIT_EXCEEDED`
- **THEN** the app SHALL say the list is full and to delete one first

### Requirement: The default start place stays on the device

Which favorite is the default start place SHALL be stored only on the device. When the default place is no longer in the list, the default SHALL fall back to the current location.

#### Scenario: Default place deleted on another device
- **WHEN** the backend list no longer contains the default place
- **THEN** the default start place SHALL be the current location

### Requirement: Favorites never cross from one account to another

The local copy SHALL belong to one account. When a different account connects on the same device, the local copy SHALL be discarded before anything is loaded or uploaded. A request that returns after the runner has signed out, after another account has signed in, or after its task was cancelled SHALL NOT change the local copy. A migration upload SHALL stop before the next request when the signed-in account has changed.

#### Scenario: Sign-out while a save is in flight
- **WHEN** the runner signs out while a save request is still in flight
- **THEN** the returned result SHALL be discarded and nothing SHALL be written back to the device

#### Scenario: Sign-out during migration
- **WHEN** the runner signs out while local favorites are being uploaded
- **THEN** no further upload SHALL be sent and nothing SHALL be written back to the device

#### Scenario: Another account's copy is left on the device
- **WHEN** an account connects and the local copy belongs to a different account
- **THEN** the local copy SHALL be discarded and none of its places SHALL be uploaded
