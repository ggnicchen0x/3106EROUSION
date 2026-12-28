# Compass final security and build audit

Date: 2026-12-28. Scope: uncommitted working tree in `compass new` (branch `main` @ `bf1eac0`), plus read-only review of `backend/`.
Status: **not compiled, not built, not run on a device.** No commits, no pushes, no code changed in this pass.
Secret values are never reproduced in this file.

## 1. Working tree

- 17 modified tracked files (908 insertions, 71 deletions).
- 8 untracked Compass Swift files, 2 untracked docs (`COMPASS_MIGRATION_MATRIX.md` from another session; `MIGRATION_INVENTORY.md`, edited in this pass).
- `project.pbxproj` change is purely additive: +32 lines, 0 removed.
- Nothing was overwritten. The other session's matrix file was not edited.

## 2. Verified results

| Check | Result | Evidence |
|---|---|---|
| Swift syntax, all 256 `.swift` files (tree-sitter-swift) | 0 parse errors | `scratchpad/swift_parse_check.py`. Sanity check: a deliberately broken file is flagged. This is a parser, not a compiler. |
| Missing-import heuristic, 19 changed or new Swift files | 4 flagged (UIKit symbols, SwiftUI-only import) | `CompassContactView`, `DesignSystem`, `RepositoryHomeView`, `CompassStatusBanner`. HEAD has the same pattern in about 10 files. Low risk; add explicit `import UIKit` to the new files. |
| Localization keys used by changed or new Swift | 188 keys, all present in en, zh-Hans, vi, ko | `scratchpad/keys_audit.py` |
| `Tests/check_strings_alignment.sh` | PASS (2898 keys per language) | Run with a `python3` shim to Python 3.13 |
| `Tests/run_sandbox_static_tests.sh` | PASS | Run with the same shim |
| pbxproj structure | Braces balanced, 341 object IDs, no duplicate definitions | `scratchpad/pbx_check.py` |
| pbxproj membership, 8 Compass files | fileRef, buildFile, group, and Sources-phase entry all present | Sources phase `3105A700` belongs to target `3106`. The 8 entries use bare IDs with no `/* */` comment, which is valid. Open in Xcode once to normalise. |
| Version triple | 3.2.14 / build 43 in Info.plist, pbxproj, and update.json | From turn 2 |
| Backend auth and patch harness (scratch copy) | 22/22 PASS, run twice | `scratchpad/e2e_backend_test.py`, `run7.log` |
| Backend reseller suite (scratch DB copy) | 13 pass, 1 fail | See section 4, item B1 |
| Live backend DB | Not modified | `auth_gateway.db` mtime 2026-12-27 09:04, before this pass |

## 3. Not run here (needs macOS, Xcode, or a device)

- `Tests/run_policy_tests.sh`: needs PlistBuddy, `rg`, and `swiftc`. Not run.
- `xcodebuild` (build, `-list`), `swiftc` on the Swift tests, and the GitHub Actions workflow itself.
- Any on-device or simulator runtime check: login, session restore, heartbeat, Keychain, splash, navigation, download progress and cancel.
- Compile-level checks of concurrency and API availability. Grep-level scan found no iOS 17+ APIs; not exhaustive.

## 4. Findings

### Backend

- **B1 — reseller suite fails on a fresh DB (test fixture, not production).** `test_admin_to_seller_version_synchronization` fails with `no such column: system_config.safe_status`. The fixture calls `database.models.init_db()`, which does not add `safe_status`. The column is added only by `main.py` `init_db()` (line 366), which runs from `lifespan`. `TestClient(main.app)` without `with` skips lifespan. The live DB already has the column, so production is unaffected. Fix: run the app lifespan in the fixture, or call `main.init_db()`. Test file not modified.
- **B2 — startup wipes release data (code, high).** `main.py:447–448` runs `DELETE FROM package_releases` and `DELETE FROM user_release_acknowledgments` on every start, with no guard. Confirm intent before any change.
- **B3 — v2 patch fetch ignores HMAC (test).** `/api/v2/patches/fetch` returns 200 with an invalid signature. Fix: verify the device P-256 signature (D3, needs approval).
- **B4 — v2 validate ignores device signature (test).** Signature `00` returns `valid: true`. Same fix.
- **B5 — hard-coded secrets and credential hashes in `backend/config.py` defaults (code).** Values are not reproduced here. See section 5.
- **B6 — `ALLOW_LEGACY_ADMIN_API_KEY` defaults to true (code).** Disable in production.
- **B7 — `SystemConfig.app_version` default `1.1.6` controls the 426 gate (code).** The validate fallback is `1.1.2`. Confirm the stored value.

### Client (Swift)

- **C1 — deep link injects a session (code, high).** `CompassAuthService.handleActivationURL` (around line 695) accepts `compass://activate?key&udid&token`. It saves the token, overwrites the enrolled UDID, and sets the status to active with no server check. Any app that can open the scheme can plant a session. The matrix's "UDID only from authorized compass://activate link" is not an authorization check. Fix: validate the token with the server before persisting, or remove the link path.
- **C2 — legacy session resurrects after logout (code, high).** `migrateLegacySessionIfNeeded` copies old `CompassAuth` Keychain items whenever the new token is absent and never deletes them. `logout()` leaves them, so the next launch restores the old session. Fix: delete legacy items after migration, add a one-time flag, and clear legacy items on logout.
- **C3 — `deinit` touches a main-actor property (code, medium).** `CompassAuthService` is `@MainActor`, and its `deinit` cancels `heartbeatTask`. Likely a concurrency warning in Swift 5 mode, possibly an error on newer compilers. Fix: remove the `deinit`, since the type is a singleton.
- **C4 — continuation race in `downloadFile` (code, medium, unverified).** `withCheckedThrowingContinuation` is created inside `withTaskCancellationHandler`, and `task.resume()` runs after the handler is installed. If cancel fires before resume, the continuation may never resume. Needs a device test. Also give the continuation an explicit type, `CheckedContinuation<(URL, URLResponse), Error>`, to avoid fragile inference.
- **C5 — device key is software-only (code, decision).** The P-256 key is raw bytes in the Keychain, not in the Secure Enclave. `KeychainStore.writeData` deletes then adds, so a failed add loses the item. Fix: write with add-then-update, or update first.
- **C6 — enrolled UDID is not validated (code, low).** `saveEnrolledHardwareUDID` uppercases without format checks.
- **C7 — "allow insecure HTTP" toggle in release UI (code, medium).** `CompassServerConfigSheet` (`CompassLicenseView.swift:340`) exposes an opt-in for plain HTTP to all users. Gate it behind `#if DEBUG`.
- **C8 — server-supplied URLs opened without scheme check (code, low).** `CompassStatusBanner` and `ContentView` call `UIApplication.shared.open` on `download_url` and `action_url` from the server. Accept only `https`.
- **C9 — `if let udid, !udid.isEmpty` (Swift 5.7+).** Fine on Xcode 16 in CI; noted only.

### Workflow (`.github/workflows/build-unsigned-ipa.yml`)

- **W1 — sentinel step may fail intermittently (code, medium, unverified).** `grep -rhoE … | head -1` under GitHub's default `bash -eo pipefail` can return SIGPIPE (141), which fails the step. The sentinel is also the first matching literal in file order, so it is a weak gate, not a proof of build provenance.
- **W2 — `permissions: contents: write`** is broader than the job needs. Nit.
- **W3 — CI runs no Swift unit tests**, only the policy script, which needs macOS tools. Expected, but state it.
- Referenced files all exist: `Tests/run_policy_tests.sh`, `Tests/check_strings_alignment.sh`, `Tests/run_sandbox_static_tests.sh`, `ThreeOneOSSix.xcodeproj`, and the entitlements file. The scheme `3106` is not in `xcshareddata/xcschemes`, so it must be autocreated or come from the user scheme. Verify with `xcodebuild -list` on macOS.

## 5. Hard-coded secrets and credential rotation checklist

No values are recorded in this file.

- **New Swift code (the 8 new files, plus the changed ones):** no hard-coded secrets or credentials found by pattern scan. The matrix claim holds for these files.
- **Old app (`compass old`):** the HMAC key is embedded in `CloudPatchService` and `ByteAuthService`, XOR-masked with a fixed byte. Treat it as public, since it ships in every IPA.
- **Backend `config.py` defaults:** `SECRET_KEY`, `HMAC_SECRET`, `ADMIN_API_KEY`, admin username and password hashes. A comment names the admin password. Treat all of these as exposed if the file was ever shared or committed. `backend/` is not a git repo, so history cannot be checked here.
- **Backend `.env`:** not read.

Checklist (user actions on the server):

1. Generate new values for `SECRET_KEY`, `HMAC_SECRET`, `ADMIN_API_KEY`, the admin password, and the admin password and username hashes. Store them in the server environment or `.env` only.
2. Remove the hard-coded defaults from `config.py`. Make the app refuse to start if a required secret is missing.
3. Set `ALLOW_LEGACY_ADMIN_API_KEY` to false, then retest the admin panel.
4. Rotate and re-check anything else in `.env`.
5. Restart the backend. Invalidate existing JWTs and sessions. Revoke and re-issue license tokens if they were signed with the old `SECRET_KEY`.
6. Change the admin password in the comment-named account. Remove the comment from `config.py`.
7. Rotate `HMAC_SECRET` only after B3 and B4 are fixed, since the HMAC key is already public in the old app.
8. Check the server access logs for admin-key use from unknown IPs.

## 6. HTTPS review (no transport weakening)

- `Info.plist` has no `NSAppTransportSecurity` key. ATS stays at iOS defaults: HTTPS, TLS 1.2 or later.
- `NSAllowsArbitraryLoads` appears nowhere in the project.
- `COMPASS_API_BASE_URL` is empty, so the app reports "not configured". This is intentional.
- `CompassAuthConfiguration.validateBaseURL` requires HTTPS unless the host is localhost, 127.0.0.1, or `::1`, or the user opts in (see C7).
- Server: the live server is plain HTTP. It needs an HTTPS front (reverse proxy or domain) before login works. Set `COMPASS_API_BASE_URL` to the `https://` origin. Do not add ATS exceptions.

## 7. Build readiness

**Not ready to claim a successful build.** Verified: syntax parses, keys present, project structure valid, both shell tests that run here pass. Not verified: compilation, linking, concurrency diagnostics, signing, CI run, runtime.

Blocking before a build can be claimed:

- A macOS run of `xcodebuild -list` and `xcodebuild build` (scheme `3106`, Release, iphoneos, unsigned).
- A macOS run of `Tests/run_policy_tests.sh` with PlistBuddy and `rg` available.
- Fix or confirm C3 and C4 with the compiler.

## 8. Marketplace consistency (inventory vs matrix)

- Matrix and inventory now agree: the general repository marketplace has download progress, cancel (with temp cleanup), retry, and SHA-256 plus size checks for patch and IPA. The code supports this.
- The inventory previously listed these under not-done, which was wrong for the general marketplace. Corrected. Its not-done item now refers only to the VPS v2 catalog and fetch client, which is still not built.
- Matrix claims to qualify: "Static QA passed" should say "tree-sitter parse only". The "UDID only from authorized link" claim is contradicted by C1.

## 9. Proposed fixes (superseded: applied in the remediation pass, see section 11)

In priority order:

1. C1 deep-link session injection.
2. C2 legacy session resurrection.
3. B3 and B4 backend signature verification (D3).
4. B2 startup DELETE, after the intent is confirmed.
5. C3 `deinit`, C4 continuation type and race.
6. C7 gate the HTTP toggle to `#if DEBUG`; C8 restrict to https.
7. W1 sentinel step.
8. B1 test fixture lifespan.
9. Explicit `import UIKit` in the four flagged files.

## 10. Open decisions

- D1 marketplace source (replace AltGallery, add alongside, or keep separate). Unanswered.
- D2 old-only screens.
- D3 approval for backend signature fixes.
- D4 HTTPS base URL.
- D5 secret rotation (user action, section 5).
- New: F10/B2 intent, and whether to move the device key to the Secure Enclave (C5).

## 11. Git state

Nothing committed, nothing pushed. Final diff is available for review on request. The backend was not modified; all backend tests ran on scratch copies with a scratch database.

## 11. Remediation pass (2026-12-28, second pass)

Approved by the owner. Source changes only. Nothing committed, pushed, or deployed. Live backend data was not touched: all backend runs used scratch copies and scratch SQLite files.

Status legend: **FIXED** = source changed and the change was checked as far as this machine allows. **FAILED** = attempted and did not verify. **UNVERIFIED** = source changed, but the check needs macOS, Xcode, or a device.

| ID | Issue | Status | Change | Evidence / residual risk |
|---|---|---|---|---|
| C1 | Deep-link session injection | FIXED (code), UNVERIFIED (runtime) | `handleActivationURL` no longer stores anything synchronously. `completeActivation` calls `/api/v2/auth/validate` with the link's token and UDID. Only a server `valid: true` persists the session and the UDID. | Residual: a valid token for any license still works if planted. The link's key is not cross-checked against the token's license claim, because validate does not return it. Consider an in-app confirmation. |
| C2 | Legacy session returns after logout | FIXED (code), UNVERIFIED (runtime) | Legacy items are deleted after one-time migration (flag `compass.auth.legacy_migrated_v1`). `logout` also clears them. | Residual: users who logged out on the pre-fix build still have legacy items, so they are restored once on upgrade and must log out again. |
| B2 | Startup deletes release data | FIXED, VERIFIED | Removed the unguarded `DELETE FROM package_releases` and `DELETE FROM user_release_acknowledgments` from `main.py` `init_db()`. | `regress_startup.py`: original code, rows 1→0 on restart (FAIL). Patched code, rows 1→1 (PASS). |
| B1 | Reseller test fixture and migration | FIXED, VERIFIED | Fixture now runs `main.init_db()` too. Suite refuses to run unless `DATABASE_URL` is set to a name containing `test`. | Isolated DB: 14/14 passed (was 13/14). Guard refuses with no env var and with a production-style name. |
| C3 | Actor isolation (`deinit` on `@MainActor`) | FIXED (code), UNVERIFIED (compile) | Removed `deinit` from `CompassAuthService` (singleton). Activation `Task` uses `self.` explicitly. | The implicit-self `Task` pattern in `PackageRepositoryStore` matches pre-existing HEAD code. No CI run confirms that either compiles. |
| C4 | Download continuation race | FIXED (code), UNVERIFIED (runtime) | `PackageRepositoryRedirectDelegate` now guards continuation and staged-file state with an `NSLock`. A new `download(_:)` method resumes the continuation exactly once, and handles cancel before resume and cancel during download. Cancelled downloads remove their staged file. | No device test. The race is closed by construction, not by measurement. |
| C7 | HTTP in production builds | FIXED (code), UNVERIFIED (compile) | `insecureHTTPPermitted` is true only under `#if DEBUG`. Release rejects every `http://` URL, ignores the stored opt-in, and compiles out the HTTP toggle. | Checked in `project.pbxproj`: `SWIFT_ACTIVE_COMPILATION_CONDITIONS = "DEBUG"` appears only in the Debug configuration. |
| W1 | Intermittent CI sentinel failure | FIXED (code), UNVERIFIED (macOS run) | Sentinel uses `grep \| sort -u \| sed -n '1p'` with `\|\| true`, so there is no early pipe close under `pipefail`. | Workflow parses as YAML. The sentinel is still a weak gate, since it proves only that some literal is in the binary. |
| CI-1 | No shared scheme for `xcodebuild -scheme 3106` | FIXED (code), UNVERIFIED (macOS run) | Added `ThreeOneOSSix.xcodeproj/xcshareddata/xcschemes/3106.xcscheme`, pointing at target `3105A500` (`PRODUCT_NAME = 3106`). | XML is well-formed. Run `xcodebuild -list` on macOS to confirm the scheme resolves. |
| B3/B4 | Signature validation on v2 fetch and validate | NOT CHANGED (separate review) | Deliberately left out of this pass, per the owner's instruction. | Preconditions for the review: `Device.public_key` exists in the model. The Device model comment says "Secure Enclave", but the app key is software-only. The client canonical message for validate is `license:device:timestamp`, while server canonical messages differ per endpoint. Align the formats before enforcing. |

### Checks run in this pass

| Check | Result |
|---|---|
| tree-sitter Swift parse, all 256 files | 0 parse errors |
| Import heuristic (19 changed or new files) | Same 4 UIKit-only-import warnings as before. Not changed, out of scope. |
| Localization keys (188 used) | All present in en, zh-Hans, vi, ko |
| `Tests/check_strings_alignment.sh` (python3 shim) | PASS |
| `Tests/run_sandbox_static_tests.sh` (python3 shim) | PASS |
| pbxproj brace balance, duplicate IDs, dangling refs | None. The flagged `3105A228` is a false positive: it points at the `Localizable.strings` `PBXVariantGroup`. |
| Scheme XML, workflow YAML | Both parse |
| Backend e2e auth harness, isolated DB (patched copy) | 22/22 PASS |
| Reseller suite, isolated DB (patched copy) | 14/14 PASS |
| Reseller suite guard | Refuses without `DATABASE_URL` and with a non-test name |
| Startup data-loss regression (B2) | Before: FAIL. After: PASS. |
| `Tests/run_policy_tests.sh` | NOT RUN. Needs PlistBuddy (fails at its first check) and `swiftc`. Both are macOS-only. |
| `xcodebuild`, Swift unit tests, on-device runtime | NOT RUN. macOS or device required. |

### Files changed in this pass

- `backend/main.py`: removed startup `DELETE` block (B2).
- `backend/tests/test_reseller_suite.py`: DB guard and `main.init_db()` in fixture (B1).
- `compass new/ThreeOneOSSix/helpers/CompassAuthService.swift`: C1, C2, C3, C7 storage flag.
- `compass new/ThreeOneOSSix/helpers/CompassAuthConfiguration.swift`: C7.
- `compass new/ThreeOneOSSix/helpers/PackageRepositoryStore.swift`: C4.
- `compass new/ThreeOneOSSix/views/CompassLicenseView.swift`: C7 toggle.
- `compass new/.github/workflows/build-unsigned-ipa.yml`: W1.
- `compass new/ThreeOneOSSix.xcodeproj/xcshareddata/xcschemes/3106.xcscheme`: new (CI-1).
- `compass new/docs/FINAL_SECURITY_BUILD_AUDIT.md`: this section.

### Still open

- D1 (marketplace source), D2 (old-only screens), D3 (backend signature review, B3/B4), D4 (HTTPS base URL), D5 (secret rotation, server owner's action).
- B2 intent: removed because the unguarded deletion was data-destructive. Confirm no one relied on the wipe.
- C2 residual for pre-fix logged-out users (see table).

## 12. Build verification status (GitHub Actions, macOS)

**Compilation status: UNVERIFIED.** No macOS, Xcode, or Swift toolchain is available in this environment, and nothing here has been compiled. Do not describe the app as building until the `Build unsigned IPA` workflow passes on `macos-15` (section 16).

What static checking covered, with no confirmed compile error found:

| Check | Result |
|---|---|
| Every Swift file on disk is in target `3106`'s Sources phase | Yes, 256 of 256. No orphan files. |
| Sources-phase entries point to existing files | Yes. The 16 `.m`/`.c` entries exist under `ThreeOneOSSix/`. |
| Member references (`authService.`, `repositoryStore.`, `AppInfo.`, `AppTheme.`, enum cases, and others) | 0 unresolved |
| Switch exhaustiveness on `CompassLicenseStatus` (8 cases), `CompassNoticeKind`, `PackageDownloadPhase`, `CompassAuthError` (15 cases) | All complete |
| Download API labels (`install(_:using:)`, `retryDownload`, `cancelDownload`, `downloadProgress`, `PackageDownloadProgress.bytesReceived`) | Match their call sites |
| `AppInfo.launchAttestationToken` (open item from earlier) | Declared at `helpers/Utils.swift:142` |
| `.glassEffect` (iOS 26 API) in `PFXLiquidGlassView.swift` | Guarded by `@available(iOS 26.0, *)` and `#available` at the call site. Pre-existing in HEAD. |
| tree-sitter Swift parse, 256 files | 0 errors |
| Bridging header, entitlements, `Info.plist` | All exist |
| Frameworks phase | `IOKit.framework` only, plus `OTHER_LDFLAGS = -lz`. Other system frameworks come from `import`. |
| `.strings`, four languages | 2898 keys each, 0 duplicates, 0 malformed lines, UTF-8 without BOM |
| Version triple (`MARKETING_VERSION`, `CURRENT_PROJECT_VERSION`, `Info.plist`, `update.json`) | 3.2.14 / 43 everywhere |
| Shared scheme `3106` | Points at target `3105A500` (`PRODUCT_NAME = 3106`). Well-formed XML. |
| Release configuration | `DEBUG` is defined only in Debug. The `#if DEBUG` HTTP code is compiled out of release builds. |

Known non-fatal or pre-existing items to watch in the first CI log:

- Four files use UIKit symbols with only `import SwiftUI` (`CompassContactView`, `DesignSystem`, `RepositoryHomeView`, `CompassStatusBanner`). HEAD already has this pattern in several files. If the compiler reports an unresolved UIKit name, add `import UIKit` to that file.
- `FXLayoutCore.swift` and `FXUIComponents.swift` each appear twice in the Sources phase, with two buildfile entries (already in HEAD). If Xcode reports a duplicate-compile error, remove one buildfile entry for each.
- `Tests/run_policy_tests.sh` compiles a fixed list of Swift files with `swiftc -O`. Those files are unchanged in this pass, but the step is the first real build-time test and has never run in this environment.

## 13. Remaining authentication security limitations

These are open after this pass. Each one needs its own decision or review.

1. **Device key is a software key.** The P-256 device key is stored as raw bytes in the Keychain, not in the Secure Enclave. On a compromised device it can be exported. `Device.public_key` in the backend model says "Secure Enclave", which is inaccurate for this client.
2. **v2 heartbeat and fetch do not verify the device signature (B3/B4).** The server checks the session token and device binding only. A stolen token can be used from another device until it expires or is revoked. This is deliberately deferred to the separate signature review. Preconditions: align the canonical message format per endpoint, then enforce verification against the enrolled public key.
3. **Enrollment link carries a session.** A valid token for any license can be planted through `compass://activate` (C1 narrowed this, but did not remove it). There is no user confirmation step. Another app can register the `compass` scheme, so the scheme is not exclusive to Compass.
4. **One-time legacy carry-over (C2).** Users who logged out on the pre-fix build may be signed back in once after upgrade. They should log out again.
5. **Local session is trusted until the first heartbeat.** `restoreSession()` (`helpers/CompassAuthService.swift`) sets status `.active` from the stored token and license data, before any server check. Local expiry is advisory. The server is authoritative. The heartbeat interval defaults to 30 seconds, with a floor of 5 seconds.
6. **v1 HMAC is public.** The HMAC key is embedded in the old app (F4) and is therefore not a secret. Any v1 endpoint that relies on it protects nothing. `ENABLE_V1_PROTOCOL` defaults to `true` (`backend/config.py:51`). Whether to disable it in production is an operator decision.
7. **Legacy admin key.** `ALLOW_LEGACY_ADMIN_API_KEY` defaults to true (section 5).
8. **No certificate pinning.** The app relies on the system trust store. That is the ATS default, and it is adequate only with a publicly trusted certificate.
9. **Keychain writes are not atomic.** `KeychainStore.writeData` deletes, then adds. If the add fails, the item is lost. Changing this to add-then-update is a small follow-up.
10. **Revocation latency.** A revoked license is blocked at the next heartbeat, so the latency is up to one heartbeat interval.

## 14. HTTPS requirements

- The server must be served over HTTPS with a publicly trusted certificate, and it must support TLS 1.2 or later.
- The release app accepts only `https://` server URLs. There is no HTTP opt-in in release builds (C7). `http://` is accepted only in Debug, and only for localhost.
- `COMPASS_API_BASE_URL` in `Info.plist` is currently empty, so release builds show "not configured" until a user enters an HTTPS URL in the server settings, or the plist value is set before the build. Decide which one before release.
- Do not add `NSAllowsArbitraryLoads` or `NSExceptionDomains` for the server. The project currently has no ATS exception of any kind, and it should stay that way.
- The old app's update checker points at a raw bot-hosting address (`compass old/ThreeOneOSSix/helpers/AppUpdateChecker.swift`). Confirm that address's scheme and host before any user is pointed at it. The new app will not sign in to a server that is HTTP-only. Put the server behind an HTTPS reverse proxy or domain first, and redirect plain HTTP to HTTPS at the proxy.
- Check after deployment: `openssl s_client -connect <host>:443 -servername <host>`, and confirm the certificate chain is valid and the response includes a redirect from port 80.

## 15. Credential-rotation requirements

Section 5 has the checklist. Requirements that were not explicit there:

- Rotate every value in section 5 before any production deploy. Treat values in `config.py` defaults as exposed, because they were present in the source tree.
- Rotate `HMAC_SECRET` only after B3 and B4 are fixed, since the old app embeds the HMAC key and the value is already public.
- After rotating `SECRET_KEY`, previously issued session tokens become invalid. Plan for every device to sign in again.
- Confirm that `.env` is excluded from any future repository or backup. This pass did not read `.env`.
- These are owner actions on the server. Nothing in this pass rotated a credential.

## 16. Startup DELETE removal: maintenance check

Removing the two unguarded `DELETE` statements from `main.py` `init_db()` (B2) does not interfere with legitimate maintenance. Checked:

- **Only startup path:** `lifespan` → `main.init_db()`. It no longer deletes any release rows.
- **Operator reset is still available:** `POST /admin/releases/clear` (`main.py`, around line 5749) deletes `PackageRelease` and `UserReleaseAcknowledgment` on explicit admin request. It is unchanged.
- **Targeted baseline cleanup, not on app startup:** `database/models.py` `init_db()` deletes rows whose notes or tag look like placeholder baselines. Its only caller is the test fixture, so production startup never reaches it. Unchanged.
- **No seeding that depended on the wipe:** `init_db()` does not insert `package_releases` rows, so the removed `DELETE` had no seeding partner.
- **Release writes are ordinary:** `services/release_service.py` inserts and reads rows, with de-duplication by filename and SHA-256. It does not rely on a startup wipe.

Caveat: two separate definitions of the `package_releases` table exist, one in `main.py` (line 201, its own `declarative_base()` at line 115) and one in `database/models.py` (line 108). Both are used at runtime: `routes/seller_routes.py` and `services/release_service.py` import the `models.py` version. Keep the two schemas in sync. This pass does not change them.

If an operator did rely on the startup wipe to clear stale releases, the replacement is the admin action in the bullet above, run deliberately.

## 17. Backend changes (not in git, not deployed)

`backend/` is outside the Git repository. The changes below are on disk only. They are **not deployed**, and they are **not part of the testing branch**. Review them with the patch text below, and deploy only after approval.

```diff
--- a/main.py
+++ b/main.py
@@ -441,10 +441,4 @@
             from sqlalchemy import text
             await conn.execute(text("ALTER TABLE system_config ADD COLUMN updated_at DATETIME"))
-        except Exception:
-            pass
-        try:
-            from sqlalchemy import text
-            await conn.execute(text("DELETE FROM package_releases"))
-            await conn.execute(text("DELETE FROM user_release_acknowledgments"))
         except Exception:
             pass
--- a/tests/test_reseller_suite.py
+++ b/tests/test_reseller_suite.py
@@ -3,4 +3,14 @@
 import asyncio
 from decimal import Decimal
+
+# This suite deletes rows. It must only ever run against an isolated test
+# database, which has to be named explicitly through DATABASE_URL.
+_TEST_DB_URL = os.environ.get("DATABASE_URL", "")
+if "test" not in _TEST_DB_URL.lower():
+    raise RuntimeError(
+        "test_reseller_suite.py refuses to run: set DATABASE_URL to an isolated "
+        "database whose name contains 'test' (never the production database)."
+    )
+
 from fastapi.testclient import TestClient
 from passlib.hash import pbkdf2_sha256
@@ -18,5 +28,8 @@
 @pytest.fixture(scope="session", autouse=True)
 def prepare_database():
+    # Use the app's own startup migrations (main.init_db) so the schema matches
+    # what the running server creates, including system_config.safe_status.
     asyncio.run(init_db())
+    asyncio.run(main.init_db())
     yield
     async def cleanup_test_artifacts():
```

Scratch-only verification: `regress_startup.py` (before FAIL, after PASS), reseller suite 14/14 on an isolated database, e2e auth harness 22/22 on a copy.

## 18. Testing branch and CI verification (exact steps)

Nothing has been pushed. The branch below is created locally. Pushing it is your decision.

Branch name: `testing/xcode-ci-verify`. It is cut from `main` at `bf1eac0`. Do not merge it into `main`.

Why `workflow_dispatch`: the workflow runs automatically only on pushes to branches `3106` and `main`. A push to `testing/xcode-ci-verify` would not trigger it, so start it manually.

Steps, run in PowerShell from the repo root:

```powershell
cd "C:\Users\admin\Documents\Compass\compass new"
git status --short
git log --oneline -2
git branch --show-current
```

```powershell
git push -u origin testing/xcode-ci-verify
```

Start the workflow on that branch, from the GitHub web UI (Actions → "Build unsigned IPA" → Run workflow → branch `testing/xcode-ci-verify`). Or, if you install GitHub CLI first:

```powershell
gh workflow run "Build unsigned IPA" --ref testing/xcode-ci-verify
```

```powershell
gh run list --workflow "Build unsigned IPA" --branch testing/xcode-ci-verify --limit 3
```

```powershell
gh run watch <RUN_ID> --exit-status
```

If it fails:

```powershell
gh run view <RUN_ID> --log-failed
```

Pass criteria, in order. The build is verified only when all of these pass:

1. **Show Xcode and scheme:** `xcodebuild -list` prints scheme `3106`.
2. **Policy tests:** `run_policy_tests.sh` passes. This covers version triple, `update.json`, strings alignment, the `allSatisfy` guard, the sandbox static checks, and the `swiftc` build and run of the policy binary.
3. **Build:** `xcodebuild ... build` exits 0 with `CODE_SIGNING_ALLOWED=NO`.
4. **Package:** `Compass-<version>-unsigned.ipa` is created.
5. **Verify artifact:** prints `artifact sentinel OK`.
6. **Upload:** artifact `Compass-unsigned-ipa` appears on the run.

Download the artifact on success:

```powershell
gh run download <RUN_ID> -n Compass-unsigned-ipa
```

If CI fails, record the first failing step and its error text in section 12 of this document. Fix only what the log proves is broken. Do not claim the build passed until the run is green.

## 19. Identity and branding (this pass)

Application identity, applied on `testing/xcode-ci-verify`. Not pushed. Not on `main`.

| Item | Value | Where |
|---|---|---|
| App name, home-screen name | `Compass` | `CFBundleDisplayName`, `CFBundleName`, `INFOPLIST_KEY_CFBundleDisplayName` (Debug and Release) |
| Bundle identifier | `com.compass.app` | `PRODUCT_BUNDLE_IDENTIFIER` (Debug and Release), `Info.plist` |
| App Group (placeholder, re-signed by the signing tool) | `group.com.compass.app` | `ThreeOneOSSix.entitlements` |
| Document and UTI identifiers | `com.compass.app.patch-package`, `.config-package`, `.patch-import` | `Info.plist` (6 references, all changed together) |
| Build target, scheme, product | `3106`, `3106.app`, `PRODUCT_NAME = 3106` | Kept. Required by the scheme, CI paths and `release.sh` packaging. |
| Version | `3.2.14` / build `43` | **Unchanged. See the held item below.** |

**Held: version 1.1.2.** The requested `1.1.2` was not applied. `update.json` is read at runtime by the app (`helpers/AppUpdateChecker.swift`) and is regenerated by `scripts/release.sh` from a real build. The live manifest is `3.2.14`. Setting `1.1.2` would (a) advertise a version older than the published release, and (b) leave `update.json` pointing at the 3.2.14 IPA. Both need a decision, and a 1.1.2 IPA needs to be built first. Options: keep `3.2.14`, or publish `1.1.2` through `release.sh` as an explicit downgrade.

**Bundle ID change consequences (applied as requested):**
- Existing installs of `com.qingtang.3106` will not upgrade in place. The new bundle is a separate app with its own sandbox and Keychain namespace.
- Users must re-activate their license key. The legacy session migration only reads items that the old bundle owns.
- Patch workspaces and backups under `Documents/3106/` and `Application Support/3106/` are on-disk paths, not bundle-scoped. They stay readable, but the app will not see data stored in the old container.
- The old bundle ID stays in the self-protection lists (`CleanerSafetyPolicy`, `AppSaveBackupService`, `AdLockCatalog`, `AVXVaultCore`). `com.compass.app` is added alongside it. `release.sh` now checks for `com.compass.app`.

**User-facing rename (`3106` to `Compass`):** 169 localized values in `en`, `zh-Hans`, `vi` and `ko` (keys unchanged, 2898 per language), the About title and labels, diagnostic and log headers, sample repository names, the Wi-Fi transfer page and realm, export file prefixes, and the default proxy-module name. The update-check user-agent is unchanged.

**Deliberately kept `3106`:**
- File extensions: `.3106`, `.3106cfg`, `.3106save`, `.3106fullbackup`, `.3106_pre_restore_bak`. Existing packages depend on them.
- On-disk folders under `Documents/` and `Application Support/` (`3106/...`). Renaming them would orphan existing backups.
- Format identifier `3106.prefs.v1`.
- Repository and URL paths (`gitee.com/tangzhanyuan/3106`, `QuinnTangO/3106`).
- Wi-Fi transfer username `3106`. Changing it would break existing `curl -u` commands.
- Status-bar carrier presets `3106` / `3106 5GA`. These are content the user applies to the device, not app branding.
- `reason:` audit strings and the `3106 scan` background-task name. Not displayed as UI text.

**CI artifact naming:** artifact `Compass-unsigned-ipa`, IPA `Compass-<version>-unsigned.ipa`. The app bundle path `3106.app` is unchanged.

**Pre-existing content, not changed by this pass:** the tree contains exploit-related code and strings (`exploit/hotd0g`, `worse_query`, CVE references in `Localizable.strings`). This pass adds no new exploit functionality and does not alter that code. Pushing to `origin/main` would publish it, so that push needs explicit approval.

