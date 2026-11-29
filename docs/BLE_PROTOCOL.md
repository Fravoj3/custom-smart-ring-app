# R11M Smart Ring — Verified BLE Protocol & Communication Findings

This document summarizes the Bluetooth Low Energy (BLE) protocol and firmware behavior observed and verified on the **R11M** smart ring (`zhuhai_jieli` Jieli SoC, firmware `2.18`, `deviceId=163`, advertised as `R11M B382`).

> Note: Despite looking similar to Colmi rings, the R11M does **not** use the Colmi protocol. It uses the **Yucheng `be940000` (`ycbtsdk`)** protocol.

---

## Connection & Security

- **No OS Pairing / Bonding / Encryption Required:** `02 01` (`SupportFunction`) flags confirm `ISHASENCRYPTION=0` and `ISHASCREATEBOND=0`. Connect directly over GATT without triggering OS pairing dialogs.
- **Confirmed Capabilities:**
  - **Supported:** Battery & charging state, clock sync, auto-monitoring interval, live & historical HR, SpO2, BP (calibrated estimate), steps/sport intervals, and sleep stages.
  - **Not in Hardware/Firmware:** Skin temperature sensor, native HRV, respiratory rate, ECG, and raw PPG waveforms (`03 02` returns `0xFC`).

---

## GATT Services & Characteristics

| Purpose | UUID | Properties | Notes |
| :--- | :--- | :--- | :--- |
| Primary Service | `be940000-7333-be46-b7ae-689e71722bd5` | — | Yucheng command & history service |
| Command Char | `be940001-7333-be46-b7ae-689e71722bd5` | Write Without Response, Notify/Indicate | Send commands & receive acks/history |
| Live Data Char | `be940003-7333-be46-b7ae-689e71722bd5` | Notify/Indicate | Live HR/SpO2/BP & history data chunks |
| OTA / DFU Char | `be940002-7333-be46-b7ae-689e71722bd5` | Write Without Response | **Never write to this** |
| WeChat Sport Service | `0000fee7-0000-1000-8000-00805f9b34fb` | — | Passive step counter service |
| WeChat Step Char | `0000fea1-0000-1000-8000-00805f9b34fb` | Read, Notify/Indicate | Cumulative daily steps/distance/kcal |

### Safety Rules
Never write to:
- `be940002-...` (OTA/DFU)
- Group `0x0A` (`OtaDevice`) or Group `0x08` (`Factory`)
- History delete opcodes (`05 40`–`05 44`)

---

## Packet Framing & CRC

Every packet on `be940001` and `be940003` uses:

```text
[group: u8][cmd: u8][length: u16 LE (total = 6 + payload)][payload: N bytes][crc16: u16 LE]
```

- **CRC:** CRC-16/CCITT-FALSE (polynomial `0x1021`, init `0xFFFF`, no reflection, no final XOR) computed over bytes `0 .. length - 3`.
- **Status replies:** `0x00` = OK, `0xFC` = unsupported.
- **Timestamps:** `u32 LE` seconds since `2000-01-01 00:00:00` in **ring-local time**.

---

## Key Commands (`be940001`)

- **Set Time (`01 00`):** `year(u16 LE), month(1–12), day(1–31), hour, min, sec, weekday(Mon=0..Sun=6)`
- **Auto-Monitor (`01 0c`):** `enabled(0/1), interval_min(u8)` (default `30`; `15` gives smoother overnight HR at higher battery cost)
- **DeviceInfo / Battery (`02 00`):** req `b"GC"` (`47 43`) → `id(u16 LE), subVer(u8), mainVer(u8), batState(u8: 0=normal, 1=low, 2=charging, 3=full), batteryPct(u8), bind(u8), sync(u8)`
- **SupportFunction (`02 01`):** req `b"GF"` (`47 46`) → 22+ byte capability bitmask
- **DeviceName (`02 03`):** req `b"GP"` (`47 50`) → null-terminated ASCII (`"R11M\0"`)
- **Real Sport Stream (`03 09`):** `enabled(1/0), interval_s(u8)` — streams live steps while foregrounded; **must be disabled when backgrounding**
- **NowStep (`02 0c`):** Reads current step/distance/calorie snapshot
- **Live Measurement (`03 2f`):** `start_stop(1/0), type(0=HR, 1=BP, 2=SpO2)`
  - Live data arrives on `be940003`: `06 01` HR (`bpm`), `06 02` SpO2 (`%`), `06 03` BP (`[SBP, DBP, HR]`).
  - Ring ends test with `04 0e`; acknowledge with `frame(0x04, 0x0e, [0x00])`.

---

## Group `05` Non-Destructive History Sync (3-Step Flow)

1. Send `frame(0x05, queryCmd)` with empty payload.
   - If reply payload length `< 10` (e.g. `00 00`), bucket is empty.
   - If length `>= 10`, reply header is `<HII` (`recordCount`, `totalPackets`, `totalBytes`).
2. Concatenate all incoming `05 <dataCmd>` chunk payloads into one buffer (no per-chunk ACK).
3. On `05 80` (`<HHH`: `packetCount`, `expectedBytes`, `expectedCrc16`):
   - Verify CRC-16/CCITT-FALSE over the assembled buffer.
   - Reply `frame(0x05, 0x80, [0x00])` if valid, else `[0x04]`.
   - Never send `05 40`–`05 44` delete opcodes; leaving records on the ring keeps sync non-destructive across multiple devices.

### Active History Buckets & Binary Layouts

| Bucket | Query | Data Cmd | Binary Layout |
| :--- | :--- | :--- | :--- |
| Steps/Sport | `05 02` | `05 11` | `14B` (`<IIHHH`): `start_s, end_s, steps, distance_m, calories` |
| Sleep | `05 04` | `05 13` | `20B` header (`[2..3]` blockLen, `[4..7]` start_s, `[8..11]` end_s; if `[12..13]==0xFFFF`, `[14..19]` are REM/deep/light in seconds, else minutes) + `8B` stages (`type u8, start_s u32 LE, dur_s u24 LE`). Codes: `241`=Deep, `242`=Light, `243`=REM, `244`=Awake |
| Heart Rate | `05 06` | `05 15` | `6B` (`<IBB`): `timestamp_s, type, bpm` |
| HistoryAll | `05 09` | `05 18` | `20B`: `0..3` start_s, `4..5` steps (`u16`), `6` HR, `7` SBP, `8` DBP, `9` SpO2 (remaining bytes unused/0 on R11M) |

---

## Practical Observations & Battery Findings

- **Connection Priority (`highPerformance` vs `balanced`):** Keeping `BleConnectionPriority.highPerformance` active after connecting (~7.5–15 ms interval) drains the ring overnight (~6–10 hours). Elevating to `highPerformance` only during Group `05` transfers and immediately dropping back to `BleConnectionPriority.balanced` preserves multi-day battery life.
- **`03 09` Live Sport Stream & `fea1` Behavior:** `03 09` actively wakes the ring at the requested interval and should be turned off when the app leaves the foreground. Also, `05 11` sport buckets flush periodically (~30 min), so live `fea1` deltas must be anchored against flushed `05 11` increments rather than reset blindly on manual sync.
- **Auto-Monitor Interval:** `30 min` matches the stock app's multi-day battery behavior; `15 min` doubles overnight optical LED wakeups.
