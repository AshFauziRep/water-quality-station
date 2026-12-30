#Smart City Water Quality Monitoring System

An IoT solution that continuously monitors **pH** and **turbidity** levels in real time, executes an automated **Sense → Decide → Act** safety loop with a motorized shut-off valve, a **Flutter app** to monitor the changes and an interactive **3D Model** to demeonstrate the usage.

---

## Project Overview & Motivation

Cities often rely on slow, manual water sampling that misses pollution events—such as illegal chemical dumping in storm drains, construction mud runoff, or rusty supply pipes.

This project plans to deploy at urban water points. It continuously measures **pH** and **turbidity**, which it will then react to keep residents and maintenance teams informed online.

---

## System Architecture (`Sense → Decide → Act`)

1. **Physical Edge Layer (`Maker Feather AIoT S3`):**
   - The **pH** and **turbidity** sensors.
   - The **Red, Yellow, and Green LEDs** for visual feedback.
   - The **SG90 micro servo motor** to represent the shut-off valve.
2. **Cloud Data Layer (`Firebase Realtime Database`):**
   - Eliminates the need for a dedicated backend server or MQTT broker.
3. **User Application Layer (`Flutter`):**
   - Live monitoring dashboard for **Civilian** and **Admin/Maintenance** users.
   - **Live 3D Model** accessible to both roles.

---

## Features

- **Autonomous Sensor** Reads live pH and turbidity values every 2 seconds.
- **Automated Safety Valve**
  - **SAFE (Green LED):** Valve **OPEN (`0°`)** — normal water supply.
  - **MODERATE (Yellow LED):** Warning state — valve remains open, then **closes (`90°`) after 10 minutes** if the condition persists.
  - **UNSAFE (Red LED):** Valve **CLOSES (`90°`) immediately** to protect downstream households.
- **Manual Override with Timer**
  - Toggle `autoMode` off from the Flutter app and open the valve for **10–60 minutes** (in 10-minute increments) or manually close it.
- **Live 3D Model**
  - Interactive model showing an underground cutaway pipe network supplying houses, animated water flow droplets, sensor probes, status LED, and a brass ball shut-off valve.

---

## Hardware & Pinout

| Component | Board Pin / GPIO |
| :--- | :--- |
| **Microcontroller** | Cytron Maker Feather AIoT S3 (ESP32-S3) |
| **Turbidity Sensor** | `A3` |
| **pH Sensor** | `A5` |
| **Red LED (Unsafe)** | Pin `6` |
| **Yellow LED (Moderate)** | Pin `9` |
| **Green LED (Safe)** | Pin `10` |
| **SG90 Servo Signal** | Maker Port `DA` (`GPIO 42`) |
| **VP Power Enable** | `GPIO 11` (`HIGH` in `setup()`) |

---

## Project Structure

```text
├── arduino/
│   └── water_station.ino 
├── lib/
│   ├── main.dart       
│   └── water_3d_modal.dart 
├── web/
│   ├── index.html
│   └── station_3d.html 
└── README.md
```

---

## Firebase Realtime Database Schema

Create a **Firebase Realtime Database** and add these exact keys at the **root node** (`/`). The firmware, Flutter app, and 3D Model all read and write to this same node:

```json
{
  "ph": 7.12,
  "turbidity": 4.5,
  "autoMode": true,
  "valveOpen": true,
  "overrideMinutes": 0,
  "overrideUntil": 0
}
```

| Field | Type | Default | Description |
| :--- | :--- | :--- | :--- |
| `ph` | `number` | `7.12` | Live pH reading pushed by the Maker Feather every 2 seconds. |
| `turbidity` | `number` | `4.5` | Live turbidity reading (NTU) pushed by the Maker Feather every 2 seconds. |
| `autoMode` | `boolean` | `true` | `true` = autonomous Green/Yellow/Red sensor rules. `false` = manual override from Flutter. |
| `valveOpen` | `boolean` | `true` | `true` = valve OPEN (`0°`). `false` = valve CLOSED (`90°`). |
| `overrideMinutes` | `number` | `0` | Duration selected in the Flutter manual override dialog (`10`–`60` min). |
| `overrideUntil` | `number` | `0` | Timestamp marking when the manual override timer expires. |

---

## Getting Started

### 1. Firebase Setup
1. Go to the [Firebase Console](https://console.firebase.google.com/) and create a new project.
2. Open **Build → Realtime Database** and click **Create Database**.
3. Under the **Data** tab, add the root JSON fields shown in the **Database Schema** section above.
4. Copy your database URL and append **`/.json`** to the end:
   ```text
   https://<your-project-id>-default-rtdb.<region>.firebasedatabase.app/.json
   ```
5. *(For testing/demo only)* Set your Realtime Database **Rules** to allow read/write access during development:
   ```json
   {
     "rules": {
       ".read": true,
       ".write": true
     }
   }
   ```
   *(Remember to lock down your database rules before production deployment.)*

### 2. Arduino Setup
1. Open the firmware sketch (`arduino/water_station.ino`) in the **Arduino IDE**.
2. Install the required board package and libraries:
   - **ESP32** board package (select **Cytron Maker Feather AIoT S3**)
   - `ESP32Servo`
   - Built-in: `WiFi`, `WiFiClientSecure`, `HTTPClient`
3. Update your **2.4 GHz Wi-Fi credentials** and **`FIREBASE_URL`**:
   ```cpp
   const char* WIFI_SSID = "YOUR_2.4GHZ_WIFI_SSID";
   const char* WIFI_PASSWORD = "YOUR_WIFI_PASSWORD";
   const char* FIREBASE_URL = "https://<your-db>.firebasedatabase.app/.json";
   ```
4. Upload the sketch to your Maker Feather AIoT S3.
5. Open the **Serial Monitor (`115200` baud)** and verify that both **`GET code: 200`** and **`PATCH code: 200`** print every 2 seconds.

### 3. 3D Modal
1. Open `web/station_3d.html`.
2. Replace `YOUR_FIREBASE_DB_URL` near line 38 with your exact Firebase Realtime Database `.json` URL (same URL used in the Arduino sketch).

### 4. Flutter App Setup
1. Install dependencies:
   ```bash
   flutter pub get
   ```
2. Run the app in Chrome (a full restart is required whenever `web/station_3d.html` changes):
   ```bash
   flutter run -d chrome
   ```
3. Tap the floating **3D Valve** nozzle button in the bottom-right corner to inspect the live 3D water station model from either the **Civilian** or **Admin** view.
