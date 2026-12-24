"use client";

import { useEffect, useState } from "react";
import { Button } from "@/components/ui/button";
import { DatePicker } from "@/components/ui/date-picker";
import { Field, TextField } from "@/components/ui/field";
import { Select } from "@/components/ui/select";
import { TimePicker } from "@/components/ui/time-picker";
import { useToast } from "@/components/ui/toast";
import { ApiError, api } from "@/lib/api";
import { getToken } from "@/lib/auth-store";
import { formatBrazilPhone, parsePriceToCents, PRICE_MAX_LENGTH, validateBrazilPhone, validateEmail, validateNotes, validatePersonName } from "@/lib/validators";
import { formatDateTime } from "@/lib/utils";

type ServiceOption = { id: number; name: string; price_from_cents: number; active: boolean };
type ArtistOption = { id: number; name: string };

type Props = {
  role: string;
  onCreated: () => void;
};

function pad(value: number) {
  return String(value).padStart(2, "0");
}

// Próxima meia hora a partir de agora. Depois das 21h, sugere amanhã às 10h.
function nextSlot() {
  const now = new Date();
  const next = new Date(now);
  next.setSeconds(0, 0);
  next.setMinutes(now.getMinutes() < 30 ? 30 : 60);
  if (next.getHours() >= 21 || next.getDate() !== now.getDate()) {
    const tomorrow = new Date(now.getFullYear(), now.getMonth(), now.getDate() + 1, 10, 0);
    return { date: localISO(tomorrow), time: "10:00" };
  }
  return { date: localISO(next), time: `${pad(next.getHours())}:${pad(next.getMinutes())}` };
}

function localISO(value: Date) {
  return `${value.getFullYear()}-${pad(value.getMonth() + 1)}-${pad(value.getDate())}`;
}

function combine(date: string, time: string) {
  const [year, month, day] = date.split("-").map(Number);
  const [hour, minute] = time.split(":").map(Number);
  return new Date(year, (month || 1) - 1, day || 1, hour || 0, minute || 0).toISOString();
}

export function EncaixeForm({ role, onCreated }: Props) {
  const toast = useToast();
  const [services, setServices] = useState<ServiceOption[]>([]);
  const [artists, setArtists] = useState<ArtistOption[]>([]);
  const [name, setName] = useState("");
  const [phone, setPhone] = useState("");
  const [email, setEmail] = useState("");
  const [serviceId, setServiceId] = useState("");
  const [artistId, setArtistId] = useState("");
  const [initial] = useState(nextSlot);
  const [date, setDate] = useState(initial.date);
  const [time, setTime] = useState(initial.time);
  const [price, setPrice] = useState("");
  const [priceTouched, setPriceTouched] = useState(false);
  const [notes, setNotes] = useState("");
  const [errors, setErrors] = useState<Record<string, string>>({});
  const [overlaps, setOverlaps] = useState<ApiError["overlaps"]>();
  const [saving, setSaving] = useState(false);

  useEffect(() => {
    const token = getToken();
    if (!token) return;
    api<{ services: ServiceOption[] }>("/api/v1/services", { token }).then((data) => {
      const active = data.services.filter((service) => service.active);
      setServices(active);
      if (active[0]) {
        setServiceId(String(active[0].id));
        if (active[0].price_from_cents) setPrice((active[0].price_from_cents / 100).toFixed(2).replace(".", ","));
      }
    });
    if (role === "artist") return;
    api<{ artists: ArtistOption[] }>("/api/v1/artists", { token }).then((data) => {
      setArtists(data.artists);
      if (data.artists[0]) setArtistId(String(data.artists[0].id));
    });
  }, [role]);

  function chooseService(next: string) {
    setServiceId(next);
    if (priceTouched) return;
    const service = services.find((item) => String(item.id) === next);
    setPrice(service?.price_from_cents ? (service.price_from_cents / 100).toFixed(2).replace(".", ",") : "");
  }

  async function submit(event: { preventDefault(): void }, confirmOverlap = false) {
    event.preventDefault();
    const token = getToken();
    if (!token) return;
    const next: Record<string, string> = {};
    const nameError = validatePersonName(name);
    const phoneError = validateBrazilPhone(phone);
    const notesError = validateNotes(notes);
    if (nameError) next.name = nameError;
    if (phoneError) next.phone = phoneError;
    if (email.trim()) {
      const emailError = validateEmail(email);
      if (emailError) next.email = emailError;
    }
    if (!serviceId) next.service = "Escolha o serviço.";
    if (role !== "artist" && !artistId) next.artist = "Escolha o tatuador.";
    if (!date) next.date = "Escolha o dia.";
    if (notesError) next.notes = notesError;
    let cents: number | null = null;
    if (price.trim()) {
      const parsed = parsePriceToCents(price);
      if ("error" in parsed) next.price = parsed.error;
      else cents = parsed.cents;
    }
    setErrors(next);
    if (Object.keys(next).length > 0) return;

    if (!confirmOverlap) setOverlaps(undefined);
    setSaving(true);
    try {
      await api("/api/v1/appointments", {
        method: "POST",
        token,
        body: JSON.stringify({
          confirm_overlap: confirmOverlap,
          appointment: {
            source: "encaixe",
            customer_name: name.trim(),
            customer_phone: phone,
            customer_email: email.trim(),
            service_id: Number(serviceId),
            artist_id: role === "artist" ? undefined : Number(artistId),
            starts_at: combine(date, time),
            notes: notes.trim(),
            price_cents: cents,
          },
        }),
      });
      toast.success("Encaixe feito", name.trim());
      onCreated();
    } catch (err) {
      if (err instanceof ApiError && err.status === 409 && err.overlaps?.length) {
        setOverlaps(err.overlaps);
        return;
      }
      toast.error(err instanceof Error ? err.message : "Não foi possível encaixar.");
    } finally {
      setSaving(false);
    }
  }

  return (
    <form className="space-y-4" noValidate onSubmit={(event) => submit(event, false)}>
      <p className="text-sm text-muted">Fora da grade do link. Se esse horário já estiver ocupado, eu aviso antes de marcar.</p>
      <Field label="Cliente" name="customer_name" maxLength={80} value={name} error={errors.name} onChange={(event) => setName(event.target.value)} />
      <Field
        label="WhatsApp"
        name="customer_phone"
        type="tel"
        inputMode="tel"
        value={phone}
        error={errors.phone}
        placeholder="(11) 98765-4321"
        onChange={(event) => setPhone(formatBrazilPhone(event.target.value))}
      />
      <Field label="E-mail" name="customer_email" maxLength={120} type="email" value={email} error={errors.email} hint="Opcional. No balcão quase sempre só tem o WhatsApp." onChange={(event) => setEmail(event.target.value)} />
      <label className="block text-sm text-muted">
        <span className="mb-1.5 block">Serviço</span>
        <Select
          value={serviceId}
          options={services.map((service) => ({ value: String(service.id), label: service.name }))}
          onChange={chooseService}
        />
        {errors.service && <span className="mt-1 block text-sm text-danger">{errors.service}</span>}
      </label>
      {role !== "artist" && (
        <label className="block text-sm text-muted">
          <span className="mb-1.5 block">Tatuador</span>
          <Select
            value={artistId}
            options={artists.map((artist) => ({ value: String(artist.id), label: artist.name }))}
            onChange={setArtistId}
          />
          {errors.artist && <span className="mt-1 block text-sm text-danger">{errors.artist}</span>}
        </label>
      )}
      <div className="flex flex-wrap items-end gap-3">
        <label className="text-sm text-muted">
          <span className="mb-1.5 block">Dia</span>
          <DatePicker value={date} onChange={setDate} />
          {errors.date && <span className="mt-1 block text-sm text-danger">{errors.date}</span>}
        </label>
        <TimePicker ariaLabel="Horário do encaixe" kicker="Hora" value={time} onChange={setTime} />
      </div>
      {new Date(combine(date, time)) < new Date() && (
        <p className="-mt-2 text-sm text-accent">Esse horário já passou. A sessão vai direto para Passados.</p>
      )}
      <Field
        label="Valor"
        name="price"
        inputMode="decimal"
        maxLength={PRICE_MAX_LENGTH}
        value={price}
        error={errors.price}
        placeholder="A confirmar"
        hint="Vazio fica a confirmar. Dá para fechar o orçamento depois."
        onChange={(event) => {
          setPriceTouched(true);
          setPrice(event.target.value);
        }}
      />
      <TextField label="Observação" name="notes" value={notes} error={errors.notes} maxLength={500} onChange={(event) => setNotes(event.target.value)} />
      {overlaps && overlaps.length > 0 && (
        <div className="space-y-2 rounded-xl border border-amber-400/40 bg-amber-400/10 p-3 text-sm">
          <p className="font-medium text-foreground">Já tem sessão nesse horário.</p>
          {overlaps.map((item) => (
            <p key={item.id} className="text-muted">
              {item.customer_name} · {item.service} · {formatDateTime(item.starts_at)}
            </p>
          ))}
          <Button type="button" disabled={saving} onClick={(event) => submit(event, true)}>
            {saving ? "Encaixando..." : "Encaixar mesmo assim"}
          </Button>
        </div>
      )}
      <Button type="submit" disabled={saving}>{saving ? "Encaixando..." : "Fazer encaixe"}</Button>
    </form>
  );
}
