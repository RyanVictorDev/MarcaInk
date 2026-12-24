"use client";

import { useCallback, useEffect, useRef, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Modal } from "@/components/ui/modal";
import { LoadingBlock, Skeleton } from "@/components/ui/skeleton";
import { useToast } from "@/components/ui/toast";
import { api, Billing } from "@/lib/api";
import { getToken } from "@/lib/auth-store";
import { cn, statusLabel } from "@/lib/utils";
import { PLAN_LIMITS, PLANS, planName } from "@/lib/plans";

const day = (iso: string) => new Date(iso.length === 10 ? `${iso}T12:00:00` : iso).toLocaleDateString("pt-BR");

export default function AssinaturaPage() {
  const toast = useToast();
  const [billing, setBilling] = useState<Billing | null>(null);
  const [busy, setBusy] = useState<string | null>(null);
  const [confirming, setConfirming] = useState(false);
  // Voltou do checkout pago: o webhook pode levar uns segundos para chegar.
  const [waiting, setWaiting] = useState(false);
  const polls = useRef(0);

  const load = useCallback(async () => {
    const token = getToken();
    if (!token) return null;
    const res = await api<{ billing: Billing }>("/api/v1/billing", { token });
    setBilling(res.billing);
    return res.billing;
  }, []);

  useEffect(() => {
    const params = new URLSearchParams(window.location.search);
    const back = params.get("checkout");
    if (back) window.history.replaceState(null, "", window.location.pathname);
    const token = getToken();
    if (!token) return;
    api<{ billing: Billing }>("/api/v1/billing", { token }).then(({ billing: b }) => {
      setBilling(b);
      if (back === "pago" && b.pending_plan) setWaiting(true);
      else if (back === "voltou" && b.pending_plan) toast.info("Pagamento não concluído", "Seu plano não mudou. Pode tentar de novo quando quiser.");
    });
  }, [toast]);

  useEffect(() => {
    if (!waiting) return;
    const timer = window.setInterval(async () => {
      polls.current += 1;
      const b = await load().catch(() => null);
      if (b && !b.pending_plan) {
        setWaiting(false);
        toast.success("Pagamento confirmado", `Plano ${planName(b.plan)} ativo.`);
      } else if (polls.current >= 20) {
        setWaiting(false);
        toast.info("Ainda confirmando", "O AbacatePay ainda não avisou o pagamento. Atualize a página em alguns minutos.");
      }
    }, 3000);
    return () => window.clearInterval(timer);
  }, [waiting, load, toast]);

  async function activate(plan: string) {
    const token = getToken();
    if (!token) return;
    setBusy(plan);
    try {
      const res = await api<{ mode: string; message?: string; checkout_url?: string }>("/api/v1/billing/checkout", {
        method: "POST",
        token,
        body: JSON.stringify({ plan }),
      });
      if (res.mode === "abacate" && res.checkout_url) {
        window.location.assign(res.checkout_url);
        return;
      }
      await load();
      toast.success("Assinatura atualizada", res.message);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível atualizar a assinatura.");
    }
    setBusy(null);
  }

  async function cancel() {
    const token = getToken();
    if (!token) return;
    setBusy("cancel");
    try {
      const res = await api<{ billing: Billing; message: string }>("/api/v1/billing/cancel", { method: "POST", token });
      setBilling(res.billing);
      toast.success("Assinatura cancelada", res.message);
      setConfirming(false);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível cancelar.");
    }
    setBusy(null);
  }

  if (!billing) {
    return (
      <LoadingBlock>
        <Skeleton className="h-9 w-44" />
        <Card className="space-y-3">
          <Skeleton className="h-4 w-16" />
          <Skeleton className="h-8 w-40" />
          <Skeleton className="h-4 w-48" />
        </Card>
        <Card className="space-y-3">
          <Skeleton className="h-5 w-48" />
          <div className="flex flex-wrap gap-2">
            <Skeleton className="h-10 w-28" />
            <Skeleton className="h-10 w-28" />
            <Skeleton className="h-10 w-28" />
          </div>
        </Card>
      </LoadingBlock>
    );
  }

  if (billing.free_access) {
    return (
      <div className="space-y-6">
        <h1 className="text-3xl font-semibold">Plano</h1>
        <Card>
          <p className="text-sm text-muted">Situação</p>
          <p className="mt-1 text-2xl font-semibold">Acesso liberado</p>
          <p className="mt-2 text-sm text-muted">Seu estúdio está usando o MarcaInk completo, sem cobrança e sem prazo de teste.</p>
        </Card>
      </div>
    );
  }

  const status = billing.subscription_status;
  const cancelledWithAccess = status === "cancelled" && billing.subscription_active && billing.current_period_end;

  return (
    <div className="space-y-6">
      <h1 className="text-3xl font-semibold">Plano</h1>
      <Card>
        <p className="text-sm text-muted">Situação</p>
        <p className="mt-1 text-2xl font-semibold">{statusLabel(status)}</p>
        <p className="mt-2 text-sm text-muted">
          Plano atual: <span className="text-foreground">{planName(billing.plan)}</span>
        </p>
        {status === "trialing" && billing.trial_ends_at && (
          <p className="mt-1 text-sm text-muted">Teste grátis até {day(billing.trial_ends_at)}</p>
        )}
        {status === "active" && billing.paid && billing.current_period_end && (
          <p className="mt-1 text-sm text-muted">Próxima cobrança por volta de {day(billing.current_period_end)}</p>
        )}
        {cancelledWithAccess && (
          <p className="mt-1 text-sm text-muted">Acesso liberado até {day(billing.current_period_end!)}. Depois disso, a agenda pública pausa.</p>
        )}
        {status === "past_due" && (
          <p className="mt-2 text-sm text-red-400">
            {billing.subscription_active && billing.past_due_until
              ? `A última cobrança falhou. O link de agendamento continua no ar até ${day(billing.past_due_until)}. Assine de novo abaixo até lá para nada parar.`
              : "A última cobrança falhou e o link de agendamento pausou. Assine de novo abaixo para voltar a receber agendamentos."}
          </p>
        )}
        {billing.pending_plan && (
          <p className="mt-3 flex items-center gap-2 rounded-xl border border-card-border px-3 py-2 text-sm" role="status" aria-live="polite">
            {waiting && <span className="h-2 w-2 animate-pulse rounded-full bg-accent" aria-hidden />}
            {waiting
              ? `Confirmando o pagamento do plano ${planName(billing.pending_plan)}…`
              : `Pagamento do plano ${planName(billing.pending_plan)} ainda não confirmado.`}
          </p>
        )}
        {status === "active" && billing.paid && (
          <button
            type="button"
            className="mt-4 text-sm text-muted underline-offset-4 hover:text-foreground hover:underline"
            onClick={() => setConfirming(true)}
          >
            Cancelar assinatura
          </button>
        )}
      </Card>
      <div>
        <p className="font-medium">Escolha o plano</p>
        <p className="mt-1 text-sm text-muted">
          {billing.provider === "mock"
            ? "Modo demonstração: a troca é aplicada na hora, sem cobrança."
            : "Pagamento mensal no cartão pelo AbacatePay. O plano muda assim que o pagamento é confirmado."}
        </p>
        <div className="mt-4 grid gap-3 md:grid-cols-3">
          {PLANS.map((plan) => {
            const current = plan.id === billing.plan && status === "active";
            return (
              <Card key={plan.id} className={cn("flex flex-col", plan.highlight && "border-accent/50 shadow-[0_0_40px_-16px_var(--accent)]")}>
                <p className="flex items-center justify-between text-sm text-muted">
                  {plan.name}
                  {plan.id === billing.plan ? (
                    <span className="rounded-full border border-card-border px-2 py-0.5 text-[11px]">Atual</span>
                  ) : (
                    plan.highlight && (
                      <span className="rounded-full bg-accent-fill px-2 py-0.5 text-[11px] font-semibold text-on-accent">Recomendado</span>
                    )
                  )}
                </p>
                <p className="mt-1 text-2xl font-semibold">
                  {plan.price}
                  <span className="text-sm font-normal text-muted">/mês</span>
                </p>
                <p className="mt-1 text-sm text-muted">{plan.artists}</p>
                {PLAN_LIMITS[plan.id] !== null && (billing.artist_count ?? 0) > (PLAN_LIMITS[plan.id] ?? 0) && (
                  <p className="mt-2 rounded-lg border border-amber-400/50 bg-amber-400/10 px-2.5 py-1.5 text-xs">
                    Sua equipe tem {billing.artist_count}. Neste plano, só {PLAN_LIMITS[plan.id] === 1 ? "o primeiro cadastrado fica" : `os ${PLAN_LIMITS[plan.id]} primeiros cadastrados ficam`} no link; os outros saem até você mudar de plano.
                  </p>
                )}
                <Button
                  className="mt-4"
                  variant={plan.highlight ? "primary" : "outline"}
                  disabled={current || busy !== null || waiting}
                  onClick={() => activate(plan.id)}
                >
                  {current ? "Seu plano" : busy === plan.id ? "Abrindo pagamento…" : `Assinar ${plan.name}`}
                </Button>
              </Card>
            );
          })}
        </div>
      </div>
      <Modal open={confirming} title="Cancelar assinatura?" onClose={() => setConfirming(false)}>
        <p className="text-sm text-muted">
          Não haverá novas cobranças. Você segue com acesso
          {billing.current_period_end ? ` até ${day(billing.current_period_end)}` : " até o fim do período pago"}; depois, a página de
          agendamento pausa.
        </p>
        <div className="mt-5 flex flex-col-reverse gap-2 sm:flex-row sm:justify-end">
          <Button variant="outline" onClick={() => setConfirming(false)}>
            Manter assinatura
          </Button>
          <Button variant="outline" className="text-red-400" disabled={busy === "cancel"} onClick={cancel}>
            {busy === "cancel" ? "Cancelando…" : "Cancelar assinatura"}
          </Button>
        </div>
      </Modal>
    </div>
  );
}
