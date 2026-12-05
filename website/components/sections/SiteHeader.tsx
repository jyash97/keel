'use client';
// SiteHeader.tsx: the sticky top bar: brand, section links (the one in view is marked), Star on GitHub, the theme button
// and Download; a menu sheet on phones. Starts with a "Skip to content" link for keyboard users.
import { useRef, type KeyboardEvent } from 'react';
import { KeelLogo } from '@/components/KeelLogo';
import { DownloadIcon, GitHubIcon } from '@/components/Icons';
import { site } from '@/lib/site';
import type { SceneVals } from '@/lib/scene/types';

export function SiteHeader({ v }: { v: SceneVals }) {
  const menuButton = useRef<HTMLButtonElement>(null);

  // Escape closes the phone menu and puts focus back on the button that opened it.
  const onKeyDown = (e: KeyboardEvent) => {
    // (`v.menuOpen` is the string 'true' or 'false', ready for aria-expanded.)
    if (e.key === 'Escape' && v.menuOpen === 'true') {
      v.closeMenu();
      menuButton.current?.focus();
    }
  };

  return (
    <>
      {/* Hidden until it has focus (the .skip-link rule in landing.css). The story above Features is long. */}
      <a className="sr-only skip-link" href="#features">
        Skip to content
      </a>
      <header
        onKeyDown={onKeyDown}
        className="topbar"
        style={{
          position: 'sticky',
          top: '0',
          zIndex: '60',
          background: 'var(--hdrBg)',
          backdropFilter: 'blur(18px) saturate(1.5)',
          WebkitBackdropFilter: 'blur(18px) saturate(1.5)',
          boxShadow: `0 1px 0 ${v.hdrLine}`,
        }}
      >
        <nav aria-label="Main" className="topnav" data-analytics-location="nav">
          <a className="brand" href="#keel-story" aria-label="Keel, back to the top" data-analytics="top">
            <KeelLogo />
            <span>Keel</span>{' '}
          </a>
          <div className="toplinks hide-sm">
            <a className="toplink" href="#features" aria-current={v.nav_features} data-analytics="features">
              Features
            </a>
            <a className="toplink" href="#privacy" aria-current={v.nav_privacy} data-analytics="privacy">
              Privacy
            </a>
            <a className="toplink" href="#download" aria-current={v.nav_download} data-analytics="download_section">
              Download
            </a>
            <a className="toplink" href="#faq" aria-current={v.nav_faq} data-analytics="faq">
              FAQ
            </a>
          </div>
          <div className="topactions">
            <a
              className="iconlink hide-sm"
              href={site.repoUrl}
              target="_blank"
              rel="noopener"
              aria-label="Star Keel on GitHub"
              title="Star Keel on GitHub"
              data-analytics="github_star"
            >
              <GitHubIcon size={16} />
            </a>{' '}
            <button
              className="theme-btn"
              type="button"
              onClick={v.cycleTheme}
              aria-label={v.themeLabel}
              title={v.themeTitle}
            >
              <svg
                aria-hidden="true"
                style={{ display: v.themeAuto }}
                width="16"
                height="16"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.8"
              >
                <circle cx="12" cy="12" r="8.2"></circle>
                <path d="M12 3.8a8.2 8.2 0 0 1 0 16.4Z" fill="currentColor" stroke="none"></path>
              </svg>
              <svg
                aria-hidden="true"
                style={{ display: v.themeLight }}
                width="16"
                height="16"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.8"
                strokeLinecap="round"
              >
                <circle cx="12" cy="12" r="4.2"></circle>
                <path d="M12 2.5v2.2M12 19.3v2.2M2.5 12h2.2M19.3 12h2.2M5.3 5.3l1.6 1.6M17.1 17.1l1.6 1.6M5.3 18.7l1.6-1.6M17.1 6.9l1.6-1.6"></path>
              </svg>
              <svg
                aria-hidden="true"
                style={{ display: v.themeDark }}
                width="16"
                height="16"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.8"
                strokeLinejoin="round"
              >
                <path d="M20 14.6A8.3 8.3 0 0 1 9.4 4a8.3 8.3 0 1 0 10.6 10.6Z"></path>
              </svg>
            </button>{' '}
            <span className="topsep hide-sm" aria-hidden="true"></span>{' '}
            <a className="btn btn-primary topcta hide-sm" href={v.downloadHref}>
              <DownloadIcon size={15} />
              Download
            </a>{' '}
            <button
              ref={menuButton}
              className="menu-btn show-sm"
              type="button"
              onClick={v.toggleMenu}
              aria-expanded={v.menuOpen}
              aria-controls="keel-menu"
              aria-label="Menu"
            >
              <svg
                aria-hidden="true"
                width="18"
                height="18"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.8"
                strokeLinecap="round"
              >
                <path d="M4 8h16M4 16h16"></path>
              </svg>
            </button>
          </div>
        </nav>
        <div id="keel-menu" className="sheet show-sm" style={{ display: v.menuDisplay }} data-analytics-location="menu">
          <a className="sheetlink" href="#features" onClick={v.closeMenu} data-analytics="features">
            Features
          </a>
          <a className="sheetlink" href="#privacy" onClick={v.closeMenu} data-analytics="privacy">
            Privacy
          </a>
          <a className="sheetlink" href="#download" onClick={v.closeMenu} data-analytics="download_section">
            Download
          </a>
          <a className="sheetlink" href="#faq" onClick={v.closeMenu} data-analytics="faq">
            FAQ
          </a>{' '}
          <a
            className="btn btn-primary"
            href={v.downloadHref}
            onClick={v.closeMenu}
            style={{ width: '100%', boxSizing: 'border-box', marginTop: '8px' }}
          >
            <DownloadIcon size={15} />
            Download Keel
          </a>
        </div>
      </header>
    </>
  );
}
