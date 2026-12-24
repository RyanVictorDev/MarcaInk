"use client";

import { useState } from "react";
import { BellRing, CalendarPlus, Check } from "lucide-react";
import { Button } from "@/components/ui/button";
import { CalendarEvent, detectDevice, googleCalendarLink, icsLink } from "@/lib/calendar";
import { cn } from "@/lib/utils";

// O passo mais importante depois de marcar: guardar na agenda do celular, que avisa o
// cliente antes da sessão. O botão principal muda conforme o aparelho.
export function SaveToCalendar({ event, token }: { event: CalendarEvent; token: string }) {
  const [opened, setOpened] = useState<"google" | "file" | null>(null);
  const [device] = useState(() => detectDevice(navigator.userAgent));

  const google = { kind: "google" as const, label: "Google Agenda", href: googleCalendarLink(event, device), newTab: !device.inApp && !device.android };
  const phone = {
    kind: "file" as const,
    label: device.ios ? "calendário do iPhone" : device.android ? "calendário do celular" : "iPhone ou Outlook",
    href: icsLink(token, device),
    newTab: false,
  };
  const [main, other] = device.ios ? [phone, google] : [google, phone];
  // No Android o arquivo é baixado, e quem abre o calendário do celular é o toque nele.
  const downloaded = opened === "file" && device.android;

  return (
    <section
      aria-labelledby="salvar-agenda"
      className={cn(
        "rounded-2xl border-2 p-5 text-center transition-colors duration-300",
        opened ? "border-card-border bg-card" : "fresh-glow border-accent bg-accent/10"
      )}
    >
      <h2 id="salvar-agenda" className="flex items-center justify-center gap-2 text-lg font-semibold">
        {opened ? <Check className="h-5 w-5 text-accent" aria-hidden /> : <BellRing className="h-5 w-5 text-accent" aria-hidden />}
        {downloaded ? "Agora abra o arquivo baixado" : opened ? "Confirme na agenda que abriu" : "Falta só salvar na agenda"}
      </h2>
      <p className="mt-1 text-sm text-muted" role="status">
        {downloaded
          ? "Toque em agendamento.ics no aviso de download e salve no seu calendário. Se não achar, tire um print desta tela."
          : opened
          ? "Toque em salvar por lá para guardar. Se não abriu, tente de novo ou tire um print desta tela."
          : "Assim o seu celular te avisa antes da sessão e você não perde o horário."}
      </p>
      <div className="mt-4 grid gap-2">
        {[main, other].map(({ kind, label, href, newTab }, index) => (
          <Button
            key={label}
            href={href}
            target={newTab ? "_blank" : undefined}
            rel={newTab ? "noreferrer" : undefined}
            size={index === 0 ? "lg" : "md"}
            variant={index === 0 && !opened ? "primary" : "outline"}
            className="min-h-11"
            onClick={() => setOpened(kind)}
          >
            {index === 0 && <CalendarPlus className="h-5 w-5" />} {opened === kind ? (kind === "file" && downloaded ? "Baixar de novo" : "Abrir de novo") : `Salvar no ${label}`}
          </Button>
        ))}
      </div>
    </section>
  );
}
