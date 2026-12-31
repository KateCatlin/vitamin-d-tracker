# Vitamin D Tracker Privacy Policy

Effective December 30, 2026

This policy covers every version of the app, including versions that aren't out yet. **Version 1.0 has no accounts and no connection to Claude.** The parts about connecting Claude and editing past days apply to version 2.0 and later.

Kate Catlin develops Vitamin D Tracker, shown as Sunlevel on your iPhone. You can use the app without an account. The app calculates vitamin D estimates on your device. Unless you connect Claude, as described below, it does not send your health records to the developer. It does not sell personal information, show ads, or track you across apps or websites.

## Information on your device

The app uses information you provide to estimate vitamin D levels, show your history, and track sun exposure.

- Your profile (including your chosen city and skin type), vitamin D blood test results, and sun sessions are stored in the device’s Keychain.
- Supplement plans, days you mark a supplement as not taken, doses you change for a single day, daily updates, estimates, and preferences are stored in local app storage. Device backups may include this information depending on your settings.
- The app records local counts and last-use dates for events such as opening the app, completing onboarding, starting a session, and entering a lab result. These counters do not contain the lab values. The app does not upload them to the developer.

## UV lookups and external services

Opening Sun Session can trigger a UV lookup even before you start a timer. The app sends coordinates for the selected city or session location to Apple Weather through WeatherKit. When you add past time outside, the app also sends the period you entered, to the hour before and after it, to look up recorded UV. It uses a default location if none is set. It does not request your phone’s GPS position or include your health records in the weather request. The app can reuse a UV reading for 15 minutes and estimates clear-sky UV if Apple Weather is unavailable.

To avoid these requests, avoid opening Sun Session and adding past time outside. There is no separate switch for weather requests. Apple handles requests under [Apple’s privacy policy](https://www.apple.com/legal/privacy/). Apple may also provide the developer with App Store analytics or diagnostics under your Apple settings.

Opening this policy or the project’s issue tracker connects you to GitHub, which handles visits under [GitHub’s privacy statement](https://docs.github.com/en/site-policy/privacy-policies/github-general-privacy-statement).

## Connecting Claude (version 2.0 and later)

This feature is optional and off unless you turn it on in **Settings → Connect to Claude**. It lets you tell Claude about time in the sun and your vitamin D supplement, and have the app updated.

- When you connect, you sign in with Apple. An online service run by the developer stores the ID Apple gives it for you. It also stores a token from Apple, used only to revoke the sign-in when you delete your account. It does not ask for or store your name or email.
- When Claude sends a session, the service stores its start time, length, skin exposed, and cloud cover. If you tell Claude where you were, it also stores that city’s name, approximate coordinates, and time zone. It deletes the session once your phone confirms receiving it, or after 14 days.
- When Claude sends a supplement change, the service stores the date, whether you took it, and any dose and type. It deletes the change on the same schedule.
- The service does not receive your vitamin D estimate, lab results, saved city, skin type, or anything already saved in the app, including your supplement history.
- Cloudflare hosts the service for the developer. What you tell Claude is also handled under [Anthropic’s privacy policy](https://www.anthropic.com/legal/privacy).

**Disconnect** in the same screen deletes your account with the service, anything still waiting there, and Claude’s access. It also asks Apple to revoke the sign-in. If Apple can’t be reached, the service keeps only the token, for up to 30 days, to try again. **Delete All Data** does this too. If your phone is offline, the app tries again the next time you open it.

## Retention and deletion

The app keeps your records locally until you remove them. To clear your profile, lab results, supplement history, estimates, daily logs, and sun sessions, choose **Settings → Privacy → Delete All Data** and confirm. Use this before uninstalling because Keychain items can survive app removal. The reset also clears local usage counts and last-use dates. New activity after the reset starts a new history. These steps do not erase existing device backups or records held by external services.

## Questions and changes

For privacy questions, [open a GitHub issue](https://github.com/KateCatlin/vitamin-d-tracker/issues/new). Issues are public. Please keep questions general and do not post health information, locations, or other personal details.

We will publish changes to this policy here and update the effective date.
