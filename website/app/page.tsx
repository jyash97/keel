// The landing page, a server component. The scroll story and the header need the browser, so they live in
// <KeelSite /> (a client component); the sections after the story are static and are rendered here, once, at
// build time, then handed to it. The whole page is exported as static HTML.
import type { Metadata } from 'next';
import { KeelSite } from '@/components/KeelSite';
import { DownloadSection } from '@/components/sections/DownloadSection';
import { FaqSection } from '@/components/sections/FaqSection';
import { FeatureGrid } from '@/components/sections/FeatureGrid';
import { FirstOpenSection } from '@/components/sections/FirstOpenSection';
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
    'See your Claude Code and Codex usage limits, and pause agents before they run out',
    'Get a notification when an agent needs your answer',
    'Keep work and personal accounts apart, and see each one’s limits',
    'Pause agents when memory runs low, and stop what they left running',
    'Keep your Mac awake while agents work',
    'Move the old project copies (git worktrees) agents leave behind to the Trash',
    'Share one skill with Claude Code, Codex and every account',
    'Free and open source (GPL v3)',
  ],
  downloadUrl: site.downloadUrl,
  license: 'https://www.gnu.org/licenses/gpl-3.0.html',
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
            <FirstOpenSection />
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
