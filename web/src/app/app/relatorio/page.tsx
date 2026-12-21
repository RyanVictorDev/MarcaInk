"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { useStaff } from "@/components/staff-context";
import { MethodSplit, methodTone } from "@/components/method-split";
import { CountUp } from "@/components/count-up";
import { Card } from "@/components/ui/card";
import { DatePicker } from "@/components/ui/date-picker";
import { LoadingBlock, Skeleton, SkeletonRows } from "@/components/ui/skeleton";
import { useToast } from "@/components/ui/toast";
import { api } from "@/lib/api";
import { getToken } from "@/lib/auth-store";
import { cn, formatBrl, PAYMENT_LABELS } from "@/lib/utils";

type Entry = {
  id: number;
  paid_at: string;
  amount_cents: number;
  method: string;
  note: string | null;
  appointment_id: number;
  customer_name: string;
  service: string;
  artist: string;
  automatic?: boolean;
  reviewed?: boolean;
};

type Report = {
  auto_complete?: boolean;
  auto_payment_method?: string | null;
  to_review?: number;
  from: string;
  to: string;
  on: string;
  total_cents: number;
  by_method: Record<string, number>;
  by_artist?: ArtistTotal[];
  entries: Entry[];
};

type ArtistTotal = {
  artist_id: number;
  artist: string;
  total_cents: number;
  commission_percent: number | null;
  commission_cents: number | null;
};

type Preset = "today" | "yesterday" | "week" | "month";

function toISO(date: Date) {
  const month = String(date.getMonth() + 1).padStart(2, "0");
  const day = String(date.getDate()).padStart(2, "0");
  return `${date.getFullYear()}-${month}-${day}`;
}

function fromISO(value: string) {
  const [year, month, day] = value.split("-").map(Number);
  return new Date(year, (month || 1) - 1, day || 1);
}

function todayISO() {
  return toISO(new Date());
}

function addDays(iso: string, days: number) {
  const date = fromISO(iso);
  date.setDate(date.getDate() + days);
  return toISO(date);
}

function startOfWeek(iso: string) {
  const date = fromISO(iso);
  const offset = date.getDay() === 0 ? 6 : date.getDay() - 1;
  date.setDate(date.getDate() - offset);
  return toISO(date);
}

function startOfMonth(iso: string) {
  const date = fromISO(iso);
  return toISO(new Date(date.getFullYear(), date.getMonth(), 1));
}

function presetRange(preset: Preset) {
  const today = todayISO();
  if (preset === "today") return { from: today, to: today };
  if (preset === "yesterday") {
    const day = addDays(today, -1);
    return { from: day, to: day };
  }
  if (preset === "week") return { from: startOfWeek(today), to: today };
  return { from: startOfMonth(today), to: today };
}

function activePreset(from: string, to: string): Preset | null {
  const match = (["today", "yesterday", "week", "month"] as Preset[]).find((preset) => {
    const range = presetRange(preset);
    return range.from === from && range.to === to;
  });
  return match ?? null;
}

function clampRange(from: string, to: string) {
  let start = from;
  let end = to;
  if (start > end) [start, end] = [end, start];
  if (fromISO(end).getTime() - fromISO(start).getTime() > 366 * 86400000) start = addDays(end, -366);
  return { from: start, to: end };
}

function clock(iso: string) {
  return new Intl.DateTimeFormat("pt-BR", { hour: "2-digit", minute: "2-digit" }).format(new Date(iso));
}

function dayLabel(iso: string) {
  return new Intl.DateTimeFormat("pt-BR", { day: "2-digit", month: "2-digit" }).format(new Date(iso));
}

function entryCount(count: number) {
  if (count === 0) return "Nenhuma entrada";
  if (count === 1) return "1 entrada";
  return `${count} entradas`;
}

export default function ReportPage() {
  const { role } = useStaff();
  const initial = presetRange("today");
  const [from, setFrom] = useState(initial.from);
  const [to, setTo] = useState(initial.to);
  const [report, setReport] = useState<Report | null>(null);
  const [selected, setSelected] = useState<string[]>([]);
  const [reloadKey, setReloadKey] = useState(0);
  const [reviewing, setReviewing] = useState(false);
  const toast = useToast();
  const preset = activePreset(from, to);
  const ranged = from !== to;

  useEffect(() => {
    const token = getToken();
    if (!token) return;
    let ignore = false;
    setReport(null);
    setSelected([]);
    api<Report>(`/api/v1/report?from=${from}&to=${to}`, { token }).then((data) => {
      if (!ignore) setReport(data);
    });
    return () => {
      ignore = true;
    };
  }, [from, to, reloadKey]);

  async function markReviewed() {
    const token = getToken();
    if (!token) return;
    setReviewing(true);
    try {
      const result = await api<{ reviewed: number }>("/api/v1/report/review", { method: "POST", token, body: JSON.stringify({ from, to }) });
      toast.success("Conferido", result.reviewed === 1 ? "1 lançamento automático confirmado." : `${result.reviewed} lançamentos automáticos confirmados.`);
      setReloadKey((value) => value + 1);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível confirmar.");
    } finally {
      setReviewing(false);
    }
  }

  function applyRange(nextFrom: string, nextTo: string) {
    const range = clampRange(nextFrom, nextTo);
    setFrom(range.from);
    setTo(range.to);
  }

  function toggleMethod(method: string) {
    setSelected((current) => (current.includes(method) ? current.filter((item) => item !== method) : [...current, method]));
  }

  const methodsOnDay = Object.keys(PAYMENT_LABELS).filter((method) => (report?.by_method[method] || 0) > 0);
  const visible = report ? report.entries.filter((entry) => selected.length === 0 || selected.includes(entry.method)) : [];

  return (
    <div className="space-y-6">
      <div className="flex flex-wrap items-end justify-between gap-4">
        <div>
          <h1 className="text-3xl font-semibold">Caixa</h1>
          <p className="text-muted">{ranged ? "O que entrou no caixa nesse período" : "O que entrou no caixa nesse dia"}</p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <div className="flex flex-wrap gap-2" role="group" aria-label="Período">
            {(
              [
                ["today", "Hoje"],
                ["yesterday", "Ontem"],
                ["week", "Esta semana"],
                ["month", "Este mês"],
              ] as const
            ).map(([id, label]) => (
              <button
                key={id}
                type="button"
                aria-pressed={preset === id}
                onClick={() => {
                  const range = presetRange(id);
                  setFrom(range.from);
                  setTo(range.to);
                }}
                className={cn(
                  "rounded-full border px-3 py-1 text-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent/50",
                  preset === id ? "border-foreground/30 bg-hover text-foreground" : "border-card-border text-muted"
                )}
              >
                {label}
              </button>
            ))}
          </div>
          <div className="grid w-full grid-cols-2 gap-2 sm:flex sm:w-auto sm:items-center">
            <label className="flex flex-col gap-1 text-xs text-muted sm:flex-row sm:items-center sm:gap-2 sm:text-sm">
              De
              <DatePicker id="report-from" value={from} onChange={(value) => value && applyRange(value, to)} />
            </label>
            <label className="flex flex-col gap-1 text-xs text-muted sm:flex-row sm:items-center sm:gap-2 sm:text-sm">
              Até
              <DatePicker id="report-to" value={to} min={from} onChange={(value) => value && applyRange(from, value)} />
            </label>
          </div>
        </div>
      </div>

      {!report ? (
        <LoadingBlock label="Carregando caixa">
          <Card>
            <Skeleton className="h-4 w-16" />
            <Skeleton className="mt-3 h-10 w-40" />
            <Skeleton className="mt-4 h-2 w-full" />
          </Card>
          <Card className="space-y-3">
            <Skeleton className="h-5 w-28" />
            <SkeletonRows count={4} />
          </Card>
        </LoadingBlock>
      ) : (
        <>
          {report.auto_complete && (
            <Card className="flex flex-wrap items-center justify-between gap-3 border-accent/40 bg-accent/5">
              <div className="min-w-0 text-sm">
                <p className="font-medium text-foreground">Baixa automática ligada</p>
                <p className="mt-0.5 text-muted">
                  {report.auto_payment_method
                    ? `Horário concluído sozinho entra aqui como ${PAYMENT_LABELS[report.auto_payment_method] ?? report.auto_payment_method}.`
                    : "Horário passado vira concluído sozinho, sem lançar valor aqui."}{" "}
                  Todo dia às 21h você recebe um e-mail para conferir. Se alguém pagou diferente, toque na entrada e corrija.
                </p>
              </div>
              {(report.to_review ?? 0) > 0 && role !== "artist" && (
                <button
                  type="button"
                  disabled={reviewing}
                  onClick={markReviewed}
                  className="shrink-0 rounded-xl bg-accent-fill px-3 py-2 text-sm font-medium text-on-accent disabled:opacity-40"
                >
                  Está tudo certo ({report.to_review})
                </button>
              )}
            </Card>
          )}
          <Card>
            <div className="grid gap-6 lg:grid-cols-[minmax(0,16rem)_minmax(0,1fr)] lg:items-end">
              <div>
                <p className="text-sm text-muted">Entrou</p>
                <p className="mt-2 text-4xl font-semibold tracking-tight tabular-nums">
                  <CountUp cents={report.total_cents} />
                </p>
                <p className="mt-2 text-sm text-muted">{entryCount(report.entries.length)}</p>
              </div>
              {report.total_cents > 0 ? (
                <MethodSplit byMethod={report.by_method} totalCents={report.total_cents} active={selected} onToggle={toggleMethod} />
              ) : (
                <p className="text-sm text-muted">As entradas lançadas nas sessões da agenda aparecem aqui, separadas por Pix, dinheiro e cartão.</p>
              )}
            </div>
          </Card>

          {(report.by_artist ?? []).length > 0 && (
            <Card>
              <div className="flex flex-wrap items-center justify-between gap-3">
                <h2 className="font-semibold">Comissões</h2>
                <p className="text-sm text-muted">Sobre o que entrou no período</p>
              </div>
              <ul className="mt-4 divide-y divide-card-border">
                {(report.by_artist ?? []).map((row) => (
                  <li key={row.artist_id} className="flex items-center justify-between gap-3 py-2.5 text-sm">
                    <div className="min-w-0">
                      <p className="truncate font-medium">{row.artist}</p>
                      <p className="text-xs text-muted">
                        Entrou {formatBrl(row.total_cents)}
                        {row.commission_percent != null ? ` · ${row.commission_percent}%` : ""}
                      </p>
                    </div>
                    {row.commission_cents != null ? (
                      <p className="shrink-0 font-semibold tabular-nums text-accent">{formatBrl(row.commission_cents)}</p>
                    ) : (
                      <p className="shrink-0 text-xs text-muted">Sem % definida na Equipe</p>
                    )}
                  </li>
                ))}
              </ul>
            </Card>
          )}

          {report.entries.length > 0 && (
            <Card>
              <div className="flex flex-wrap items-center justify-between gap-3">
                <h2 className="font-semibold">Entradas</h2>
                <p className="text-sm text-muted">
                  {selected.length === 0 ? "Da mais recente para a mais antiga" : `${entryCount(visible.length)} de ${report.entries.length}`}
                </p>
              </div>
              <div className="mt-4 flex flex-wrap gap-2" role="group" aria-label="Filtrar por método">
                <button
                  type="button"
                  aria-pressed={selected.length === 0}
                  onClick={() => setSelected([])}
                  className={cn(
                    "rounded-full border px-3 py-1 text-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent/50",
                    selected.length === 0 ? "border-foreground/30 bg-hover text-foreground" : "border-card-border text-muted"
                  )}
                >
                  Todos
                </button>
                {methodsOnDay.map((method) => {
                  const tone = methodTone(method);
                  const pressed = selected.includes(method);
                  return (
                    <button
                      key={method}
                      type="button"
                      aria-pressed={pressed}
                      onClick={() => toggleMethod(method)}
                      className={cn(
                        "inline-flex items-center gap-1.5 rounded-full border px-3 py-1 text-sm focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent/50",
                        pressed ? tone.chip : "border-card-border text-muted"
                      )}
                    >
                      <span className={cn("h-2 w-2 rounded-full", tone.bar)} aria-hidden="true" />
                      {PAYMENT_LABELS[method] ?? method}
                    </button>
                  );
                })}
              </div>
              <div className="mt-4 space-y-2">
                {visible.length === 0 && <p className="text-sm text-muted">Nenhuma entrada com esses métodos.</p>}
                {visible.map((entry) => (
                  <Link
                    key={entry.id}
                    href={`/app/agenda?sessao=${entry.appointment_id}`}
                    className={cn(
                      "grid items-center gap-3 rounded-xl bg-surface-muted px-4 py-3 text-left transition hover:bg-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent/50",
                      ranged ? "grid-cols-[3.5rem_minmax(0,1fr)_auto]" : "grid-cols-[3.25rem_minmax(0,1fr)_auto]"
                    )}
                  >
                    <span className="text-sm font-medium tabular-nums text-muted">
                      {ranged && <span className="block text-xs">{dayLabel(entry.paid_at)}</span>}
                      {clock(entry.paid_at)}
                    </span>
                    <span className="min-w-0">
                      <span className="flex flex-wrap items-center gap-x-2 gap-y-1">
                        <span className="font-medium text-foreground">{entry.customer_name}</span>
                        <span className={cn("rounded-md border px-1.5 py-0.5 text-xs", methodTone(entry.method).chip)}>{PAYMENT_LABELS[entry.method] ?? entry.method}</span>
                        {entry.automatic && !entry.reviewed && (
                          <span className="rounded-md border border-amber-400/50 px-1.5 py-0.5 text-xs text-amber-300 light:text-amber-800">Automático · conferir</span>
                        )}
                      </span>
                      <span className="mt-0.5 block truncate text-sm text-muted">
                        {entry.service}
                        {role === "artist" ? "" : ` · ${entry.artist}`}
                        {entry.note ? ` · ${entry.note}` : ""}
                      </span>
                    </span>
                    <span className="shrink-0 text-sm font-medium tabular-nums text-foreground">{formatBrl(entry.amount_cents)}</span>
                  </Link>
                ))}
              </div>
            </Card>
          )}
        </>
      )}
    </div>
  );
}
