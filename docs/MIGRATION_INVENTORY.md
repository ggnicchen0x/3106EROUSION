# Compass migration: inventory and status

Written 2026-12-28. Covers what was checked in this pass and what it proves.
Nothing here is a claim of compiled or running functionality unless marked **verified**.

## 1. Workspace

| Path | Role | State |
|---|---|---|
| `compass old/` | Reference app (git, `main`) | Working tree: `AGENTS.md`, `README.en.md` deleted. Not modified. |
| `compass new/` | Migration target (git, `main` @ `bf1eac0`) | Uncommitted work in progress: 17 modified tracked files (908 insertions, 71 deletions; includes `App.swift`, `ContentView.swift`, `Info.plist`, `DesignSystem.swift`, `PackageRepositoryStore.swift`, `RepositoryMarketplaceView.swift`, `project.pbxproj`, and the four `Localizable.strings`), 8 new Compass Swift files, and 2 untracked docs. Not authored in this pass; left as found. |
| `backend/` | VPS FastAPI server (not a git repo) | Not modified in this pass. Contains a real `.env` and a live SQLite DB; neither was read or changed. |
| `ipa/` | `Compass-1.1.2-unsigned.ipa` | Not inspected. |

Toolchain on this machine: Windows 11, Python 3.13. **No Swift, Xcode or `xcodebuild`.** The Swift code has not been compiled anywhere in this pass. The CI workflow (`.github/workflows/build-unsigned-ipa.yml`) builds scheme `3106` on `macos-15` and runs `Tests/run_policy_tests.sh`.

## 2. Verification status

| Check | Status | Evidence |
|---|---|---|
| Backend v2 auth + patch delivery contract | **verified** (22/22) | `scratchpad/e2e_backend_test.py` against a scratch copy of `backend/` with a scratch SQLite DB. Real DB and `.env` not touched. |
| Client/server signature format (P-256, raw r‖s, canonical strings) | **verified** by the test above | Test signs exactly as `CompassDeviceIdentityService` does (`rawRepresentation`). |
| Login body keys and `V2-AUTH` canonical string match backend | verified by reading both sides | `CompassAuthService.swift` L224–236 vs `main.py` `V2LoginRequest` / `login_v2` |
| Validate body keys match backend | verified by reading both sides | `CompassAuthService.swift` L408–413 vs `ValidateRequest` |
| Localization keys identical across en / zh-Hans / vi / ko (2898 each) | **verified** | `Tests/check_strings_alignment.sh` key extraction, diffed directly |
| Version triple: Info.plist = pbxproj = update.json (3.2.14, build 43) | **verified** | grep of the three files |
| Compass Swift files in Xcode target (build file, file ref, group, Sources phase) | **verified** for all 8 files | Matrix check on `project.pbxproj`. Entries were added by an uncommitted pbxproj edit that appeared during this session; this pass did not make it. |
| Unresolved project-local type names in the 8 Compass Swift files | **none found** (heuristic) | Only SDK names (SwiftUI, Foundation, CryptoKit, Security) were unresolved. This is not a compiler check. |
| Swift compiles | **not verified** | No toolchain here. Needs the macOS CI job or a Mac. |
| Policy script `Tests/run_policy_tests.sh` | **not run** | Needs `PlistBuddy` and `rg`; the strings step also needs `python3`. |
| App runtime: login UI, Keychain, heartbeat, download progress | **not verified** | Requires a build and a device or simulator. |
| Real VPS (live server) | **not contacted** | No network calls to the production host. |

## 3. Backend contract (v2), as verified

Base URL: the server root. The app requires HTTPS (see §5, F5).

| Endpoint | Request keys | Response | Errors observed |
|---|---|---|---|
| `POST /api/v2/auth/challenge` | `device_hash` (16–128 chars), `client_version` | `nonce` (64 hex), `server_time`, `expires_in: 120` | 429 on rate limit |
| `POST /api/v2/auth/login` | `license_key`, `device_hash`, `nonce`, `device_public_key`, `device_signature`, `device_name`, `device_model`, `os_version`, `app_version` | `success`, `status`, `protocol`, `token` (JWT), `expires_at` (ISO or `LIFETIME`), `server_time` | 400 nonce replayed, expired, or bound to another device; 401 bad signature or unknown key; 409 license already bound to another device; 426 app too old; 429 spam lockout (10 min); 503 `PAUSED` |
| `POST /api/v2/auth/validate` | `token`, `device_hash`, `app_version`, `timestamp`, `signature` | `valid`, `status`, `server_time`, `expires_at`, `remaining_seconds`, `signature` | 401 invalid or revoked session; 403 `force_logout` for revoked, banned or expired license; 426; 503 `PAUSED` |
| `GET /api/v2/patches/catalog` | none | `status`, `features[]` (`id`, `name`, `files{ffmax,ffth}`), `safe_status` | Only entries whose files exist on disk are listed (10 of 21 in the test copy). |
| `POST /api/v2/patches/fetch` | `feature_name`, `token`, `device_hash`, `timestamp` (±90 s), `signature`, `app_version` | Binary `application/octet-stream` with `X-Patch-Filename`, `X-Patch-SHA256`, `X-Patch-Timestamp`, `X-Patch-Signature` | 400 stale timestamp; 401 invalid session; 403 device mismatch or revoked session; 404 unknown feature |

**Feature-name mapping (important for the client):** catalog `id` (e.g. `aimdrag`) is not a fetch key. Fetch keys are `<id>_<variant>` (e.g. `aimdrag_ffmax`), per `FEATURE_FILE_MAP`. `aimdrag_ffmax` verified; `aimdrag_ffth` uses the same map but was not tested separately.

**Client gap:** no Swift code calls `patches/catalog` or `patches/fetch`. `CompassAPIEndpoint` lists auth, status, version-check, releases and enroll only.

## 4. Feature inventory

### 4a. Old-only Swift files (in `compass old`, not in `compass new`)

| File | Lines | Role in old app | Status in new tree | Notes / limits |
|---|---|---|---|---|
| `ByteAuthService.swift` | 716 | License auth (v2 challenge/login/validate) | **Superseded** by `CompassAuthService.swift` | Old embeds an HMAC key (`hmacKey`). Do not port that. |
| `ByteLoginView.swift` | 257 | Login screen | **Superseded** by `CompassLoginView.swift` (wired through `CompassLicenseView`) | — |
| `ByteSplashView.swift` | 109 | Splash | **Superseded** by `CompassSplashView.swift` (wired in `App.swift`) | — |
| `CloudPatchService.swift` | 332 | Catalog + fetch of cloud patches | **Not migrated** | Embeds an HMAC key; base URL is plain `http://`. Replacement client needed (see §6). |
| `FFPatchCatalog.swift` | 211 | Local cheat catalog data | **Not migrated** | Likely superseded by backend catalog. Decision D2. |
| `FFCheatHubView.swift` | 624 | Cheat hub UI | **Not migrated** | Decision D2. |
| `FFAccountView.swift` | 739 | Account UI | **Not migrated** | Decision D2. |
| `CompassHomeView.swift` | 264 | Home dashboard | **Not referenced** in new tree | `FeatureHubView` and `RepositoryHomeView` cover home. Decision D2. |
| `CompassLockView.swift` | 284 | Lock screen | **Not migrated** | Decision D2. |
| `CompassSupportView.swift` | 205 | Support page | **Not referenced** | `CompassContactView.swift` exists in new tree. |
| `HeadingManager.swift` | 60 | Heading helper | **Not migrated** | Decision D2. |
| `Assets.xcassets/FFIcon`, `FFMaxIcon` imagesets | — | Icons | **Not in new asset catalog** | Old assets copied to `compass new` if needed. |

### 4b. New-tree feature groups (not in old)

Present in `compass new`, grouped by folder. **Compile status: not verified** for every group.

`Features/CardFX`, `CrossMediaFX`, `DiagFX`, `HomeLayoutFX`, `KeypadLockFX`, `PrefsFX`, `RingtoneFX`, `Shared`, `StatusBadgeIconFX`, `VaultFX`; plus `helpers/` (migration engine, backup, Gestalt, patch projects, sandbox, Wi-Fi share, and others) and `exploit/hotd0g`. The new tree has 256 Swift files against 167 in the old tree; the list of new-only files is in `compass new/ThreeOneOSSix`.

### 4c. Compass migration files (current state)

| File | Role | Status |
|---|---|---|
| `helpers/CompassAuthConfiguration.swift` | Endpoints, base-URL validation (HTTPS required outside localhost) | Present, in target. Not compiled. |
| `helpers/CompassAuthModels.swift` | Session, license status, errors | Present, in target. Not compiled. |
| `helpers/CompassAuthService.swift` (805 lines) | Login, validate, heartbeat, session restore, Keychain | Present, in target. Not compiled. Wired into `App.swift`, `ContentView`, `SettingsView`, `FeatureHubView`. |
| `helpers/CompassDeviceIdentityService.swift` | P-256 device key (Keychain), `publicKeyHex`, `sign` | Present, in target. Not compiled. |
| `helpers/CompassNetworkClient.swift` | JSON POST/GET wrapper | Present, in target. Not compiled. |
| `helpers/KeychainStore.swift` | Keychain access | Present, in target. Not compiled. |
| `views/CompassLicenseView.swift` | License screen, calls `authService.login` | Present, in target. Not compiled. |
| `views/CompassStatusBanner.swift` | Notices | Present, in target. Not compiled. |
| `views/CompassLoginView.swift`, `CompassSplashView.swift`, `CompassContactView.swift` | Login, splash, contact | Present, in target. Not compiled. |
| `helpers/PackageRepositoryStore.swift` | Marketplace store (repo.json sources, downloads, SHA-256 checks) | Present. Download phases, progress, cancel (with temp cleanup), retry, and SHA-256 + size verification for patch and IPA downloads are in the code (not compiled). Seeds AltGallery as the only source (see D1). Simulator-only sample data under `#if targetEnvironment(simulator)` plus `--simulate-repository`; not in device builds. This is the general repository marketplace. It is separate from the VPS v2 catalog client, which is not built. |

## 5. Findings

Test-confirmed findings are marked **(test)**. Code-reading findings are marked **(code)**. Secret values are deliberately not reproduced here.

- **F1 — v2 patch fetch ignores the HMAC signature (test).** For `/api/v2/` the HMAC check is skipped on failure; an invalid signature still returns 200. Session token and device binding are the only checks. Fix: verify the device P-256 signature against the enrolled `Device.public_key`.
- **F2 — v2 validate does not verify the device signature (test).** A valid session with signature `00` still returns `valid: true`. The app signs every heartbeat, but the server ignores it. Same fix as F1.
- **F3 — hard-coded secrets and credentials in `backend/config.py` (code).** The file contains default values for `SECRET_KEY`, `HMAC_SECRET`, `ADMIN_API_KEY`, and admin username and password hashes, and a code comment names the admin password. `ALLOW_LEGACY_ADMIN_API_KEY` defaults to `true`. Rotate every value, move them to the environment, and disable the legacy key. Anything that has been in source control or shipped should be treated as exposed.
- **F4 — the HMAC key is already public (code).** The old app embeds the HMAC key in two places (`CloudPatchService`, `ByteAuthService`), obfuscated only by a fixed XOR byte. That is not secret storage, so any HMAC-based check on v1 protects nothing. Rotating `HMAC_SECRET` is only useful after F1 and F2 are fixed.
- **F5 — the live server is plain HTTP (code).** The old client base URL is `http://` on a raw host and port. The new client refuses HTTP outside localhost or an explicit opt-in. The server needs an HTTPS front (reverse proxy or domain) before the new app can log in.
- **F6 — `COMPASS_API_BASE_URL` in `Info.plist` is empty (code).** The app reports "not configured" until the HTTPS base URL is set. This is intentional, not a placeholder.
- **F7 — version gate depends on the DB (code).** `SystemConfig.app_version` defaults to `1.1.6` in the model and the validate fallback is `1.1.2`. The stored value controls the 426 gate. Clients at 3.2.14 pass with the default.
- **F8 — deep link injects a session with no server check (code).** `CompassAuthService.handleActivationURL` accepts `compass://activate?key=…&udid=…&token=…`, stores the token and overwrites the enrolled device UDID, and sets status to active without calling the server. Any app that can open the scheme can plant a session. Fix: validate the token with `/api/v2/auth/validate` before persisting, or drop the link path.
- **F9 — legacy session comes back after logout (code).** `migrateLegacySessionIfNeeded` copies the old `CompassAuth` Keychain items whenever the new token is absent, and never deletes them. `logout` does not clear them, so the next launch restores the old session. Fix: delete legacy items after migration, add a one-time flag, and clear legacy items on logout.
- **F10 — backend startup wipes release data (code).** `main.py` `init_db()` (run from `lifespan` on every start) runs `DELETE FROM package_releases` and `DELETE FROM user_release_acknowledgments` with no guard. Every restart erases release rows and acknowledgments. Confirm whether this is intentional before any change.
- **F11 — device key is software-only (code).** The P-256 device key is stored as raw bytes in the Keychain, not in the Secure Enclave. `KeychainStore.writeData` deletes then adds, so a failed add loses the item. Decide whether to move to the Secure Enclave (decision needed).

## 6. Decisions needed

- **D1 — marketplace source.** `PackageRepositoryStore` seeds the AltGallery source under a comment that calls it an operator-set single-source policy. Wiring the Compass VPS catalog in would change that policy. Options: (a) replace AltGallery with the VPS catalog, (b) add the VPS catalog as a second source, or (c) keep it separate.
- **D2 — old-only screens.** `FFCheatHubView`, `FFAccountView`, `CompassLockView`, `CompassHomeView`, `FFPatchCatalog`, `HeadingManager`: migrate, replace, or drop.
- **D3 — backend fixes F1 and F2.** Needs approval before any backend change. The change is to verify the device signature in both endpoints.
- **D4 — HTTPS base URL.** Needed before the app can log in against the VPS (F5).
- **D5 — secret rotation (F3, F4).** This is a user action on the server, not something I can do from here.

## 7. Not done in this pass

- Swift compile, Xcode build, and the CI policy script (no toolchain here).
- App runtime checks: login, session restore, heartbeat, Keychain, splash, navigation.
- A v2 catalog and fetch client in Swift for the VPS (`/api/v2/patches/catalog`, `/api/v2/patches/fetch`), with progress, SHA-256 verification against `X-Patch-SHA256`, and temp-file cleanup. The general repository marketplace already has these behaviours (section 4), but it is not the VPS client.
- `.3106` import and management in the app.
- Testing of `/api/v2/releases/*`, `/api/v2/auth/version-check`, enrollment, and the admin/seller panels.
- Moving the scratch e2e harness into the repo (it currently lives in the session scratchpad and uses scratch paths).
