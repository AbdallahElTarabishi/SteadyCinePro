# SteadyCine Pro — iPhone Cinema & Gimbal App for Hohem iSteady X3 SE

تطبيق آيفون احترافي مصمّم خصيصاً لجيمبل **Hohem iSteady X3 SE**، يجمع بين:
- **Blackmagic Camera**: التحكم اليدوي الكامل + أدوات المراقبة السينمائية (False Color, Zebra, Focus Peaking, .cube LUTs, Histogram, Rack Focus A/B/C, Apple Log, ProRes).
- **Final Cut Camera**: واجهة نظيفة وسريعة (Clean Monitor Mode) + Servo Zoom ناعم + Live Multicam لمراقبة والتحكم عن بُعد من آيفون أو آيباد آخر.
- **Hohem Joy (iSteady X3 SE)**: ربط بلوتوث BLE + دعم زر التصوير الفعلي بالريموت والمقبض + تتبع ذكي للوجه والأشياء (Vision AI) + التحكم بإيماءات اليد (✋ للتصوير، ✌️ للتتبع) + أوضاع إبداعية (Dolly Zoom, Inception 360°, Tracklapse, Panorama, Moments) + ضبط حساسية المحاور والمعايرة 6 جهات.

---

## Architecture / هيكل المشروع

- `project.yml` — XcodeGen spec to generate `SteadyCinePro.xcodeproj` (iOS 17.0+, Swift 5.10)
- `.github/workflows/ios-build.yml` — Cloud macOS build pipeline to produce `SteadyCinePro-unsigned.ipa`
- `SteadyCinePro/App/` — `SteadyCineProApp.swift`, `AppCoordinator.swift`
- `SteadyCinePro/Models/` — `CameraModels.swift`, `GimbalModels.swift`
- `SteadyCinePro/Camera/` — `CameraEngine.swift`, `AudioMeter.swift`
- `SteadyCinePro/Monitoring/` — `CubeLUTParser.swift`, `MonitoringPipeline.swift`, `MetalPreviewView.swift`
- `SteadyCinePro/Gimbal/` — `HohemBLEManager.swift`, `GimbalCommandTable.swift`, `HardwareShutterBridge.swift`
- `SteadyCinePro/Vision/` — `VisionTrackingEngine.swift`
- `SteadyCinePro/CreativeModes/` — `CreativeModeEngine.swift`
- `SteadyCinePro/Multicam/` — `MulticamSyncManager.swift`
- `SteadyCinePro/Views/` — HUD, Overlay, Gimbal Drawer, GATT Inspector, Format Settings, Multicam, Media Browser

---

## Important Note on Hohem iSteady X3 SE Bluetooth Protocol

Hohem **does not publish a public BLE SDK** for the iSteady X3 SE (`SX3-XXXXXX`).  
SteadyCine Pro solves this cleanly in two layers:
1. **Works Out-of-the-Box**: `HardwareShutterBridgeView` uses iOS 17.2+ `AVCaptureEventInteraction` so the physical shutter button on the X3 SE handle & magnetic remote triggers recording immediately via standard Bluetooth HID.
2. **BLE GATT Inspector & Hex Mapper**: Inside **Gimbal Drawer → Open GATT Inspector & Hex Mapper**, you can connect to your `SX3-*` device, inspect live GATT services/characteristics, view TX/RX packets, and customize/import the exact hex command bytes for Pan/Tilt/Modes/Calibration without recompiling the app.

---

## How to Build & Install on iPhone

### Option 1 — On a Mac (Xcode 16+)
```bash
brew install xcodegen
xcodegen generate
open SteadyCinePro.xcodeproj
```
Select your Apple Team in **Signing & Capabilities**, connect your iPhone, and press **Run (`Cmd+R`)**.

### Option 2 — From Windows (via GitHub Actions + Sideloadly / AltStore)
1. Push this folder to a GitHub repository.
2. Run the **Build iOS App (Unsigned IPA)** workflow in the **Actions** tab.
3. Download the `SteadyCinePro-unsigned-ipa` artifact.
4. Sign and install `SteadyCinePro-unsigned.ipa` onto your iPhone using **Sideloadly** or **AltStore** on Windows.
