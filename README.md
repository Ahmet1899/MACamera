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
