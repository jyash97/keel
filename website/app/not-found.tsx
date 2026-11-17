import Link from 'next/link';
import { LegalPage } from '@/components/legal/LegalPage';

export default function NotFound() {
  return (
    <LegalPage>
      <main style={{ maxWidth: 980, margin: '0 auto', padding: '120px 24px' }}>
        <p className="mono" style={{ margin: '0 0 14px', fontSize: 12, color: 'var(--text3)' }}>
          404
        </p>
        <h1 style={{ margin: 0, fontSize: 44, fontWeight: 600, letterSpacing: '-0.03em' }}>This page drifted away.</h1>
        <p style={{ margin: '18px 0 0', color: 'var(--text2)' }}>
          <Link href="/">Back to the site</Link>
        </p>
      </main>
    </LegalPage>
  );
}
