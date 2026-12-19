"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { ArrowUpRight } from "lucide-react";
import { MethodSplit } from "@/components/method-split";
import { CountUp } from "@/components/count-up";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { LoadingBlock, Skeleton, SkeletonRows } from "@/components/ui/skeleton";
import { api, DashboardData } from "@/lib/api";
import { getToken } from "@/lib/auth-store";
import { useStaff } from "@/components/staff-context";
import { cn, sessionPriceLabel, statusLabel } from "@/lib/utils";

function statusTone(status: string) {
  if (status === "confirmed") return "border-emerald-400 bg-emerald-400 text-on-accent light:border-emerald-800 light:bg-emerald-800 light:text-white";
  if (status === "completed") return "border-sky-400 bg-sky-400 text-on-accent light:border-sky-800 light:bg-sky-800 light:text-white";
  if (status === "cancelled") return "border-rose-400 bg-rose-400 text-on-accent light:border-rose-800 light:bg-rose-800 light:text-white";
  if (status === "no_show") return "border-violet-400 bg-violet-400 text-on-accent light:border-violet-800 light:bg-violet-800 light:text-white";
  return "border-card-border text-muted";
}

function whenParts(iso: string) {
  const date = new Date(iso);
  return {
    day: new Intl.DateTimeFormat("pt-BR", { day: "2-digit" }).format(date),
    month: new Intl.DateTimeFormat("pt-BR", { month: "short" }).format(date).replace(".", ""),
    time: new Intl.DateTimeFormat("pt-BR", { hour: "2-digit", minute: "2-digit" }).format(date),
  };
}

export default function DashboardPage() {
  const { role } = useStaff();
  const [data, setData] = useState<DashboardData | null>(null);
  const ownAgenda = role === "artist";

  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    const token = getToken();
    if (!token) return;
    let active = true;
    const load = () =>
      api<DashboardData>("/api/v1/dashboard", { token })
        .then((next) => {
          if (!active) return;
          setData(next);
          setFailed(false);
        })
        .catch(() => {
          if (active) setFailed(true);
        });
    load();
    // Quando um cliente marca ou cancela pelo link, os números atualizam sozinhos.
    window.addEventListener("marcaink:bookings-changed", load);
    return () => {
      active = false;
      window.removeEventListener("marcaink:bookings-changed", load);
    };
  }, [attempt]);

  if (!data && failed) {
    return (
      <Card className="space-y-3">
        <p className="font-medium">Não deu para carregar o início</p>
        <p className="text-sm text-muted">Confira sua internet e tente de novo.</p>
        <Button variant="outline" onClick={() => setAttempt((value) => value + 1)}>
          Tentar de novo
        </Button>
      </Card>
    );
  }

  if (!data) {
    return (
      <LoadingBlock label="Carregando painel">
        <div className="flex flex-wrap items-end justify-between gap-4">
          <div className="space-y-2">
            <Skeleton className="h-9 w-48" />
            <Skeleton className="h-4 w-40" />
          </div>
          <Skeleton className="h-10 w-44" />
        </div>
        <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
          {Array.from({ length: 4 }, (_, index) => (
            <Card key={index} className="space-y-3">
              <Skeleton className="h-4 w-24" />
              <Skeleton className="h-8 w-20" />
              <Skeleton className="h-3 w-32" />
            </Card>
          ))}
        </div>
        <Card className="space-y-3">
          <Skeleton className="h-5 w-52" />
          <SkeletonRows count={4} />
        </Card>
      </LoadingBlock>
    );
  }

  const quotes =
    data.open_quotes === 1 ? "1 sessão com valor a confirmar" : `${data.open_quotes} sessões com valor a confirmar`;

  return (
    <div className="space-y-6">
      <div className="flex min-w-0 flex-col items-start gap-3 sm:flex-row sm:flex-wrap sm:items-end sm:justify-between sm:gap-4">
        <div className="min-w-0">
          <h1 className="text-2xl font-semibold sm:text-3xl">Início</h1>
          <p className="text-muted">{ownAgenda ? "Visão da sua agenda" : "Visão rápida do estúdio"}</p>
        </div>
        <Link href={data.public_booking_url} target="_blank" rel="noopener noreferrer">
          <Button variant="outline">
            Ver página pública <ArrowUpRight className="h-4 w-4" />
          </Button>
        </Link>
      </div>

      <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
        <Card className="flex h-full flex-col">
          <p className="text-sm text-muted">Hoje</p>
          <p className="mt-2 text-3xl font-semibold tabular-nums">{data.today_count}</p>
          <p className="mt-auto pt-3 text-xs text-muted">pendentes e confirmadas</p>
        </Card>
        <Card className="flex h-full flex-col">
          <p className="text-sm text-muted">Esta semana</p>
          <p className="mt-2 text-3xl font-semibold tabular-nums">{data.week_count}</p>
          <p className="mt-auto pt-3 text-xs text-muted">ainda por vir</p>
        </Card>
        <Link href="/app/relatorio" className="group block h-full rounded-2xl focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent/50">
          <Card className="flex h-full flex-col transition group-hover:border-accent/60">
            <p className="text-sm text-muted">Entrou hoje</p>
            <p className="mt-2 text-3xl font-semibold tabular-nums">
              <CountUp cents={data.today_cents} />
            </p>
            <p className="mt-auto pt-3 text-xs text-accent">Abrir o dia</p>
          </Card>
        </Link>
        <Card className="flex h-full flex-col">
          <p className="text-sm text-muted">Cancelamentos</p>
          <p className="mt-2 text-3xl font-semibold tabular-nums">{data.cancellation_rate}%</p>
          <p className="mt-auto pt-3 text-xs text-muted">nos últimos 30 dias</p>
        </Card>
      </div>

      {data.today_cents > 0 && (
        <Card>
          <div className="mb-4 flex items-center justify-between gap-3">
            <h2 className="font-semibold">Como entrou hoje</h2>
            <Link href="/app/relatorio" className="text-sm text-accent hover:underline">
              Ver entradas
            </Link>
          </div>
          <MethodSplit byMethod={data.today_by_method} totalCents={data.today_cents} />
        </Card>
      )}

      {data.open_quotes > 0 && (
        <Link
          href="/app/agenda"
          className="flex items-center justify-between gap-3 rounded-2xl border border-accent/40 bg-accent/10 px-5 py-3 text-sm transition hover:bg-accent/15 focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent/50"
        >
          <span>{quotes}</span>
          <span className="shrink-0 text-accent">Ver na agenda</span>
        </Link>
      )}

      <Card>
        <div className="flex items-center justify-between gap-3">
          <h2 className="font-semibold">Próximos agendamentos</h2>
          <Link href="/app/agenda" className="text-sm text-accent hover:underline">
            Abrir agenda
          </Link>
        </div>
        <div className="mt-4 space-y-2">
          {data.upcoming.length === 0 && (
            <p className="text-sm text-muted">Nenhum agendamento futuro. Compartilhe seu link público.</p>
          )}
          {data.upcoming.map((appointment) => {
            const when = whenParts(appointment.starts_at);
            return (
              <Link
                key={appointment.id}
                href={`/app/agenda?sessao=${appointment.id}`}
                className="flex items-center gap-3 rounded-xl bg-surface-muted px-3 py-3 text-left transition hover:bg-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent/50 sm:px-4"
              >
                <span className="flex w-14 shrink-0 flex-col items-center rounded-lg bg-background/50 py-1.5 text-center">
                  <span className="text-sm font-semibold tabular-nums leading-none">{when.day}</span>
                  <span className="mt-0.5 text-[11px] uppercase tracking-wide text-muted">{when.month}</span>
                  <span className="mt-1 text-xs tabular-nums text-foreground">{when.time}</span>
                </span>
                <span className="min-w-0 flex-1">
                  <span className="block truncate font-medium text-foreground">{appointment.customer_name}</span>
                  <span className="block truncate text-sm text-muted">
                    {appointment.service}
                    {ownAgenda ? "" : ` · ${appointment.artist}`}
                    {` · ${sessionPriceLabel(appointment.price_cents, appointment.price_confirmed)}`}
                  </span>
                </span>
                <span className={cn("shrink-0 rounded-xl border px-2.5 py-1 text-xs font-medium", statusTone(appointment.status))}>
                  {statusLabel(appointment.status)}
                </span>
              </Link>
            );
          })}
        </div>
      </Card>
    </div>
  );
}
