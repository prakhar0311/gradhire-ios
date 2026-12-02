# GradHire Premium: setup and test checklist

Everything to configure outside the code, in order, then the sandbox test
pass. No secret values belong in this file or in Git.

## 1. Supabase (project "gradhire")

There are two migrations, pushed at different times.

1. `20261130000012_subscriptions.sql` (**already pushed**):
   - plan limits in `resume_limits` (free optimizations 5, premium 3/10/100, guest 1 per month on the device);
   - the `entitlements`, `monthly_usage` and `revenuecat_events` tables;
   - the plan-aware saved-resume trigger;
   - the 7-day free week for every account that existed when it ran.

   The free saved-resume limit stays at 3/10 for now, and an account whose free week hasn't started yet gets Premium room. Nobody on the current App Store version loses anything.
2. `20261202000014_separate_premium_usage.sql`: counts free and Premium optimizations separately (`monthly_usage.premium_used`), so optimizations made on Premium never use up the free 5. **Push it before the backend with this change deploys** (Render deploys on every push to `main`). It only adds things, so the running backend keeps working.
3. `20261201000013_free_plan_limits.sql`: saved resumes become free 2 + 6 tailored versions, Premium 4 + 10. **Push it at release** (the current App Store version reads these limits). Until then, push 14 alone by moving 13 out of `supabase/migrations` for that push:
   ```bash
   supabase db push
   ```
4. To change any limit later, edit `resume_limits` in Table editor. The backend picks it up within a minute; no deploy or app update.

## 2. Backend (Render)

Add two environment variables (placeholders are in `.env.example`):

| Variable | Where it comes from |
|---|---|
| `REVENUECAT_WEBHOOK_AUTH` | A long random string you make up; the same value goes in RevenueCat's webhook settings (step 4) |
| `REVENUECAT_SECRET_API_KEY` | RevenueCat > Project settings > API keys > **Secret** key (v1, `sk_…`) |

Deploy the backend **after** the migration is pushed.

## 3. App Store Connect

1. **Agreements, Tax, and Banking:** the Paid Applications agreement must be active.
2. **Subscriptions:** create a subscription group named **GradHire Premium** with two auto-renewable products:
   - `gradhire_premium_monthly`: 1 month
   - `gradhire_premium_3month`: 3 months

   Product IDs can't be reused once created, so choose deliberately.
3. For each product, set:
   - the price;
   - a display name and description;
   - a review screenshot of the paywall;
   - optionally, an introductory offer (e.g. a 1-week free trial). The app shows the trial only to eligible Apple IDs.
4. **Users and Access > Integrations > In-App Purchase:** create an In-App Purchase key (.p8) for RevenueCat.
5. **App Store Server Notifications:** set the Production and Sandbox URLs to the ones RevenueCat gives you (step 4).
6. **Users and Access > Sandbox:** create a sandbox tester.
7. **App Information:** fill in the Privacy Policy URL. Add Apple's standard EULA link to the app description:
   `https://www.apple.com/legal/internet-services/itunes/dev/stdeula/`
8. **App Review notes:** "Premium is on the paywall: upload a resume, open a job, tap Optimize, then tap 'Edit what's included' or the Premium badge on the skills checklist. Account > Upgrade to Premium also opens it."
9. Submit the subscriptions together with the app version.

## 4. RevenueCat

1. Create a project and add an **App Store** app with bundle ID `com.prakhar.gradhire`. Upload the In-App Purchase key (.p8) from step 3.4.
2. **Entitlement:** identifier `premium` (exactly).
3. **Products:** import both App Store products and attach both to `premium`.
4. **Offering:** `default`, marked current, with two packages:
   - Monthly (`$rc_monthly`) → `gradhire_premium_monthly`
   - Three Month (`$rc_three_month`) → `gradhire_premium_3month`
5. **Integrations > Webhooks:**
   - URL: `https://gradhire-backend.onrender.com/webhooks/revenuecat`
   - Authorization header value: the `REVENUECAT_WEBHOOK_AUTH` value from step 2
   - Environment: both sandbox and production

   Use **Send test event**; the backend answers 200.
6. Copy the URL RevenueCat shows for **Apple Server Notifications** into App Store Connect (step 3.5).
7. **API keys:** copy the **public** App Store SDK key (`appl_…`) into your local `Config/Secrets.xcconfig` as `REVENUECAT_API_KEY`. Never use the secret key there.

## 5. The app (local files only)

- `Config/Secrets.xcconfig`: `REVENUECAT_API_KEY = appl_…`
- `Config/App.xcconfig`: `PRIVACY_POLICY_URL = https:/$()/your-site/privacy`.
  This one is committed and isn't secret. The paywall hides its Privacy Policy link until it's set, but **Apple requires it**, so set it before submitting.

## 6. App Privacy (App Store Connect > App Privacy)

Add one data type:

- **Purchases > Purchase History**
  - Used for: App Functionality
  - Linked to the user: Yes
  - Used for tracking: No

Everything else is unchanged. The app's `PrivacyInfo.xcprivacy` already
declares it, and RevenueCat's SDK ships its own privacy manifest.

---

## Sandbox test checklist

On a device, sign in to the sandbox tester under **Settings > Developer > Sandbox Apple Account**.

### Free plan and limits

- [ ] New free account: the Optimize button reads "5 of 5 free optimizations left this month".
- [ ] Optimize 5 different jobs; the counter goes 4, 3, 2, 1, 0 (Job Details, dashboard "Your plan", Account).
- [ ] Reopening an already-optimized job doesn't use one.
- [ ] 6th new job: the app shows "You're out of free optimizations" and opens the paywall with the "used your 5 free optimizations … wait until [1st]" message.
- [ ] Backend check with the app bypassed: call `POST /resume/analysis` for a 6th job directly with the user's token (curl). It returns **429** with header `X-Error-Code: limit_reached` and makes no OpenAI call.
- [ ] Monthly reset: in Supabase, change that user's `monthly_usage.month` to last month. The counter is back to 5 on the next app launch or foreground.

### Locked features (each has its own paywall message)

- [ ] Skills checklist (Optimize screen): Premium badge; tapping it says "Confirm skills you have and watch your score update with Premium".
- [ ] "Edit what's included": badge; "Choose exactly what goes on your one-page resume with Premium".
- [ ] Dashboard Skill Gaps: locked card; "See which skills your matched jobs ask for most with Premium".
- [ ] Saving a 3rd original resume (or a 7th tailored version): the limit sheet's "Save more with Premium" says "Save up to 4 resumes and 10 tailored versions with Premium".
- [ ] Backend: `/resume/confirm-skills`, `/insights/skill-gaps`, and `/resume/render` with `include` return **403 `premium_required`** for a free user.

### Paywall

- [ ] Both plans show App Store prices. The 3-month plan says "Best value · Save N%", where N matches the real prices.
- [ ] Trial text appears only for an eligible Apple ID; the auto-renew terms show the selected plan's price.
- [ ] Restore Purchases and Terms of Use work; Privacy Policy appears once `PRIVACY_POLICY_URL` is set.
- [ ] Light and dark theme; largest text size.

### Purchase and premium

- [ ] Buy monthly: the paywall closes, the "Welcome to Premium" toast appears, everything unlocks at once (no relaunch).
- [ ] Usage shows "Unlimited optimizations with Premium".
- [ ] Skills checklist: tick a skill → "Add to my resume and re-score" → the score updates.
- [ ] Skill gaps load on the dashboard; "Edit what's included" opens and regenerates the PDF.
- [ ] Saved resumes: 4 originals and 10 tailored versions allowed.
- [ ] Supabase `entitlements` row: `is_premium = true`, `environment = SANDBOX`.
- [ ] Cancel the purchase sheet: nothing changes (`purchase_cancelled` event).
- [ ] Account shows Premium, "Renews on …", Manage subscription (Apple's sheet) and Restore Purchases.
- [ ] Delete app, reinstall, sign in: Premium returns. On another device, Restore Purchases → Premium.
- [ ] Fair use: set the premium user's `optimizations_used` to 100. The next new job shows "You've reached this month's fair-use limit; it resets on [date]" (no paywall), and `limit_reached` is logged with `fair_use`.

### Expiry

- [ ] Sandbox monthly renews every 5 minutes, up to 12 times. Cancel in Manage subscription and wait for expiry.
- [ ] After it expires (on return to the app), the user is free again. All 4 resumes and 10 versions stay viewable, but saving a new one is refused until under the free limit. Locked features show badges again.

### Guests

- [ ] Continue as guest: one optimization works.
- [ ] The second new job shows "Sign in to continue" (no paywall).
- [ ] Relaunching (or signing out) doesn't give another one; it comes back on the 1st of the month (IST).
- [ ] A guest tapping a Premium badge gets the sign-in sheet; after signing in, the paywall opens.

### Existing users' free week

- [ ] An account created before the migration opens the new app: "A week of Premium, on us" card on Home, `grace_period_started` logged, everything unlocked. Account shows "Free Premium week ends on …".
- [ ] Dismiss the card: it never comes back (also after reinstall or another device).
- [ ] Reinstalling doesn't restart the week (`entitlements.grace_started_at` is unchanged).
- [ ] An account created after the migration gets no free week.
- [ ] When the week ends (or set `grace_ends_at` to the past), the user is free; saved data is untouched.

### Regression

- [ ] Sign in with Apple and Google, sign out, Delete Account (its message mentions cancelling the subscription in Settings if subscribed).
- [ ] Search, filters, For You matches, tracker, dashboard, active resume, Apply flow, light/dark toggle.
- [ ] Analytics in Firebase DebugView:
  - `paywall_viewed`, `paywall_dismissed`, `premium_feature_tapped`
  - `purchase_started`, `purchase_completed`, `purchase_cancelled`, `purchase_failed`, `restore_completed`
  - `limit_reached`, `grace_period_started`
