// The landing page, a server component. The scroll story and the header need the browser, so they live in
// <KeelSite /> (a client component); the sections after the story are static and are rendered here, once, at
// build time, then handed to it. The whole page is exported as static HTML.
import type { Metadata } from 'next';
import { KeelSite } from '@/components/KeelSite';
import { DownloadSection } from '@/components/sections/DownloadSection';
import { FaqSection } from '@/components/sections/FaqSection';
import { FeatureGrid } from '@/components/sections/FeatureGrid';
import { Features } from '@/components/sections/Features';
import { PrivacySection } from '@/components/sections/PrivacySection';
import { SetupSection } from '@/components/sections/SetupSection';
import { SiteFooter } from '@/components/sections/SiteFooter';
import { WaterSection } from '@/components/sections/WaterSection';
import { faqItems } from '@/lib/content/faq';
import { site } from '@/lib/site';
import './landing.css';
import './features.css';

export const metadata: Metadata = { alternates: { canonical: '/' } };

// Structured data, so search engines can show Keel as a free macOS app and the FAQ as questions and answers.
const softwareApplication = {
  '@context': 'https://schema.org',
  '@type': 'SoftwareApplication',
  name: 'Keel',
  description: site.description,
  url: site.url,
  applicationCategory: 'DeveloperApplication',
  operatingSystem: 'macOS 13 or later',
  featureList: [
    'Usage limits for Claude Code and Codex, across accounts, with a daily usage chart',
    'Pause agents near a usage limit or a budget per conversation, and resume with one click',
    'Know when an account starts using paid usage credits after a limit, and which session uses tokens fast',
    'Keep separate Claude Code and Codex accounts, like work and personal, each with its own sign-in and limits',
    'See which agent needs you or is asking a question, with a notification and a jump to its terminal',
    'Know when a subagent may be stuck',
    'Allow or deny an agent’s permission prompt from the menu bar (optional)',
    'Pause agents when memory runs out',
    'See and stop the dev servers and tools agents leave running',
    'Keep your Mac awake while agents work, even with the lid closed',
    'Remove old git worktrees agents made',
    'One list of skills and tools across Claude Code, Codex, Gemini CLI and Cursor, with a security check',
    'Free and open source (MIT)',
  ],
  downloadUrl: site.downloadUrl,
  license: 'https://opensource.org/licenses/MIT',
  isAccessibleForFree: true,
  offers: { '@type': 'Offer', price: '0', priceCurrency: 'USD' },
  author: { '@type': 'Person', name: 'jyash97', url: 'https://github.com/jyash97' },
  codeRepository: site.repoUrl,
  image: new URL('/og.png', site.url).toString(),
};

const faqPage = {
  '@context': 'https://schema.org',
  '@type': 'FAQPage',
  mainEntity: faqItems.map(({ q, a }) => ({
    '@type': 'Question',
    name: q,
    acceptedAnswer: { '@type': 'Answer', text: a },
  })),
};

/** JSON for a <script>: "<" is escaped so no text can close the tag. */
const json = (data: object) => JSON.stringify(data).replace(/</g, '\\u003c');

export default function Home() {
  return (
    <>
      <KeelSite
        below={
          <>
            <Features />
            <FeatureGrid />
            <PrivacySection />
            <SetupSection />
            <DownloadSection />
            <FaqSection />
            <WaterSection />
          </>
        }
        footer={<SiteFooter />}
      />
      <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: json(softwareApplication) }} />
      <script type="application/ld+json" dangerouslySetInnerHTML={{ __html: json(faqPage) }} />
    </>
  );
}
