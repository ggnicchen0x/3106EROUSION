# 3106 Compass fork — iOS 27.3.0 port

Status at end of Windows session (2026-12-28).

## What was asked

Make the private 3106 fork (branded "Compass" / Byte license auth / FF cheat
hub views) compatible with iOS 27.3.0 (public build `24C69`), using the
upstream 3106 v3.2.13 release as the technical reference.

## Approach taken (option 2)

Upstream `3106-3106` (v3.2.13, already 27.3.0-compatible with `hotd0g`
backend) was used as the base. The fork-specific files were grafted on top.

- Base copied: `C:\Users\admin\Desktop\NEW IOS PRJ\3106-3106` →
  `C:\Users\admin\Desktop\NEW IOS PRJ\3106-merged`
- 11 fork source files + 2 asset sets copied from `3106-main` into the base.
- `App.swift`, `ContentView.swift`, `SettingsView.swift`,
  `helpers/AppTabNavigationState.swift`,
  `helpers/MobileGestaltService.swift`,
  `views/DesignSystem.swift`, `Info.plist`, and `project.pbxproj` were merged
  by hand.

Nothing was built or run — this machine is Windows with no Xcode.

## Files added to merged tree

Copied as-is from `3106-main/ThreeOneOSSix/`:

| Path                                   | Role                                 |
|----------------------------------------|--------------------------------------|
| `helpers/ByteAuthService.swift`        | License key auth, heartbeat, URL activation |
| `helpers/CloudPatchService.swift`      | Server-fetched patch catalog + download |
| `helpers/FFPatchCatalog.swift`         | FF variants (`.ffth` / `.ffmax`) + catalog entries |
| `helpers/HeadingManager.swift`         | CoreLocation CL heading for CompassLockView |
| `views/ByteLoginView.swift`            | License-key entry screen |
| `views/ByteSplashView.swift`           | Post-unlock splash transition |
| `views/CompassHomeView.swift`          | Home-tab landing page |
| `views/CompassLockView.swift`          | Compass unlock gate (heading-based) |
| `views/CompassSupportView.swift`       | Degraded-mode support screen |
| `views/FFAccountView.swift`            | License / profile account view |
| `views/FFCheatHubView.swift`           | Per-variant cheat catalog UI |
| `Assets.xcassets/FFIcon.imageset/`     | FFth variant icon |
| `Assets.xcassets/FFMaxIcon.imageset/`  | FFmax variant icon |

Each Swift file is registered in `project.pbxproj` (Sources build phase +
views/helpers groups). The patch script is at
`%TEMP%\claude\s\600136039537\scratchpad\patch_pbxproj.py` with a backup of
the original pbxproj in the same folder.

## Files modified in merged tree

### `ThreeOneOSSix/App.swift`
- Base: upstream 3.2.13.
- Re-added: `CompassLockView` gate + `ByteSplashView` transition + Byte
  session lifecycle (onAppear / onChange scenePhase, logout on expiry,
  heartbeat stop in background) + `compass://activate` URL handler.
- Kept upstream: `MobileGestaltService.registerSafetyIntegrations()`,
  `BackupCenter.shared.recoverPendingJournals()`,
  `AppUpdateChecker.checkWithOutcome` + Gitee update alert,
  `DisplayAttributionSheet`, `TempSpaceRegistry.purgeExpired()`.
- Launch log line reads `app: Compass <ver> (<build>) launching …` (fork
  branding) instead of upstream's `3106`.
- `displayIdentityAttribution(... enabled: !showOnboarding && !compassLocked
  && !showSplash)` so the attribution does not try to anchor on the lock /
  splash scenes.

### `ThreeOneOSSix/ContentView.swift`
- Base: fork's structure (Home / Cheats / Cleaner / Account tab shape,
  Byte login state, maintenance / forced-update notifications).
- Re-added from upstream: `UnlockBanner` overlay + `UnlockView` sheet,
  `ScanCoordinator` + `ScanRunningBanner`, `ScanProgressSheet`,
  `patchStorePresentation` + `repositoryStorePresentation`, AppGroup alert.
- Sections now map:
  - `.home` → `CompassHomeView`
  - `.cheats` → `FFCheatHubView`
  - `.account` → `FFAccountView`
  - `.support` → `CompassSupportView` (only shown in maintenance / forced-
    update state)
  - `.new` / `.sources` / `.installed` / `.files` / `.search` / `.cleaner`
    / `.backup` / `.wallpapers` → upstream views
- Simulator argument prefix retained for `--simulate-cheats-tab`,
  `--simulate-account-tab`, `--simulate-cleaner-tab`, and the usual
  upstream flags.

### `ThreeOneOSSix/views/SettingsView.swift`
- Base: upstream 3.2.13 (Gitee updater, experimental toggle, support matrix,
  sandbox diag, wallpaper reset, GitHub link row).
- Re-added: `compass.unlock_degree` picker (0°–350° in 10° steps, with
  cardinal names), Compass logo + branding, logout row when
  `ByteAuthService.shared.isLoggedIn` is true.
- Logout button posts `.byteDidLogout` and dismisses the sheet.

### `ThreeOneOSSix/helpers/AppTabNavigationState.swift`
- Added three `AppSection` cases: `.cheats`, `.account`, `.support`.
- Added `titleKey` entries (`tab.cheats`, `tab.account`, `tab.support`) and
  SF Symbol glyphs (`flame.fill`, `person.crop.circle.fill`, `lifepreserver`).
- Extended `FeatureVisibility` with `isLoggedIn`, `isMaintenanceActive`,
  `isUpdateRequired`. `visibleSections` now returns:
  - `[.home, .support]` under maintenance or forced update
  - `[.home, .cheats, .account]` when logged out
  - `[.home, .cheats, .cleaner, .account]` when logged in

### `ThreeOneOSSix/helpers/MobileGestaltService.swift`
- Re-added `readUDID()` + its `udidKey` constant. Returns the
  `LBJfwOEzExRxzlAnSuI7eg` CacheExtra slot as `String?`. Called by
  `ByteAuthService.deviceIdentifier()` and `FFAccountView` for display.

### `ThreeOneOSSix/views/DesignSystem.swift`
- Replaced upstream's orange accent with the fork's red
  `Color(red: 230/255, green: 57/255, blue: 70/255)` so the Compass visual
  identity stays intact.
- Added `AppTheme.statusGreen`, `.cardFill`, `.cardGradientOpacity`,
  `.cardBorderOpacity`; `pageBackground` is now `Color.black` (fork).
- Added `AppCardBackground` ViewModifier + `.appCardBackground()` extension.
- Added `AccentBarCard` component.
- Appended `CompassDirection.cardinalName(for:)` at end of file.

### `ThreeOneOSSix/Info.plist`
- Added `compass://` URL scheme (`CFBundleURLName
  com.qingtang.3106.compass-activate`) alongside the existing
  `threeoneossix` / `threeoneosfive` entry.
- Added `NSLocationWhenInUseUsageDescription` (CoreLocation heading is used
  by `CompassLockView` only).

### Localization
Only the three tab labels are seeded in all four `.strings` files
(`en.lproj`, `zh-Hans.lproj`, `vi.lproj`, `ko.lproj`):

- `tab.cheats` → Cheats / 作弊 / Cheat / 치트
- `tab.account` → Account / 账户 / Tài khoản / 계정
- `tab.support` → Support / 支持 / Hỗ trợ / 지원

All other fork-specific keys referenced by `FFCheatHubView` / `FFAccountView`
/ `ByteLoginView` (`cheats.*`, `account.*`, `common.*`) are **not** copied
over. The upstream `Localization.swift` falls back to the key string if a
key is missing, so UI will render keys verbatim (e.g. `account.welcome`)
until the strings are populated.

## Status (per project CLAUDE.md status_report rules)

1. **Files written or changed.** See "Files added" and "Files modified"
   above. `project.pbxproj` was rewritten by `patch_pbxproj.py`; braces
   balanced (632/632), one Begin/End marker per section.
2. **Build.** NOT BUILT — this machine is Windows with no Xcode, no
   `xcodebuild`. No build or policy-test run was performed.
3. **Isolated checks run.** None. Fork helpers were static-scanned for
   references to `AppInfo.*`, `MobileGestaltService.*`, `SandboxAccess.*`;
   all referenced symbols exist in the merged tree. The 4 fork helpers
   (`ByteAuthService`, `CloudPatchService`, `FFPatchCatalog`,
   `HeadingManager`) depend only on `Foundation`, `FileManager`,
   `CoreLocation`, `URLSession`, and `MobileGestaltService.readUDID()`
   (which was re-added).
4. **Behavior on device.** NOT VERIFIED on any iOS version.

## What still needs doing on the Mac

In priority order:

### 1. Build the project

```
cd "<merged-path>"
xcodebuild -project ThreeOneOSSix.xcodeproj -scheme 3106 \
    -configuration Debug -sdk iphoneos -destination 'generic/platform=iOS' \
    CODE_SIGN_IDENTITY="" CODE_SIGNING_REQUIRED=NO build
```

Expect compile errors to land first on:

- **Localization misses** — any `.text("foo.bar")` where the key isn't in
  `.strings`. These are visual, not compile errors; they render the raw key.
- **Upstream helpers whose signatures changed between 3.2.8 and 3.2.13** in
  methods the fork views call. The static pass found none, but `AppInfo` is
  accessed in six places and the Swift compiler will catch any remaining
  drift immediately.
- **SF Symbol names.** `tab.support` uses `lifepreserver`; `tab.cheats` uses
  `flame.fill`. Both valid in the iOS 16+ symbol set.

### 2. Populate the FF/Compass localization keys

Grep the four fork views for `language.text("<key>")` and copy the entries
from the old `3106-main/ThreeOneOSSix/*/Localizable.strings`:

```
rg -o 'language\.text\(\s*"([^"]+)"' -r '$1' \
    ThreeOneOSSix/views/FF*.swift \
    ThreeOneOSSix/views/Compass*.swift \
    ThreeOneOSSix/views/Byte*.swift | sort -u
```

Copy the corresponding `"key" = "value";` lines from the four old lproj
files into the four merged lproj files. The upstream policy test counts
keys per locale and asserts equality across the four, so add each key to
all four locales or disable that specific assertion.

### 3. Run the policy test suite

```
bash Tests/run_policy_tests.sh
```

Known failure: localization key count drift (step 2 fixes the structural
part; the per-count assertion will need the fork keys added). The sandbox
static guards and 20,802 policy-and-logic assertions should all still pass —
they were untouched.

### 4. Device matrix

Primary target: iOS 27.3.0 (`24C69`) — exercised by upstream v3.2.13.
Regression check: iOS 18.7.12, 26.7.3, and 27.3 beta 1 (`24C5037i`) as the
CLAUDE.md pasted spec required. Compass unlock (heading-based lock screen)
and Byte login are fork-only paths that have never run on 27.3 on any
machine — budget real-device time for them.

## Risks and open questions

- **Nothing was built.** All of the above is source-level work only.
  Expect at least one compile iteration on the Mac.
- **`AppTheme.accent` changed from upstream orange to fork red.** Any
  upstream view not yet audited that expects the orange shade will still
  compile (same symbol, different value) but look off.
- **`AppSection` raw-value ordering.** `.cheats` / `.account` / `.support`
  were appended, so their raw values are 9/10/11. Any persisted tab
  selection from a previous install that stored a raw value ≥9 is now valid.
  `TabBarSelection.defaultRaw = "0,4,5,6,8"` was not changed; it still maps
  to home/files/search/cleaner/backup. `FeatureVisibility.visibleSections`
  is now hand-authored and ignores `defaultRaw`, so this is cosmetic.
- **`project.pbxproj` was hand-patched**, not generated by Xcode. A
  structural issue the brace-count check doesn't see would show up as
  "cannot open project" when first opened in Xcode. The backup at
  `%TEMP%\claude\s\600136039537\scratchpad\pbxproj.bak` can be restored.
- **Cloud catalog backend.** `CloudPatchService` points at whatever server
  the fork originally used. Nothing was changed there; it will behave
  exactly as it did in `3106-main`. If that endpoint is offline the fork
  views degrade gracefully (`isSafe` becomes false, catalog shows empty).

## Reverting

If this port needs to be thrown away, `C:\Users\admin\Desktop\NEW IOS PRJ\
3106-main` is untouched. `3106-3106` upstream copy is also untouched.
Everything grafted lives only in `3106-merged`.
