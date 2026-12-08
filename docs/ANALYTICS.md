# Keel analytics guide (for product)

How to answer product questions about Keel from its opt-in usage stats in PostHog: setup, what the data is, the
funnels and dashboards to build, and which question each one answers. The exact event list, with every property,
is in [PRIVACY.md](PRIVACY.md) and in code at `Sources/KeelCore/Analytics/AnalyticsEvent.swift` (the only things
Keel can ever send).

## 1. Setup (once)

1. Create a PostHog project (US or EU cloud). Copy the **Project API key** (`phc_...`, public, not a secret).
2. In the project settings turn on **Discard client IP data**. Keel already sends `$geoip_disable: true` and
   never creates person profiles (`$process_person_profile: false`); this makes sure no IP is stored either.
3. In the GitHub repository, add the Actions variables `KEEL_POSTHOG_KEY` and, for an EU project,
   `KEEL_POSTHOG_HOST=https://eu.i.posthog.com`. Release builds pick them up. A build without the key has no
   stats code path and no stats UI at all.
4. Build the dashboards in section 5. Define the actions in section 3 first, so every insight uses the same
   definitions.

## 2. What the data is (read before trusting a number)

- **Opt-in only.** Only people who said yes send anything, so every number describes *opted-in users*, not
  all users. They skew toward engaged users. Compare trends over time, not absolute levels, and use GitHub
  release download counts for the size of the whole user base.
- **The opt-in rate itself is not in PostHog** (people who decline send nothing). Estimate it as weekly
  `analytics_opted_in` / weekly DMG downloads.
- **The first run is complete.** Keel asks on the last onboarding screen; events from before the answer are held
  in memory and sent only on a yes, so install and onboarding funnels start at the true beginning.
- **One person = one install.** `distinct_id` is a random id per install, made at opt-in. Turning stats off and
  on again makes a new id. Two Macs are two "people". There are no person profiles, so use **event-based**
  insights and unique `distinct_id` counts.
- **Counts are buckets**: `"0"`, `"1"`, `"2-5"`, `"6-20"`, `"21+"`. Filter with "is not 0", break down by the
  bucket; never average them.
- **Every event carries**: `app_version`, `macos` (e.g. `15.1`), `arch`, `session_id` (one app run),
  `install_age` (`0`, `1`, `2-7`, `8-30`, `31+` days), `accounts` (bucket). Use them as breakdowns everywhere.
- **Nothing identifying exists**: no names, paths, repos, emails, prompts, URLs or error text. If a question
  needs those, it cannot be answered from stats (ask users instead).

## 3. Shared definitions (create as PostHog actions / cohorts)

| Name | Definition |
|---|---|
| New install | `app_launched` where `first_launch = true` |
| Active day | `app_active` (sent once per local day while Keel runs) |
| Activated | `limits_first_seen` (any tool): Keel showed real Claude or Codex limits. This is the "aha" moment. |
| Engaged day | `panel_opened` at least once that day |
| Cleanup done | `cleanup_completed` where `count` is not `0`, or `processes_stopped` |
| Power user (cohort) | 4+ active days in the last 7, and any of: `session_limits_on = true` on `app_active`, `cleanup_completed`, `global_skills_synced` |
| Churned (cohort) | had `app_active` 8-30 days ago, none in the last 7 |

**North-star metric: weekly active installs** (unique `distinct_id` with `app_active` in a week). Supporting:
activation rate (new installs that reach Activated within 1 day), week-4 retention, cleanups per active install.

## 4. Funnels

Build each as a PostHog funnel (ordered, unique by `distinct_id`, the conversion window given). Break down by
`app_version` to see whether a release helped, and by `macos` or `install_age` when noted.

### Acquisition and activation
1. **Install to activated** (1 day): `app_launched [first_launch=true]` → `onboarding_started` →
   `onboarding_completed` → `account_connected [tool=claude]` → `limits_first_seen`.
   *Where do new users drop before they see value?*
2. **Onboarding screens** (1 hour): `onboarding_started` → `onboarding_step_viewed [step=1]` → `onboarding_goals_chosen` →
   `[step=3]` → `onboarding_completed`. The setup's screens keep fixed numbers (1 goals, 2 "Here's what changes", 3 "You're set.", 4 the folders step when shown, 5 "Back up your settings first", shown to everyone between screen 1 (or 4) and 2 since Dec 2026, 6 the terminals step (two or more accounts, before 5), 7 the status line step (never in the first setup; after 5)); screen 2
   is skipped by people whose goals edit no file, so make step 2 an optional step or compare the two paths. Pair with a trend of
   `onboarding_skipped` broken down by `at_step`. *Which screen loses people?* Before the setup redesign (Nov 2026) `step` and
   `at_step` counted a six-step tour (1 to 6): start any funnel on this one at the version that shipped the setup.
   Since the remembered setup steps (Dec 2026) people who update also see the steps that are new to them ("New in Keel"),
   which send only `onboarding_step_viewed` (no `onboarding_started`, `onboarding_skipped` or `onboarding_completed`, and
   nothing for Later): `onboarding_step_viewed [step=5]` without an `onboarding_started` in the same hour is an upgrader
   seeing the backup step, so keep the funnel above starting at `onboarding_started`.
2a. **Onboarding goals** (1 hour): `onboarding_goals_chosen` broken down by `goals` (a list: limits, needs_you, memory, disk, awake) shows
   what people ask for (the defaults are limits and needs_you, plus memory on a Mac with 16 GB or less, so the interesting numbers are
   how often a default is unticked and how often disk or awake is ticked). `onboarding_applied` broken down by `results` (`limits:ok`,
   `memory:failed` ...) shows which goal fails and how often; `notification_permission_result` by `result` shows how many say yes when
   asked in context; `feature_toggled [source=onboarding]` counts the features the setup turned on. *Does the setup turn things on, and do they work?*
3. **Connect Claude** (1 day): `account_connect_shown [tool=claude]` → `account_connected [tool=claude]`. Pair
   with `account_connect_failed` broken down by `code`. *Does the confirm card scare people off, and why does
   connecting fail?*
4. **First week** (7 days): `limits_first_seen` → `app_active` on a later day → any Cleanup done.
   *Do activated users come back and get a second kind of value?*
5. **Open at login** (2 days): `feature_toggled [feature=open_at_login, on=true]` → `login_item_result
   [status=enabled]` → `app_launched [launch_source=login_item]`. Break down `login_item_result` by `status`.
   *Does auto-start work on real Macs (translocated, needs approval)?*

### Core features
6. **Worktree cleanup** (1 hour): `tab_viewed [tab=workspace]` → `workspace_scan_started` →
   `workspace_scan_completed [stale is not 0]` → `cleanup_confirm_shown [kind=worktree]` →
   `cleanup_completed [kind=worktree]`. Also track `cleanup_cancelled` by `kind`.
   *How many people with stale worktrees actually clean them, and where do they hesitate?*
7. **node_modules cleanup**: as 6 with `kind=node_modules`.
8. **Protected worktree removal**: as 6 with `kind=protected` (expect low; a rise means scans flag too much).
9. **Leftover processes** (30 min): `tab_viewed [tab=memory]` → `memory_tab_state [leftovers is not 0]` →
   `stop_confirm_shown` → `processes_stopped`. Break down by `scope`; compare `stop_cancelled`.
   *Do people trust Keel to stop processes?* `processes_stopped [force=true]` share shows how often SIGTERM
   was not enough.
10. **Jump to a session** (5 min): `panel_opened` → `session_jumped`. Break down by `host` and `agent`.
    *Is Jump a reason to open the panel, and which terminals matter?*
11. **Multi-account** (7 days): `account_added` → `account_connected` → `account_switched`. Break down
    `account_switched` by `source`. *Do people with several accounts use switching?*

### Limits and Session limits
12. **Limits awareness → protection** (1 day): `limit_threshold_crossed [level=90]` →
    `settings_opened` → `session_limits_card_shown` → `feature_toggled [feature=session_limits, on=true]`.
    *Does hitting a limit make people turn on Session limits?*
13. **Session limits in use** (14 days): `feature_toggled [session_limits, on=true]` → `session_paused` →
    `session_resumed`. Break down `session_paused` by `reason` and `tool`. A high resume share right after a
    pause can mean thresholds are too low. Watch `feature_toggled [session_limits, on=false]` after a pause
    (annoyance signal).
14b. **Permission prompts in Keel** (7 days): `feature_toggled [answer_prompts, on=true]` → `ask_shown [tool, kind]` →
    `ask_answered [answer, where, seconds]`. A high share of `answer=terminal` or `timeout` means people prefer the terminal
    or miss the notification; `where=notification` against `panel` shows which surface works. No text is ever sent.
14a. **Memory pause in use** (7 days): `feature_toggled [memory_pause, on=true]` → `memory_pause_started [level]` →
    `memory_pause_lifted [reason, duration]`. A high share of `reason=manual` with a short `duration` means the level is too
    sensitive; many `reason=cap` means memory does not recover (holding does not free what agents already use). Watch
    `feature_toggled [memory_pause, on=false]` after a pause (annoyance signal).
14d. **Stuck subagents** (14 days): `feature_toggled [notify_stuck]`, `notification_shown [kind=subagent_stuck]` → `notification_clicked [kind=subagent_stuck]`. A low click share means the alerts are noise (the threshold or the rules are too eager); `feature_toggled [notify_stuck, on=false]` right after a notification says the same.
14e. **Usage credits and fast sessions** (14 days): `feature_toggled [notify_credits]`, `feature_toggled [notify_token_burn]`, `feature_toggled [pause_before_credits]`, `notification_shown [kind=credits]` → `notification_clicked [kind=credits]`, `notification_shown [kind=token_burn]` → `notification_clicked [kind=token_burn]`. A `pause_before_credits, on=true` soon after a `credits` notification says the notice was useful; `notify_token_burn, on=false` right after a `token_burn` notification says it was noise. No amount, balance or account is sent.
14b. **Freezing commands in use** (7 days): `feature_toggled [freeze_commands, on=true]` → `commands_frozen [count]` →
    `commands_thawed [reason, duration]`. Many `reason=cap` means memory does not recover within 90 s (freezing alone does not
    free memory); `reason=manual` with a short `duration` means freezing is unwelcome. Watch `feature_toggled [freeze_commands, on=false]`.
14. **Early resets**: trend of `limit_reset_detected` by `tool` and `early`. *How often do providers reset
    limits early?* (Good content for release notes and marketing.)

### Agent Awake and lid-closed mode
15. **Agent Awake** (1 day): `feature_toggled [agent_awake, on=true]` → `awake_ended`. Break down
    `awake_ended` by `reason`: lots of `battery` or `heat` means the defaults are too strict; `time_limit` means
    runs are longer than 4 hours.
16. **Lid-closed mode** (7 days): `lid_mode_warning_shown` → `feature_toggled [lid_mode, on=true]` →
    `lid_run_started` → `lid_password_result [result=approved]` → `lid_run_ended`. Break down
    `lid_password_result` by `result` and `lid_run_ended` by `reason`. *Is the password prompt the blocker?*
    Then `lid_check` by `result` and `duration`: `failed` after a run that started means lid-closed mode did not hold
    (`inconclusive` is Keel not running or its readings interrupted). *Does lid-closed mode really keep the Mac awake?*
17. **Sleep incidents**: trend of `mac_slept_while_working` and `notification_shown [kind=sleep_still_off]`.
    The second should stay near zero; any rise is a bug to look at.

### Library and skills
18. **Library** (1 hour): `tab_viewed [tab=library]` → `library_scanned` → `global_skills_card_shown` →
    `global_skills_synced`. Break down `library_scanned` by `tools` and `findings`.
    *Do people want skills shared across agents, and how many have security findings?*
19. **Export and compare**: trends of `library_exported`, `library_compared` (niche; keep only if used).

### Updates, notifications, support
20. **Update adoption** (7 days): `update_available_shown` → `update_download_clicked` → `app_launched` with
    the new `app_version`. Also an `app_active` trend broken down by `app_version` (share on latest).
21. **Notification value** (1 hour): `notification_shown` → `notification_clicked`, broken down by `kind`.
    Kinds with many shows and few clicks are noise; consider changing their defaults.
22. **Star on GitHub** (30 days): `settings_opened` → `support_clicked` (`link` is always `star`; it comes from Settings
    or the last setup screen). Relate to `install_age`: do long-time users star more?
23. **Stats consent source**: `analytics_opted_in` by `source` (onboarding vs the Now card vs Settings).

## 5. Dashboards

**A. Growth (weekly review)**
- Weekly active installs (unique `app_active`), with a 12-week line
- New installs per week (`app_launched [first_launch=true]`)
- DAU/WAU stickiness (unique `app_active` per day / per week)
- Retention: cohort by New install, returning event Active day, weekly, 8 weeks
- Share on the latest version (`app_active` by `app_version`)
- macOS and arch mix (`app_active` by `macos`, `arch`)

**B. Activation**
- Funnels 1, 2, 3, 4, 5
- Time to Activated (funnel 1, "time to convert" view)
- `account_connect_failed` by `code`, `login_item_result` by `status`

**C. Feature adoption** (each as % of weekly active installs)
- Session limits on, Agent Awake on, lid-closed mode enabled, open at login, check for updates
  (all from `app_active` properties: unique installs where the property is true / all)
- Weekly users of: worktree cleanup, process stop, Jump, Library scan, skills sync, account switch
- Tab views per week by `tab`; panel opens per active day (`panel_opened` / `app_active`)
- Funnels 6, 9, 12, 13, 15, 16, 18

**D. Health and trust**
- `error_shown` by `area` and `code`, per 100 active installs, broken down by `app_version`
- `cleanup_cancelled` and `stop_cancelled` rates (cancels / confirm shown)
- `processes_stopped [force=true]` share
- `mac_slept_while_working`, `notification_shown [kind=sleep_still_off]`
- `app_quit` by `uptime` (short uptimes after launch can mean crashes or people quitting in confusion)

**E. Release check (open after every release, filter `app_version = new`)**
- Errors per active install vs the previous version
- Funnel 1 conversion vs the previous version
- Update adoption (funnel 20)

## 6. Question → where the answer is

| Question | Answer from |
|---|---|
| How many people use Keel each week, and is it growing? | Dashboard A: weekly active installs, new installs |
| Do people keep using it after the first week / month? | Dashboard A retention; Churned cohort size |
| What makes someone stay? | Retention broken down by "did X in week 1" (Session limits on, cleanup done, accounts ≥ 2) |
| Where do new users get stuck? | Funnels 1-3 |
| How long until a user gets value? | Funnel 1, time to convert |
| Which features matter, which can go? | Dashboard C adoption percentages and their trend |
| Do users trust Keel with destructive actions? | Funnels 6 and 9 confirm → completed; cancel rates |
| Are the default thresholds right? | `awake_ended` reasons, `session_paused` → `session_resumed` time, `notification_*` click rates |
| Which agents and terminals should we prioritise? | `session_jumped` by `host`/`agent`, `library_scanned` `tools`, `limits_first_seen` by `tool` |
| How many users have multiple accounts? | `app_active` by `accounts` |
| Is a release better or worse? | Dashboard E |
| Does auto-start work? | Funnel 5, `login_item_result` |
| Does the update notice work? | Funnel 20 |
| Do people support the project? | Funnel 22 |
| Which Macs and macOS versions to support? | `app_active` by `macos`, `arch` |
| How common are early limit resets? | Funnel 14 |

## 7. Adding an event

1. Add the case and its properties to `AnalyticsEvent` (bools, small enums or buckets only).
2. Call `track(...)` where the outcome is known, not where the button is pressed.
3. Add it to [PRIVACY.md](PRIVACY.md) and to this guide (which funnel or dashboard uses it).
4. A new property that could identify a person, a machine or a project is not allowed.

## 8. Website

The website (keel.jyash97.com) sends its own anonymous events to PostHog: every visitor, not only opted-in app
users, minus those with Do Not Track or Global Privacy Control on. The event list and properties are in
[PRIVACY.md](PRIVACY.md#website-analytics); setup (the Vercel variables, **Discard client IP data**) is in
`website/README.md` > Analytics.

- **Keep it apart from the app.** Website events all have `$lib = keel-site`; filter on it (or use a separate
  PostHog project). Website ids (`distinct_id`, one per tab session) never match app install ids, so a visitor
  cannot be followed into the app. Join the two only in aggregate: downloads per week next to new installs per
  week.
- **One "person" is one tab session.** Unique `distinct_id` counts are visits, not people; a returning visitor
  counts again.
- **Web analytics dashboard.** PostHog's built-in Web analytics reads `$pageview`, `$session_id`, `$pathname`,
  `$referring_domain` and `utm_*`, so visitors, top pages, referrers and campaigns work out of the box. Device and
  browser breakdowns are empty (no user agent is parsed); use `viewport`.

| Question | Insight |
|---|---|
| How many visitors turn into a download click? | Funnel `$pageview` (`$pathname = /`) → `download_clicked`, unique `distinct_id`, broken down by `$referring_domain` or `utm_source`. Add `section_viewed [section = download]` as a middle step to see who reaches the download section. |
| Which buttons work, and where? | `cta_clicked` and `download_clicked` broken down by `location`; `cta_clicked` by `cta`. |
| How far do people read? | `section_viewed` by `section` (unique `distinct_id` / `$pageview` on `/`); `scroll_depth` by `percent`; `story_progress` by `percent` (where the scroll story loses people). |
| What do people want to know before downloading? | `faq_opened` by `question`. |
| Where do visitors come from? | `$pageview` by `$referring_domain`, then by `utm_source` / `utm_campaign` (tag shared links with `?utm_source=...&utm_campaign=...`). |
| Do visitors go on to star the project? | `cta_clicked` where `cta` is `github_star`, by `location`. |
| Do people stay? | `time_on_page` by `bucket` (best effort: phones that close tabs in the background may not send it). |
| How many people actually download? | Not PostHog: a click is not a finished download, and people also download from the releases page. Use GitHub's per-asset `download_count`: `gh api repos/jyash97/keel/releases --jq '.[] \| {tag: .tag_name, assets: [.assets[] \| {name, download_count}]}'` (`Keel.dmg` is the copy the site links; `Keel-X.Y.Z-canary.N.dmg` the canary pre-releases). |
