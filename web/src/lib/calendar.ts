// Links para o cliente guardar a sessão na agenda do celular.

export type CalendarEvent = {
  title: string;
  startsAt: string;
  endsAt: string;
  location?: string;
  details?: string;
};

function stamp(iso: string) {
  return new Date(iso).toISOString().replace(/[-:]/g, "").replace(/\.\d{3}/, "");
}

function googleCalendarParams(event: CalendarEvent) {
  const params = new URLSearchParams({
    action: "TEMPLATE",
    text: event.title,
    dates: `${stamp(event.startsAt)}/${stamp(event.endsAt)}`,
  });
  if (event.location) params.set("location", event.location);
  if (event.details) params.set("details", event.details);
  // URLSearchParams escreve espaço como "+", e o app mostraria o sinal no título.
  return params.toString().replace(/\+/g, "%20");
}

export type Device = { ios: boolean; android: boolean; inApp: boolean };

// O link do estúdio costuma ser aberto dentro do Instagram, que não salva na agenda.
export function detectDevice(userAgent: string): Device {
  return {
    ios: /iPhone|iPad|iPod/.test(userAgent),
    android: /Android/.test(userAgent),
    inApp: /Instagram|FBAN|FBAV|TikTok|musical_ly|BytedanceWebview/i.test(userAgent),
  };
}

// Dentro do Instagram, sai para o navegador (ou o app da agenda) do celular.
function leaveApp(url: string, device: Device) {
  if (!device.inApp) return url;
  if (device.ios) return url.replace(/^http/, "x-safari-http");
  if (device.android) {
    const scheme = new URL(url).protocol.replace(":", "");
    return `intent://${url.replace(/^https?:\/\//, "")}#Intent;scheme=${scheme};S.browser_fallback_url=${encodeURIComponent(url)};end`;
  }
  return url;
}

export function googleCalendarLink(event: CalendarEvent, device: Device) {
  const params = googleCalendarParams(event);
  const web = `https://calendar.google.com/calendar/render?${params}`;
  if (!device.android) return leaveApp(web, device);

  // No Android, abre o app do Google Agenda; sem o app, o navegador vai para a versão web.
  // O app só atende www.google.com/calendar/event: o endereço /render sempre abre no navegador.
  return `intent://www.google.com/calendar/event?${params}#Intent;scheme=https;package=com.google.android.calendar;S.browser_fallback_url=${encodeURIComponent(web)};end`;
}

// Arquivo .ics servido pela API: abre direto no Calendário do iPhone e no Outlook.
export function icsLink(token: string, device: Device) {
  return leaveApp(`${window.location.origin}/api/v1/public/bookings/calendar/${token}`, device);
}

export function whatsappUrl(phone: string, text: string) {
  const digits = phone.replace(/\D/g, "");
  const full = digits.startsWith("55") ? digits : `55${digits}`;
  return `https://wa.me/${full}?text=${encodeURIComponent(text)}`;
}
