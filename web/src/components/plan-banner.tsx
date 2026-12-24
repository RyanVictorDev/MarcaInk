"use client";

import Link from "next/link";
import { AlertTriangle, Clock } from "lucide-react";
import { useStaff } from "@/components/staff-context";
import { cn } from "@/lib/utils";

const WARN_DAYS = 3;
// Igual a Studio::PAST_DUE_GRACE_DAYS na API.
const PAST_DUE_GRACE_DAYS = 7;

function daysUntil(iso: string) {
  return Math.ceil((new Date(iso).getTime() - Date.now()) / 86_400_000);
}

// Avisa o dono no painel quando o link de agendamento parou ou está para parar.
export function PlanBanner() {
  const { studio, role } = useStaff();
  if (role !== "owner" || studio.free_access) return null;

  let tone: "warn" | "stop" | null = null;
  let text = "";

  if (studio.subscription_active === false) {
    tone = "stop";
    text =
      studio.subscription_status === "trialing"
        ? "Seu teste grátis acabou e o link de agendamento está pausado. Escolha um plano para os clientes voltarem a marcar."
        : studio.subscription_status === "past_due"
          ? "A última cobrança não passou e o link de agendamento está pausado. Atualize o pagamento para voltar a receber horários."
          : "Seu plano terminou e o link de agendamento está pausado. Renove para os clientes voltarem a marcar.";
  } else if (studio.subscription_status === "past_due" && studio.past_due_since) {
    const until = new Date(new Date(studio.past_due_since).getTime() + PAST_DUE_GRACE_DAYS * 86_400_000);
    tone = "warn";
    text = `A última cobrança não passou. O link de agendamento continua no ar até ${until.toLocaleDateString("pt-BR")}. Atualize o pagamento até lá para nada parar.`;
  } else if (studio.subscription_status === "trialing" && studio.trial_ends_at) {
    const days = daysUntil(studio.trial_ends_at);
    if (days <= WARN_DAYS) {
      tone = "warn";
      text = days <= 1 ? "Seu teste grátis acaba amanhã. Escolha um plano para o link não pausar." : `Seu teste grátis acaba em ${days} dias. Escolha um plano para o link não pausar.`;
    }
  } else if (studio.subscription_status === "cancelled" && studio.current_period_end) {
    const days = daysUntil(studio.current_period_end);
    if (days <= WARN_DAYS) {
      tone = "warn";
      text = days <= 1 ? "Seu plano foi cancelado e termina amanhã. Depois disso o link pausa." : `Seu plano foi cancelado e termina em ${days} dias. Depois disso o link pausa.`;
    }
  }

  const paused = studio.paused_artists ?? [];
  if (!tone && paused.length > 0 && studio.subscription_active !== false) {
    tone = "warn";
    const names = paused.length === 1 ? paused[0] : `${paused.slice(0, -1).join(", ")} e ${paused[paused.length - 1]}`;
    const allowance = studio.artist_limit === 1 ? "1 pessoa" : `${studio.artist_limit} pessoas`;
    text = `Seu plano inclui ${allowance} no link. ${names} ${paused.length === 1 ? "está fora" : "estão fora"} do link de agendamento até você mudar de plano. A agenda deles continua aqui.`;
  }

  if (!tone) return null;
  const Icon = tone === "stop" ? AlertTriangle : Clock;

  return (
    <div
      role={tone === "stop" ? "alert" : "status"}
      className={cn(
        "mb-4 flex flex-col gap-3 rounded-2xl border px-4 py-3 text-sm sm:flex-row sm:items-center sm:justify-between",
        tone === "stop" ? "border-danger/50 bg-danger/10 text-foreground" : "border-accent/40 bg-accent/10 text-foreground"
      )}
    >
      <p className="flex items-start gap-2">
        <Icon className={cn("mt-0.5 h-4 w-4 shrink-0", tone === "stop" ? "text-danger" : "text-accent")} aria-hidden />
        {text}
      </p>
      <Link href="/app/assinatura" className="shrink-0 rounded-xl bg-accent-fill px-3 py-2 text-center text-sm font-medium text-on-accent">
        Ver planos
      </Link>
    </div>
  );
}
