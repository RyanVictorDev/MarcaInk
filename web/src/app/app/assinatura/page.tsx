"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { LoadingBlock, Skeleton } from "@/components/ui/skeleton";
import { useToast } from "@/components/ui/toast";
import { api, Studio } from "@/lib/api";
import { getToken } from "@/lib/auth-store";
import { statusLabel } from "@/lib/utils";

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
      <h1 className="text-3xl font-semibold">Assinatura</h1>
      <Card>
        <p className="text-sm text-muted">Status</p>
        <p className="mt-1 text-2xl font-semibold">{statusLabel(studio.subscription_status)}</p>
        <p className="mt-2 text-sm text-muted">
          Plano atual: <span className="text-foreground">{studio.plan}</span>
        </p>
        {studio.trial_ends_at && (
          <p className="mt-1 text-sm text-muted">Trial até {new Date(studio.trial_ends_at).toLocaleDateString("pt-BR")}</p>
        )}
      </Card>
      <Card className="space-y-3">
        <p className="font-medium">Ativar com AbacatePay</p>
        <p className="text-sm text-muted">Pagamento recorrente via AbacatePay (Pix ou cartão).</p>
        <div className="flex flex-wrap gap-2">
          {["solo", "studio", "pro"].map((plan) => (
            <Button key={plan} variant="outline" onClick={() => activate(plan)}>
              Plano {plan}
            </Button>
          ))}
        </div>
      </Card>
    </div>
  );
}