import type { NextConfig } from "next";

const dev = process.env.NODE_ENV !== "production";
// Com a API no mesmo endereço (produção), o navegador só fala com o próprio site.
const publicApi = process.env.NEXT_PUBLIC_API_URL?.trim() ?? "";
const apiOrigin = /^https?:\/\//.test(publicApi) ? ` ${new URL(publicApi).origin}` : "";

const securityHeaders = [
  { key: "X-Frame-Options", value: "DENY" },
  {
    key: "Content-Security-Policy",
    value:
      `frame-ancestors 'none'; base-uri 'self'; form-action 'self'; default-src 'self'; script-src 'self' 'unsafe-inline'${dev ? " 'unsafe-eval'" : ""}; style-src 'self' 'unsafe-inline'; img-src 'self' data: blob:; font-src 'self' data:; connect-src 'self'${apiOrigin}${dev ? " ws: http:" : ""}; object-src 'none'`,
  },
  { key: "Strict-Transport-Security", value: "max-age=31536000" },
  { key: "X-Content-Type-Options", value: "nosniff" },
  { key: "Referrer-Policy", value: "strict-origin-when-cross-origin" },
  { key: "Permissions-Policy", value: "camera=(), microphone=(), geolocation=()" },
];

const nextConfig: NextConfig = {
  poweredByHeader: false,
  async rewrites() {
    const api = process.env.API_PROXY_URL?.replace(/\/$/, "") || "http://api:3041";
    return [{ source: "/api/:path*", destination: `${api}/api/:path*` }];
  },
  async headers() {
    return [
      {
        source: "/:path*",
        headers: securityHeaders,
      },
    ];
  },
};

export default nextConfig;