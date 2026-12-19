"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { LoadingBlock, Skeleton } from "@/components/ui/skeleton";
import { useToast } from "@/components/ui/toast";
import { api, Studio } from "@/lib/api";
import { getToken } from "@/lib/auth-store";
import { cn, statusLabel } from "@/lib/utils";
import { PLANS, planName } from "@/lib/plans";

export default function AssinaturaPage() {
  const toast = useToast();
  const [studio, setStudio] = useState<Studio | null>(null);

  useEffect(() => {
    const token = getToken();
    if (!token) return;
    api<{ studio: Studio }>("/api/v1/studio", { token }).then((r) => setStudio(r.studio));
  }, []);

  async function activate(plan: string) {
    const token = getToken();
    if (!token) return;
    try {
      const res = await api<{ mode: string; message: string; checkout_url?: string }>("/api/v1/billing/checkout", {
        method: "POST",
        token,
        body: JSON.stringify({ plan }),
      });
      if (res.mode === "abacate" && res.checkout_url) {
        window.location.assign(res.checkout_url);
        return;
      }
      const me = await api<{ studio: Studio }>("/api/v1/studio", { token });
      setStudio(me.studio);
      toast.success("Assinatura atualizada", res.message);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível atualizar a assinatura.");
    }
  }

  if (!studio) {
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

  return (
    <div className="space-y-6">
      <h1 className="text-3xl font-semibold">Plano</h1>
      <Card>
        <p className="text-sm text-muted">Situação</p>
        <p className="mt-1 text-2xl font-semibold">{statusLabel(studio.subscription_status)}</p>
        <p className="mt-2 text-sm text-muted">
          Plano atual: <span className="text-foreground">{planName(studio.plan)}</span>
        </p>
        {studio.subscription_status === "trialing" && studio.trial_ends_at && (
          <p className="mt-1 text-sm text-muted">Teste grátis até {new Date(studio.trial_ends_at).toLocaleDateString("pt-BR")}</p>
        )}
      </Card>
      <div>
        <p className="font-medium">Escolha o plano</p>
        <p className="mt-1 text-sm text-muted">Pagamento recorrente pelo AbacatePay, no Pix ou no cartão.</p>
        <div className="mt-4 grid gap-3 md:grid-cols-3">
          {PLANS.map((plan) => {
            const current = plan.id === studio.plan && studio.subscription_status === "active";
            return (
              <Card key={plan.id} className={cn("flex flex-col", plan.highlight && "border-accent/50 shadow-[0_0_40px_-16px_var(--accent)]")}>
                <p className="flex items-center justify-between text-sm text-muted">
                  {plan.name}
                  {plan.id === studio.plan ? (
                    <span className="rounded-full border border-card-border px-2 py-0.5 text-[11px]">Atual</span>
                  ) : (
                    plan.highlight && (
                      <span className="rounded-full bg-accent-fill px-2 py-0.5 text-[11px] font-semibold text-on-accent">Mais escolhido</span>
                    )
                  )}
                </p>
                <p className="mt-1 text-2xl font-semibold">
                  {plan.price}
                  <span className="text-sm font-normal text-muted">/mês</span>
                </p>
                <p className="mt-1 text-sm text-muted">{plan.artists}</p>
                <Button
                  className="mt-4"
                  variant={plan.highlight ? "primary" : "outline"}
                  disabled={current}
                  onClick={() => activate(plan.id)}
                >
                  {current ? "Seu plano" : `Assinar ${plan.name}`}
                </Button>
              </Card>
            );
          })}
        </div>
      </div>
    </div>
  );
}