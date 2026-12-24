"use client";

import { useEffect, useMemo, useState } from "react";
import { MessageCircle, Search } from "lucide-react";
import { useStaff } from "@/components/staff-context";
import { Card } from "@/components/ui/card";
import { Input } from "@/components/ui/input";
import { LoadingBlock, SkeletonRows } from "@/components/ui/skeleton";
import { api } from "@/lib/api";
import { getToken } from "@/lib/auth-store";
import { whatsappUrl } from "@/lib/calendar";
import { cn, formatBrl } from "@/lib/utils";
import { displayPhone } from "@/lib/validators";

type Client = {
  phone: string;
  name: string;
  visits: number;
  last_visit_at: string | null;
  next_at: string | null;
  no_shows: number;
  paid_cents: number;
  open_fee_cents?: number;
  away: boolean;
};

type Filter = "all" | "away";

function daysSince(iso: string) {
  return Math.max(0, Math.floor((Date.now() - new Date(iso).getTime()) / 86_400_000));
}

function shortDate(iso: string) {
  return new Intl.DateTimeFormat("pt-BR", { day: "2-digit", month: "short", hour: "2-digit", minute: "2-digit" }).format(new Date(iso));
}

function lastVisitLabel(client: Client) {
  if (!client.last_visit_at) return "Ainda não veio";
  const days = daysSince(client.last_visit_at);
  if (days === 0) return "Veio hoje";
  if (days === 1) return "Veio ontem";
  return `Veio há ${days} dias`;
}

export default function ClientesPage() {
  const { studio } = useStaff();
  const [clients, setClients] = useState<Client[]>([]);
  const [awayDays, setAwayDays] = useState(30);
  const [loading, setLoading] = useState(true);
  const [error, setError] = useState("");
  const [query, setQuery] = useState("");
  const [filter, setFilter] = useState<Filter>("all");

  useEffect(() => {
    const token = getToken();
    if (!token) return;
    const handle = window.setTimeout(() => {
      const search = query.trim() ? `?q=${encodeURIComponent(query.trim())}` : "";
      api<{ clients: Client[]; away_days: number }>(`/api/v1/clients${search}`, { token })
        .then((response) => {
          setClients(response.clients);
          setAwayDays(response.away_days);
          setError("");
        })
        .catch((err) => setError(err instanceof Error ? err.message : "Não foi possível carregar os clientes."))
        .finally(() => setLoading(false));
    }, query ? 250 : 0);
    return () => window.clearTimeout(handle);
  }, [query]);

  const awayCount = useMemo(() => clients.filter((client) => client.away).length, [clients]);
  const shown = filter === "away" ? clients.filter((client) => client.away) : clients;

  function comeBackText(client: Client) {
    const firstName = client.name.split(" ")[0];
    const link = typeof window === "undefined" ? "" : `${window.location.origin}/s/${studio.slug}`;
    return `Oi, ${firstName}! Faz um tempinho que você não aparece aqui no ${studio.name}. Bora planejar a próxima tattoo? Escolhe o melhor horário por aqui: ${link}`;
  }

  return (
    <div className="space-y-6">
      <div>
        <h1 className="text-2xl font-semibold sm:text-3xl">Clientes</h1>
        <p className="text-muted">Quem já tatuou com vocês, quantas sessões fez e quem sumiu.</p>
      </div>

      <div className="flex flex-col gap-3 sm:flex-row sm:items-center">
        <div className="relative flex-1">
          <Search className="pointer-events-none absolute left-3.5 top-1/2 h-4 w-4 -translate-y-1/2 text-muted" aria-hidden />
          <Input
            aria-label="Buscar cliente"
            placeholder="Buscar por nome ou WhatsApp"
            value={query}
            onChange={(event) => setQuery(event.target.value)}
            className="pl-10"
          />
        </div>
        <div className="flex gap-2" role="group" aria-label="Filtro">
          {([
            ["all", `Todos (${clients.length})`],
            ["away", `Sumidos (${awayCount})`],
          ] as const).map(([value, label]) => (
            <button
              key={value}
              type="button"
              aria-pressed={filter === value}
              onClick={() => setFilter(value)}
              className={cn(
                "rounded-xl border px-3 py-2 text-sm font-medium transition",
                filter === value ? "border-accent bg-accent/15 text-accent" : "border-card-border text-muted hover:bg-hover hover:text-foreground"
              )}
            >
              {label}
            </button>
          ))}
        </div>
      </div>

      {filter === "away" && (
        <p className="text-sm text-muted">
          Sem visita há mais de {awayDays} dias e sem horário marcado. Um &quot;chamar de volta&quot; costuma trazer boa parte deles.
        </p>
      )}

      {loading ? (
        <LoadingBlock label="Carregando clientes">
          <SkeletonRows />
        </LoadingBlock>
      ) : error ? (
        <Card className="text-center">
          <p className="font-medium">Não deu para carregar os clientes</p>
          <p className="text-sm text-muted">{error}</p>
        </Card>
      ) : shown.length === 0 ? (
        <Card className="text-center text-sm text-muted">
          {filter === "away" ? "Ninguém sumido. A clientela está em dia." : "Quando alguém marcar, aparece aqui."}
        </Card>
      ) : (
        <ul className="grid gap-3 md:grid-cols-2">
          {shown.map((client) => (
            <li key={client.phone} className="min-w-0">
              <Card className="flex h-full flex-col gap-3 p-4">
                <div className="flex items-start justify-between gap-3">
                  <div className="min-w-0">
                    <p className="truncate font-medium">{client.name}</p>
                    <p className="text-sm text-muted">{displayPhone(client.phone)}</p>
                  </div>
                  <div className="flex shrink-0 flex-col items-end gap-1">
                    {(client.open_fee_cents ?? 0) > 0 && (
                      <span className="rounded-full border border-violet-400/50 px-2 py-0.5 text-xs text-violet-300 light:text-violet-800">
                        Multa {formatBrl(client.open_fee_cents ?? 0)}
                      </span>
                    )}
                    {client.away && (
                      <span className="rounded-full border border-amber-400/50 px-2 py-0.5 text-xs text-amber-300 light:text-amber-800">Sumido</span>
                    )}
                  </div>
                </div>
                <dl className="grid grid-cols-3 gap-2 text-sm">
                  <div>
                    <dt className="text-xs text-muted">Sessões</dt>
                    <dd className="font-medium">{client.visits}</dd>
                  </div>
                  <div>
                    <dt className="text-xs text-muted">Pagou</dt>
                    <dd className="font-medium">{formatBrl(client.paid_cents)}</dd>
                  </div>
                  <div>
                    <dt className="text-xs text-muted">Faltas</dt>
                    <dd className="font-medium">{client.no_shows}</dd>
                  </div>
                </dl>
                <div className="mt-auto flex items-center justify-between gap-3 border-t border-card-border pt-3 text-sm">
                  <span className="text-muted">
                    {client.next_at ? <>Próximo: <span className="text-foreground">{shortDate(client.next_at)}</span></> : lastVisitLabel(client)}
                  </span>
                  <a
                    href={whatsappUrl(client.phone, comeBackText(client))}
                    target="_blank"
                    rel="noopener noreferrer"
                    className={cn(
                      "inline-flex shrink-0 items-center gap-1.5 rounded-lg px-2.5 py-1.5 text-xs font-medium",
                      client.away ? "bg-accent-fill text-on-accent" : "border border-accent/40 text-accent hover:bg-accent/10"
                    )}
                  >
                    <MessageCircle className="h-3.5 w-3.5" aria-hidden />
                    {client.away ? "Chamar de volta" : "WhatsApp"}
                  </a>
                </div>
              </Card>
            </li>
          ))}
        </ul>
      )}
    </div>
  );
}
