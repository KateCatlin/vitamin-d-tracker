# Releasing version 2

Version 1.0 was submitted to the App Store on December 22, 2026, from the [`v1.0`](https://github.com/KateCatlin/vitamin-d-tracker/releases/tag/v1.0) tag. App Review checks the build that was uploaded, so work on `main` doesn't affect it.

**Wait for version 1.0 to be approved before changing anything in App Store Connect.** The app privacy answers apply to the whole app, not to one version, so publishing the version 2 answers early would describe features version 1.0 doesn't have. If Apple asks for a fix to 1.0, branch from the `v1.0` tag, not from `main`.

## When 1.0 is approved

1. Mark the GitHub `v1.0` release as the latest release instead of a pre-release.
2. In App Store Connect, add version 2.0.
3. Archive `main` in Xcode and upload it.
4. Update the app privacy answers below, just before submitting 2.0.
5. Add the review notes below and submit.
6. Tag the submitted commit `v2.0` and create its release.

## App privacy answers for 2.0

Connect to Claude is optional, but Apple counts anything an app sends off the device and keeps. Answer **Yes** to collecting data, then:

| Data type | What it is here | Linked to the person | Used for tracking | Purpose |
|---|---|---|---|---|
| Health & Fitness → Health | Sun sessions and supplement changes sent through Claude, until the phone collects them | Yes | No | App Functionality |
| Identifiers → User ID | The ID from Sign in with Apple | Yes | No | App Functionality |
| Location → Coarse Location | The city named for a sun session | Yes | No | App Functionality |

Not collected: name, email, precise location, lab results, estimates, usage data. `PrivacyInfo.xcprivacy` says the same and has to stay in step with this table.

## Review notes for 2.0

> Connect to Claude is optional. In Settings → Connect to Claude, sign in with Apple. The app then collects sun sessions and vitamin D supplement changes that the user asked Claude, a separate app by Anthropic, to send. This app sends no user data to an AI service.
>
> The rest of the app works without an account. To delete the account, use Disconnect on the same screen or Settings → Privacy → Delete All Data. Both delete it from our server and revoke Sign in with Apple.

## Check before submitting

- [ ] Someone other than the developer has connected, sent a session, and disconnected.
- [ ] After disconnecting, Sunlevel is gone from Sign in with Apple in that person's Apple Account settings.
- [ ] `MAX_ACCOUNTS` and the Cloudflare plan suit the number of people expected.
- [ ] The [privacy policy](PRIVACY.md) and [support page](SUPPORT.md) are current.
