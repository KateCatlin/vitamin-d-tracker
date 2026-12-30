# Vitamin D Tracker Privacy Policy

Effective December 22, 2026

Kate Catlin develops Vitamin D Tracker. You can use the app without an account. The app calculates vitamin D estimates on your device. It does not send your health records to the developer, sell personal information, show ads, or track you across apps or websites.

## Information on your device

The app uses information you provide to estimate vitamin D levels, show your history, and track sun exposure.

- Your profile (including your chosen city and skin type), vitamin D blood test results, and sun sessions are stored in the device’s Keychain.
- Supplement plans, days you mark a supplement as not taken, doses you change for a single day, daily updates, estimates, and preferences are stored in local app storage. Device backups may include this information depending on your settings.
- The app records local counts and last-use dates for events such as opening the app, completing onboarding, starting a session, and entering a lab result. These counters do not contain the lab values. The app does not upload them to the developer.

## UV lookups and external services

Opening Sun Session can trigger a UV lookup even before you start a timer. The app sends coordinates for the selected city or session location to Apple Weather through WeatherKit. When you add past time outside, the app also sends the period you entered, to the hour before and after it, to look up recorded UV. It uses a default location if none is set. It does not request your phone’s GPS position or include your health records in the weather request. The app can reuse a UV reading for 15 minutes and estimates clear-sky UV if Apple Weather is unavailable.

To avoid these requests, avoid opening Sun Session and adding past time outside. There is no separate switch for weather requests. Apple handles requests under [Apple’s privacy policy](https://www.apple.com/legal/privacy/). Apple may also provide the developer with App Store analytics or diagnostics under your Apple settings.

Opening this policy or the project’s issue tracker connects you to GitHub, which handles visits under [GitHub’s privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

## Retention and deletion

The app keeps your records locally until you remove them. To clear your profile, lab results, supplement history, estimates, daily logs, and sun sessions, choose **Settings → Privacy → Delete All Data** and confirm. Use this before uninstalling because Keychain items can survive app removal. The reset also clears local usage counts and last-use dates. New activity after the reset starts a new history. These steps do not erase existing device backups or records held by external services.

## Questions and changes

For privacy questions, [open a GitHub issue](https://github.com/KateCatlin/vitamin-d-tracker/issues/new). Issues are public. Please keep questions general and do not post health information, locations, or other personal details.

We will publish changes to this policy here and update the effective date.
