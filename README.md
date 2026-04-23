# ATLAS — Adaptive Traffic Light AI System

Flutter Web panel for configuring, managing, and monitoring a smart traffic light system powered by Google Gemini AI.

## Features

- **Interactive Map** — Google Maps background (2D/Satellite/Terrain/Hybrid) with surveillance camera filter overlay and vignette effect
- **Hub Management** — Add, configure, and monitor traffic hubs with cameras and traffic lights
- **AI Traffic Analysis** — Gemini 2.0 Flash analyzes camera feeds to count vehicles (special, regular, heavy) per traffic light zone
- **Adaptive Switching** — Dynamic traffic light timing calculated from real-time vehicle data with emergency vehicle priority
- **Overlay Zone Editor** — Draw colored polygon zones on camera feeds to map road sections to traffic lights
- **24h State History** — Automatic storage and cleanup of hub/traffic light states
- **Draggable Panels** — Floating, collapsible, movable UI panels over the map

## Architecture

```
lib/
├── main.dart                    # Entry point
├── models/                      # Data models
│   ├── hub.dart                 # Hub (road segment board)
│   ├── traffic_light.dart       # Traffic light
│   ├── analysis_result.dart     # AI analysis response
│   ├── hub_state_record.dart    # 24h state snapshots
│   └── notification_item.dart   # Alert notifications
├── providers/
│   └── app_state.dart           # Central state management
├── services/
│   ├── gemini_service.dart      # Gemini AI integration
│   ├── storage_service.dart     # SharedPreferences persistence
│   └── traffic_calculator.dart  # Traffic light timing formulas
├── screens/
│   └── map_screen.dart          # Main map screen
├── widgets/
│   ├── draggable_panel.dart     # Reusable floating panel
│   ├── status_bar.dart          # Bottom status bar
│   ├── panels/
│   │   ├── hub_list_panel.dart      # Left panel: hub list
│   │   ├── hub_detail_panel.dart    # Hub configuration dialog
│   │   ├── map_controls_panel.dart  # Bottom-right: map view switch
│   │   └── notifications_panel.dart # Top-right: notifications
│   └── overlays/
│       ├── camera_filter_overlay.dart # CCTV filter + vignette
│       └── overlay_editor.dart        # Zone drawing editor
└── utils/
    ├── constants.dart           # Colors, defaults
    └── theme.dart               # App theme
```

## Setup

### Prerequisites

- Flutter SDK 3.11+
- Google Maps API Key (with Maps JavaScript API enabled)
- Gemini API Key (from Google AI Studio)

### Configuration

Create a `.env` file in the project root:

```
GOOGLE_MAPS_API_KEY=your_google_maps_api_key
GEMINI_API_KEY=your_gemini_api_key
AI_TEST_MODE=false
```

- `AI_TEST_MODE=true` — skip real Gemini API calls and use a built-in deterministic test response (camera `Latest Feed` still works).
- `AI_TEST_MODE=false` — send frames to Gemini normally.

Update `web/index.html` — replace `GOOGLE_MAPS_API_KEY_PLACEHOLDER` with your actual Google Maps API key.

### Run Locally

```bash
flutter pub get
flutter run -d chrome
```

### Deploy to Google Cloud Run

```bash
# Build and deploy using Cloud Build
gcloud builds submit --config=cloudbuild.yaml \
  --substitutions=_GOOGLE_MAPS_API_KEY=your_key

# Or deploy manually
docker build --build-arg GOOGLE_MAPS_API_KEY=your_key -t atlas .
docker run -p 8080:8080 atlas
```

## Tech Stack

- **Frontend**: Flutter Web
- **AI**: Google Gemini 2.0 Flash (via `google_generative_ai`)
- **Maps**: Google Maps (via `google_maps_flutter_web`)
- **State**: Provider
- **Storage**: SharedPreferences (browser localStorage)
- **Deployment**: Google Cloud Run + Nginx
