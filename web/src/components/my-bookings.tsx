"use client";

import Link from "next/link";
import { FormEvent, useEffect, useState } from "react";
import { CalendarClock, Loader2 } from "lucide-react";
import { Button } from "@/components/ui/button";
import { Field } from "@/components/ui/field";
import { Modal } from "@/components/ui/modal";
import { ApiError, MyAppointments, publicApi } from "@/lib/api";
import { cn, formatDateTime, formatMoney, statusLabel } from "@/lib/utils";

type Step = "contact" | "code" | "list";

function storageKey(slug: string) {
  return `marcaink_cliente_${slug}`;
}

function readToken(slug: string) {
  try {
    return sessionStorage.getItem(storageKey(slug));
  } catch {
    return null;
  }
}

function writeToken(slug: string, token: string | null) {
  try {
    if (token) sessionStorage.setItem(storageKey(slug), token);
    else sessionStorage.removeItem(storageKey(slug));
  } catch {
    // Sem armazenamento (aba anônima): vale só enquanto a página estiver aberta.
  }
}

// "Meus horários": o cliente entra com WhatsApp ou e-mail e um código de 6 dígitos
// que chega no e-mail do agendamento. Sem senha e sem cadastro.
export function MyBookings({ slug, phone }: { slug: string; phone?: string | null }) {
  const [open, setOpen] = useState(false);
  const [step, setStep] = useState<Step>("contact");
  const [contact, setContact] = useState("");
  const [code, setCode] = useState("");
  const [token, setToken] = useState<string | null>(null);
  const [data, setData] = useState<MyAppointments | null>(null);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState("");
  const [notice, setNotice] = useState("");

  useEffect(() => {
    if (!open || !token) return;
    let ignore = false;
    publicApi
      .myAppointments(slug, token)
      .then((result) => {
        if (ignore) return;
        setData(result);
        setStep("list");
      })
      .catch(() => {
        if (ignore) return;
        writeToken(slug, null);
        setToken(null);
        setStep("contact");
      });
    return () => {
      ignore = true;
    };
  }, [open, token, slug]);

  function openModal() {
    const saved = readToken(slug);
    if (saved) setToken(saved);
    setError("");
    setOpen(true);
  }

  async function sendCode(event?: FormEvent) {
    event?.preventDefault();
    if (contact.trim().length < 6) {
      setError("Digite o WhatsApp com DDD ou o e-mail que você usou ao marcar.");
      return;
    }
    setBusy(true);
    setError("");
    try {
      const result = await publicApi.requestAccess(slug, contact.trim());
      setNotice(result.message);
      setCode("");
      setStep("code");
    } catch (err) {
      setError(err instanceof Error ? err.message : "Não deu para enviar o código.");
    } finally {
      setBusy(false);
    }
  }

  async function verify(event: FormEvent) {
    event.preventDefault();
    if (code.replace(/\D/g, "").length !== 6) {
      setError("O código tem 6 números.");
      return;
    }
    setBusy(true);
    setError("");
    try {
      const result = await publicApi.verifyAccess(slug, contact.trim(), code);
      writeToken(slug, result.token);
      setToken(result.token);
    } catch (err) {
      setError(err instanceof ApiError ? err.message : "Não deu para conferir o código.");
    } finally {
      setBusy(false);
    }
  }

  function signOut() {
    writeToken(slug, null);
    setToken(null);
    setData(null);
    setContact("");
    setCode("");
    setStep("contact");
  }

  const firstName = data?.name?.split(" ")[0];

  return (
    <>
      <button
        type="button"
        onClick={openModal}
        className="inline-flex items-center gap-1.5 rounded-full border border-card-border px-3 py-1.5 text-sm text-muted transition hover:border-accent/50 hover:text-foreground"
      >
        <CalendarClock className="h-4 w-4" /> Meus horários
      </button>
      <Modal open={open} title={step === "list" && firstName ? `Oi, ${firstName}!` : "Meus horários"} onClose={() => setOpen(false)}>
        {step === "contact" && (
          <form className="space-y-4" onSubmit={sendCode} noValidate>
            <p className="text-sm text-muted">Veja, cancele ou marque de novo. Mandamos um código para o e-mail que você usou no agendamento.</p>
            <Field
              label="WhatsApp ou e-mail"
              name="contact"
              autoComplete="email"
              value={contact}
              placeholder="(85) 99999-9999 ou voce@email.com"
              error={error}
              onChange={(e) => setContact(e.target.value)}
            />
            <Button type="submit" className="w-full" disabled={busy}>
              {busy ? <Loader2 className="h-4 w-4 animate-spin" /> : "Receber código"}
            </Button>
          </form>
        )}

        {step === "code" && (
          <form className="space-y-4" onSubmit={verify} noValidate>
            <p className="text-sm text-muted">{notice}</p>
            <Field
              label="Código de 6 números"
              name="code"
              inputMode="numeric"
              autoComplete="one-time-code"
              maxLength={7}
              value={code}
              error={error}
              className="text-center text-2xl tracking-[0.4em]"
              onChange={(e) => setCode(e.target.value.replace(/[^\d]/g, "").slice(0, 6))}
            />
            <Button type="submit" className="w-full" disabled={busy}>
              {busy ? <Loader2 className="h-4 w-4 animate-spin" /> : "Entrar"}
            </Button>
            <div className="flex justify-between text-sm">
              <button type="button" className="text-muted hover:text-foreground" onClick={() => (setStep("contact"), setError(""))}>
                Trocar contato
              </button>
              <button type="button" className="text-accent" disabled={busy} onClick={() => sendCode()}>
                Mandar de novo
              </button>
            </div>
          </form>
        )}

        {step === "list" && data && (
          <div className="space-y-5">
            {data.open_fee_cents > 0 && (
              <div className="rounded-xl border border-danger/40 bg-danger/5 p-3 text-sm">
                <p className="font-medium">Multa em aberto: {formatMoney(data.open_fee_cents)}</p>
                <p className="mt-1 text-muted">
                  Pague para marcar de novo{data.pix_key ? ` · Pix: ${data.pix_key}` : ""}
                  {phone ? " e mande o comprovante no WhatsApp do estúdio." : "."}
                </p>
              </div>
            )}

            <section>
              <h3 className="text-sm font-medium">Próximos</h3>
              {data.upcoming.length === 0 ? (
                <p className="mt-2 text-sm text-muted">Nenhum horário marcado.</p>
              ) : (
                <ul className="mt-2 space-y-2">
                  {data.upcoming.map((item) => (
                    <li key={item.cancel_token} className="rounded-xl border border-card-border px-3 py-3">
                      <p className="font-medium first-letter:uppercase">{formatDateTime(item.starts_at)}</p>
                      <p className="text-sm text-muted">
                        {item.service} · com {item.artist}
                      </p>
                      {item.cancellable ? (
                        <Link href={`/cancelar/${item.cancel_token}`} className="mt-2 inline-block text-sm font-medium text-danger">
                          Cancelar este horário
                        </Link>
                      ) : (
                        <p className="mt-2 text-xs text-muted">Passou do prazo para cancelar pelo link. Fale com o estúdio.</p>
                      )}
                    </li>
                  ))}
                </ul>
              )}
            </section>

            {data.past.length > 0 && (
              <section>
                <h3 className="text-sm font-medium">Anteriores</h3>
                <ul className="mt-2 divide-y divide-card-border rounded-xl border border-card-border">
                  {data.past.map((item) => (
                    <li key={item.cancel_token} className="flex items-center justify-between gap-3 px-3 py-2.5 text-sm">
                      <span className="min-w-0">
                        <span className="block truncate">{item.service}</span>
                        <span className="block text-xs text-muted first-letter:uppercase">{formatDateTime(item.starts_at)}</span>
                      </span>
                      <span className={cn("shrink-0 text-xs", item.open_fee_cents > 0 ? "text-danger" : "text-muted")}>
                        {item.open_fee_cents > 0 ? `Multa ${formatMoney(item.open_fee_cents)}` : statusLabel(item.status)}
                      </span>
                    </li>
                  ))}
                </ul>
              </section>
            )}

            <div className="flex items-center justify-between gap-3">
              <Button onClick={() => setOpen(false)}>Marcar outro horário</Button>
              <button type="button" className="text-sm text-muted hover:text-foreground" onClick={signOut}>
                Sair
              </button>
            </div>
          </div>
        )}

        {step === "list" && !data && (
          <div className="flex justify-center py-6" aria-busy="true">
            <Loader2 className="h-5 w-5 animate-spin text-muted" />
          </div>
        )}
      </Modal>
    </>
  );
}
