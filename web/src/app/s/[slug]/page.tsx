"use client";

import { useParams } from "next/navigation";
import { CSSProperties, FormEvent, useEffect, useMemo, useState } from "react";
import { Loader2, MapPin, MessageCircle, Phone } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Card } from "@/components/ui/card";
import { Field, TextField } from "@/components/ui/field";
import Link from "next/link";
import { ThemeToggle } from "@/components/theme-toggle";
import { SaveToCalendar } from "@/components/save-to-calendar";
import { MyBookings } from "@/components/my-bookings";
import { Skeleton } from "@/components/ui/skeleton";
import { ApiError, BookedAppointment, PublicStudioResponse, publicApi, Slot } from "@/lib/api";
import { displayPhone, formatBrazilPhone, normalizePhone, validateBrazilPhone, validateEmail, validateNotes, validatePersonName } from "@/lib/validators";
import { TATTOO_PLACEMENTS, TATTOO_SIZES } from "@/lib/tattoo";
import { cn, formatDateTime, formatMoney } from "@/lib/utils";
import { whatsappUrl } from "@/lib/calendar";

const steps = ["Serviço", "Artista", "Horário", "Seus dados"] as const;

type Customer = { name: string; email: string; phone: string; notes: string; placement: string; size: string };
type FieldKey = Exclude<keyof Customer, "placement" | "size"> | "consent";
type FeeDue = { amount_cents: number; pix_key?: string | null; phone?: string | null };

// Quantos dias a agenda mostra. A API aceita no máximo 31 por consulta.
const DAYS_AHEAD = 30;

const emptyCustomer: Customer = { name: "", email: "", phone: "", notes: "", placement: "", size: "" };

// O link é do estúdio: nada de menu do MarcaInk no topo, só o tema. A marca fica discreta no rodapé.
function BookingTop({ slug, phone }: { slug?: string; phone?: string | null }) {
  return (
    <div className="flex items-center justify-end gap-2">
      {slug && <MyBookings slug={slug} phone={phone} />}
      <ThemeToggle />
    </div>
  );
}

function PoweredBy() {
  return (
    <p className="mt-10 text-center text-xs text-muted">
      Agenda online por{" "}
      <Link href="/" className="font-semibold text-foreground hover:text-accent">
        MarcaInk
      </Link>
    </p>
  );
}

export default function PublicBookingPage() {
  const { slug } = useParams<{ slug: string }>();
  const [data, setData] = useState<PublicStudioResponse | null>(null);
  const [step, setStep] = useState(0);
  const [serviceId, setServiceId] = useState<number | null>(null);
  const [artistId, setArtistId] = useState<number | null>(null);
  const [slots, setSlots] = useState<Slot[]>([]);
  const [slotsLoading, setSlotsLoading] = useState(false);
  const [slotsFailed, setSlotsFailed] = useState(false);
  const [loadAttempt, setLoadAttempt] = useState(0);
  const [offline, setOffline] = useState(false);
  const [startsAt, setStartsAt] = useState<string | null>(null);
  const [error, setError] = useState("");
  const [slotsVersion, setSlotsVersion] = useState(0);
  const [slotNotice, setSlotNotice] = useState("");
  const [booked, setBooked] = useState<BookedAppointment | null>(null);
  const [submitting, setSubmitting] = useState(false);
  const [consent, setConsent] = useState(false);
  const [feeDue, setFeeDue] = useState<FeeDue | null>(null);
  const [customer, setCustomer] = useState<Customer>(emptyCustomer);
  const [fieldErrors, setFieldErrors] = useState<Partial<Record<FieldKey, string>>>({});
  const [touched, setTouched] = useState<Partial<Record<FieldKey, boolean>>>({});

  useEffect(() => {
    publicApi
      .studio(slug)
      .then(setData)
      .catch((e) => {
        // Só o 404 quer dizer que o estúdio não existe; o resto é internet ou servidor.
        if (e instanceof ApiError && e.status === 404) setError("Estúdio não encontrado");
        else setOffline(true);
      });
  }, [slug, loadAttempt]);

  const service = useMemo(() => data?.services.find((s) => s.id === serviceId), [data, serviceId]);
  const [pickedDay, setPickedDay] = useState("");

  // Separa os horários por dia: o cliente escolhe o dia e depois a hora,
  // em vez de rolar uma lista com duas semanas inteiras.
  const slotDays = useMemo(() => {
    const groups = new Map<string, { key: string; weekday: string; date: string; slots: Slot[] }>();
    for (const slot of slots) {
      const at = new Date(slot.starts_at);
      const key = at.toLocaleDateString("en-CA");
      if (!groups.has(key)) {
        groups.set(key, {
          key,
          weekday: at.toLocaleDateString("pt-BR", { weekday: "short" }).replace(".", ""),
          date: at.toLocaleDateString("pt-BR", { day: "2-digit", month: "2-digit" }),
          slots: [],
        });
      }
      groups.get(key)!.slots.push(slot);
    }
    return [...groups.values()];
  }, [slots]);
  const activeDay = slotDays.find((day) => day.key === pickedDay) ?? slotDays[0];

  useEffect(() => {
    if (!serviceId || !artistId) return;
    let cancelled = false;
    setSlotsLoading(true);
    setSlotsFailed(false);
    setSlots([]);
    setStartsAt(null);
    const now = new Date();
    const day = (offset: number) => new Date(now.getTime() - now.getTimezoneOffset() * 60000 + offset * 86400000).toISOString().slice(0, 10);
    publicApi
      .slots(slug, { artist_id: String(artistId), service_id: String(serviceId), from: day(0), to: day(DAYS_AHEAD) })
      .then((r) => {
        if (!cancelled) setSlots(r.slots);
      })
      .catch(() => {
        if (!cancelled) setSlotsFailed(true);
      })
      .finally(() => {
        if (!cancelled) setSlotsLoading(false);
      });
    return () => {
      cancelled = true;
    };
  }, [slug, serviceId, artistId, slotsVersion]);

  // Sem envio de e-mail ligado, o endereço não serve para nada: não trava quem quer marcar.
  const emailOptional = data?.studio.email_required === false;

  function errorsFor(values: Customer, accepted: boolean) {
    return {
      name: validatePersonName(values.name) ?? undefined,
      email: emailOptional && !values.email.trim() ? undefined : validateEmail(values.email) ?? undefined,
      phone: validateBrazilPhone(values.phone) ?? undefined,
      notes: validateNotes(values.notes) ?? undefined,
      consent: accepted ? undefined : "Autorize o uso dos dados para concluir o agendamento.",
    };
  }

  function showError(key: FieldKey) {
    return touched[key] ? fieldErrors[key] : undefined;
  }

  function touch(key: FieldKey, values = customer, accepted = consent) {
    const next = errorsFor(values, accepted);
    setTouched((prev) => ({ ...prev, [key]: true }));
    setFieldErrors((prev) => ({ ...prev, [key]: next[key] }));
  }

  async function submitBooking(event: FormEvent<HTMLFormElement>) {
    event.preventDefault();
    const next = errorsFor(customer, consent);
    setFieldErrors(next);
    setTouched({ name: true, email: true, phone: true, notes: true, consent: true });
    if (Object.values(next).some(Boolean) || !serviceId || !artistId || !startsAt || submitting) return;

    setError("");
    setFeeDue(null);
    setSubmitting(true);
    try {
      const result = await publicApi.book(slug, {
        service_id: serviceId,
        artist_id: artistId,
        starts_at: startsAt,
        customer_name: customer.name.trim().replace(/\s+/g, " "),
        customer_email: customer.email.trim().toLowerCase(),
        customer_phone: normalizePhone(customer.phone),
        notes: customer.notes.trim(),
        tattoo_placement: customer.placement || null,
        tattoo_size: customer.size || null,
      });
      setBooked(result.appointment);
    } catch (e) {
      if (e instanceof ApiError && e.status === 402 && e.data?.fee) {
        setFeeDue(e.data.fee as FeeDue);
        setError(e.message);
      } else if (e instanceof ApiError && e.status === 409) {
        // Outra pessoa pegou o horário segundos antes. Volta para a escolha
        // com a lista atualizada e mantém os dados já digitados.
        setSlotNotice("Alguém acabou de reservar esse horário. Escolha outro; seus dados continuam preenchidos.");
        setSlotsVersion((value) => value + 1);
        setStep(2);
      } else {
        setError(e instanceof Error ? e.message : "Não foi possível agendar");
      }
    } finally {
      setSubmitting(false);
    }
  }

  if (error && !data) {
    return (
      <div className="mx-auto min-h-screen max-w-2xl px-4 pb-16 pt-8">
        <BookingTop />
        <p className="p-8 text-center text-danger">{error}</p>
      </div>
    );
  }

  if (offline && !data) {
    return (
      <div className="mx-auto min-h-screen max-w-2xl px-4 pb-16 pt-8">
        <BookingTop />
        <div role="alert" className="flex flex-col items-center gap-4 p-8 text-center">
          <p className="text-lg font-medium">Não deu para abrir a agenda</p>
          <p className="max-w-sm text-sm text-muted">Confira sua internet e tente de novo.</p>
          <Button
            onClick={() => {
              setOffline(false);
              setLoadAttempt((value) => value + 1);
            }}
          >
            Tentar de novo
          </Button>
        </div>
      </div>
    );
  }

  if (!data) {
    return (
      <div className="mx-auto min-h-screen max-w-2xl px-4 pb-16 pt-8">
        <BookingTop />
        <div className="space-y-4" aria-busy="true">
          <span className="sr-only">Carregando estúdio</span>
          <Skeleton className="h-10 w-48" />
          <Skeleton className="h-4 w-64 max-w-full" />
          <Skeleton className="h-28 w-full" />
          <Skeleton className="h-16 w-full" />
          <Skeleton className="h-16 w-full" />
        </div>
      </div>
    );
  }

  if (!data.studio.booking_enabled) {
    return (
      <div className="mx-auto min-h-screen max-w-2xl px-4 pb-16 pt-8">
        <BookingTop slug={data.studio.my_bookings_enabled ? slug : undefined} phone={data.studio.phone} />
        <div className="stencil-in mt-2">
          <h1 className="text-3xl font-semibold">{data.studio.name}</h1>
          <p className="mt-4 text-muted">
            O agendamento online deste estúdio está pausado no momento.
            {data.studio.phone ? ` Fale direto com o estúdio pelo ${displayPhone(data.studio.phone)}.` : " Fale direto com o estúdio."}
          </p>
        </div>
      </div>
    );
  }

  if (booked) {
    // Regra do pico e do fim: a última tela é a que o cliente lembra. Ela
    // resume tudo e deixa o próximo passo (guardar na agenda) a um toque.
    const artistName = data.artists.find((artist) => artist.id === artistId)?.name;
    const event = {
      title: `${service?.name ?? "Sessão"} · ${booked.studio_name}`,
      startsAt: booked.starts_at,
      // ends_at inclui o intervalo de limpeza do estúdio; para o cliente vale só a duração do serviço.
      endsAt: service
        ? new Date(new Date(booked.starts_at).getTime() + service.duration_minutes * 60000).toISOString()
        : booked.ends_at,
      location: data.studio.address,
      details: [artistName && `Com ${artistName}`, `Para cancelar: ${window.location.origin}/cancelar/${booked.cancel_token}`]
        .filter(Boolean)
        .join("\n"),
    };
    const firstName = customer.name.trim().split(/\s+/)[0];
    return (
      <div className="mx-auto flex min-h-screen max-w-lg flex-col justify-center px-5 py-10">
        <div className="stencil-in flex flex-col items-center text-center">
          <svg viewBox="0 0 72 72" className="h-16 w-16" aria-hidden>
            <circle className="ink-stroke" cx="36" cy="36" r="30" />
            <path className="ink-check" d="M22 38 l10 10 18-22" />
          </svg>
          <h1 className="mt-4 text-2xl font-semibold">{firstName ? `Fechado, ${firstName}!` : "Agendamento confirmado"}</h1>
          <p className="mt-1 text-muted">Seu horário está reservado. O estúdio já foi avisado.</p>
        </div>

        <Card className="seq-in mt-6 space-y-1" style={{ "--i": 2 } as CSSProperties}>
          <p className="text-lg font-semibold first-letter:uppercase">{formatDateTime(booked.starts_at)}</p>
          <p className="text-sm text-foreground">
            {service?.name}
            {artistName ? ` · com ${artistName}` : ""}
          </p>
          <p className="text-sm text-muted">{booked.studio_name}</p>
          {data.studio.address && (
            <p className="inline-flex items-center gap-1 text-sm text-muted">
              <MapPin className="h-4 w-4 shrink-0" /> {data.studio.address}
            </p>
          )}
        </Card>

        <div className="seq-in mt-4 grid gap-2" style={{ "--i": 4 } as CSSProperties}>
          <SaveToCalendar event={event} token={booked.cancel_token} />
          {data.studio.phone && (
            <Button
              variant="outline"
              href={whatsappUrl(
                data.studio.phone,
                `Oi! Acabei de marcar ${service?.name ?? "uma sessão"} para ${formatDateTime(booked.starts_at)}${artistName ? ` com ${artistName}` : ""}. Sou ${customer.name.trim()}.`
              )}
              target="_blank"
              rel="noreferrer"
            >
              <MessageCircle className="h-4 w-4" /> Mandar referências no WhatsApp
            </Button>
          )}
        </div>

        {data.studio.cancellation_policy && (
          <p className="mt-6 text-center text-xs text-muted">{data.studio.cancellation_policy}</p>
        )}
        <p className="mt-2 text-center text-sm text-muted">
          Imprevisto?{" "}
          <Link href={`/cancelar/${booked.cancel_token}`} className="text-accent hover:underline">
            Cancelar agendamento
          </Link>
        </p>
        <PoweredBy />
      </div>
    );
  }

  return (
    <div className="mx-auto min-h-screen max-w-2xl px-4 pb-16 pt-8">
      <BookingTop slug={data.studio.my_bookings_enabled ? slug : undefined} phone={data.studio.phone} />
      <div className="stencil-in mt-2">
        <h1 className="text-3xl font-semibold">{data.studio.name}</h1>
        <div className="mt-2 flex flex-wrap gap-4 text-sm text-muted">
          {data.studio.address && (
            <span className="inline-flex min-w-0 items-center gap-1 [overflow-wrap:anywhere]">
              <MapPin className="h-4 w-4 shrink-0" /> {data.studio.address}
            </span>
          )}
          {data.studio.phone && (
            <span className="inline-flex items-center gap-1">
              <Phone className="h-4 w-4" /> {displayPhone(data.studio.phone)}
            </span>
          )}
        </div>
      </div>

      <Card className="ink-frame stencil-in mt-8" style={{ animationDelay: "90ms" }}>
        <div className="mb-3 flex justify-between text-xs text-muted">
          <span>
            Passo {step + 1} de {steps.length}
          </span>
          <span>{steps[step]}</span>
        </div>
        <div className="needle-track mb-5" aria-hidden>
          <div className="needle-fill" style={{ width: `${((step + 1) / steps.length) * 100}%` }} />
        </div>
        <div className="mb-6 flex flex-wrap gap-2">
          {steps.map((label, i) => (
            <div
              key={label}
              className={cn(
                "rounded-full px-3 py-1 text-xs transition",
                i === step ? "bg-accent-fill text-on-accent" : i < step ? "bg-accent/20 text-accent" : "bg-hover text-muted"
              )}
            >
              {label}
            </div>
          ))}
        </div>

        <div key={step} className="stencil-in">
          {step === 0 && (
            <div className="space-y-3">
              <h2 className="font-medium">Escolha o serviço</h2>
              {data.services.map((s) => (
                <button
                  key={s.id}
                  type="button"
                  onClick={() => setServiceId(s.id)}
                  className={cn(
                    "w-full rounded-xl border px-4 py-3 text-left transition",
                    serviceId === s.id ? "border-accent bg-accent/10" : "border-card-border hover:border-accent/40"
                  )}
                >
                  <p className="font-medium">{s.name}</p>
                  <p className="text-sm text-muted">
                    {s.duration_minutes} min · {s.price_from_cents ? `a partir de ${formatMoney(s.price_from_cents)}` : formatMoney(s.price_from_cents)}
                  </p>
                </button>
              ))}
              <Button className="w-full" disabled={!serviceId} onClick={() => setStep(1)}>
                Continuar
              </Button>
            </div>
          )}

          {step === 1 && (
            <div className="space-y-3">
              <h2 className="font-medium">Escolha o artista</h2>
              {data.artists.map((a) => (
                <button
                  key={a.id}
                  type="button"
                  onClick={() => setArtistId(a.id)}
                  className={cn(
                    "flex w-full items-center gap-3 rounded-xl border px-4 py-3 text-left transition",
                    artistId === a.id ? "border-accent bg-accent/10" : "border-card-border hover:border-accent/40"
                  )}
                >
                  <span className="h-3 w-3 rounded-full" style={{ background: a.color }} />
                  {a.name}
                </button>
              ))}
              <div className="flex gap-2">
                <Button variant="ghost" onClick={() => setStep(0)}>
                  Voltar
                </Button>
                <Button className="flex-1" disabled={!artistId} onClick={() => setStep(2)}>
                  Continuar
                </Button>
              </div>
            </div>
          )}

          {step === 2 && (
            <div className="space-y-3">
              <h2 className="font-medium">Horários disponíveis</h2>
              <p className="text-sm text-muted">{service?.name}</p>
              {slotNotice && (
                <p role="alert" className="rounded-lg border border-accent/40 bg-accent/10 px-3 py-2 text-sm text-foreground">
                  {slotNotice}
                </p>
              )}
              {slotsLoading && (
                <div className="grid grid-cols-3 gap-2">
                  {Array.from({ length: 6 }, (_, index) => (
                    <Skeleton key={index} className="h-10" />
                  ))}
                </div>
              )}
              {!slotsLoading && slotsFailed && (
                <div role="alert" className="space-y-3 rounded-lg border border-card-border p-4 text-center text-sm">
                  <p>Não deu para carregar os horários. Confira sua internet.</p>
                  <Button variant="outline" onClick={() => setSlotsVersion((value) => value + 1)}>
                    Tentar de novo
                  </Button>
                </div>
              )}
              {!slotsLoading && !slotsFailed && slotDays.length === 0 && (
                <p className="text-sm text-muted">
                  Sem horários livres nos próximos {DAYS_AHEAD} dias.
                  {data?.studio.phone ? ` Fale com o estúdio pelo ${displayPhone(data.studio.phone)}.` : ""}
                </p>
              )}
              {!slotsLoading && activeDay && (
                <>
                  <div className="snap-row -mx-1 flex gap-2 overflow-x-auto px-1 pb-1" role="group" aria-label="Escolha o dia">
                    {slotDays.map((day) => (
                      <button
                        key={day.key}
                        type="button"
                        aria-pressed={day.key === activeDay.key}
                        onClick={(event) => {
                          setPickedDay(day.key);
                          event.currentTarget.scrollIntoView({ behavior: "smooth", inline: "center", block: "nearest" });
                        }}
                        className={cn(
                          "flex min-w-16 shrink-0 flex-col items-center rounded-xl border px-3 py-2 text-sm transition active:scale-95",
                          day.key === activeDay.key ? "border-accent bg-accent/15 text-foreground" : "border-card-border text-muted hover:border-accent/40"
                        )}
                      >
                        <span className="text-xs capitalize">{day.weekday}</span>
                        <span className="font-medium tabular-nums">{day.date}</span>
                      </button>
                    ))}
                  </div>
                  <div className="grid grid-cols-3 gap-2 sm:grid-cols-4" role="group" aria-label={`Horários de ${activeDay.weekday}, ${activeDay.date}`}>
                    {activeDay.slots.map((slot, index) => (
                      <button
                        key={`${activeDay.key}-${slot.starts_at}`}
                        style={{ "--i": index } as CSSProperties}
                        type="button"
                        aria-label={slot.label}
                        aria-pressed={startsAt === slot.starts_at}
                        onClick={() => {
                          setStartsAt(slot.starts_at);
                          setSlotNotice("");
                        }}
                        className={cn(
                          "seq-in rounded-lg border px-3 py-2.5 text-sm tabular-nums transition active:scale-95",
                          startsAt === slot.starts_at ? "border-accent bg-accent/15" : "border-card-border hover:border-accent/40"
                        )}
                      >
                        {new Date(slot.starts_at).toLocaleTimeString("pt-BR", { hour: "2-digit", minute: "2-digit" })}
                      </button>
                    ))}
                  </div>
                </>
              )}
              <div className="flex gap-2">
                <Button variant="ghost" onClick={() => setStep(1)}>
                  Voltar
                </Button>
                <Button className="flex-1" disabled={!startsAt} onClick={() => setStep(3)}>
                  Continuar
                </Button>
              </div>
            </div>
          )}

          {step === 3 && (
            <form className="space-y-3" noValidate onSubmit={submitBooking}>
              <h2 className="font-medium">Seus dados</h2>
              <Field
                label="Nome completo"
                maxLength={80}
                name="name"
                autoComplete="name"
                placeholder="Nome e sobrenome"
                value={customer.name}
                error={showError("name")}
                onChange={(e) => setCustomer((prev) => ({ ...prev, name: e.target.value }))}
                onBlur={(e) => touch("name", { ...customer, name: e.target.value })}
              />
              <Field
                label={emailOptional ? "E-mail (opcional)" : "E-mail"}
                name="email"
                maxLength={120}
                type="email"
                autoComplete="email"
                inputMode="email"
                placeholder="nome@email.com"
                value={customer.email}
                error={showError("email")}
                onChange={(e) => setCustomer((prev) => ({ ...prev, email: e.target.value }))}
                onBlur={(e) => touch("email", { ...customer, email: e.target.value })}
              />
              <Field
                label="WhatsApp"
                name="phone"
                type="tel"
                autoComplete="tel"
                inputMode="tel"
                placeholder="(11) 98765-4321"
                value={customer.phone}
                error={showError("phone")}
                onChange={(e) => {
                  const raw = e.target.value.replace(/\D/g, "");
                  const phone = formatBrazilPhone(e.target.value);
                  const next = { ...customer, phone };
                  setCustomer(next);
                  if (raw.length > 13) {
                    setTouched((prev) => ({ ...prev, phone: true }));
                    setFieldErrors((prev) => ({ ...prev, phone: "Esse número está longo demais." }));
                  } else if (touched.phone) {
                    touch("phone", next);
                  }
                }}
                onBlur={(e) => touch("phone", { ...customer, phone: formatBrazilPhone(e.target.value) })}
              />
              <fieldset>
                <legend className="mb-1.5 text-sm text-muted">Onde vai ser a tattoo? <span className="text-xs">(opcional)</span></legend>
                <div className="flex flex-wrap gap-2">
                  {TATTOO_PLACEMENTS.map((item) => (
                    <button
                      key={item.value}
                      type="button"
                      aria-pressed={customer.placement === item.value}
                      onClick={() => setCustomer((prev) => ({ ...prev, placement: prev.placement === item.value ? "" : item.value }))}
                      className={cn(
                        "rounded-full border px-3 py-1.5 text-sm transition",
                        customer.placement === item.value ? "border-accent bg-accent/15 text-accent" : "border-card-border text-muted hover:text-foreground"
                      )}
                    >
                      {item.label}
                    </button>
                  ))}
                </div>
              </fieldset>
              <fieldset>
                <legend className="mb-1.5 text-sm text-muted">Tamanho aproximado <span className="text-xs">(opcional)</span></legend>
                <div className="grid grid-cols-2 gap-2">
                  {TATTOO_SIZES.map((item) => (
                    <button
                      key={item.value}
                      type="button"
                      aria-pressed={customer.size === item.value}
                      onClick={() => setCustomer((prev) => ({ ...prev, size: prev.size === item.value ? "" : item.value }))}
                      className={cn(
                        "rounded-xl border px-3 py-2 text-left text-sm transition",
                        customer.size === item.value ? "border-accent bg-accent/15 text-accent" : "border-card-border text-muted hover:text-foreground"
                      )}
                    >
                      <span className="block font-medium">{item.label}</span>
                      <span className="block text-xs opacity-80">{item.hint}</span>
                    </button>
                  ))}
                </div>
              </fieldset>
              <TextField
                label="Ideia da tattoo"
                name="notes"
                placeholder="Opcional — estilo, referências, cores"
                maxLength={500}
                value={customer.notes}
                error={showError("notes")}
                hint={`${customer.notes.length}/500`}
                onChange={(e) => setCustomer((prev) => ({ ...prev, notes: e.target.value }))}
                onBlur={(e) => touch("notes", { ...customer, notes: e.target.value })}
              />
              <div>
                <label className="flex gap-2 text-xs text-muted">
                  <input
                    type="checkbox"
                    className="mt-0.5"
                    checked={consent}
                    onChange={(e) => {
                      const accepted = e.target.checked;
                      setConsent(accepted);
                      if (touched.consent) touch("consent", customer, accepted);
                    }}
                    onBlur={() => touch("consent")}
                  />
                  <span>
                    Autorizo o tratamento dos meus dados para agendamento, conforme a{" "}
                    <a href="/privacidade" className="text-accent underline" target="_blank" rel="noreferrer">
                      política de privacidade
                    </a>
                    .
                  </span>
                </label>
                {showError("consent") && (
                  <p role="alert" className="mt-1.5 text-xs text-danger">
                    {fieldErrors.consent}
                  </p>
                )}
              </div>
              <p className="text-xs text-muted">{data.studio.cancellation_policy}</p>
              {(data.studio.no_show_fee_percent ?? 0) > 0 && (
                <p className="text-xs text-muted">
                  Falta sem aviso gera multa de {data.studio.no_show_fee_percent}% do valor, paga antes do próximo agendamento.
                </p>
              )}
              {feeDue ? (
                <div role="alert" className="space-y-2 rounded-xl border border-danger/40 bg-danger/5 p-3 text-sm">
                  <p className="font-medium text-foreground">Ficou uma multa de {formatMoney(feeDue.amount_cents)} em aberto</p>
                  <p className="text-muted">É de uma falta ou cancelamento em cima da hora. Assim que o estúdio confirmar o pagamento, você marca normalmente.</p>
                  {feeDue.pix_key && (
                    <div className="flex items-center justify-between gap-2 rounded-lg border border-card-border px-3 py-2">
                      <span className="min-w-0 truncate">
                        Pix: <span className="font-medium text-foreground">{feeDue.pix_key}</span>
                      </span>
                      <button type="button" className="shrink-0 text-xs font-medium text-accent" onClick={() => navigator.clipboard?.writeText(feeDue.pix_key ?? "")}>
                        Copiar
                      </button>
                    </div>
                  )}
                  {data.studio.phone && (
                    <a
                      className="inline-flex items-center gap-1.5 text-xs font-medium text-accent"
                      href={whatsappUrl(data.studio.phone, `Oi! Paguei a multa de ${formatMoney(feeDue.amount_cents)}. Segue o comprovante. Sou ${customer.name.trim()}.`)}
                      target="_blank"
                      rel="noreferrer"
                    >
                      <MessageCircle className="h-4 w-4" /> Mandar o comprovante no WhatsApp
                    </a>
                  )}
                </div>
              ) : (
                error && <p className="text-sm text-danger">{error}</p>
              )}
              <div className="flex gap-2">
                <Button type="button" variant="ghost" onClick={() => setStep(2)}>
                  Voltar
                </Button>
                <Button className="flex-1" type="submit" disabled={submitting}>
                  {submitting ? (
                    <>
                      <Loader2 className="h-4 w-4 animate-spin" /> Reservando seu horário...
                    </>
                  ) : (
                    "Confirmar agendamento"
                  )}
                </Button>
              </div>
            </form>
          )}
        </div>
      </Card>
      <PoweredBy />
    </div>
  );
}
