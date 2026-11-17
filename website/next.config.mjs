// Static export: `next build` writes plain HTML, CSS and JS to out/, which Cloudflare Pages serves as is.
/** @type {import('next').NextConfig} */
const nextConfig = {
  output: 'export',
  trailingSlash: true,
  images: { unoptimized: true },
  reactStrictMode: true,
  poweredByHeader: false,
  // No ESLint setup in this project: skip the lint step instead of warning about it on every build.
  eslint: { ignoreDuringBuilds: true },
};

export default nextConfig;
