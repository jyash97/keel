import type { MetadataRoute } from 'next';
import { site } from '@/lib/site';

export const dynamic = 'force-static';

// The web app manifest: the name and icons a browser uses when the site is saved to a home screen.
export default function manifest(): MetadataRoute.Manifest {
  return {
    name: 'Keel',
    short_name: 'Keel',
    description: site.description,
    start_url: '/',
    display: 'browser',
    background_color: '#111214',
    theme_color: '#111214',
    icons: [
      { src: '/icon-192.png', sizes: '192x192', type: 'image/png' },
      { src: '/icon-512.png', sizes: '512x512', type: 'image/png' },
    ],
  };
}
