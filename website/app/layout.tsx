// layout.tsx: the document shell for every page: fonts (self-hosted by next/font), metadata, and a tiny
// script that sets <html data-theme> before the first paint so a light-mode visitor never sees a dark flash.
// The landing page's structured data (JSON-LD) is in app/page.tsx.
import type { Metadata, Viewport } from 'next';
import { Geist, Geist_Mono } from 'next/font/google';
import type { ReactNode } from 'react';
import { Analytics } from '@/components/Analytics';
import { DownloadNotice } from '@/components/DownloadNotice';
import { site } from '@/lib/site';
import { themeInitScript } from '@/lib/theme';
import './globals.css';

const geist = Geist({ subsets: ['latin'], variable: '--font-geist', display: 'swap' });
// The monospace face is only used by small labels below the first screen, so it is not preloaded.
const geistMono = Geist_Mono({
  subsets: ['latin'],
  variable: '--font-geist-mono',
  display: 'swap',
  preload: false,
});

const title = 'Keel: a menu bar app for Claude Code and Codex';

export const metadata: Metadata = {
  metadataBase: new URL(site.url),
  title: { default: title, template: '%s · Keel' },
  description: site.description,
  applicationName: 'Keel',
  openGraph: {
    type: 'website',
    url: '/',
    siteName: 'Keel',
    title,
    description: site.description,
    images: [site.ogImage],
  },
  twitter: { card: 'summary_large_image', title, description: site.description, images: [site.ogImage.url] },
  keywords: [
    'Claude Code',
    'Codex',
    'macOS',
    'menu bar app',
    'AI coding agents',
    'git worktrees',
    'memory',
    'usage limits',
    'usage chart',
    'skills',
    'MCP',
    'Agent Awake',
    'Gemini CLI',
    'memory pause',
    'Claude Code accounts',
    'open source',
  ],
  authors: [{ name: 'jyash97', url: site.repoUrl }],
  creator: 'jyash97',
  category: 'developer tools',
  icons: {
    icon: [
      { url: '/favicon.ico', sizes: '48x48' },
      { url: '/favicon.svg', type: 'image/svg+xml' },
    ],
    apple: '/apple-touch-icon.png',
  },
};

export const viewport: Viewport = {
  width: 'device-width',
  initialScale: 1,
  viewportFit: 'cover',
  themeColor: [
    { media: '(prefers-color-scheme: dark)', color: '#111214' },
    { media: '(prefers-color-scheme: light)', color: '#FBFBFA' },
  ],
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en" className={`${geist.variable} ${geistMono.variable}`} suppressHydrationWarning>
      <head>
        {/* Runs before paint: puts the saved or system theme on <html> (lib/theme.ts), so there is no flash. */}
        <script dangerouslySetInnerHTML={{ __html: themeInitScript }} />
      </head>
      <body>
        {children}
        {/* Anonymous visit and click counts (lib/analytics.ts): off without NEXT_PUBLIC_POSTHOG_KEY. */}
        <Analytics />
        {/* After a click on any disk-image link: what macOS will say on first open (Keel isn't notarized yet). */}
        <DownloadNotice />
      </body>
    </html>
  );
}
