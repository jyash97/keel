// FaqSection.tsx: questions people ask, as native <details> (no script). The questions are in
// lib/content/faq.ts; add one there and it shows up here and in the page's FAQ structured data.
import { Chevron } from '@/components/Chevron';
import { faqItems } from '@/lib/content/faq';

export function FaqSection() {
  return (
    <section
      id="faq"
      className="faq"
      data-analytics-section="faq"
      data-analytics-location="faq"
      style={{ borderTop: '1px solid var(--line)' }}
    >
      <div style={{ maxWidth: '780px', margin: '0 auto', padding: '104px 24px' }}>
        <p className="eyebrow">Questions</p>
        <h2
          style={{
            margin: '0 0 28px',
            fontSize: '42px',
            lineHeight: '1.06',
            fontWeight: '600',
            letterSpacing: '-0.03em',
          }}
        >
          Before you download
        </h2>
        {faqItems.map((item, i) => (
          <details
            key={item.id}
            // faq_opened (lib/analytics.ts) sends this id, never the question's text.
            data-analytics-faq={item.id}
            style={{
              borderTop: '1px solid var(--line)',
              // Each question has a rule above it; the last one also closes the list with a rule below.
              borderBottom: i === faqItems.length - 1 ? '1px solid var(--line)' : undefined,
            }}
          >
            <summary>
              {item.q}
              <Chevron />
            </summary>
            <p style={{ margin: '0 0 22px', color: 'var(--text2)' }}>{item.a}</p>
          </details>
        ))}
      </div>
    </section>
  );
}
