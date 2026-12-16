# iOS AARRR and Pro conversion

Reviewed 2026-12-14. PostHog project `785394`. These are working definitions, not governed metrics.

- [AARRR lifecycle milestones](https://us.posthog.com/project/785394/insights/zaDB8qAG) — measure each milestone against installs. A buyer need not return or share first.
- [Ordered 24-hour checkout funnel](https://us.posthog.com/project/785394/insights/TToFH7uF) — use this to locate drop-offs on the purchase path.

## Baseline

People who installed on December 11–12, 2026, iOS and iPadOS combined. Exclude test accounts, TestFlight and sideloads. Allow 24 hours per install for activation, sharing and checkout. Retention uses UTC calendar days instead.

- Acquisition: 138 people fired `Application Installed`.
- Activation: 77 saved a scene or custom item (`scene_saved` or `custom_item_saved`), 55.8%.
- Retention: 23 saved on both install day and the next UTC day, 16.7% of installs or 34.8% of the 66 install-day savers.
- Referral proxy: 4 tapped Share, 2.9%. This measures intent, not completed shares or referred installs.
- Revenue proxy: 3 bought Pro, 2.17%. The app reports a StoreKit-verified one-time purchase, not a restore. This counts buyers, not net proceeds or refunds.

## Checkout

138 installs → 31 saw Pro (22.5% of installs) → 6 started checkout (19.4% of viewers) → 3 purchased (50% of starters).

Four people cancelled, including one who retried successfully. No checkout errors were recorded in this cohort. iPhone: 1/85 purchased; iPadOS: 2/53. Three purchases are too few to establish a device difference or conclude the price is wrong.

Of 77 savers, 51 were non-Pro with monetization enabled and never saw the paywall. That makes reach worth testing; it does not establish that showing more offers will increase sales.

## Next review

1. Recompute the 24-hour baseline on newer cohorts. Separately compare seven-day conversion using only installs with seven full days of follow-up. Keep the windows distinct.
2. Test a dismissible Pro preview after the first successful save against the current flow. Measure purchases per install within 24 hours. Monitor paywall reach, first-save completion and next-day repeat saves.
3. Separately test a before/after export preview with explicit one-time pricing. Track checkout starts per viewer and purchases per install.
4. Investigate the 61 installers who never saved. Test guiding users through a first animation and measure first saves and next-day repeat saves.

Revisit pricing once more purchases have accumulated. Track attributed installs separately if referral becomes a priority.
