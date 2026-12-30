# IoT Water Quality Monitoring & Automated Shut-Off System

An end-to-end IoT solution that continuously monitors **pH** and **turbidity** levels in real time, automatically controls a motorized shut-off valve based on water safety thresholds, syncs bi-directionally with **Firebase Realtime Database**, and provides both a **Flutter Web/Mobile app** (Civilian & Admin/Maintenance views) and an interactive **3D Digital Twin** built with **Three.js**.

---

## Features

- **Autonomous Sensor Monitoring:** Reads live pH and turbidity values every 2 seconds on the **Maker Feather AIoT S3** (ESP32-S3).
- **Automated Safety Valve Logic:**
  - **SAFE (Green LED):** Valve **OPEN (`0°`)** — normal water supply.
  - **MODERATE (Yellow LED):** Warning state — valve remains open, then **closes (`90°`) after 10 minutes** if condition persists.
  - **UNSAFE (Red LED):** Valve **CLOSES (`90°`) immediately** to protect downstream households.
- **Manual Override with Timer (Admin/Maintenance):**
  - Toggle `autoMode` off from the Flutter app and open the valve for **10–60 minutes** (in 10-minute increments) or manually close it.
  - Bi-directional sync with Firebase guarantees the hardware obeys the override without overwriting Flutter state.
- **Live 3D Digital Twin (`station_3d.html`):**
  - Interactive Three.js visualization showing an underground cutaway pipe network supplying 3 houses, animated water flow droplets, sensor probes, status LED, and a brass ball shut-off valve with a blue lever handle.
  - Embedded directly inside the Flutter app via a floating **3D Valve** nozzle button accessible to both **Civilian** and **Admin** users.
  - Polls Firebase every 1.5 seconds to mirror real-time hardware states.

---

## Hardware & Pinout

| Component | Board Pin / GPIO |
| :--- | :--- |
| **Microcontroller** | Maker Feather AIoT S3 (ESP32-S3) |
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
│   └── water_station.ino          # ESP32-S3 firmware (sensors, servo, LEDs, Firebase HTTPS)
├── lib/
│   ├── main.dart                  # Flutter app (Civilian & Admin views, manual override dialog)
│   └── water_3d_modal.dart        # Popup dialog embedding the Three.js 3D view
├── web/
│   ├── index.html
│   └── station_3d.html            # Live Firebase-synced 3D digital twin (Three.js)
└── README.md
