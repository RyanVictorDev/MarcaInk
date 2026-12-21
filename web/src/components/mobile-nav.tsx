"use client";

import Link from "next/link";
import { usePathname, useRouter } from "next/navigation";
import { ExternalLink, LayoutDashboard, LogOut, Menu, X } from "lucide-react";
import { useState } from "react";
import { BookingAlertsButton } from "@/components/booking-alerts";
import { Logo } from "@/components/logo";
import { ThemeToggle } from "@/components/theme-toggle";
import { useStaff } from "@/components/staff-context";
import { clearToken } from "@/lib/auth-store";
import { roleLabel } from "@/lib/roles";
import { cn } from "@/lib/utils";
import { useLiquidGlass } from "@/lib/liquid-glass";

const SHORT: Record<string, string> = {
  "/app": "Início",
  "/app/agenda": "Agenda",
  "/app/clientes": "Clientes",
  "/app/relatorio": "Caixa",
  "/app/servicos": "Serviços",
  "/app/tatuadores": "Equipe",
  "/app/assinatura": "Plano",
  "/app/config": "Config",
};

const COLUMNS: Record<number, string> = {
  3: "grid-cols-3",
  4: "grid-cols-4",
  5: "grid-cols-5",
  6: "grid-cols-6",
  7: "grid-cols-7",
  8: "grid-cols-8",
};

type NavLink = { href: string; label: string; icon: typeof LayoutDashboard };

export function MobileNav({ links }: { links: NavLink[] }) {
  const pathname = usePathname();
  const router = useRouter();
  const { studio, user, role } = useStaff();
  const [open, setOpen] = useState(false);
  const barRef = useLiquidGlass<HTMLElement>({ radius: 26, bezel: 18, depth: 30, dispersion: 4, blur: 3 });
  const columns = COLUMNS[links.length] ?? "grid-cols-3";

  return (
  <>
    <header className="sticky top-0 z-40 mb-4 flex items-center justify-between rounded-2xl border border-card-border bg-card/90 p-3 backdrop-blur md:hidden">
      <Logo className="text-base" />
      <div className="flex items-center gap-2">
        <BookingAlertsButton />
        <ThemeToggle />
      <button
        type="button"
        aria-label={open ? "Fechar menu" : "Abrir menu"}
        className="rounded-lg border border-card-border p-2"
        onClick={() => setOpen((v) => !v)}
      >
        {open ? <X className="h-5 w-5" /> : <Menu className="h-5 w-5" />}
      </button>
      </div>
    </header>

    {open && (
      <nav className="fixed inset-0 z-50 flex flex-col gap-2 overflow-y-auto bg-background p-6 md:hidden">
        <div className="mb-4 flex items-center justify-between">
          <Logo />
          <button type="button" aria-label="Fechar" onClick={() => setOpen(false)}>
            <X className="h-6 w-6" />
          </button>
        </div>
        <div className="mb-2 rounded-xl bg-surface-muted px-4 py-3 text-sm">
          <p className="font-medium text-foreground">{studio.name}</p>
          <p className="text-muted">
            {user.name} · <span className="text-accent">{roleLabel(role)}</span>
          </p>
          <a
            href={`/s/${studio.slug}`}
            target="_blank"
            rel="noreferrer"
            className="mt-2 inline-flex items-center gap-1 text-accent"
          >
            /s/{studio.slug} <ExternalLink className="h-3.5 w-3.5" />
          </a>
        </div>
        {links.map(({ href, label, icon: Icon }) => (
          <Link
            key={href}
            href={href}
            onClick={() => setOpen(false)}
            className={cn(
              "flex items-center gap-3 rounded-xl px-4 py-3 text-base",
              pathname === href ? "bg-accent/15 text-accent" : "text-muted"
            )}
          >
            <Icon className="h-5 w-5" />
            {label}
          </Link>
        ))}
        <button
          type="button"
          className="mt-auto flex items-center gap-3 rounded-xl px-4 py-3 text-base text-muted"
          onClick={() => {
            clearToken();
            setOpen(false);
            router.push("/");
          }}
        >
          <LogOut className="h-5 w-5" /> Sair
        </button>
      </nav>
    )}

    <nav
      ref={barRef}
      aria-label="Navegação principal"
      className="liquid liquid-bar fixed bottom-[max(0.75rem,env(safe-area-inset-bottom))] left-3 right-3 z-30 rounded-[26px] p-1.5 md:hidden"
    >
      <ul className={cn("grid gap-1", columns)}>
        {links.map(({ href, icon: Icon }) => (
          <li key={href}>
            <Link
              href={href}
              className={cn(
                "flex flex-col items-center gap-0.5 rounded-[20px] px-1 py-1.5 text-[10px] transition active:scale-95",
                pathname === href ? "liquid-drop text-accent" : "text-muted"
              )}
            >
              <Icon className="h-4 w-4" />
              <span className="truncate">{SHORT[href] ?? "Menu"}</span>
            </Link>
          </li>
        ))}
      </ul>
    </nav>
  </>
  );
}