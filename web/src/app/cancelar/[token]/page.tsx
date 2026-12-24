"use client";

import Link from "next/link";
import { useParams } from "next/navigation";
import { useEffect, useState } from "react";
import { ThemeToggle } from "@/components/theme-toggle";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Skeleton } from "@/components/ui/skeleton";
import { ApiError, CancellationInfo, publicApi } from "@/lib/api";
import { formatDateTime, formatMoney } from "@/lib/utils";

type State = "loading" | "ready" | "cancelled" | "missing" | "offline";

export default function CancelBookingPage() {
  const { token } = useParams<{ token: string }>();
  const [info, setInfo] = useState<CancellationInfo | null>(null);
  const [state, setState] = useState<State>("loading");
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");

  useEffect(() => {
    publicApi
      .cancellation(token)
      .then(({ appointment }) => {
        setInfo(appointment);
        setState(appointment.status === "cancelled" ? "cancelled" : "ready");
      })
      .catch((e) => setState(e instanceof ApiError && e.status === 404 ? "missing" : "offline"));
  }, [token]);

  async function cancel() {
    if (busy) return;
    setBusy(true);
    setError("");
    try {
      await publicApi.cancel(token);
      setState("cancelled");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Não foi possível cancelar agora.");
    } finally {
      setBusy(false);
    }
  }

  return (
    <div className="mx-auto min-h-screen max-w-lg px-4 pb-16 pt-8">
      <div className="flex justify-end">
        <ThemeToggle />
      </div>

      <div className="stencil-in mt-2">
        {state === "offline" && (
          <div role="alert" className="flex flex-col items-center gap-4 p-8 text-center">
            <p className="text-lg font-medium">Não deu para abrir seu agendamento</p>
            <p className="text-sm text-muted">Confira sua internet e tente de novo.</p>
            <Button onClick={() => window.location.reload()}>Tentar de novo</Button>
          </div>
        )}
        {state === "loading" && (
          <div className="space-y-3" aria-busy="true">
            <span className="sr-only">Carregando agendamento</span>
            <Skeleton className="h-8 w-56" />
            <Skeleton className="h-28 w-full" />
          </div>
        )}

        {state === "missing" && (
          <>
            <h1 className="text-2xl font-semibold">Link não encontrado</h1>
            <p className="mt-2 text-muted">Confira se copiou o link inteiro ou fale direto com o estúdio.</p>
          </>
        )}

        {info && state === "cancelled" && (
          <>
            <h1 className="text-2xl font-semibold">Agendamento cancelado</h1>
            <p className="mt-2 text-muted">
              Sua sessão de {formatDateTime(info.starts_at)} no {info.studio_name} foi cancelada e o estúdio já foi avisado.
            </p>
            <Link href={`/s/${info.studio_slug}`} className="mt-6 inline-block text-sm text-accent hover:underline">
              Marcar outro horário
            </Link>
          </>
        )}

        {info && state === "ready" && (
          <>
            <h1 className="text-2xl font-semibold">Cancelar agendamento</h1>
            <Card className="mt-6 space-y-1 text-sm">
              <p className="font-medium text-foreground">{info.service}</p>
              <p className="text-muted">
                {formatDateTime(info.starts_at)} · com {info.artist}
              </p>
              <p className="text-muted">{info.studio_name}</p>
            </Card>

            {info.cancellable ? (
              <>
                <p className="mt-4 text-sm text-muted">Depois de cancelar, o horário fica livre para outra pessoa.</p>
                {info.paid_cents > 0 && (
                  <p className="mt-2 text-sm text-muted">
                    Você já pagou {formatMoney(info.paid_cents)} ao estúdio. O que acontece com esse valor segue a política
                    de cancelamento do {info.studio_name}; o estúdio vai ser avisado.
                  </p>
                )}
                {error && <p className="mt-3 text-sm text-danger">{error}</p>}
                <Button className="mt-6 w-full" onClick={cancel} disabled={busy}>
                  {busy ? "Cancelando..." : "Cancelar minha sessão"}
                </Button>
              </>
            ) : (
              <p className="mt-4 text-sm text-muted">
                O cancelamento pelo link vale até {info.cancellation_hours}h antes da sessão. Agora, fale direto com o estúdio.
              </p>
            )}
          </>
        )}
      </div>
      <p className="mt-10 text-center text-xs text-muted">
        Agenda online por{" "}
        <Link href="/" className="font-semibold text-foreground hover:text-accent">
          MarcaInk
        </Link>
      </p>
    </div>
  );
}
