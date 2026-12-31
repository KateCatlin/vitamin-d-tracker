# Vitamin D Tracker Support

## Contact Kate Catlin

For help with the iPhone app, [open a support request on GitHub](https://github.com/KateCatlin/vitamin-d-tracker/issues/new). You can also [browse existing questions](https://github.com/KateCatlin/vitamin-d-tracker/issues) or suggest a feature. Posting requires a GitHub account.

**GitHub issues are public.** Please leave out lab results, health information, locations, and contact details. If you include a screenshot, crop or cover any personal information first.

For a bug report, include your iPhone model, iOS version, the steps you took, and what happened instead of what you expected. If the issue involves UV readings, mention whether the app displayed Apple Weather or Estimated UV.

## Common questions

### Why can’t I start a sun session?

The app enables the start button at a UV index of 3 or higher. This is a rule for tracking sessions. Check **Settings → My City** if the reading looks wrong.

### Why does the UV reading say “Estimated UV”?

When Apple Weather is unavailable, the app estimates clear-sky UV from the location and time. Check your internet connection and reopen **Sun Session**. The app can reuse a recent Apple Weather reading for up to 15 minutes.

### How do I update my estimate?

Pull down on the dashboard to refresh it. To record a lab measurement, go to **Settings → Enter New Test Result** and check the date and units before saving. To change your supplement plan, choose **Settings → Current Supplement**.

### Why didn’t my blood level change when I stopped a session?

The model spreads the estimated contribution from sunlight over subsequent days. See **Settings → View Model Assumptions** for details. The app provides estimates only. Ask a healthcare professional about test results, supplements, or sun exposure.

### How do I use Claude with the app?

This is in version 2.0 and later. Open **Settings → Connect to Claude**, sign in with Apple, and follow the steps there. After that, you can tell Claude about time in the sun or a missed supplement and the app updates.

### Claude says it doesn’t have permission

In Claude, open **Customize → Connectors**, choose Sunlevel, then **Disconnect** and **Connect** again. If the app itself says Claude is no longer connected, reconnect in **Settings → Connect to Claude**.

### How do I delete my records?

Choose **Settings → Privacy → Delete All Data** and confirm **Delete Everything**. This permanently removes your tracking records from the device. The developer cannot recover them. Read the [Privacy Policy](PRIVACY.md) for details about local usage counters and backups.
