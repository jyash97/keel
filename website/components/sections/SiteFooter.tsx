// SiteFooter.tsx: links, legal pages and support. Outside links come from lib/site.ts.
import { KeelLogo } from '@/components/KeelLogo';
import { site } from '@/lib/site';

export function SiteFooter() {
  return (
    <>
      <footer className="site-foot">
        <div className="foot-in">
          <div className="foot-grid">
            <div className="foot-brand">
              <a className="brand" href="#keel-story">
                <KeelLogo />
                <span>Keel</span>
              </a>
              <p>A quiet menu bar app that keeps your Mac calm while Claude Code and Codex work. Free for everyone.</p>
              <div className="foot-pills">
                <a className="foot-pill" href={site.sponsorUrl} target="_blank" rel="noopener">
                  <svg
                    aria-hidden="true"
                    width="14"
                    height="14"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="1.8"
                    strokeLinejoin="round"
                  >
                    <path d="M12 20s-7.5-4.6-7.5-10.2A4.3 4.3 0 0 1 12 7.2a4.3 4.3 0 0 1 7.5 2.6C19.5 15.4 12 20 12 20Z"></path>
                  </svg>
                  Sponsor
                </a>{' '}
                <a className="foot-pill" href={site.coffeeUrl} target="_blank" rel="noopener">
                  <svg
                    aria-hidden="true"
                    width="14"
                    height="14"
                    viewBox="0 0 24 24"
                    fill="none"
                    stroke="currentColor"
                    strokeWidth="1.8"
                    strokeLinecap="round"
                    strokeLinejoin="round"
                  >
                    <path d="M4.5 9h12v5.5a5 5 0 0 1-5 5h-2a5 5 0 0 1-5-5Z"></path>
                    <path d="M16.5 10.5h1.2a2.3 2.3 0 0 1 0 4.6h-1.4"></path>
                    <path d="M8.5 3.5c-.6.8.6 1.6 0 2.5M12 3.5c-.6.8.6 1.6 0 2.5"></path>
                  </svg>
                  Buy me a coffee
                </a>
              </div>
            </div>
            <nav className="foot-col" aria-label="Product">
              <p className="foot-h">Product</p>
              <a href="#features">Features</a> <a href="#privacy">Privacy</a> <a href="#download">Download</a>{' '}
              <a href="#faq">FAQ</a>
            </nav>
            <nav className="foot-col" aria-label="Legal">
              <p className="foot-h">Legal</p>
              <a href="/privacy/">Privacy policy</a> <a href="/terms/">Terms of use</a>{' '}
              <a href={site.repoUrl} target="_blank" rel="noopener">
                Open source (MIT)
              </a>
            </nav>
            <nav className="foot-col" aria-label="Support">
              <p className="foot-h">Support</p>
              <a href={site.repoUrl} target="_blank" rel="noopener">
                GitHub
              </a>{' '}
              <a href={site.sponsorUrl} target="_blank" rel="noopener">
                GitHub Sponsors
              </a>{' '}
              <a href={site.coffeeUrl} target="_blank" rel="noopener">
                Buy me a coffee
              </a>
            </nav>
          </div>
          <div className="foot-bottom">
            <span>© 2026 Keel. Made by one developer in Indore, India.</span>{' '}
            <span style={{ display: 'inline-flex', flexWrap: 'wrap', gap: '8px 20px', alignItems: 'center' }}>
              <span className="foot-status">
                <i></i>macOS 13 or later
              </span>
              <a href="https://shaders.paper.design" target="_blank" rel="noopener">
                Shaders by Paper
              </a>
            </span>
          </div>
        </div>
      </footer>
    </>
  );
}
