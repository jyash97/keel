// SiteFooter.tsx: links, legal pages and the GitHub repository (star it there). Outside links come from lib/site.ts.
import { KeelLogo } from '@/components/KeelLogo';
import { GitHubIcon } from '@/components/Icons';
import { site } from '@/lib/site';

export function SiteFooter() {
  return (
    <footer className="site-foot" data-analytics-location="footer">
      <div className="foot-in">
        <div className="foot-grid">
          <div className="foot-brand">
            <a className="brand" href="#keel-story" data-analytics="top">
              <KeelLogo tight size={12} />
              <span>Keel</span>
            </a>
            <p>Free and open source, for Claude Code and Codex.</p>
            <div className="foot-pills">
              <a className="foot-pill" href={site.repoUrl} target="_blank" rel="noopener" data-analytics="github_star">
                <GitHubIcon size={14} />
                Star on GitHub
              </a>
            </div>
          </div>
          <nav className="foot-col" aria-label="Product">
            <p className="foot-h">Product</p>
            <a href="#features" data-analytics="features">
              Features
            </a>{' '}
            <a href="#privacy" data-analytics="privacy">
              Privacy
            </a>{' '}
            <a href="#download" data-analytics="download_section">
              Download
            </a>{' '}
            <a href="#faq" data-analytics="faq">
              FAQ
            </a>
          </nav>
          <nav className="foot-col" aria-label="Legal">
            <p className="foot-h">Legal</p>
            <a href="/privacy/" data-analytics="privacy_page">
              Privacy policy
            </a>{' '}
            <a href="/terms/" data-analytics="terms_page">
              Terms of use
            </a>{' '}
            <a href={site.repoUrl} target="_blank" rel="noopener" data-analytics="github">
              Open source (GPL v3)
            </a>
          </nav>
          <nav className="foot-col" aria-label="Support">
            <p className="foot-h">Support</p>
            <a href={site.repoUrl} target="_blank" rel="noopener" data-analytics="github">
              GitHub
            </a>{' '}
            <a href={`${site.repoUrl}/issues`} target="_blank" rel="noopener" data-analytics="github">
              Report an issue
            </a>
          </nav>
        </div>
        <div className="foot-bottom">
          <span>
            © 2026 Keel. Made by{' '}
            <a href={site.authorUrl} rel="author" data-analytics="author" className="foot-author">
              Yash
            </a>{' '}
            in Indore, India.
          </span>{' '}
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
  );
}
