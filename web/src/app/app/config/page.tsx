"use client";

import { FormEvent, useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { DatePicker } from "@/components/ui/date-picker";
import { TimePicker } from "@/components/ui/time-picker";
import { Field, TextField } from "@/components/ui/field";
import { Select } from "@/components/ui/select";
import { LoadingBlock, Skeleton } from "@/components/ui/skeleton";
import { useToast } from "@/components/ui/toast";
import { useStaff } from "@/components/staff-context";
import { api } from "@/lib/api";
import { getToken } from "@/lib/auth-store";
import {
  displayPhone,
  formatBrazilPhone,
  normalizePhone,
  validateBrazilPhone,
  validateInstagram,
  validatePolicy,
  validateStudioName,
} from "@/lib/validators";
import { cn } from "@/lib/utils";
import { whatsappUrl } from "@/lib/calendar";

type Affected = { id: number; customer_name: string; customer_phone: string; starts_at: string; service: string; artist: string };

type Studio = {
  name: string;
  phone?: string | null;
  address?: string | null;
  instagram?: string | null;
  cancellation_policy?: string | null;
  cancellation_hours: number;
  buffer_minutes: number;
  min_booking_hours: number;
  auto_complete?: boolean;
  auto_payment_method?: string | null;
  no_show_fee_percent?: number;
  pix_key?: string | null;
};

const AUTO_PAYMENT_OPTIONS = [
  { value: "", label: "Só marcar como concluído" },
  { value: "pix", label: "Lançar como Pix" },
  { value: "cash", label: "Lançar como dinheiro" },
  { value: "credit", label: "Lançar como crédito" },
  { value: "debit", label: "Lançar como débito" },
];

type Rules = { cancellation_hours: string; buffer_minutes: string; min_booking_hours: string };

const RULE_LIMITS: Record<keyof Rules, { max: number; label: string }> = {
  min_booking_hours: { max: 720, label: "Antecedência mínima" },
  buffer_minutes: { max: 240, label: "Intervalo entre sessões" },
  cancellation_hours: { max: 720, label: "Prazo para o cliente cancelar" },
};

type Hour = { day_of_week: number; open: boolean; opens_at: string; closes_at: string };
type ClosedDay = { id: number; day: string; note: string | null; starts_at: string | null; ends_at: string | null };
type ClosedScope = "day" | "time";

const WEEK = [
  { day: 1, label: "Segunda" },
  { day: 2, label: "Terça" },
  { day: 3, label: "Quarta" },
  { day: 4, label: "Quinta" },
  { day: 5, label: "Sexta" },
  { day: 6, label: "Sábado" },
  { day: 0, label: "Domingo" },
];

function localToday() {
  const now = new Date();
  const local = new Date(now.getTime() - now.getTimezoneOffset() * 60000);
  return local.toISOString().slice(0, 10);
}

const timeClass =
  "rounded-xl border border-card-border bg-surface px-3 py-2 text-sm text-foreground focus:border-accent/60 focus:outline-none focus:ring-2 focus:ring-accent/20 disabled:opacity-40";

export default function ConfigPage() {
  const toast = useToast();
  const { role, studio: staffStudio, updateStudio } = useStaff();
  const [affected, setAffected] = useState<{ day: string; items: Affected[] } | null>(null);
  const readOnly = role === "artist";
  const [studio, setStudio] = useState<Studio | null>(null);
  const [name, setName] = useState("");
  const [phone, setPhone] = useState("");
  const [address, setAddress] = useState("");
  const [instagram, setInstagram] = useState("");
  const [policy, setPolicy] = useState("");
  const [autoComplete, setAutoComplete] = useState(false);
  const [autoPayment, setAutoPayment] = useState("");
  const [feePercent, setFeePercent] = useState("0");
  const [pixKey, setPixKey] = useState("");
  const [rules, setRules] = useState<Rules>({ cancellation_hours: "", buffer_minutes: "", min_booking_hours: "" });
  const [fieldErrors, setFieldErrors] = useState<Record<string, string>>({});
  const [hours, setHours] = useState<Hour[]>([]);
  const [savingHours, setSavingHours] = useState(false);
  const [closedDays, setClosedDays] = useState<ClosedDay[]>([]);
  const [closedDate, setClosedDate] = useState("");
  const [closedNote, setClosedNote] = useState("");
  const [closedScope, setClosedScope] = useState<ClosedScope>("day");
  const [closedFrom, setClosedFrom] = useState("12:00");
  const [closedUntil, setClosedUntil] = useState("13:00");

  useEffect(() => {
    const token = getToken();
    if (!token) return;
    api<{ studio: Studio }>("/api/v1/studio", { token }).then((r) => {
      setStudio(r.studio);
      setName(r.studio.name);
      setPhone(displayPhone(r.studio.phone));
      setAddress(r.studio.address ?? "");
      setInstagram(r.studio.instagram ?? "");
      setPolicy(r.studio.cancellation_policy ?? "");
      setAutoComplete(r.studio.auto_complete ?? false);
      setAutoPayment(r.studio.auto_payment_method ?? "");
      setFeePercent(String(r.studio.no_show_fee_percent ?? 0));
      setPixKey(r.studio.pix_key ?? "");
      setRules({
        cancellation_hours: String(r.studio.cancellation_hours),
        buffer_minutes: String(r.studio.buffer_minutes),
        min_booking_hours: String(r.studio.min_booking_hours),
      });
    });
    api<{ hours: Hour[]; closed_days: ClosedDay[] }>("/api/v1/schedule", { token }).then((r) => {
      setHours(r.hours);
      setClosedDays(r.closed_days);
    });
  }, []);

  function updateHour(day: number, patch: Partial<Hour>) {
    setHours((current) => current.map((hour) => (hour.day_of_week === day ? { ...hour, ...patch } : hour)));
  }

  async function onSubmit(e: FormEvent<HTMLFormElement>) {
    e.preventDefault();
    const token = getToken();
    if (!token || !studio) return;
    const next: Record<string, string> = {};
    const nameError = validateStudioName(name);
    const phoneError = validateBrazilPhone(phone, false);
    const instagramError = validateInstagram(instagram);
    const policyError = validatePolicy(policy);
    if (nameError) next.name = nameError;
    if (phoneError) next.phone = phoneError;
    if (instagramError) next.instagram = instagramError;
    if (policyError) next.policy = policyError;
    (Object.keys(RULE_LIMITS) as (keyof Rules)[]).forEach((key) => {
      const value = Number(rules[key]);
      if (rules[key].trim() === "" || !Number.isInteger(value) || value < 0 || value > RULE_LIMITS[key].max) {
        next[key] = `Use um número inteiro de 0 a ${RULE_LIMITS[key].max}.`;
      }
    });
    const fee = Number(feePercent);
    if (feePercent.trim() === "" || !Number.isInteger(fee) || fee < 0 || fee > 100) next.no_show_fee_percent = "Use um número inteiro de 0 a 100.";
    if (pixKey.trim().length > 120) next.pix_key = "A chave Pix pode ter no máximo 120 caracteres.";
    setFieldErrors(next);
    if (Object.keys(next).length > 0) return;

    try {
      const updated = await api<{ studio: Studio }>("/api/v1/studio", {
        method: "PATCH",
        token,
        body: JSON.stringify({
          studio: {
            name: name.trim(),
            phone: phone ? normalizePhone(phone) : "",
            address: address.trim(),
            instagram: instagram.trim(),
            cancellation_policy: policy.trim(),
            cancellation_hours: Number(rules.cancellation_hours),
            buffer_minutes: Number(rules.buffer_minutes),
            min_booking_hours: Number(rules.min_booking_hours),
            auto_complete: autoComplete,
            auto_payment_method: autoPayment || null,
            no_show_fee_percent: fee,
            pix_key: pixKey.trim(),
          },
        }),
      });
      setStudio(updated.studio);
      updateStudio({ auto_complete: updated.studio.auto_complete, auto_payment_method: updated.studio.auto_payment_method, no_show_fee_percent: updated.studio.no_show_fee_percent, pix_key: updated.studio.pix_key, name: updated.studio.name });
      setPhone(displayPhone(updated.studio.phone));
      toast.success("Dados do estúdio salvos");
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível salvar");
    }
  }

  async function saveHours() {
    const token = getToken();
    if (!token) return;
    if (!hours.some((hour) => hour.open)) {
      toast.error("Deixe pelo menos um dia aberto.");
      return;
    }
    const invalid = hours.find((hour) => hour.open && hour.closes_at <= hour.opens_at);
    if (invalid) {
      toast.error("O fechamento precisa ser depois da abertura.");
      return;
    }
    setSavingHours(true);
    try {
      const updated = await api<{ hours: Hour[] }>("/api/v1/schedule", {
        method: "PATCH",
        token,
        body: JSON.stringify({ hours }),
      });
      setHours(updated.hours);
      toast.success("Horários salvos");
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível salvar os horários.");
    } finally {
      setSavingHours(false);
    }
  }

  async function addClosedDay(event: FormEvent) {
    event.preventDefault();
    const token = getToken();
    if (!token) return;
    if (!closedDate) {
      toast.error("Escolha o dia.");
      return;
    }
    if (closedScope === "time" && closedFrom >= closedUntil) {
      toast.error("O horário final tem que ser depois do início.");
      return;
    }
    try {
      const created = await api<{ closed_day: ClosedDay; affected?: Affected[] }>("/api/v1/closed_days", {
        method: "POST",
        token,
        body: JSON.stringify({
          closed_day: {
            day: closedDate,
            note: closedNote.trim(),
            starts_at: closedScope === "time" ? closedFrom : null,
            ends_at: closedScope === "time" ? closedUntil : null,
          },
        }),
      });
      setClosedDays((current) => [...current, created.closed_day].sort((a, b) => a.day.localeCompare(b.day) || (a.starts_at ?? "").localeCompare(b.starts_at ?? "")));
      setAffected(created.affected && created.affected.length > 0 ? { day: created.closed_day.day, items: created.affected } : null);
      setClosedDate("");
      setClosedNote("");
      toast.success(closedScope === "time" ? "Horário fechado" : "Dia fechado", created.closed_day.note || undefined);
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível fechar esse dia.");
    }
  }

  async function removeClosedDay(id: number) {
    const token = getToken();
    if (!token) return;
    try {
      await api(`/api/v1/closed_days/${id}`, { method: "DELETE", token });
      setClosedDays((current) => current.filter((day) => day.id !== id));
      toast.success("Fechamento removido");
    } catch (err) {
      toast.error(err instanceof Error ? err.message : "Não foi possível reabrir esse dia.");
    }
  }

  if (!studio) {
    return (
      <LoadingBlock>
        <div className="space-y-2">
          <Skeleton className="h-9 w-56" />
          <Skeleton className="h-4 w-80 max-w-full" />
        </div>
        <div className="grid items-start gap-6 xl:grid-cols-2">
          <Card className="space-y-4">
            {Array.from({ length: 5 }, (_, index) => (
              <Skeleton key={index} className="h-10 w-full" />
            ))}
          </Card>
          <Card className="space-y-3">
            {Array.from({ length: 4 }, (_, index) => (
              <Skeleton key={index} className="h-12 w-full" />
            ))}
          </Card>
        </div>
      </LoadingBlock>
    );
  }

  return (
    <div className="stencil-in space-y-6">
      <div>
        <h1 className="text-3xl font-semibold">Configurações</h1>
        <p className="text-muted">
          {readOnly
            ? "Dias em que a loja funciona. Quem altera é o dono ou o tatuador responsável."
            : "Dados do estúdio, semana de trabalho e dias fechados."}
        </p>
      </div>
      <div className={readOnly ? "" : "grid items-start gap-6 xl:grid-cols-[minmax(0,28rem)_minmax(0,1fr)]"}>
        {!readOnly && <Card className="ink-frame">
          <form className="space-y-4" noValidate onSubmit={onSubmit}>
            <Field label="Nome do estúdio" name="name" maxLength={80} value={name} error={fieldErrors.name} onChange={(e) => setName(e.target.value)} />
            <Field
              label="WhatsApp"
              name="phone"
              type="tel"
              inputMode="tel"
              value={phone}
              error={fieldErrors.phone}
              placeholder="(11) 98765-4321"
              onChange={(e) => setPhone(formatBrazilPhone(e.target.value))}
            />
            <Field label="Endereço" name="address" maxLength={160} value={address} placeholder="Rua, número, bairro" onChange={(e) => setAddress(e.target.value)} />
            <Field
              label="Instagram"
              name="instagram"
              maxLength={60}
              value={instagram}
              error={fieldErrors.instagram}
              placeholder="@estudio"
              onChange={(e) => setInstagram(e.target.value)}
            />
            <fieldset className="space-y-4 rounded-xl border border-card-border p-4">
              <legend className="px-1 text-sm font-medium text-foreground">Regras do link de agendamento</legend>
              <Field
                label="Antecedência mínima (horas)"
                name="min_booking_hours"
                type="number"
                inputMode="numeric"
                min={0}
                max={720}
                value={rules.min_booking_hours}
                error={fieldErrors.min_booking_hours}
                hint="O cliente não marca para daqui a menos que isso."
                onChange={(e) => setRules((current) => ({ ...current, min_booking_hours: e.target.value }))}
              />
              <Field
                label="Intervalo entre sessões (minutos)"
                name="buffer_minutes"
                type="number"
                inputMode="numeric"
                min={0}
                max={240}
                value={rules.buffer_minutes}
                error={fieldErrors.buffer_minutes}
                hint="Tempo para limpar a maca e preparar a próxima sessão."
                onChange={(e) => setRules((current) => ({ ...current, buffer_minutes: e.target.value }))}
              />
              <Field
                label="Prazo para o cliente cancelar (horas antes)"
                name="cancellation_hours"
                type="number"
                inputMode="numeric"
                min={0}
                max={720}
                value={rules.cancellation_hours}
                error={fieldErrors.cancellation_hours}
                hint="Depois disso, o link de cancelamento para de funcionar."
                onChange={(e) => setRules((current) => ({ ...current, cancellation_hours: e.target.value }))}
              />
            </fieldset>
            <TextField
              label="Política de cancelamento"
              name="cancellation_policy"
              value={policy}
              error={fieldErrors.policy}
              hint={`${policy.length}/800`}
              maxLength={800}
              onChange={(e) => setPolicy(e.target.value)}
            />
            <fieldset className="space-y-4 rounded-xl border border-card-border p-4">
              <legend className="px-1 text-sm font-medium text-foreground">Baixa e faltas</legend>
              <label className="flex cursor-pointer items-start gap-3 text-sm">
                <input
                  type="checkbox"
                  className="mt-0.5 h-4 w-4 accent-[var(--accent)]"
                  checked={autoComplete}
                  onChange={(e) => {
                    setAutoComplete(e.target.checked);
                    if (e.target.checked && !autoPayment) setAutoPayment("pix");
                  }}
                />
                <span>
                  <span className="block font-medium">Dar baixa sozinho</span>
                  <span className="block text-xs text-muted">
                    Desligada por padrão. Ligando, 15 minutos depois do fim o horário confirmado vira Concluído e você só marca quem faltou ou cancelou.
                  </span>
                </span>
              </label>
              {autoComplete && (
                <div className="space-y-1.5">
                  <p className="text-sm font-medium">Na baixa automática</p>
                  <Select value={autoPayment} options={AUTO_PAYMENT_OPTIONS} onChange={setAutoPayment} />
                  <p className="text-xs text-muted">Lançando, o valor da sessão já entra no Caixa. Dá para corrigir depois na sessão.</p>
                  <p className="rounded-lg border border-accent/40 bg-accent/5 px-3 py-2 text-xs text-foreground">
                    Ligada: todo dia às 21h você recebe um e-mail com as baixas automáticas do dia para conferir valores e formas de pagamento.
                    No Caixa, elas aparecem como &quot;Automático · conferir&quot; até você confirmar.
                  </p>
                </div>
              )}
              <Field
                label="Multa por falta (% do valor)"
                name="no_show_fee_percent"
                type="number"
                inputMode="numeric"
                min={0}
                max={100}
                value={feePercent}
                error={fieldErrors.no_show_fee_percent}
                hint="0 desliga. Quem faltar fica com a multa e só marca de novo pelo link depois de pagar. Cancelamento em cima da hora: você escolhe cobrar na sessão."
                onChange={(e) => setFeePercent(e.target.value)}
              />
              <Field
                label="Chave Pix para a multa"
                name="pix_key"
                maxLength={120}
                value={pixKey}
                error={fieldErrors.pix_key}
                placeholder="CPF, CNPJ, e-mail, celular ou chave aleatória"
                hint="Aparece para o cliente quando ele tentar marcar com multa em aberto."
                onChange={(e) => setPixKey(e.target.value)}
              />
            </fieldset>
            <Button type="submit">Salvar dados</Button>
          </form>
        </Card>}

        <div className="space-y-6">
          <Card className="ink-frame">
            <h2 className="text-lg font-semibold">Funcionamento</h2>
            <p className="mt-1 text-sm text-muted">Vale para o estúdio inteiro. O cliente só vê horários dentro desses dias.</p>
            <div className="mt-5 space-y-2">
              {WEEK.map(({ day, label }) => {
                const hour = hours.find((item) => item.day_of_week === day);
                if (!hour) return null;
                return (
                  <div key={day} className="flex flex-wrap items-center gap-3 rounded-xl border border-card-border bg-surface-muted px-3 py-2">
                    {readOnly ? (
                      <span className={cn("w-28 text-sm font-medium", hour.open ? "text-foreground" : "text-muted")}>{label}</span>
                    ) : (
                      <button
                        type="button"
                        aria-pressed={hour.open}
                        className={cn(
                          "w-28 rounded-lg px-3 py-1.5 text-left text-sm font-medium transition",
                          hour.open ? "bg-accent-fill text-on-accent" : "text-muted hover:bg-hover hover:text-foreground"
                        )}
                        onClick={() => updateHour(day, { open: !hour.open })}
                      >
                        {label}
                      </button>
                    )}
                    {hour.open ? (
                      readOnly ? (
                        <span className="text-sm">{hour.opens_at} até {hour.closes_at}</span>
                      ) : (
                      <div className="flex items-center gap-2 text-sm">
                        <TimePicker
                          ariaLabel={`${label} abre às`}
                          kicker="Abre"
                          value={hour.opens_at}
                          onChange={(opens_at) => updateHour(day, { opens_at })}
                        />
                        <span className="text-muted">até</span>
                        <TimePicker
                          ariaLabel={`${label} fecha às`}
                          kicker="Fecha"
                          value={hour.closes_at}
                          onChange={(closes_at) => updateHour(day, { closes_at })}
                        />
                      </div>
                      )
                    ) : (
                      <span className="text-sm text-muted">Fechado</span>
                    )}
                  </div>
                );
              })}
            </div>
            {!readOnly && (
            <div className="mt-4">
              <Button type="button" onClick={saveHours} disabled={savingHours || hours.length === 0}>
                {savingHours ? "Salvando..." : "Salvar horários"}
              </Button>
            </div>
            )}
          </Card>

          <Card className="ink-frame">
            <h2 className="text-lg font-semibold">Dias fechados</h2>
            <p className="mt-1 text-sm text-muted">
              {readOnly
                ? "Dias ou horários em que a loja não atende, mesmo estando na semana."
                : "Feriado, folga ou um horário específico. Some do link, mesmo estando na semana."}
            </p>
            {!readOnly && <form className="mt-4 space-y-3" onSubmit={addClosedDay}>
              <div className="flex flex-wrap gap-2" role="group" aria-label="Tipo de fechamento">
                {([
                  ["day", "Dia todo"],
                  ["time", "Horário"],
                ] as const).map(([scope, label]) => (
                  <button
                    key={scope}
                    type="button"
                    aria-pressed={closedScope === scope}
                    className={cn(
                      "rounded-lg px-3 py-1.5 text-sm font-medium transition",
                      closedScope === scope ? "bg-accent-fill text-on-accent" : "text-muted hover:bg-hover hover:text-foreground"
                    )}
                    onClick={() => setClosedScope(scope)}
                  >
                    {label}
                  </button>
                ))}
              </div>
              <div className="flex flex-wrap items-end gap-3">
                <label className="text-sm text-muted">
                  <span className="mb-1.5 block">Dia</span>
                  <DatePicker min={localToday()} value={closedDate} onChange={setClosedDate} />
                </label>
                {closedScope === "time" && (
                  <div className="flex items-center gap-2">
                    <TimePicker ariaLabel="Fecha a partir de" kicker="Das" value={closedFrom} onChange={setClosedFrom} />
                    <span className="text-sm text-muted">até</span>
                    <TimePicker ariaLabel="Fecha até" kicker="Até" value={closedUntil} onChange={setClosedUntil} />
                  </div>
                )}
                <label className="min-w-48 flex-1 text-sm text-muted">
                  <span className="mb-1.5 block">Motivo</span>
                  <input
                    type="text"
                    maxLength={80}
                    placeholder="Natal, folga, convenção"
                    value={closedNote}
                    onChange={(e) => setClosedNote(e.target.value)}
                    className={`${timeClass} block w-full`}
                  />
                </label>
                <Button type="submit">{closedScope === "time" ? "Fechar horário" : "Fechar dia"}</Button>
              </div>
            </form>}
            {affected && (
              <div role="alert" className="mt-4 rounded-2xl border border-amber-400/50 bg-amber-400/10 p-4 text-sm">
                <p className="font-medium">
                  {affected.items.length === 1 ? "1 cliente já estava marcado nesse período." : `${affected.items.length} clientes já estavam marcados nesse período.`}
                </p>
                <p className="mt-1 text-muted">Avise cada um e depois cancele ou remarque na Agenda.</p>
                <ul className="mt-3 divide-y divide-card-border">
                  {affected.items.map((item) => {
                    const when = new Intl.DateTimeFormat("pt-BR", { day: "2-digit", month: "2-digit", hour: "2-digit", minute: "2-digit" }).format(new Date(item.starts_at));
                    const link = typeof window === "undefined" ? "" : `${window.location.origin}/s/${staffStudio.slug}`;
                    const text = `Oi, ${item.customer_name.split(" ")[0]}! ${staffStudio.name} aqui. Vamos precisar fechar no seu horário (${when}). Desculpa! Bora remarcar? Escolhe outro horário aqui: ${link}`;
                    return (
                      <li key={item.id} className="flex items-center justify-between gap-3 py-2">
                        <span className="min-w-0">
                          <span className="block truncate font-medium">{item.customer_name}</span>
                          <span className="block text-xs text-muted">{when} · {item.service} · {item.artist}</span>
                        </span>
                        <a className="shrink-0 rounded-lg border border-accent/40 px-2.5 py-1 text-xs font-medium text-accent hover:bg-accent/10" href={whatsappUrl(item.customer_phone, text)} target="_blank" rel="noopener noreferrer">
                          Avisar no WhatsApp
                        </a>
                      </li>
                    );
                  })}
                </ul>
                <button type="button" className="mt-2 text-xs text-muted underline" onClick={() => setAffected(null)}>Fechar aviso</button>
              </div>
            )}
            <ul className="mt-4 space-y-2">
              {closedDays.length === 0 && <li className="text-sm text-muted">Nenhum dia fechado pela frente.</li>}
              {closedDays.map((closed) => (
                <li key={closed.id} className="flex items-center justify-between gap-3 rounded-xl bg-surface-muted px-3 py-2 text-sm">
                  <span>
                    {new Date(`${closed.day}T12:00:00`).toLocaleDateString("pt-BR", {
                      weekday: "short",
                      day: "2-digit",
                      month: "short",
                    })}
                    <span className="text-muted"> · {closed.starts_at && closed.ends_at ? `${closed.starts_at}–${closed.ends_at}` : "Dia todo"}</span>
                    {closed.note ? <span className="text-muted"> · {closed.note}</span> : null}
                  </span>
                  {!readOnly && (
                  <button type="button" className="shrink-0 text-muted hover:text-foreground" onClick={() => removeClosedDay(closed.id)}>
                    Remover
                  </button>
                  )}
                </li>
              ))}
            </ul>
          </Card>
        </div>
      </div>
    </div>
  );
}
