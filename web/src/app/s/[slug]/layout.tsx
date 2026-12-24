import type { Metadata } from "next";

// Título e prévia do link com o nome do estúdio (WhatsApp, Instagram, aba do navegador).
export async function generateMetadata({ params }: { params: Promise<{ slug: string }> }): Promise<Metadata> {
  const { slug } = await params;
  const fallback: Metadata = { title: "Agendamento online" };
  const api = process.env.API_PROXY_URL?.replace(/\/$/, "");
  if (!api) return fallback;

  try {
    const res = await fetch(`${api}/api/v1/public/studios/${encodeURIComponent(slug)}`, {
      next: { revalidate: 300 },
      signal: AbortSignal.timeout(1500),
    });
    if (!res.ok) return fallback;
    const { studio } = await res.json();
    const title = `Agende no ${studio.name}`;
    const description = "Escolha o serviço, o tatuador e o melhor horário para você.";
    return { title, description, openGraph: { title, description, type: "website", locale: "pt_BR" } };
  } catch {
    return fallback;
  }
}

export default function StudioLayout({ children }: { children: React.ReactNode }) {
  return children;
}
