# FaceTouch

A macOS menu bar app that watches for face touching via your webcam and keeps X and Reddit out of reach with Focus Lock.

<img width="632" height="560" alt="image" src="https://github.com/user-attachments/assets/62fbd862-74c5-49eb-a527-f52ee3d1d3c6" />



I built this because I kept catching myself picking at my beard while thinking and during meetings. This is technically called trichotillomania. It's also just good hygiene — touching your face is one of the main ways cold and flu viruses spread, and most people do it dozens of times per hour without realizing it.

Facetouch uses Apple's Vision framework to detect hand-face contact and color analysis to catch fabric covering the mouth area.

## What it does

- **Automatic updates** — checks every six hours, downloads signed updates, and installs them when FaceTouch quits or restarts. You can also choose **Check for Updates…** from the menu.

- **Focus Lock** — blocks X/Twitter and Reddit from the same menu bar app. Unlocking requires a 15-minute wait followed by an explicit confirmation.

- **Face touch detection** — requires connected, confident hand joints and flags when a finger gets too close to your face
- **Mouth covered detection** (optional) — compares lip color to cheek skin tone to detect fabric (shirt collar, mask, etc.)
- **Full-screen red overlay** fades in from clear to solid red over 15 seconds while an alert remains active, with a buzz that gets louder over the same 15 seconds. Clicks pass through it; it clears when the alert ends.
- **Timed pause** — pause for 15 minutes, 1 hour, or the rest of the day
- **Menu bar history** showing the last 10 checks with timestamps
- **Live preview mode** with real-time detection status, lip color delta readout, and the face outline and hand bones drawn over the video
- **Configurable check interval** (2s to 60s)
- **Configurable mouth cover sensitivity** — off by default, adjustable to low/medium/high
- Automatically pauses on battery power and resumes on external power, preserving manual pauses. Live preview closes on battery power.
- Automatically pauses when your screen sleeps

## Focus Lock

Open **Focus Lock** from the FaceTouch menu. On first setup, choose **Install & block X and Reddit** and approve the macOS administrator prompt. Existing Focus Lock installations are reused, including their current block, unlock timer, and owner instructions.

The blocker runs as a separate root-owned background service. Pausing face detection, switching to battery power, closing its window, or quitting FaceTouch does not stop website blocking. macOS starts the service at boot and restarts it if it exits.

To unlock, start the 15-minute wait in FaceTouch. The sites stay blocked throughout the wait and afterward until you choose **Unlock now**. You can cancel the request. Sleep counts; time powered off does not. Changing the system clock cannot shorten the wait.

Blocking combines hosts entries, domain-specific DNS, and managed browser rules. Chrome and Firefox receive additional URL rules; Safari and apps using macOS DNS use the system block. X/Twitter and Reddit subdomains, media hosts, and short links are included. Unrelated DNS and VPN settings are preserved. iCloud Private Relay is unavailable while blocking is on and that restriction is removed when you unlock.

This is a commitment tool, not an absolute security boundary: an administrator can deliberately undo it, and custom proxies or software that bypasses these layers can still access content. Agent reminders in the service files ask maintenance tools to preserve the protection, but do not enforce access control. The service does not record or forward your browsing activity.

## How face detection works

The detector grabs frames from your front camera at whatever interval you set. For each check it looks at up to 30 frames (about a second) and alerts on the first one that shows a touch, since the first frames after the camera wakes up are dark while it auto-exposes.

**Face touching**: Vision framework detects face landmarks and all 21 hand pose joints. A finger must have at least three consecutive joints with confidence of 0.5 or higher before it counts. Isolated points, disconnected guesses, and coincident joints are ignored, reducing false detections on blankets and other objects. A partially visible finger can still count without a visible wrist. The preview uses this same filter. The face zone is the outline of the landmarks plus an estimated forehead; the hand is a set of bones between joints, each padded to roughly finger width. If any bone comes within 18% of the face width of the outline, it triggers. Goes into continuous mode while touching is detected, and clears as soon as the face is visible with no hand on it (or after about 2 seconds without finding the face).

**Mouth covering** (off by default): Samples RGB values around the outer lip landmarks and compares against a cheek patch near the nose. If the Euclidean color distance exceeds the configured threshold, something non-skin is covering the mouth. Works well for shirt collars, less reliable with skin-tone fabrics. Enable it from the menu bar under Mouth Cover Detection. I made it work for me, but this probably won't work well for all skin tones and lighting conditions. If it doesn't work well for you, sorry in advance! Let's chat - we can likely add some configuration options to make it work for more people and situations.

## Performance

- Uses ~2% CPU during periodic checks (camera on briefly every 10s)
- Memory footprint is around 50MB

## Install

Grab `FaceTouch.app.zip` from [Releases](https://github.com/sberan/facetouch/releases), unzip it, and move to Applications.

If macOS blocks it on first launch, run `xattr -cr FaceTouch.app` in Terminal.

Requires macOS 14+. Releases include native Apple Silicon and Intel executables.

## Automatic updates

Version 2.1 and later use Sparkle to verify the signed update feed and downloaded archive before extraction. Updates install on quit; after a day without quitting, Sparkle can offer a restart to finish an update. Use **Automatic Updates** in the menu to change this preference. No system profiling is enabled.

The FaceTouch app is owned by your Mac account so routine app updates do not need administrator authentication. The Focus Lock service, state, and rules stay root-owned and continue running during app updates. Updating that protected service still requires the app's normal administrator prompt.

Older versions need one manual update to gain automatic updates. Release builds use increasing GitHub workflow run numbers for update comparison. The release workflow signs archives and appcasts using the repository's encrypted `SPARKLE_PRIVATE_KEY` Actions secret; the backup signing key is stored in the maintainer's macOS Keychain under the `com.facetouch.app` Sparkle account. Never commit or bundle that private key.

## Build from source

```
git clone https://github.com/sberan/facetouch.git
cd facetouch
bash build.sh
open FaceTouch.app
```

Needs Xcode command line tools (`xcode-select --install`). The build includes the Focus Lock service and installer; it downloads the checksum-pinned Sparkle 2.10.1 framework through Swift Package Manager.

Run the blocker, hand-detection regression, and detector power checks with:

```sh
swift test
bash scripts/test-detector.sh
bash build.sh
python3 scripts/test-updater.py
```

The app is signed with a Developer ID when one is available locally, otherwise ad hoc. GitHub builds are not notarized. Ad hoc UI builds disable Library Validation to load the embedded Sparkle framework without an Apple signing identity; other hardened-runtime settings and the protected service's signing settings are preserved. CI tests and builds pull requests, and publishes `FaceTouch.app.zip` with a SHA-256 checksum after a successful push to `main`.
