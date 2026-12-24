"use client";

import { ReactNode, useEffect, useState } from "react";
import { ChevronDown } from "lucide-react";
import { DatePicker } from "@/components/ui/date-picker";
import { Skeleton } from "@/components/ui/skeleton";
import { useToast } from "@/components/ui/toast";
import { api } from "@/lib/api";
import { getToken } from "@/lib/auth-store";
import { whatsappUrl } from "@/lib/calendar";
import { placementLabel, sizeLabel } from "@/lib/tattoo";
import { useStaff } from "@/components/staff-context";
import { displayPhone, parsePriceToCents, PRICE_MAX_LENGTH } from "@/lib/validators";
import { cn, formatBrl, formatDateTime, PAYMENT_LABELS, sessionPriceLabel, statusLabel } from "@/lib/utils";

const STATUSES = ["confirmed", "completed", "cancelled", "no_show"] as const;
const METHODS = ["pix", "cash", "credit", "debit", "other"] as const;

const STATUS_TONE: Record<string, { idle: string; active: string }> = {
  confirmed: {
    idle: "border-emerald-400/45 text-emerald-300 hover:bg-emerald-400/10 light:border-emerald-800/45 light:bg-emerald-800/10 light:text-emerald-900",
    active: "border-emerald-400 bg-emerald-400 text-on-accent light:border-emerald-800 light:bg-emerald-800 light:text-white",
  },
  completed: {
    idle: "border-sky-400/45 text-sky-300 hover:bg-sky-400/10 light:border-sky-800/45 light:bg-sky-800/10 light:text-sky-900",
    active: "border-sky-400 bg-sky-400 text-on-accent light:border-sky-800 light:bg-sky-800 light:text-white",
  },
  cancelled: {
    idle: "border-rose-400/45 text-rose-300 hover:bg-rose-400/10 light:border-rose-800/45 light:bg-rose-800/10 light:text-rose-900",
    active: "border-rose-400 bg-rose-400 text-on-accent light:border-rose-800 light:bg-rose-800 light:text-white",
  },
  no_show: {
    idle: "border-violet-400/45 text-violet-300 hover:bg-violet-400/10 light:border-violet-800/45 light:bg-violet-800/10 light:text-violet-900",
    active: "border-violet-400 bg-violet-400 text-on-accent light:border-violet-800 light:bg-violet-800 light:text-white",
  },
};

type Payment = { id: number; amount_cents: number; method: string; note: string | null; paid_at: string; recorded_by: string | null; automatic?: boolean };
type Audit = { id: number; summary: string; created_at: string };
type Detail = {
  id: number;
  starts_at: string;
  ends_at: string;
  status: string;
  source: string;
  customer_name: string;
  customer_email: string | null;
  customer_phone: string;
  notes: string | null;
  price_cents: number | null;
  price_confirmed: boolean;
  reminder_sent_at: string | null;
  auto_completed_at?: string | null;
  fee_cents?: number | null;
  open_fee_cents?: number;
  tattoo_placement: string | null;
  tattoo_size: string | null;
  paid_cents: number;
  service: { name: string; duration_minutes?: number | null };
  artist: { name: string };
  payments: Payment[];
  audits: Audit[];
};

function clock(iso: string) {
  return new Intl.DateTimeFormat("pt-BR", { hour: "2-digit", minute: "2-digit" }).format(new Date(iso));
}

// O fim guardado inclui o intervalo de limpeza; para quem lê, vale o fim do serviço.
function serviceEnd(appointment: Detail) {
  const minutes = appointment.service.duration_minutes;
  if (!minutes) return appointment.ends_at;
  const end = new Date(new Date(appointment.starts_at).getTime() + minutes * 60_000);
  return end < new Date(appointment.ends_at) ? end.toISOString() : appointment.ends_at;
}

function cancelText(appointment: Detail, studioName: string, slug: string) {
  const firstName = appointment.customer_name.split(" ")[0];
  const link = typeof window === "undefined" ? "" : `${window.location.origin}/s/${slug}`;
  return `Oi, ${firstName}! ${studioName} aqui. Precisamos cancelar seu horário de ${formatDateTime(appointment.starts_at)}. Desculpa! Escolhe outro horário por aqui: ${link}`;
}

function reminderText(appointment: Detail, studioName: string) {
  const firstName = appointment.customer_name.split(" ")[0];
  const day = new Intl.DateTimeFormat("pt-BR", { weekday: "long", day: "2-digit", month: "2-digit" }).format(new Date(appointment.starts_at));
  return `Oi, ${firstName}! Passando pra lembrar do seu horário no ${studioName}: ${appointment.service.name}, ${day} às ${clock(appointment.starts_at)}. Se não puder vir, me avisa por aqui que eu libero o horário pra outra pessoa.`;
}

function feeText(appointment: Detail, studioName: string, pixKey?: string | null) {
  const firstName = appointment.customer_name.split(" ")[0];
  const reason = appointment.status === "no_show" ? "da falta" : "do cancelamento em cima da hora";
  const owed = formatBrl(appointment.open_fee_cents ?? 0);
  const pix = pixKey ? ` Chave Pix: ${pixKey}.` : "";
  return `Oi, ${firstName}! ${studioName} aqui. Ficou a multa ${reason} da sessão de ${formatDateTime(appointment.starts_at)}: ${owed}.${pix} Assim que pagar, me manda o comprovante que já libero seu próximo horário.`;
}

function sourceLabel(source: string) {
  if (source === "encaixe") return "Encaixe";
  if (source === "manual") return "Lançado pela equipe";
  return "Marcado pelo link";
}

export function SessionDetail({ id, role, onChanged }: { id: number; role: string; onChanged: () => void }) {
  const toast = useToast();
  const { studio } = useStaff();
  const [appointment, setAppointment] = useState<Detail | null>(null);
  const [price, setPrice] = useState("");
  const [amount, setAmount] = useState("");
  const [method, setMethod] = useState<string>("pix");
  const [note, setNote] = useState("");
  const [closing, setClosing] = useState(false);
  const [paying, setPaying] = useState(false);
  const [editingId, setEditingId] = useState<number | null>(null);
  const [editAmount, setEditAmount] = useState("");
  const [editMethod, setEditMethod] = useState("pix");
  const [editNote, setEditNote] = useState("");
  const [editDay, setEditDay] = useState("");
  const [confirmDelete, setConfirmDelete] = useState(false);
  const [historyOpen, setHistoryOpen] = useState(false);
  const [busy, setBusy] = useState(false);

  useEffect(() => {
    const token = getToken();
    if (!token) return;
    let ignore = false;
    api<{ appointment: Detail }>(`/api/v1/appointments/${id}`, { token }).then((data) => {
      if (ignore) return;
      setAppointment(data.appointment);
      setPrice(data.appointment.price_cents == null ? "" : (data.appointment.price_cents / 100).toFixed(2).replace(".", ","));
      const remaining = Math.max((data.appointment.price_cents ?? 0) - data.appointment.paid_cents, 0);
      setAmount(remaining ? (remaining / 100).toFixed(2).replace(".", ",") : "");
    });
    return () => {
      ignore = true;
    };
  }, [id]);

  function apply(next: Detail) {
    setAppointment(next);
    setPrice(next.price_cents == null ? "" : (next.price_cents / 100).toFixed(2).replace(".", ","));
    const remaining = Math.max((next.price_cents ?? 0) - next.paid_cents, 0);
    setAmount(remaining ? (remaining / 100).toFixed(2).replace(".", ",") : "");
    onChanged();
  }

  async function savePrice(confirm: boolean, raw = price) {
    const token = getToken();
    if (!token || !appointment) return;
    let cents: number | null = null;
    if (raw.trim()) {
      const parsed = parsePriceToCents(raw);
      if ("error" in parsed) {
        toast.error(parsed.error);
        return;
      }
      cents = parsed.cents;
    } else if (confirm) {
      toast.error("Informe o valor para confirmar.");
      return;
    }
    setBusy(true);
    try {
      const updated = await api<{ appointment: Detail }>(`/api/v1/appointments/${appointment.id}`, {
        method: "PATCH",
        token,
        body: JSON.stringify({ appointment: { price_cents: cents, price_confirmed: confirm && cents != null } }),
      });
      apply(updated.appointment);
      toast.success(confirm ? "Valor confirmado" : cents == null ? "Valor a confirmar" : "Valor atualizado");
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível salvar o valor.");
    } finally {
      setBusy(false);
    }
  }

  async function registerPayment(raw = amount) {
    const token = getToken();
    if (!token || !appointment) return null;
    if (!raw.trim()) return null;
    const parsed = parsePriceToCents(raw);
    if ("error" in parsed) {
      toast.error(parsed.error);
      return null;
    }
    if (parsed.cents <= 0) {
      toast.error("Informe o valor que entrou.");
      return null;
    }
    const updated = await api<{ appointment: Detail }>(`/api/v1/appointments/${appointment.id}/payments`, {
      method: "POST",
      token,
      body: JSON.stringify({ payment: { amount_cents: parsed.cents, method, note: note.trim() } }),
    });
    return updated.appointment;
  }

  async function setStatus(next: string, withPayment: boolean) {
    const token = getToken();
    if (!token || !appointment || appointment.status === next) return;
    if (next === "completed" && appointment.price_cents == null) {
      toast.error("Confirme o valor da sessão antes de concluir.");
      return;
    }
    const due = Math.max((appointment.price_cents ?? 0) - appointment.paid_cents, 0);
    const raw = amount.trim() || (due > 0 ? (due / 100).toFixed(2).replace(".", ",") : "");
    if (withPayment && !raw) {
      toast.error("Informe o valor que entrou, ou conclua sem entrada.");
      return;
    }
    setBusy(true);
    try {
      if (withPayment) {
        const paid = await registerPayment(raw);
        if (!paid) return;
        setAppointment(paid);
      }
      const updated = await api<{ appointment: Detail }>(`/api/v1/appointments/${appointment.id}`, {
        method: "PATCH",
        token,
        body: JSON.stringify({ appointment: { status: next } }),
      });
      apply(updated.appointment);
      setClosing(false);
      setNote("");
      toast.success(`Marcado como ${statusLabel(next).toLowerCase()}`, appointment.customer_name);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível atualizar.");
    } finally {
      setBusy(false);
    }
  }

  async function addPayment() {
    if (!amount.trim()) {
      toast.error("Informe o valor que entrou.");
      return;
    }
    setBusy(true);
    try {
      const paid = await registerPayment();
      if (!paid) return;
      apply(paid);
      setNote("");
      setPaying(false);
      setEditingId(null);
      toast.success("Entrada registrada");
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível registrar.");
    } finally {
      setBusy(false);
    }
  }

  function beginEdit(payment: Payment) {
    const date = new Date(payment.paid_at);
    const month = String(date.getMonth() + 1).padStart(2, "0");
    const day = String(date.getDate()).padStart(2, "0");
    setEditingId(payment.id);
    setEditAmount((payment.amount_cents / 100).toFixed(2).replace(".", ","));
    setEditMethod(payment.method);
    setEditNote(payment.note ?? "");
    setEditDay(`${date.getFullYear()}-${month}-${day}`);
    setConfirmDelete(false);
    setPaying(false);
  }

  async function saveEdit() {
    const token = getToken();
    if (!token || !appointment || editingId == null) return;
    const parsed = parsePriceToCents(editAmount);
    if ("error" in parsed || parsed.cents <= 0) {
      toast.error("error" in parsed ? parsed.error : "Informe o valor que entrou.");
      return;
    }
    setBusy(true);
    try {
      const updated = await api<{ appointment: Detail }>(`/api/v1/appointments/${appointment.id}/payments/${editingId}`, {
        method: "PATCH",
        token,
        body: JSON.stringify({ payment: { amount_cents: parsed.cents, method: editMethod, note: editNote.trim(), paid_on: editDay } }),
      });
      apply(updated.appointment);
      setEditingId(null);
      toast.success("Entrada corrigida");
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível corrigir.");
    } finally {
      setBusy(false);
    }
  }

  async function removePayment() {
    const token = getToken();
    if (!token || !appointment || editingId == null) return;
    if (!confirmDelete) {
      setConfirmDelete(true);
      return;
    }
    setBusy(true);
    try {
      const updated = await api<{ appointment: Detail }>(`/api/v1/appointments/${appointment.id}/payments/${editingId}`, {
        method: "DELETE",
        token,
      });
      apply(updated.appointment);
      setEditingId(null);
      setConfirmDelete(false);
      toast.success("Entrada removida");
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível remover.");
    } finally {
      setBusy(false);
    }
  }

  if (!appointment) {
    return (
      <div className="space-y-4" aria-busy="true">
        <span className="sr-only">Carregando sessão</span>
        <Skeleton className="h-4 w-48" />
        <Skeleton className="h-16 w-full" />
        <Skeleton className="h-24 w-full" />
        <div className="grid grid-cols-2 gap-3">
          <Skeleton className="h-16" />
          <Skeleton className="h-16" />
        </div>
        <Skeleton className="h-10 w-full" />
      </div>
    );
  }

  const feeStatus = appointment.status === "no_show" || appointment.status === "cancelled";
  const hasFee = feeStatus && (appointment.fee_cents ?? 0) > 0;
  const remaining = feeStatus ? appointment.open_fee_cents ?? 0 : Math.max((appointment.price_cents ?? 0) - appointment.paid_cents, 0);
  const settled = feeStatus ? hasFee && remaining === 0 : appointment.price_cents != null && remaining === 0;
  const feePercent = studio.no_show_fee_percent ?? 0;
  const typedPrice = price.trim() ? parsePriceToCents(price) : null;
  const typedCents = typedPrice && !("error" in typedPrice) ? typedPrice.cents : null;
  const priceLocked = appointment.price_confirmed && appointment.price_cents != null && typedCents === appointment.price_cents;
  const priceFrozen = appointment.status === "completed" || appointment.status === "cancelled" || appointment.status === "no_show";
  const balanceLabel = feeStatus ? (hasFee ? (settled ? "Multa paga" : formatBrl(remaining)) : "Nada") : appointment.price_cents == null ? "A confirmar" : settled ? "Quitado" : formatBrl(remaining);

  async function setFee(value: "auto" | 0) {
    const token = getToken();
    if (!token || !appointment) return;
    setBusy(true);
    try {
      const updated = await api<{ appointment: Detail }>(`/api/v1/appointments/${appointment.id}`, {
        method: "PATCH",
        token,
        body: JSON.stringify({ appointment: { fee_cents: value } }),
      });
      apply(updated.appointment);
      toast.success(value === 0 ? "Multa perdoada" : "Multa lançada", "O cliente só marca de novo pelo link depois de pagar.");
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível atualizar a multa.");
    } finally {
      setBusy(false);
    }
  }

  function finish() {
    if (appointment?.price_cents == null) {
      toast.error("Confirme o valor da sessão antes de concluir.");
      return;
    }
    if (settled) {
      setStatus("completed", false);
      return;
    }
    if (!amount.trim()) setAmount((remaining / 100).toFixed(2).replace(".", ","));
    setClosing(true);
  }

  return (
    <div className="space-y-5">
      <div className="text-sm">
        <p className="text-foreground">{formatDateTime(appointment.starts_at)} – {clock(serviceEnd(appointment))}</p>
        <p className="mt-1 text-muted">
          {appointment.service.name}
          {role === "artist" ? "" : ` · ${appointment.artist.name}`}
        </p>
        <p className="mt-1 text-xs text-muted">
          {sourceLabel(appointment.source)}
          {appointment.auto_completed_at && appointment.status === "completed" ? " · Baixa automática" : ""}
        </p>
      </div>

      <div className="space-y-2 rounded-xl border border-card-border px-3 py-3 text-sm">
        <div className="flex items-baseline justify-between gap-3">
          <span className="text-muted">WhatsApp</span>
          <a className="text-accent hover:underline" href={`https://wa.me/55${appointment.customer_phone.replace(/\D/g, "")}`}>{displayPhone(appointment.customer_phone)}</a>
        </div>
        {(appointment.status === "confirmed" || appointment.status === "pending") && new Date(appointment.starts_at) > new Date() && (
          <div className="flex items-center justify-between gap-3">
            <span className="text-xs text-muted">
              {appointment.reminder_sent_at ? `Lembrete enviado ${formatDateTime(appointment.reminder_sent_at)}` : "Lembrete do horário"}
            </span>
            <a
              className="shrink-0 rounded-lg border border-accent/40 px-2.5 py-1 text-xs font-medium text-accent hover:bg-accent/10"
              href={whatsappUrl(appointment.customer_phone, reminderText(appointment, studio.name))}
              target="_blank"
              rel="noopener noreferrer"
            >
              Lembrar no WhatsApp
            </a>
          </div>
        )}
        {appointment.status === "cancelled" && new Date(appointment.starts_at) > new Date() && (
          <div className="flex items-center justify-between gap-3">
            <span className="text-xs text-muted">Cancelado. O cliente já sabe?</span>
            <a
              className="shrink-0 rounded-lg border border-accent/40 px-2.5 py-1 text-xs font-medium text-accent hover:bg-accent/10"
              href={whatsappUrl(appointment.customer_phone, cancelText(appointment, studio.name, studio.slug))}
              target="_blank"
              rel="noopener noreferrer"
            >
              Avisar no WhatsApp
            </a>
          </div>
        )}
        {appointment.customer_email && (
          <div className="flex items-baseline justify-between gap-3">
            <span className="text-muted">E-mail</span>
            <a className="truncate text-accent hover:underline" href={`mailto:${appointment.customer_email}`}>{appointment.customer_email}</a>
          </div>
        )}
        {(appointment.tattoo_placement || appointment.tattoo_size) && (
          <div className="flex flex-wrap gap-x-4 gap-y-1 border-t border-card-border pt-2 text-sm">
            {placementLabel(appointment.tattoo_placement) && (
              <span><span className="text-muted">Local:</span> {placementLabel(appointment.tattoo_placement)}</span>
            )}
            {sizeLabel(appointment.tattoo_size) && (
              <span><span className="text-muted">Tamanho:</span> {sizeLabel(appointment.tattoo_size)}</span>
            )}
          </div>
        )}
        {appointment.notes && <p className="whitespace-pre-wrap border-t border-card-border pt-2 text-foreground">{appointment.notes}</p>}
      </div>

      <section className="space-y-2">
        <div className="flex items-baseline justify-between gap-3">
          <h3 className="text-sm font-medium">Orçamento</h3>
          <p className="text-sm text-foreground">{sessionPriceLabel(appointment.price_cents, appointment.price_confirmed)}</p>
        </div>
        <div className="flex flex-wrap items-center gap-2">
          <input
            inputMode="decimal" maxLength={PRICE_MAX_LENGTH}
            aria-label="Valor da sessão"
            value={price}
            placeholder="A confirmar"
            onChange={(event) => setPrice(event.target.value)}
            className="w-32 rounded-xl border border-card-border bg-surface px-3 py-2 text-sm text-foreground focus:border-accent/60 focus:outline-none focus:ring-2 focus:ring-accent/20"
          />
          <PriceLock locked={priceFrozen}>
            <button
              type="button"
              disabled={busy || priceLocked || priceFrozen}
              className={cn(
                "rounded-xl border px-3 py-2 text-sm font-medium",
                priceFrozen && "border-card-border text-muted opacity-40",
                !priceFrozen && priceLocked && "border-emerald-400/60 bg-emerald-400/15 text-emerald-300 light:border-emerald-800/50 light:bg-emerald-800/10 light:text-emerald-900",
                !priceFrozen && !priceLocked && "border-accent/50 text-accent disabled:opacity-40"
              )}
              onClick={() => savePrice(true)}
            >
              {priceLocked ? "Valor confirmado" : "Confirmar valor"}
            </button>
          </PriceLock>
          <PriceLock locked={priceFrozen}>
            <button type="button" disabled={busy || priceFrozen} className="rounded-xl px-2 py-2 text-sm text-muted hover:text-foreground disabled:opacity-40" onClick={() => savePrice(false, "")}>
              Deixar a confirmar
            </button>
          </PriceLock>
        </div>
      </section>

      {feeStatus && (hasFee || feePercent > 0) && (
        <section className="space-y-2 rounded-xl border border-violet-400/40 bg-violet-400/5 px-3 py-3 text-sm light:border-violet-800/30">
          <div className="flex items-baseline justify-between gap-3">
            <h3 className="font-medium">Multa</h3>
            <span className={cn("font-medium", settled ? "text-emerald-300 light:text-emerald-800" : "text-foreground")}>
              {hasFee ? (settled ? `${formatBrl(appointment.fee_cents ?? 0)} · paga` : `${formatBrl(remaining)} em aberto`) : "Sem multa"}
            </span>
          </div>
          {hasFee && !settled && (
            <p className="text-xs text-muted">Enquanto não pagar, o cliente não consegue marcar de novo pelo link.</p>
          )}
          <div className="flex flex-wrap gap-2">
            {!hasFee && (
              <button type="button" disabled={busy || appointment.price_cents == null} className="rounded-xl border border-accent/50 px-3 py-1.5 text-xs font-medium text-accent disabled:opacity-40" onClick={() => setFee("auto")}>
                Cobrar multa de {feePercent}%
              </button>
            )}
            {hasFee && !settled && (
              <>
                <button
                  type="button"
                  className="rounded-xl bg-accent-fill px-3 py-1.5 text-xs font-medium text-on-accent"
                  onClick={() => {
                    setAmount((remaining / 100).toFixed(2).replace(".", ","));
                    setNote("Multa");
                    setPaying(true);
                  }}
                >
                  Registrar pagamento
                </button>
                <a
                  className="rounded-xl border border-accent/40 px-3 py-1.5 text-xs font-medium text-accent hover:bg-accent/10"
                  href={whatsappUrl(appointment.customer_phone, feeText(appointment, studio.name, studio.pix_key))}
                  target="_blank"
                  rel="noopener noreferrer"
                >
                  Cobrar no WhatsApp
                </a>
                <button type="button" disabled={busy} className="rounded-xl px-2 py-1.5 text-xs text-muted hover:text-foreground disabled:opacity-40" onClick={() => setFee(0)}>
                  Perdoar
                </button>
              </>
            )}
          </div>
        </section>
      )}

      <section className="space-y-3">
        <div className="flex items-center justify-between gap-3">
          <h3 className="text-sm font-medium">Pagamentos</h3>
          <button
            type="button"
            className="rounded-xl border border-card-border px-3 py-1.5 text-sm text-muted hover:text-foreground"
            onClick={() => {
              if (!paying && !amount.trim() && remaining > 0) setAmount((remaining / 100).toFixed(2).replace(".", ","));
              setPaying((open) => !open);
            }}
          >
            {paying ? "Cancelar" : "Nova entrada"}
          </button>
        </div>
        <div className="grid grid-cols-2 gap-2">
          <div className="rounded-xl border border-card-border px-3 py-2">
            <p className="text-xs text-muted">Entrou</p>
            <p className="mt-0.5 text-sm font-medium">{formatBrl(appointment.paid_cents)}</p>
          </div>
          <div className="rounded-xl border border-card-border px-3 py-2">
            <p className="text-xs text-muted">Falta</p>
            <p className={cn("mt-0.5 text-sm font-medium", settled && "text-emerald-300 light:text-emerald-800")}>{balanceLabel}</p>
          </div>
        </div>
        {appointment.payments.length === 0 ? (
          <p className="text-sm text-muted">Nenhuma entrada ainda.</p>
        ) : (
          <ul className="divide-y divide-card-border overflow-hidden rounded-xl border border-card-border">
            {appointment.payments.map((payment) => (
              <li key={payment.id} className="px-3 py-2.5">
                {editingId === payment.id ? (
                  <div className="space-y-2">
                    <div className="flex flex-wrap items-center gap-2">
                      <input
                        inputMode="decimal" maxLength={PRICE_MAX_LENGTH}
                        aria-label="Valor corrigido"
                        value={editAmount}
                        onChange={(event) => setEditAmount(event.target.value)}
                        className="w-28 rounded-xl border border-card-border bg-surface px-3 py-2 text-sm text-foreground focus:border-accent/60 focus:outline-none focus:ring-2 focus:ring-accent/20"
                      />
                      <DatePicker value={editDay} onChange={setEditDay} />
                    </div>
                    <div className="flex flex-wrap gap-1">
                      {METHODS.map((item) => (
                        <button
                          key={item}
                          type="button"
                          aria-pressed={editMethod === item}
                          className={cn("rounded-lg border px-2 py-1 text-xs", editMethod === item ? "border-accent/60 bg-accent/15 text-accent" : "border-card-border text-muted")}
                          onClick={() => setEditMethod(item)}
                        >
                          {PAYMENT_LABELS[item]}
                        </button>
                      ))}
                    </div>
                    <input
                      aria-label="Observação da entrada"
                      value={editNote}
                      maxLength={80}
                      placeholder="Sinal, restante, troco..."
                      onChange={(event) => setEditNote(event.target.value)}
                      className="w-full rounded-xl border border-card-border bg-surface px-3 py-2 text-sm text-foreground focus:border-accent/60 focus:outline-none focus:ring-2 focus:ring-accent/20"
                    />
                    <div className="flex flex-wrap items-center gap-2">
                      <button type="button" disabled={busy} className="rounded-xl bg-accent-fill px-3 py-1.5 text-sm font-medium text-on-accent disabled:opacity-40" onClick={saveEdit}>
                        Salvar
                      </button>
                      <button type="button" disabled={busy} className="rounded-xl px-2 py-1.5 text-sm text-muted hover:text-foreground disabled:opacity-40" onClick={() => setEditingId(null)}>
                        Cancelar
                      </button>
                      <button type="button" disabled={busy} className="rounded-xl px-2 py-1.5 text-sm text-rose-300 hover:text-rose-200 disabled:opacity-40 light:text-rose-800" onClick={removePayment}>
                        {confirmDelete ? "Apagar esta entrada" : "Apagar"}
                      </button>
                    </div>
                  </div>
                ) : (
                  <div className="flex items-center justify-between gap-3">
                    <span className="min-w-0">
                      <span className="block text-sm">{PAYMENT_LABELS[payment.method] ?? payment.method}</span>
                      <span className="block truncate text-xs text-muted">
                        {clock(payment.paid_at)}
                        {payment.note ? ` · ${payment.note}` : ""}
                      </span>
                    </span>
                    <span className="flex shrink-0 items-center gap-3">
                      <span className="text-sm font-medium">{formatBrl(payment.amount_cents)}</span>
                      <button
                        type="button"
                        className="-my-2 rounded-lg px-2 py-2 text-xs text-muted transition hover:bg-hover hover:text-foreground"
                        onClick={() => beginEdit(payment)}
                      >
                        Corrigir
                      </button>
                    </span>
                  </div>
                )}
              </li>
            ))}
          </ul>
        )}
        {paying && (
          <div className="space-y-2 rounded-xl border border-card-border bg-surface-muted p-3">
            <div className="flex flex-wrap items-center gap-2">
              <input
                inputMode="decimal" maxLength={PRICE_MAX_LENGTH}
                aria-label="Valor que entrou"
                value={amount}
                placeholder="0,00"
                onChange={(event) => setAmount(event.target.value)}
                className="w-28 rounded-xl border border-card-border bg-surface px-3 py-2 text-sm text-foreground focus:border-accent/60 focus:outline-none focus:ring-2 focus:ring-accent/20"
              />
              <div className="flex flex-wrap gap-1">
                {METHODS.map((item) => (
                  <button
                    key={item}
                    type="button"
                    aria-pressed={method === item}
                    className={cn("rounded-lg border px-2 py-1 text-xs", method === item ? "border-accent/60 bg-accent/15 text-accent" : "border-card-border text-muted")}
                    onClick={() => setMethod(item)}
                  >
                    {PAYMENT_LABELS[item]}
                  </button>
                ))}
              </div>
            </div>
            <input
              aria-label="Observação do pagamento"
              value={note}
              maxLength={80}
              placeholder="Sinal, restante, troco..."
              onChange={(event) => setNote(event.target.value)}
              className="w-full rounded-xl border border-card-border bg-surface px-3 py-2 text-sm text-foreground focus:border-accent/60 focus:outline-none focus:ring-2 focus:ring-accent/20"
            />
            <button type="button" disabled={busy} className="rounded-xl bg-accent-fill px-3 py-2 text-sm font-medium text-on-accent disabled:opacity-40" onClick={addPayment}>
              Registrar entrada
            </button>
          </div>
        )}
      </section>

      <section className="space-y-2">
        <h3 className="text-sm font-medium">Status</h3>
        <div className="flex flex-wrap gap-2">
          {STATUSES.map((item) => {
            const chosen = appointment.status === item;
            const tone = STATUS_TONE[item];
            return (
              <button
                key={item}
                type="button"
                aria-pressed={chosen}
                disabled={busy}
                className={cn("rounded-xl border px-3 py-1.5 text-sm font-medium transition disabled:opacity-40", chosen ? tone.active : tone.idle)}
                onClick={() => (item === "completed" ? finish() : (setClosing(false), setStatus(item, false)))}
              >
                {statusLabel(item)}
              </button>
            );
          })}
        </div>
        {closing && !settled && (
          <div className="space-y-2 rounded-xl border border-card-border bg-surface-muted p-3 text-sm">
            <p>Falta {formatBrl(remaining)}. Dá para lançar agora ou concluir e cobrar depois.</p>
            <div className="flex flex-wrap gap-2">
              <button type="button" disabled={busy} className="rounded-xl bg-accent-fill px-3 py-1.5 font-medium text-on-accent disabled:opacity-40" onClick={() => setStatus("completed", true)}>
                Lançar e concluir
              </button>
              <button type="button" disabled={busy} className="rounded-xl border border-card-border px-3 py-1.5 disabled:opacity-40" onClick={() => setStatus("completed", false)}>
                Concluir sem lançar
              </button>
            </div>
          </div>
        )}
      </section>

      {appointment.audits.length > 0 && (
        <div>
          <button
            type="button"
            aria-expanded={historyOpen}
            className="inline-flex items-center gap-1.5 rounded-xl border border-card-border px-3 py-1.5 text-sm font-medium text-muted hover:text-foreground"
            onClick={() => setHistoryOpen((open) => !open)}
          >
            Histórico
            <span className="text-xs">{appointment.audits.length}</span>
            <ChevronDown className={cn("h-4 w-4 transition", historyOpen && "rotate-180")} />
          </button>
          {historyOpen && (
            <ul className="mt-2 space-y-1 text-xs text-muted">
              {appointment.audits.map((event) => (
                <li key={event.id}>{formatDateTime(event.created_at)} · {event.summary}</li>
              ))}
            </ul>
          )}
        </div>
      )}
    </div>
  );
}

function PriceLock({ locked, children }: { locked: boolean; children: ReactNode }) {
  if (!locked) return children;
  return (
    <span tabIndex={0} className="group/tip relative inline-flex cursor-not-allowed rounded-xl outline-none">
      <span className="pointer-events-none inline-flex">{children}</span>
      <span
        role="tooltip"
        className="pointer-events-none absolute top-full left-1/2 z-30 mt-2 hidden w-56 -translate-x-1/2 rounded-lg border border-card-border bg-card px-2.5 py-1.5 text-center text-xs leading-snug text-foreground shadow-lg group-hover/tip:block group-focus-within/tip:block"
      >
        Só dá para alterar o valor com a sessão confirmada.
      </span>
    </span>
  );
}
