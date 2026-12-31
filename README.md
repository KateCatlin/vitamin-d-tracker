# ☀️ Vitamin D Tracker

[Support](SUPPORT.md) · [Privacy Policy](PRIVACY.md)

A native iPhone app that helps you estimate your current vitamin D level over time using lab results, daily supplementation, geographic and seasonal baselines, Fitzpatrick skin type, and tracked sun exposure sessions.

> **⚠️ Disclaimer:** This app provides estimates only. It is **not medical advice** and should not be used for diagnosis or treatment. Please consult a healthcare professional for interpretation of vitamin D levels, supplementation, and sun exposure guidance.

---

## Features

- **Onboarding flow** — City selection → Fitzpatrick skin type → optional lab result → supplement dose & type (D2/D3) → medical disclaimer
- **Dashboard** — Current estimated vitamin D level, whether it’s trending up or down, and a chart with one point per day for up to 30 days. Also shows your baseline, with an explanation, and your supplement
- **Sun session tracking** — Live timer with estimated vitamin D production adjusted for skin type, UV risk indicator, and skin-type-aware overexposure alerts
- **History** — Add time outside after the fact, mark days you did not take your supplement, and change the dose for a single day
- **Claude** — Optionally add sun sessions and update your supplement by telling Claude. This is a private test for now
- **Settings** — Update Fitzpatrick skin type, enter new lab results, change supplement dose/type, and view model assumptions
- **Daily catch-up** — Recalculate missed days when the dashboard loads or refreshes
- **Beautiful design** — Light, bright, minimal UI with soft cards, rounded corners, and a sunlight-inspired yellow & sky-blue palette

## How the Estimate Is Calculated

The dashboard estimates serum **25-hydroxyvitamin D (25(OH)D)** in ng/mL. A lab result is a measurement. Values projected forward from it, the baseline, and the session totals are estimates. **The model has not been clinically validated for individual predictions.** The studies below explain the biology and provide comparisons. The linked Swift files define the app’s coefficients and calculations.

### 1. Start from a lab result or a baseline

Entering a lab result sets the estimate on the test date. The app divides nmol/L by 2.496 to get ng/mL, then replays each calendar day **after** the test through today. A test dated today receives no extra daily update. Without a test, onboarding starts at today’s baseline. Confidence labels are app rules, not statistical intervals.

See [lab units](Sources/VitaminDTrackerCore/Models/VitaminDTestResult.swift), [onboarding](VitaminDTracker/ViewModels/OnboardingViewModel.swift), [lab entry](VitaminDTracker/ViewModels/SettingsViewModel.swift) and [daily updates](Sources/VitaminDTrackerCore/Services/DailyUpdateService.swift). The [NIH vitamin D fact sheet](https://ods.od.nih.gov/factsheets/VitaminD-HealthProfessional/) explains the blood marker and assay variability.

### 2. Advance one calendar day

```text
r = 1 − 2^(−1/21) ≈ 0.03247
effective_IU = daily_plan_IU × (1 for D3, 0.5 for D2)
today = max(0, yesterday × (1 − r)
               + baseline_today × r
               + (effective_IU / 1000) × 10 × r
               + sun_input_today)
```

All contributions to the level are in ng/mL. The app selects the latest plan effective on or before each simulated day. With no active plan, or on a day marked as not taken, the supplement term is zero. A dose edited for one day replaces the plan’s dose on that day only. With no home location the background term is zero.

**Example.** At 25 ng/mL with a 25 ng/mL baseline, decay and background cancel. A plan of 1,000 IU/day of D3 adds about 0.325 ng/mL on the first simulated day with no logged sun. Holding those inputs constant, the estimate approaches 35 ng/mL. This illustrates the arithmetic, not a dose recommendation.

| Model choice | What the evidence supports |
|---|---|
| One 21-day half-life | [Jones et al. (2014)](https://pubmed.ncbi.nlm.nih.gov/24885631/) measured different half-lives for the two metabolites. The app simplifies both to one decay rate. |
| Linear rise of 10 ng/mL per 1,000 IU/day of D3 at equilibrium | [Heaney et al. (2003)](https://pubmed.ncbi.nlm.nih.gov/12499343/) reported about 0.70 nmol/L per additional µg/day, equivalent to roughly **7 ng/mL** per 1,000 IU/day in that study. The app assumes a larger response. |
| D2 receives half the D3 credit | [Tripkovic et al. (2012)](https://pubmed.ncbi.nlm.nih.gov/22552031/) found an overall D3 advantage that varied by dosing schedule. The review does not establish a universal 50% daily factor. |

Implementation lives in [VitaminDModel](Sources/VitaminDTrackerCore/Services/VitaminDModel.swift), [ModelingAssumptions](Sources/VitaminDTrackerCore/Models/ModelingAssumptions.swift) and [SupplementPlan](Sources/VitaminDTrackerCore/Models/SupplementPlan.swift).

### 3. Recalculate the background for each day

The baseline represents diet and incidental sun. For latitude in degrees and day of year starting at 1, the app computes:

```text
latitude_term = clamp(−0.333 × (abs(latitude) − 30), −12, 8)
peak_day = 172 north of or on the equator, 354.5 south
season = 8 × min(abs(latitude) / 50, 1) × cos(2π × (day − peak_day) / 365.25)
raw = 25 + latitude_term + season
baseline = clamp(2 + max(raw − 2, 0) × skin_factor, 5, 60)
```

The app reserves 2 ng/mL for diet before scaling the remainder. Fitzpatrick types I–VI use 1.20, 1.00, 0.75, 0.55, 0.35 and 0.20 respectively, with 0.65 for unknown type. These are app assumptions. Logged sessions add to this background, so recording routine exposure can double-count it.

[Webb, Kline & Holick (1988)](https://pubmed.ncbi.nlm.nih.gov/2839537/) studied latitude and winter sunlight. [NIH](https://ods.od.nih.gov/factsheets/VitaminD-HealthProfessional/) discusses diet, season and pigmentation. The numerical curve and multipliers come from [BaselineEstimator](Sources/VitaminDTrackerCore/Services/BaselineEstimator.swift) and [FitzpatrickSkinType](Sources/VitaminDTrackerCore/Models/FitzpatrickSkinType.swift).

### 4. Estimate UV during a sun session

The session screen starts with a clear-sky estimate and requests the current UV index from [Apple WeatherKit](https://developer.apple.com/weatherkit/) for the selected location. Starting a session checks again. During tracking, the app checks at most once every five minutes. Successful readings are cached for 15 minutes by coordinates rounded to 0.01°. A check can reuse a cached reading. Failed requests fall back to the clear-sky model.

The app splits recorded intervals at sample changes and local midnight, with steps of at most 60 seconds. At each midpoint it estimates solar elevation from latitude, longitude, UTC and day of year. The [NOAA solar calculator](https://gml.noaa.gov/grad/solcalc/) provides background on solar geometry. The app’s simplified clear-sky curve is `12 × max(0, sin(elevation))^2.5`.

- **Apple Weather.** When the clear-sky UV at the reading time is positive, multiply the reading by `min(2, clear_now / clear_at_reading)`. Otherwise keep the reading in daylight and use zero at night. The cloud slider has no effect on these samples.
- **Estimated UV.** Multiply the midpoint clear-sky value by `1 − 0.75 × cloud_fraction`, with the fraction between 0 and 1. This is an approximation. Neither path reconstructs unobserved weather between readings.

See [UVIndexProvider](VitaminDTracker/Services/UVIndexProvider.swift), [SunSessionViewModel](VitaminDTracker/ViewModels/SunSessionViewModel.swift) and [Apple Weather data sources](https://weatherkit.apple.com/legal-attribution.html).

### 5. Convert exposure to an estimate, then release it over time

[The version 2 model](Sources/VitaminDTrackerCore/Services/SolarDoseModel.swift) keeps skin-reddening dose (SED), vitamin D–weighted dose (SDD), oral-equivalent IU and serum input separate.

1. **UV dose.** Each step adds `0.015 × effective_UVI × minutes` standard erythema doses. For vitamin D, multiply this by a spectral ratio and a separate pigmentation factor when skin is exposed. The ratio is zero below or at the horizon. In daylight it interpolates from 0.5 near the horizon to 1.2 at 21.5° and 2 at 68.4°, then stays at 2. This approximates examples in [CIE 209:2014, Table 1 and §2.4.2](https://files.cie.co.at/cie209_2014.pdf). [Young et al. (2021)](https://pubmed.ncbi.nlm.nih.gov/34580202/) discuss uncertainty in the action spectrum.
2. **Pigmentation.** Session factors are 1 for types I and II, then decrease linearly to 1/1.3 for VI. Unknown type uses the midpoint of the two extremes. [Young et al. (2020)](https://pubmed.ncbi.nlm.nih.gov/31883961/) compared types II and VI. The interpolation and unknown-type default are app choices. These factors differ from the baseline multipliers.
3. **Daily saturation.** Let `D` be prior weighted dose that day and `d` the new step’s weighted dose, zero if no skin is exposed. Each step adds `3200 × exposed_fraction × 7.5 × exp(−D/7.5) × (1 − exp(−d/7.5))` equivalent IU. Sessions share the dose accumulator for the same recorded day. The [session location](Sources/VitaminDTrackerCore/Models/HomeLocation.swift) supplies the time zone, with a longitude-based fallback. The whole-body asymptote is 24,000 equivalent IU. The scale and saturation curve are provisional. [Bøgh et al. (2011)](https://pubmed.ncbi.nlm.nih.gov/21039402/) studied exposed area and dose, and [Webb et al. (2021)](https://pubmed.ncbi.nlm.nih.gov/34519278/) reviewed UV dose response.
4. **Delayed input.** Each completed exposure day contributes `equivalent_IU × 10 × r / 1000` ng/mL in total before subsequent decay. On day `n ≥ 1` after exposure, the fraction released is `(1 − exp(−1/7)) × exp(−(n−1)/7)`. The app sums releases from all completed sessions. The seven-day time constant and oral equivalence are modeling assumptions. Stopping a new session adds no immediate dose to the blood estimate. Older sessions without versioned samples retain their saved gain on their start day during replay.

**UV warnings.** UV 3 is the app’s entry rule. “Time to Burn” divides the skin-type threshold by the current dose rate. It gives a full-threshold duration at constant UV, not a countdown or a guarantee of safety. The alert separately compares accumulated session SED with the threshold. [UVRiskCalculator](Sources/VitaminDTrackerCore/Services/UVRiskCalculator.swift) and [FitzpatrickSkinType](Sources/VitaminDTrackerCore/Models/FitzpatrickSkinType.swift) define these rules. See [MODELING.md §6](MODELING.md#6-sun-exposure-model-version-2) for additional examples and research context.

## Project Structure

```
vitamin-d-tracker/
├── Sources/VitaminDTrackerCore/    # Core estimation model (standalone SPM library)
├── VitaminDTracker/                # SwiftUI iPhone app
│   ├── Views/                      # Onboarding, Dashboard, Sun Session, Settings
│   ├── ViewModels/                 # MVVM ObservableObject view models
│   └── ...
├── Tests/                          # Core model tests
├── MODELING.md                     # Scientific model documentation
└── README.md
```

### Architecture

- **Swift + SwiftUI** — Modern native Apple stack
- **MVVM** — `ObservableObject` view models with clear separation of concerns
- **SPM library** — Business logic lives in `VitaminDTrackerCore`, testable on Linux without Xcode
- **Local persistence** — `Codable` JSON in Keychain for profiles, labs and versioned sun samples; `UserDefaults` for other settings. No account or cloud sync, unless you connect Claude
- **Dated plans** — Lab entry can replay earlier days using the supplement history and current profile.

### Related repo

[**sunlevel-connect**](https://github.com/KateCatlin/sunlevel-connect) is the online service behind **Connect to Claude**. Claude sends it a sun session or supplement change, and the app collects it through [ClaudeConnection](VitaminDTracker/Services/ClaudeConnection.swift). That repo is private during the test, so the link only works for collaborators. The app works fully without it. The [privacy policy](PRIVACY.md) covers what the service holds.

## Getting Started

### Prerequisites

- **macOS** 14.0 or later
- **Xcode** 15.0 or later
- An Apple Developer account (for running on a physical device)

### Setup

1. **Clone the repository:**

   ```bash
   git clone https://github.com/KateCatlin/vitamin-d-tracker.git
   cd vitamin-d-tracker
   ```

2. **Open in Xcode:**

   ```bash
   open VitaminDTracker.xcodeproj
   ```

   To work on the core library alone, open the Swift package instead.

   ```bash
   open Package.swift
   ```

3. **Select an iPhone simulator or device** in Xcode’s toolbar. The app targets iPhone only.

4. **Build and run** with `⌘R`.

5. **Enable WeatherKit** for live UV readings. The app target includes the entitlement. In [Apple Developer](https://developer.apple.com/help/account/services/weatherkit/), enable WeatherKit under both **App Services** and **App Capabilities** for the signing team's App ID, then rebuild with a regenerated provisioning profile. Without this the app silently falls back to the offline clear-sky model — fully functional, just blind to today's actual cloud cover.

### Running Tests

Run the full test suite from the command line:

```bash
swift test
```

Or use `⌘U` in Xcode. The suite covers decay half-life correctness, D2/D3 differential behavior, forward-only supplement changes, multi-day catch-up idempotency, background-input convergence, sun exposure diminishing returns, SED overexposure thresholds, unit conversions (ng/mL ↔ nmol/L), baseline latitude/seasonal/skin-type effects, and Fitzpatrick skin type modeling.

## When daily updates run

The [dashboard](VitaminDTracker/Views/Dashboard/DashboardView.swift) checks for missed days when it appears or you pull to refresh. [DashboardViewModel](VitaminDTracker/ViewModels/DashboardViewModel.swift) uses the saved estimate and applies any missing calendar days. Finishing a version 2 session also checks for missed days. There is no scheduled midnight background task. If the app stays open overnight, refresh the dashboard to run the check.

## Correcting past days

**Edit Past Days** on the dashboard covers the last 14 days. A past session uses recorded hourly UV from Apple Weather, or the clear-sky model with the cloud slider when that is unavailable. A session can be in any listed city, with its time on that city’s clock. Weather UV comes as whole numbers, so a daytime reading of 0 uses the clear-sky value, up to 0.25. Overlapping sessions are rejected so sunlight is not counted twice. A dose edited for one day is that day’s total, and can be a different type than the plan. Changing the plan from a past day also corrects the days since. After a change, [HistoryReplay](Sources/VitaminDTrackerCore/Services/HistoryReplay.swift) reruns the recorded days since the last lab result or onboarding, keeping the dose and background recorded for each day.

## Analytics

The app uses a lightweight local analytics approach:

- **App Store Connect** is the primary source for download counts and install data
- **In-app tracking** records local event counts for app opens, onboarding completions, sun session starts/completions, lab result entries, and supplement updates
- **No personal health data is included in analytics**
- **No third-party analytics SDKs** are included by default

To add remote analytics (e.g., TelemetryDeck, PostHog, or similar privacy-conscious providers), extend `AnalyticsService.swift`.

## Known Limitations

- **Individual variation.** The app uses fixed coefficients and treats entered labs as exact. It does not fit responses to body weight, absorption or assay variability. The supplement term has no upper bound. Extreme inputs can produce unrealistic estimates.
- **Location and weather.** Replaying past days uses the current home location and skin type. The clear-sky model omits local ozone, altitude and aerosols. The app relies on reported exposed area and cannot measure the UV reaching a person’s skin.
- **Timing.** The serum estimate responds gradually to the moving baseline. Weather gaps, travel and missing sessions can affect the projection.

## Contributing

Contributions are welcome! Whether it's improving the estimation model, enhancing the UI, fixing bugs, or improving documentation — all help is appreciated.

### How to Contribute

1. **Fork the repository** — Click the "Fork" button at the top of this page.

2. **Create a feature branch:**

   ```bash
   git checkout -b feature/your-feature-name
   ```

3. **Make your changes** — Write clear, well-documented code. If you're modifying the estimation model, please update [MODELING.md](MODELING.md) with any new assumptions, equations, or references.

4. **Add or update tests** — All model changes should include corresponding test coverage. Run `swift test` to verify everything passes.

5. **Commit with a descriptive message:**

   ```bash
   git commit -m "Add: brief description of your change"
   ```

6. **Push to your fork and open a Pull Request:**

   ```bash
   git push origin feature/your-feature-name
   ```

   Then open a PR against the `main` branch of this repository.

### Contribution Ideas

- 🔬 **Model improvements** — Better decay curves, additional factors (e.g., BMI, age), improved sun exposure modeling
- 🌍 **Localization** — Translate the app into other languages
- ♿ **Accessibility** — VoiceOver improvements, Dynamic Type support
- 🎨 **UI/UX** — Animations, charts, historical vitamin D level graphs
- 📖 **Documentation** — Clarify scientific references, add diagrams, improve setup instructions
- 🐛 **Bug fixes** — See the [Issues](https://github.com/KateCatlin/vitamin-d-tracker/issues) tab

### Guidelines

- Please keep PRs focused — one feature or fix per PR.
- Follow the existing code style (Swift conventions, MVVM architecture).
- Be respectful and constructive in discussions.
- If you're adding scientific modeling changes, cite reputable sources (systematic reviews, public health bodies, peer-reviewed research).

## License

This project is licensed under the [MIT License](LICENSE).

---

Built with ☀️ by [@KateCatlin](https://github.com/KateCatlin)
