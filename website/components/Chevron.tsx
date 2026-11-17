// Chevron.tsx: the plus icon at the end of each FAQ question. The page's CSS (`.chev`) turns it into a minus
// when the <details> is open.
export function Chevron() {
  return (
    <svg
      className="chev"
      aria-hidden="true"
      width="16"
      height="16"
      viewBox="0 0 24 24"
      fill="none"
      stroke="currentColor"
      strokeWidth="2"
      strokeLinecap="round"
    >
      <path d="M12 5v14M5 12h14" />
    </svg>
  );
}
