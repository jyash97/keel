'use client';
// SiteHeader.tsx: the sticky top bar: brand, section links (the one in view is marked), Sponsor, the theme button
// and Download; a menu sheet on phones. Starts with a "Skip to content" link for keyboard users.
import { useRef, type KeyboardEvent } from 'react';
import { KeelLogo } from '@/components/KeelLogo';
import type { SceneVals } from '@/lib/scene/types';

export function SiteHeader({ v }: { v: SceneVals }) {
  const menuButton = useRef<HTMLButtonElement>(null);

  // Escape closes the phone menu and puts focus back on the button that opened it.
  const onKeyDown = (e: KeyboardEvent) => {
    // (`menuOpen` is the string 'true' or 'false' for aria-expanded, or a boolean once the scene types it.)
    if (e.key === 'Escape' && String(v.menuOpen) === 'true') {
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
        <nav aria-label="Main" className="topnav">
          <a className="brand" href="#keel-story" aria-label="Keel, back to the top">
            <KeelLogo />
            <span>Keel</span>{' '}
          </a>
          <div className="toplinks hide-sm">
            <a className="toplink" href="#features" aria-current={v.nav_features}>
              Features
            </a>
            <a className="toplink" href="#privacy" aria-current={v.nav_privacy}>
              Privacy
            </a>
            <a className="toplink" href="#download" aria-current={v.nav_download}>
              Download
            </a>
            <a className="toplink" href="#faq" aria-current={v.nav_faq}>
              FAQ
            </a>
          </div>
          <div className="topactions">
            <a
              className="iconlink hide-sm"
              href={v.sponsorHref}
              target="_blank"
              rel="noopener"
              style={{ display: v.sponsorNav }}
              aria-label="Support Keel"
              title="Support Keel"
            >
              <svg
                aria-hidden="true"
                width="15"
                height="15"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="1.8"
                strokeLinejoin="round"
              >
                <path d="M12 20s-7.5-4.6-7.5-10.2A4.3 4.3 0 0 1 12 7.2a4.3 4.3 0 0 1 7.5 2.6C19.5 15.4 12 20 12 20Z"></path>
              </svg>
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
              <svg
                aria-hidden="true"
                width="15"
                height="15"
                viewBox="0 0 24 24"
                fill="none"
                stroke="currentColor"
                strokeWidth="2"
                strokeLinecap="round"
                strokeLinejoin="round"
              >
                <path d="M12 4v11M7 11l5 5 5-5M5 20h14"></path>
              </svg>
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
        <div id="keel-menu" className="sheet show-sm" style={{ display: v.menuDisplay }}>
          <a className="sheetlink" href="#features" onClick={v.closeMenu}>
            Features
          </a>
          <a className="sheetlink" href="#privacy" onClick={v.closeMenu}>
            Privacy
          </a>
          <a className="sheetlink" href="#download" onClick={v.closeMenu}>
            Download
          </a>
          <a className="sheetlink" href="#faq" onClick={v.closeMenu}>
            FAQ
          </a>{' '}
          <a
            className="btn btn-primary"
            href={v.downloadHref}
            onClick={v.closeMenu}
            style={{ width: '100%', boxSizing: 'border-box', marginTop: '8px' }}
          >
            <svg
              aria-hidden="true"
              width="15"
              height="15"
              viewBox="0 0 24 24"
              fill="none"
              stroke="currentColor"
              strokeWidth="2"
              strokeLinecap="round"
              strokeLinejoin="round"
            >
              <path d="M12 4v11M7 11l5 5 5-5M5 20h14"></path>
            </svg>
            Download Keel
          </a>
        </div>
      </header>
    </>
  );
}
