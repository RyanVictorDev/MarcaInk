function resolveApiUrl(): string {
  const raw = process.env.NEXT_PUBLIC_API_URL?.trim().replace(/\/$/, "") ?? "";
  if (!raw || raw === "same-origin") return "";
  return raw;
}

const API_URL = resolveApiUrl();

export type Overlap = { id: number; customer_name: string; starts_at: string; ends_at: string; service: string };

export class ApiError extends Error {
  status: number;
  fields?: Record<string, string[]>;
  overlaps?: Overlap[];
  data?: Record<string, unknown>;
  constructor(message: string, status: number, fields?: Record<string, string[]>, overlaps?: Overlap[], data?: Record<string, unknown>) {
    super(message);
    this.status = status;
    this.fields = fields;
    this.overlaps = overlaps;
    this.data = data;
  }
}

export async function api<T>(
  path: string,
  options: RequestInit & { token?: string | null } = {}
): Promise<T> {
  const { token, headers, ...rest } = options;
  const res = await fetch(`${API_URL}${path}`, {
    ...rest,
    headers: {
      "Content-Type": "application/json",
      ...(token ? { Authorization: `Bearer ${token}` } : {}),
      ...headers,
    },
  }).catch((error) => {
    if (error instanceof DOMException && error.name === "AbortError") throw error;
    // O navegador só diz "Failed to fetch"; a pessoa precisa entender e saber que dá para repetir.
    throw new ApiError("Sem conexão com o servidor. Confira sua internet e tente de novo.", 0);
  });

  const data = await res.json().catch(() => ({}));
  if (!res.ok) {
    throw new ApiError(data.error ?? "Erro na requisição", res.status, data.fields, data.overlaps, data);
  }
  return data as T;
}

function publicStudioPath(slug: string, suffix = "") {
  const safe = encodeURIComponent(slug.trim());
  return `/api/v1/public/studios/${safe}${suffix}`;
}

export const publicApi = {
  studio: (slug: string) => api<PublicStudioResponse>(publicStudioPath(slug)),
  slots: (slug: string, q: Record<string, string>) =>
    api<{ slots: Slot[] }>(`${publicStudioPath(slug)}/slots?${new URLSearchParams(q)}`),
  book: (slug: string, body: unknown) =>
    api<{ appointment: BookedAppointment }>(`${publicStudioPath(slug)}/book`, {
      method: "POST",
      body: JSON.stringify({ booking: body }),
    }),
  cancellation: (token: string) =>
    api<{ appointment: CancellationInfo }>(`/api/v1/public/bookings/cancel/${encodeURIComponent(token)}`),
  requestAccess: (slug: string, contact: string) =>
    api<{ message: string }>(`${publicStudioPath(slug)}/access`, { method: "POST", body: JSON.stringify({ contact }) }),
  verifyAccess: (slug: string, contact: string, code: string) =>
    api<{ token: string }>(`${publicStudioPath(slug)}/access/verify`, { method: "POST", body: JSON.stringify({ contact, code }) }),
  myAppointments: (slug: string, token: string) =>
    api<MyAppointments>(`${publicStudioPath(slug)}/my-appointments`, { headers: { "X-Customer-Token": token } }),
  cancel: (token: string) =>
    api<{ message: string }>(`/api/v1/public/bookings/cancel/${encodeURIComponent(token)}`, { method: "POST" }),
};

export type CancellationInfo = {
  starts_at: string;
  ends_at: string;
  status: string;
  customer_name: string;
  service: string;
  artist: string;
  studio_name: string;
  studio_slug: string;
  cancellation_hours: number;
  cancellable: boolean;
  paid_cents: number;
};

export type MyAppointment = {
  starts_at: string;
  status: string;
  service: string;
  artist: string;
  price_cents: number | null;
  cancel_token: string;
  cancellable: boolean;
  open_fee_cents: number;
};
export type MyAppointments = { name: string | null; upcoming: MyAppointment[]; past: MyAppointment[]; open_fee_cents: number; pix_key: string | null };

export type Slot = { starts_at: string; ends_at: string; label: string };
export type BookedAppointment = { id: number; starts_at: string; ends_at: string; cancel_token: string; studio_name: string };

export type PublicStudioResponse = {
  studio: { name: string; slug: string; address?: string; phone?: string; instagram?: string; cancellation_policy?: string; no_show_fee_percent?: number; booking_enabled: boolean; my_bookings_enabled?: boolean; email_required?: boolean };
  services: { id: number; name: string; kind: string; duration_minutes: number; price_from_cents: number }[];
  artists: { id: number; name: string; color: string }[];
};

export type AuthResponse = {
  token: string;
  user: { id: number; name: string; email: string; role: string };
  studio: Studio;
};

export type Studio = {
  id: number;
  name: string;
  slug: string;
  phone?: string;
  address?: string;
  instagram?: string;
  subscription_status: string;
  plan: string;
  trial_ends_at?: string;
  pending_plan?: string | null;
  current_period_end?: string | null;
  past_due_since?: string | null;
  subscription_active?: boolean;
  paused_artists?: string[];
  artist_limit?: number | null;
  free_access?: boolean;
  cancellation_policy?: string;
  auto_complete?: boolean;
  auto_payment_method?: string | null;
  no_show_fee_percent?: number;
  pix_key?: string | null;
};

export type DashboardData = {
  today_count: number;
  week_count: number;
  today_cents: number;
  today_by_method: Record<string, number>;
  open_quotes: number;
  upcoming: {
    id: number;
    starts_at: string;
    customer_name: string;
    service: string;
    artist: string;
    status: string;
    price_cents: number | null;
    price_confirmed: boolean;
  }[];
  activity: { id: number; summary: string; created_at: string }[];
  public_booking_url: string;
  cancellation_rate: number;
};
export type Billing = {
  plan: string;
  pending_plan: string | null;
  subscription_status: string;
  subscription_active: boolean;
  trial_ends_at: string | null;
  current_period_end: string | null;
  past_due_until?: string | null;
  artist_count?: number;
  paid: boolean;
  provider: "abacatepay" | "mock";
};
