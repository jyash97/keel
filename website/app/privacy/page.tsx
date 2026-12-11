// The privacy page (from the design's Privacy.dc.html).
import type { Metadata } from 'next';
import { LegalPage } from '@/components/legal/LegalPage';
import {
  analyticsEvents,
  analyticsFacts,
  siteAnalyticsEvents,
  siteAnalyticsFacts,
} from '@/lib/content/analytics-events';
import { site } from '@/lib/site';

export const metadata: Metadata = {
  title: 'Privacy',
  description: 'Everything Keel can touch, what it keeps, and what it never does.',
  alternates: { canonical: '/privacy/' },
  openGraph: {
    type: 'website',
    url: '/privacy/',
    siteName: 'Keel',
    title: 'Privacy · Keel',
    description: 'Everything Keel can touch, what it keeps, and what it never does.',
    images: [site.ogImage],
  },
};

export default function PrivacyPage() {
  return (
    <LegalPage>
      <main style={{ maxWidth: '980px', margin: '0 auto', padding: '96px 24px 120px' }}>
        <p style={{ margin: '0 0 12px', fontSize: '13px', fontWeight: '500', color: 'var(--text3)' }}>Privacy</p>
        <h1
          style={{
            margin: '0',
            maxWidth: '720px',
            fontSize: '52px',
            lineHeight: '1.04',
            fontWeight: '600',
            letterSpacing: '-0.035em',
          }}
        >
          Everything Keel can touch.
        </h1>
        <p style={{ margin: '22px 0 64px', maxWidth: '640px', fontSize: '18px', color: 'var(--text2)' }}>
          Last updated 7 December 2026. Keel watches a lot so it can help: your processes, your agent folders, your
          worktrees. Here is all of it, what it keeps, and what it never does.
        </p>
        <section className="row">
          <h2>Network</h2>
          <div>
            <p>
              Checking for updates, which downloads a public list of versions and sends nothing about you. You can turn
              it off in Settings.
            </p>
            <p>
              Anonymous usage stats, only if you opt in. Keel asks once, and they stay off until you say yes. They say
              which features are used (for example "an old-worktree scan found 2 to 5 old worktrees" or "Agent Awake was
              turned on"). Every event carries the same few facts and no others: Keel's version, the macOS version (like
              15.1), the chip (arm64 or x86_64), a random id made when you opt in, a random id for each run, how long
              ago you installed Keel (a range) and how many accounts you have (a range). They go to PostHog, an
              analytics service, with location lookup switched off. Turning them off in Settings deletes the id and
              anything not yet sent. If you turn them on, what happened earlier in the same run is included.
            </p>
            <details>
              <summary>The full list of what can be sent</summary>
              <p>{analyticsFacts}</p>
              <ul>
                {analyticsEvents.map((line) => (
                  <li key={line}>{line}</li>
                ))}
              </ul>
            </details>
            <p className="never">
              <span>Never</span>Names, paths, prompts, code, emails, tokens, error messages, exact counts, crash uploads
              or an account. Nothing at all without your yes.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>Your processes</h2>
          <div>
            <p>
              Name, memory, CPU, folder and command line, held in memory only, plus a few named environment variables
              such as <span className="mono">CLAUDE_CONFIG_DIR</span> and <span className="mono">CODEX_HOME</span>. It
              also lists Docker containers (Docker Desktop, OrbStack and Colima, only if the engine is already running,
              and Keel never starts it) and, once you have allowed Keel to control Terminal or iTerm2 for Jump, the
              titles of their tabs, to match them to sessions. Titles stay in memory and are dropped when the panel
              closes. Nothing stops until you confirm a card that lists each process; a polite stop comes first and
              force quit is a separate button.
            </p>
            <p className="never">
              <span>Never</span>Other users' processes, system processes, or Keel itself.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>Claude Code and Codex</h2>
          <div>
            <p>
              Usage numbers from Claude Code's status line and the end of recent Codex session logs. Keel reads the end
              of a Codex log in memory and keeps only the numbers and, for each line, its event type. To tell when a
              subagent may be stuck, it notes when a subagent starts and stops, the name of the tool it is in and, for a
              command, its first 80 characters; for Codex, only when the subagent's log last changed, without opening
              it. The email each account is signed in with, to show who is signed in, saved only as a short hash, and
              the organisation name, used only to name the account for <span className="mono">~/.claude</span>. Hooks
              are added to a Claude account's settings only when you turn on Show limits and status, with a backup made
              first.
            </p>
            <p className="never">
              <span>Never</span>Keeps or sends your prompts, code or transcripts. Never reads tokens or the Keychain.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>Worktrees and skills</h2>
          <div>
            <p>
              Keel looks for worktrees in your code folders, never in Documents, Desktop or Downloads unless you add
              them. To show a running chat&apos;s branch, it reads the one small file that names it in the chat&apos;s
              folder; when that folder is in Desktop, Documents, Downloads or iCloud Drive, macOS asks you first, and
              Don&apos;t Allow is fine. It reads the skills, commands, hooks, connected tools and instruction files of Claude Code, Codex,
              Gemini CLI and Cursor. Of a connected tool it keeps only the names of environment variables, never their
              values, and command lines are saved with tokens masked.
            </p>
            <p>
              Old worktrees you confirm go to the Trash, after Keel checks again that nothing is open in them and
              nothing is unsaved; choose Delete for good and they are deleted right away instead. node_modules folders
              and worktrees with unsaved work you choose to remove go to the Trash. Shared skills are links Keel records
              and only ever removes itself. Branches stay unless you tick Delete merged PR branches; then a removed
              worktree&apos;s merged branch is deleted with <span className="mono">git branch -d</span>, which refuses
              anything unmerged. Never the main or default branch.
            </p>
            <p className="never">
              <span>Never</span>
              <span className="mono" style={{ color: 'var(--text)', fontSize: '14px', margin: '0' }}>
                git branch -D
              </span>
              ,{' '}
              <span className="mono" style={{ color: 'var(--text)', fontSize: '14px', margin: '0' }}>
                --force
              </span>
              , deleting a branch with unmerged work, or moving a skill out of its project.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>Admin rights</h2>
          <div>
            <p>
              Only for lid-closed mode, which stays off until you turn it on. macOS asks for your password; one fixed
              command turns sleep off, and a watchdog turns it back on when agents finish, the battery runs low, the Mac
              gets hot, the longest run is reached or Keel quits. macOS asks each time a lid run starts.
            </p>
            <p className="never">
              <span>Never</span>A helper that outlives the run, or seeing your password. After a crash or power loss, a
              small startup file brings sleep back at the next restart.
            </p>
          </div>
        </section>
        <section className="row">
          <h2>What Keel writes</h2>
          <div>
            <p>
              Its settings and small status files in <span className="mono">~/Library/Application Support/Keel</span>,
              readable only by you. Beyond that, only what you switch on:
            </p>
            <ul>
              <li>
                Backups, in the folder above: a copy of the settings files Keel may change, made before it changes them
                and when you press Back up now. Secret values are removed. Never a sign-in or a transcript.
              </li>
              <li>
                Hooks and a status line in the Claude folders you connect, with a{' '}
                <span className="mono">.keel-backup</span> of the file first.
              </li>
              <li>
                In a Claude folder you have connected, two more hook entries: <span className="mono">PreToolUse</span>{' '}
                for <span className="mono">AskUserQuestion</span>, so you hear about questions at once, and{' '}
                <span className="mono">StopFailure</span>, so Keel can tell a stop at a usage limit from carrying on
                with credits. They are added when Keel starts. The first saves only the tool's name, never the question;
                the second saves one word saying why the turn stopped, never the error. Keel adds only its own missing
                entries.
              </li>
              <li>
                With Show limits and status on, five more hook entries so Keel can tell when a subagent may be stuck,
                and one small file per running subagent in the folder above, deleted when it stops. Never a prompt, an
                output or transcript text.
              </li>
              <li>
                One hook in each connected Claude folder and in Codex's hooks.json, with a backup, when you turn on
                Answer permission prompts in Keel. A waiting request stays in a private folder and is deleted once
                answered.
              </li>
              <li>Codex's hooks.json, when you turn on a pause option.</li>
              <li>
                The daily usage history, <span className="mono">usage-history.json</span>, in the folder above: for each
                account and day, how many points of the weekly limit were used, the first and last weekly percent, and
                how often the 5-hour limit passed 90%. Numbers and dates only, for 35 days, and it never leaves your
                Mac. No prompts, tokens, names or file names. Delete it to start over.
              </li>
              <li>One marked block in your shell startup file, with a backup, when you connect terminals.</li>
              <li>Links for skills you use everywhere.</li>
              <li>New account folders, when you add an account.</li>
              <li>A LaunchAgents file for Open at login, only if macOS refuses the normal login item.</li>
              <li>Keel itself in Applications, if you say yes when it offers to move there.</li>
              <li>
                During a lid-closed run, a temporary file in <span className="mono">/Library/LaunchDaemons</span> that
                restores sleep at startup. A normal end removes it.
              </li>
            </ul>
            <p>
              To uninstall: turn off the pause options, turn off Show limits and status for each account, and turn off
              New terminals use the selected account. Then quit Keel, delete the app and the folder above.
            </p>
          </div>
        </section>
        <section className="row" style={{ borderBottom: '1px solid var(--line)' }}>
          <h2>This website</h2>
          <div>
            <p>
              This website counts anonymous visits and clicks with PostHog, to see which parts are read and how many
              people press Download. It sets no cookies and makes no profiles. A random id ties one visit together: it
              lasts one tab session, stays in that tab and is gone when you close it.
            </p>
            <p>
              With Do Not Track or Global Privacy Control on in your browser, the site sends nothing at all. Like any
              server, PostHog sees your IP address when the counts arrive; the site asks PostHog not to store it and not
              to look up your location from it.
            </p>
            <p>
              This is separate from the app: Keel's own usage stats are opt-in and off by default (see Network above).
              The only thing the site saves in your browser is your Light or Dark choice, if you pick one.
            </p>
            <details>
              <summary>The full list of what the website can send</summary>
              <p>{siteAnalyticsFacts}</p>
              <ul>
                {siteAnalyticsEvents.map((line) => (
                  <li key={line}>{line}</li>
                ))}
              </ul>
            </details>
            <p className="never">
              <span>Never</span>Cookies, profiles, your location, anything you type, or anything at all with Do Not
              Track or Global Privacy Control on.
            </p>
          </div>
        </section>
        <p style={{ margin: '40px 0 0', fontSize: '14px', color: 'var(--text3)' }}>
          See also: <a href="/terms/">Terms</a>
        </p>
      </main>
    </LegalPage>
  );
}
