# Custom vibecoded R11M smart ring monitor app

I created this app inspired by NOTHING UI for my cheap chinease ring R11M whose app required google account and recently added google ads. For this and also privacy concerns I wanted to create my own app without the knowlage how to communicate with bluetooth devices and how to comunicate specifically with this ring. That was made possible due to the AI advancemets, we decompiled the original app and gathered how the app comunicates. I also wanted it to have custom widgets on my computer and my phone. Because it can be connected to only one device at a time, there is a functionality to sync multiple devices when they are bot on the same network.

Built with **Flutter** for **Linux (Fedora)** and **Android**.

- **Zero cloud, zero accounts, zero telemetry.** All health data stays on your devices.
- **Non-destructive ring sync.** History is read without deleting it from the ring, so syncing across multiple devices is safe.
- **PC ↔ Phone sync.** Keeps your health data, daily steps, tags, and calibration settings in sync across devices.
---

## Screenshots

### Mobile App (Android)
| Today | Sleep | Heart | Activity |
| :---: | :---: | :---: | :---: |
| ![Android Main Screen](imgs/android%20main%20screen.png) | ![Android Sleep](imgs/android%20sleep.png) | ![Android Heart Monitor](imgs/android%20hearth%20monitor.png) | ![Android Activity Page](imgs/android%20activity%20page.png) |

### Widgets (Android & Fedora KDE Plasma 6)
| Android Home Screen Widgets | Fedora KDE Plasma 6 Desktop Widgets |
| :---: | :---: |
| ![Android Widgets](imgs/android%20widget.png) | ![Fedora Widgets](imgs/fedora%20widgets.png) |

---

## Features

### Health & Analytics
- **Today Dashboard:** Daily state summary, activity and recovery rings (Move, Steps, Sleep), compact metric tiles, and **Context Tags** with a month calendar popup (`Alcohol`, `Hard Workout`, `Late Meal`, `Travel`, `Sick`, `Battery Out`).
- **Sleep Analysis:** Sleep stage timeline (Deep / REM / Light / Awake), sleep score, efficiency, and resting heart rate.
- **Heart & Vitals:** Live heart rate, blood pressure, and SpO2 measurement, 24-hour heart rate chart, and Week/Month comparison charts.
- **Activity & Pace:** Live step counter, walking speed, speed zones, and Day/Week/Month step charts.
- **Personal Baselines & Illness Watch:** Learns your normal overnight heart rate baseline over 14 nights and flags elevated strain or early illness signs, automatically excluding tagged days and low-battery/battery-out nights.

### Multi-Device & Background Sync
- **Easy Peer Pairing:** Automatically discovers your other device on the same Wi-Fi and pairs with a 6-digit code, recovering automatically if IP addresses change.
- **Syncthing Support:** Optional folder-based sync between devices.
- **Background Sync:** Periodically syncs ring and peer data even when the app is closed (can be toggled off in Settings).

### Home Screen & Desktop Widgets
- **Android Home Screen Widgets:** Recovery Rings, Heart, Activity, and Sleep widgets.
- **KDE Plasma 6 Desktop Widgets:** Matching desktop widgets for Fedora.

---

## Hardware & BLE Protocol

For Bluetooth / GATT reverse-engineering findings, protocol details, binary layouts, and battery findings, see **[docs/BLE_PROTOCOL.md](docs/BLE_PROTOCOL.md)**.

---

## Getting Started

### Prerequisites
- Flutter SDK
- **Linux:** `clang`, `cmake`, `ninja-build`, `pkg-config`, `libgtk-3-dev`, `libsqlite3-dev`, BlueZ
- **Android:** Android SDK / ADB with USB debugging enabled
- **KDE Plasma 6 (optional, for desktop widgets):** `kpackagetool6`, `plasma5support`

### Run Tests

```bash
flutter pub get
flutter analyze && flutter test
```

### Run on Fedora Linux

```bash
flutter run -d linux
# Or build a release bundle:
flutter build linux --release
```

If using Fedora's firewall and pairing from Phone → PC:
```bash
sudo firewall-cmd --add-port=48231/tcp --permanent
sudo firewall-cmd --reload
```

### Install KDE Plasma 6 Widgets

```bash
./scripts/install_plasma_widgets.sh
```
Then right-click your KDE Plasma desktop → **Add Widgets** → search `R11M`.

### Run on Android

```bash
flutter run -d <DEVICE_ID>
```
Long-press your Android home screen → **Widgets** → **R11M Health** to add Recovery Rings, Heart, Activity, or Sleep widgets.

---

## License

Private / personal hardware companion project. See repository for license details if published.
