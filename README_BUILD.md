# StreamVault for iOS — Build, Configuration & Distribution Guide

## 1. Prerequisites (macOS Build Environment)

Because native iOS compilation, code signing, and `.ipa` archiving require Apple's macOS toolchain, open this project on a Mac with:

- **macOS 15 (Sequoia) or newer**
- **Xcode 16.0 or newer** (iOS 18+ SDK, targeting iOS 17.0+ and optimized for **iPhone 18 Pro Max**)
- **Apple Developer Program account** (required for physical device deployment, Background Audio provisioning verification, TestFlight, or signed `.ipa` distribution)

> **Important Note on IPA Status:** This project was engineered and statically verified on a Windows workstation where Xcode and Apple signing certificates are unavailable. **No `.ipa` binary has been compiled or signed on this machine.** Follow Section 5 below on macOS/Xcode to compile, run tests, and export your signed `.ipa`.

---

## 2. Opening & Running Immediately (Zero-Config Mode)

1. Copy the `StreamVault-iOS` directory to your Mac.
2. Open `StreamVault.xcodeproj` in Xcode.
3. Select the **StreamVault** scheme and pick **iPhone 18 Pro Max** (or any iOS 17+/18+ iPhone simulator).
4. Press **⌘R** to build and launch.

Out of the box (without requiring API keys first), StreamVault runs with:
- Authorised multi-variant HLS & open-license MP4 streams in **Video Mode** (`AVPlayer`, genuine HLS resolution discovery, ABR quality adaptation, PiP, captions, 0.25x–2.5x speeds).
- Authorised full-length open-license audio streams + live Apple iTunes Search API discovery in **Music Mode** (`AVQueuePlayer`, background audio, Lock Screen & Control Center integration, gapless queue, lyrics).
- All 3 isolated profiles (`deeptrax50213@gmail.com`, `deeptrax7@gmail.com`, and `Guest`) persisted in SwiftData.

---

## 3. Enabling Official Google OAuth 2.0 & YouTube Data API v3

No credentials, secrets, or tokens are hardcoded anywhere in the source code.

1. Open [Google Cloud Console](https://console.cloud.google.com/) and create or select a project.
2. Enable **YouTube Data API v3**.
3. Under **APIs & Services → Credentials**:
   - Create an **API Key** (restrict it to YouTube Data API v3 and your iOS Bundle ID `org.streamvault.ios`).
   - Create an **OAuth 2.0 Client ID** of type **iOS** with Bundle ID `org.streamvault.ios`.
4. Configure the credentials using either method:
   - **Option A (Xcode Build Settings — Recommended for Release):**
     In Xcode → `StreamVault` target → **Build Settings → User-Defined**:
     - `YOUTUBE_DATA_API_KEY` = your YouTube Data API v3 key
     - `GOOGLE_OAUTH_IOS_CLIENT_ID` = `<your-id>.apps.googleusercontent.com`
     - `GOOGLE_REVERSED_CLIENT_ID` = `com.googleusercontent.apps.<your-id>` (used by `Info.plist` `CFBundleURLSchemes` for OAuth redirect callbacks)
   - **Option B (In-App Runtime Configuration):**
     Open **Profile (top-right) → Application Settings → Accounts & Official API Credentials** and paste your API key and iOS OAuth Client ID (ensure `GOOGLE_REVERSED_CLIENT_ID` is registered in `Info.plist` for the redirect URI callback).
5. Authorize each Gmail profile separately (`deeptrax50213@gmail.com` and `deeptrax7@gmail.com`) via **Profile → Authorize Google Access**. Tokens are stored isolated per profile inside the **iOS Keychain** (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`) and refreshed silently without repeated login prompts.

---

## 4. Platform & API Compliance Notes

StreamVault strictly respects Apple App Store Review Guidelines and YouTube Terms of Service:

- **YouTube Data API v3 Limitations:** Official YouTube Data API v3 exposes metadata, search, trending lists, channels, subscriptions, and playlists—it does **not** provide raw `.m3u8`/`.mp4` video stream URLs, unrestricted watch-history sync, or background YouTube audio extraction.
  - Items originating from YouTube Data API v3 play in foreground **Video Mode** via YouTube's official compliant embed bridge (`YouTubeCompliancePlayerView`), preserving YouTube's ads, DRM, and access policies.
  - Direct native `AVPlayer` HLS/ABR playback (144p–8K genuine variant selection, PiP, custom gestures) operates on authorised HLS/MP4 media sources.
  - **Music Mode** is strictly audio-only and plays authorised audio streams (`AVQueuePlayer` + `AVAudioSession` `.playback`) that legally permit background and lock-screen listening. It never renders video and never circumvents YouTube Premium or DRM restrictions.

---

## 5. Running Unit Tests & Exporting a Signed `.ipa`

### Run Automated Tests in Xcode
Press **⌘U** in Xcode, or run via Terminal on macOS:
```bash
xcodebuild test \
  -project StreamVault.xcodeproj \
  -scheme StreamVault \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro Max'
```

### Build & Export Signed `.ipa`
1. Select the **StreamVault** target → **Signing & Capabilities**.
2. Choose your **Apple Developer Team** and confirm a unique Bundle Identifier (e.g., `org.streamvault.ios` or your team namespace).
3. Verify **Background Modes → Audio, AirPlay, and Picture in Picture** is checked (already declared in `Info.plist`).
4. Choose **Any iOS Device (arm64)** as the destination and click **Product → Archive**.
5. In Xcode Organizer, click **Distribute App** → select **App Store Connect**, **Ad Hoc**, or **Development** → follow the signing prompts to export `StreamVault.ipa`.

Or via CLI with an `ExportOptions.plist`:
```bash
xcodebuild archive \
  -project StreamVault.xcodeproj \
  -scheme StreamVault \
  -configuration Release \
  -destination 'generic/platform=iOS' \
  -archivePath build/StreamVault.xcarchive

xcodebuild -exportArchive \
  -archivePath build/StreamVault.xcarchive \
  -exportOptionsPlist ExportOptions.plist \
  -exportPath build/IPA
```
