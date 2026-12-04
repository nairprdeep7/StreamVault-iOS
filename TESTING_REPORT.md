# StreamVault iOS — Verification & Testing Report

## 1. Environment Transparency

- **Build Host:** Windows 11 (Python 3.13, OpenJDK 21; no macOS / Xcode / iOS Simulator available on this host).
- **Signed IPA Status:** **Not produced on this host.** Producing a compiled iOS binary and signed `.ipa` requires macOS + Xcode 16+ + an Apple Developer signing identity (see `README_BUILD.md`).
- **Completed Verification on Host:** Full APK reverse-inspection of `rey.apk` (`org.streamvault.android`), static Swift syntax/delimiter/import/type audit across all 49 Swift files, `project.pbxproj` referential integrity verification, `Info.plist` capability validation, strict Music Mode video-isolation code audit, and forbidden-feature removal audit.

---

## 2. Automated Static Audit Results (Executed & Passed)

| Check | Scope | Result |
| --- | --- | --- |
| Swift Delimiter & Structure Balance | All 49 `.swift` files (45 app + 4 test) | **PASS** (0 unbalanced delimiters) |
| Framework Import & Duplicate Type Check | 89 public Swift types across 49 files | **PASS** (0 missing imports, 0 duplicate types, 0 ArraySlice mismatches) |
| Xcode Project Integrity (`project.pbxproj`) | Every Swift file, `Assets.xcassets`, `LaunchScreen.storyboard`, `Info.plist` | **PASS** (100% file references verified on disk) |
| Background Audio Capability (`Info.plist`) | `UIBackgroundModes` contains `audio` | **PASS** |
| Zero Notification Remnants | `Info.plist` & all 45 app `.swift` files | **PASS** (0 `UserNotifications` / `UNUserNotificationCenter` references) |
| Strict Music Mode Video Isolation | All `Features/MusicMode/*.swift` & `MusicAudioEngine.swift` | **PASS** (0 references to `AVPlayerLayer`, `VideoPlayer`, `WKWebView`, or `NativeAVPlayerSurface`) |
| Removed Features Audit | Shorts, Downloads, Comments, Watch Later, Liked Videos, Recently Watched, Join, Ad SDKs, Scraping | **PASS** (0 remnants in app code) |

---

## 3. Unit Test Suite Included (`StreamVaultTests/`)

Run via **⌘U** in Xcode on macOS to verify runtime behavior on iOS Simulator / iPhone 18 Pro Max:

1. **`PlaybackIsolationTests.swift`**
   - `testSwitchingVideoToMusicStopsVideoImmediatelyAndNeverPlaysSimultaneously`
   - `testSwitchingMusicToVideoStopsMusicAndRestoresSavedVideoPosition`
   - `testSelectedModePersistsAcrossRestart`
2. **`ProfileIsolationTests.swift`**
   - `testDefaultProfileIsPrimaryAndAllThreeProfilesExist` (`deeptrax50213@gmail.com`, `deeptrax7@gmail.com`, `Guest`)
   - `testHistoriesAreStrictlyIsolatedAcrossPrimarySecondaryAndGuest`
   - `testVideoQualityPreferenceIsSharedGloballyAcrossAllProfiles`
3. **`VideoQualityEngineTests.swift`**
   - `testParserOnlyExposesGenuineSourceResolutions` (verifies unlisted 4K/8K are never fabricated)
   - `testAutoModeNeverForces8KOnSlowOrConstrainedNetwork`
   - `testAutoModeAdaptsUpwardOnFastWiFi`
4. **`HistoryAndSearchTests.swift`**
   - `testPausedHistoryBlocksNewEntries`
   - `testShortsFilterRejectsYouTubeShorts`
   - `testISO8601DurationParsing`
   - `testBottomNavigationContainsExactlyFourTabsWithoutProfile`

---

## 4. On-Device / Simulator QA Checklist (To Run in Xcode)

| Category | Test Scenario | Expected Outcome |
| --- | --- | --- |
| **Navigation** | Tap all 4 bottom tabs in Video Mode & Music Mode; open Profile top-right | Exactly 4 bottom tabs; Profile opens from top-right only |
| **Mode Switching** | Play video → tap top-left Red Play Logo → verify video stops immediately and logo turns into Music Note → play song → tap Music Note → verify music stops immediately and previous video position restores | Zero simultaneous playback; no video audio leaks to Music Mode; mode persists after force-quit & relaunch |
| **Music Background Audio** | Start song in Music Mode → minimize app, switch apps, lock iPhone screen | Audio continues uninterrupted; Lock Screen & Control Center display artwork, title, artist, scrubber, Play/Pause, Next/Previous |
| **Video Player** | Test Play/Pause, ±10s double-tap seek, left-side brightness drag, right-side volume drag, 0.25x–2.5x speeds, captions, PiP, fullscreen landscape, and Quality menu | Smooth native controls; only genuine HLS resolutions displayed |
| **Accounts & Isolation** | Watch videos on `deeptrax50213@gmail.com`, switch to `deeptrax7@gmail.com` and `Guest`, clear history on one profile | Histories, subscriptions, and playlists remain 100% isolated; video quality setting remains shared |
| **Themes** | Switch between Deep Purple Dark, Deep Red Light, and Automatic; restart app | Theme updates live with high contrast and persists across launches |
| **Network Resilience** | Toggle Airplane Mode & Network Link Conditioner (3G / Lossy Wi-Fi / Fast Wi-Fi) | Offline banner appears; ABR lowers resolution without endless stall loops; Retry buttons recover cleanly |
