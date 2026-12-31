## What's New on 1.1

### Liquid Glass Support (macOS 26 Tahoe+)
- Automatically adopts native **Liquid Glass** styling on macOS 26 (Tahoe) and later while preserving the classic dark camera interface on earlier macOS versions.
- Updated the camera stage on Tahoe to a full-bleed live viewfinder with floating Liquid Glass controls (top bar, quick drawer, filter strip, zoom capsule, zoom arc dial, countdown badge, status toast, bottom deck, and settings sidebar).
- Grouped adjacent glass controls inside `GlassEffectContainer` to avoid glass-on-glass artifacts and enable fluid rendering.
- Adopted `.glassProminent` for primary action buttons on macOS 26+.

### Quality-of-Life Improvements
- Added a pulsing red indicator during active video recording.
- Double-click the live camera preview to quickly reset zoom to `1.0×`.
- Added live resolution details to the resolution/FPS badge tooltip.
- Pressing `Esc` now closes the open zoom dial, inspector sidebar, filter strip, or quick drawer.
- Added an **Open Settings** shortcut alongside **Retry** on the camera error screen.
- Localized media item dates in the gallery according to the selected app language.

### Bug Fixes & Camera Reliability
- Fixed an issue where the app could get stuck indefinitely on **"Kamera hazırlanıyor…"** (connecting to camera):
  - Properly resets session state on `stop()` so the camera restarts reliably after `onDisappear` / `onAppear`.
  - Avoids marking the session as configured when no video input is available.
  - Automatically reconnects when a camera becomes available (`wasConnectedNotification`) or after waking from sleep (`NSWorkspace.didWakeNotification`).
  - Observes `AVCaptureSession.runtimeErrorNotification` with bounded auto-recovery and surfaces clear error messages instead of hanging silently.
  - Adds a frame watchdog that performs an automatic safe-format fallback restart and displays a **Retry** UI if frames still don't arrive.
  - Applies session preset after adding the video input and configures FPS after `commitConfiguration()`.
  - Prevents `switchCamera` from removing the working camera before validating the new input.
- Added single-slot preview frame coalescing to prevent main-thread frame backlog under load.
- Fixed concurrent photo captures overwriting `pendingPhotoContext` by keying contexts with `AVCapturePhotoSettings.uniqueID`.
- Fixed microphone setup/permission handling when toggling **Record Audio** back on.
- Fixed `VideoEditorView` trim handles jumping on drag by using a named coordinate space.
- Handled unreadable image/video load errors in the photo and video editors instead of spinning indefinitely.
- Improved `PreviewNSView` with an explicit root `CALayer` and proper backing scale updates.


# MACamera

**MACamera** is a native, lightweight macOS camera application designed with a clean, iOS-inspired interface. Built using SwiftUI and AVFoundation, it turns your Mac's built-in camera, external webcams, or iPhone (via Continuity Camera) into a capable photo and video studio.

## Features
- **Live Camera Preview & Multi-Device Support:** Seamlessly switch between FaceTime HD Camera, external USB webcams, and iPhone Continuity Camera.
- **Photo & Video Capture:** Supports 720p, 1080p, and max resolution video recording with frame rate options, audio toggle, countdown timer, and aspect ratio controls (Original, 4:3, 16:9, 1:1).
- **Live Filters & Color Adjustments:** Real-time Core Image filters (Mono, Noir, Vivid, Fade, Instant, Process, Warm, Sepia) plus live sliders for exposure, contrast, saturation, and warmth.
- **Built-in Fill Light:** Adjustable screen frame light and fill light for low-light environments.
- **Orientation & Mirroring:** Horizontal mirroring (with an option to mirror the captured output), vertical flip, and rotation controls.
- **Framing Guides:** Rule of Thirds (3×3), Golden Ratio, and Crosshair grid overlays.
- **Gallery & Media Editor:** Browse captured photos and videos directly in the app, trim videos, adjust photos, and save copies or overwrite originals.
- **Bilingual Support:** Automatically matches your system language (English / Turkish) or lets you switch manually from Settings without interrupting the camera feed.
- **Custom Storage:** Save all photos and videos directly to any folder you choose.

## Requirements
- macOS 14.6 or later
- Camera and Microphone permissions

## Installation
1. Go to the **Releases** section on the right.
2. Download the latest `MACamera.dmg` file.
3. Open the `.dmg` and drag **MACamera** into your **Applications** folder.
4. *(Note: Since this app is not notarized with a paid Apple Developer account, right-click the app on first launch and choose **Open** — or allow it in **System Settings > Privacy & Security**.)*

## Building from Source
1. Clone this repository.
2. Open the project in Xcode.
3. Make sure your **Signing & Capabilities** (App Sandbox with Camera & Audio Input) are configured.
4. Build and run (`Cmd + R`).
