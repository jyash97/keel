// LegalPage.tsx: the frame of the Privacy and Terms pages: a plain header with the mark and a way back.
// No script runs here: the colours follow <html data-theme>, set before paint by app/layout.tsx.
import Link from 'next/link';
import { KeelLogo } from '@/components/KeelLogo';
import type { ReactNode } from 'react';
import './legal.css';

export function LegalPage({ children }: { children: ReactNode }) {
  return (
    <div
      className="keel legal"
      style={{
        background: 'var(--bg)',
        color: 'var(--text)',
        fontFamily: 'var(--font-geist), -apple-system, sans-serif',
        lineHeight: 1.6,
        WebkitFontSmoothing: 'antialiased',
        minHeight: '100vh',
      }}
    >
      <header style={{ borderBottom: '1px solid var(--line)' }}>
        <nav
          aria-label="Main"
          data-analytics-location="legal_header"
          style={{
            maxWidth: 1200,
            margin: '0 auto',
            padding: '10px 24px',
            display: 'flex',
            alignItems: 'center',
            gap: 24,
          }}
        >
          <Link
            href="/"
            data-analytics="home"
            style={{
              display: 'inline-flex',
              alignItems: 'center',
              gap: 10,
              minHeight: 44,
              fontWeight: 600,
              fontSize: 17,
              textDecoration: 'none',
            }}
          >
            <KeelLogo tight size={13} style={{ translate: '0 1px' }} />
            Keel
          </Link>
          <span style={{ flex: 1 }} />
          <Link
            href="/"
            data-analytics="home"
            style={{
              fontSize: 14,
              color: 'var(--text2)',
              textDecoration: 'none',
              minHeight: 44,
              display: 'inline-flex',
              alignItems: 'center',
            }}
          >
            Back to the site
          </Link>
        </nav>
      </header>
      {children}
    </div>
  );
}
