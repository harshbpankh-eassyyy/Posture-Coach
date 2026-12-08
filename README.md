# Posture Coach

Posture Coach uses your webcam to remind you to straighten up while you work. Sit comfortably upright to calibrate. When you lean forward or sink lower for a few seconds, the app shows a reminder and can play a chime.

## Getting started

Download the package for your computer from **Releases**.

| Platform | Download | Open it |
| --- | --- | --- |
| macOS 14 or later, Apple silicon or Intel | Disk image (.dmg) | Open the disk image and drag Posture Coach into Applications. |
| 64-bit Windows (x64) | Standalone app (.exe) | Open the downloaded executable. |

1. Click **Start camera** and allow camera access when prompted.
2. Sit upright at your usual working distance. Click **Calibrate upright** and hold for three seconds.
3. When the status reads **Monitoring posture**, return to your work. Use **Test reminder** to preview the banner and **Slouch sensitivity** to tune how much movement triggers it.

Pause monitoring from the app, the macOS menu bar, or the Windows system tray. Recalibrate after you move the camera.

Camera frames are processed on your computer. The app never records or uploads video.

## Build from source

### macOS

With the Xcode Command Line Tools installed, run the following from the repository root. The universal app and disk image go into `dist/`.

```sh
./macos/package.sh
```

### Windows

With the .NET 10 SDK installed, run the following from the repository root. The x64 executable goes into `dist/windows/` with the .NET runtime and camera dependencies bundled.

```sh
dotnet publish windows/PostureCoach.csproj -c Release -o dist/windows
```

The macOS version uses SwiftUI, AVFoundation, and Vision. The Windows version uses WinForms, OpenCvSharp, and the YuNet face detector. Third-party license texts and notices are in [windows/Resources](windows/Resources), with the Windows notices also available from the system tray menu. [OpenCvSharp](https://github.com/shimat/opencvsharp) · [YuNet model and license](https://github.com/opencv/opencv_zoo/tree/main/models/face_detection_yunet)

Build and upload instructions are in the [release guide](docs/RELEASING.md).
