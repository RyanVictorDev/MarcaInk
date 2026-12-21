"use client";

import { useRouter } from "next/navigation";
import { createContext, ReactNode, useContext, useEffect, useState } from "react";
import { ShellSkeleton } from "@/components/ui/skeleton";
import { api, ApiError, Studio } from "@/lib/api";
import { clearToken, getToken } from "@/lib/auth-store";
import { asRole, StaffRole } from "@/lib/roles";

type StaffUser = { id: number; name: string; email: string; role: StaffRole };

type StaffState = {
  user: StaffUser;
  studio: Studio;
  role: StaffRole;
};

type StaffContextValue = StaffState & { updateStudio: (patch: Partial<Studio>) => void };

const StaffContext = createContext<StaffContextValue | null>(null);

export function StaffProvider({ children }: { children: ReactNode }) {
  const router = useRouter();
  const [state, setState] = useState<StaffState | null>(null);
  const [failed, setFailed] = useState(false);
  const [attempt, setAttempt] = useState(0);

  useEffect(() => {
    const token = getToken();
    if (!token) {
      router.replace("/login");
      return;
    }
    let active = true;
    api<{ user: StaffUser; studio: Studio }>("/api/v1/auth/me", { token })
      .then((response) => {
        if (!active) return;
        setFailed(false);
        setState({
          user: { ...response.user, role: asRole(response.user.role) },
          studio: response.studio,
          role: asRole(response.user.role),
        });
      })
      .catch((error) => {
        if (!active) return;
        // Só desloga quando o servidor recusa o token. Internet caindo ou
        // servidor fora do ar não pode jogar a pessoa para fora do painel.
        if (error instanceof ApiError && error.status === 401) {
          clearToken();
          router.replace("/login");
        } else {
          setFailed(true);
        }
      });
    return () => {
      active = false;
    };
  }, [router, attempt]);

  if (!state && failed) {
    return (
      <div className="flex min-h-dvh flex-col items-center justify-center gap-4 p-6 text-center">
        <p className="text-lg font-medium">Não deu para carregar o painel</p>
        <p className="max-w-sm text-sm text-muted">Confira sua internet e tente de novo. Você continua conectado.</p>
        <button
          type="button"
          className="rounded-xl bg-accent-fill px-4 py-2.5 text-sm font-medium text-on-accent"
          onClick={() => {
            setFailed(false);
            setAttempt((value) => value + 1);
          }}
        >
          Tentar de novo
        </button>
      </div>
    );
  }

  if (!state) {
    return <ShellSkeleton />;
  }

  const value: StaffContextValue = {
    ...state,
    updateStudio: (patch) => setState((current) => (current ? { ...current, studio: { ...current.studio, ...patch } } : current)),
  };
  return <StaffContext.Provider value={value}>{children}</StaffContext.Provider>;
}

export function useStaff() {
  const state = useContext(StaffContext);
  if (!state) throw new Error("useStaff precisa do painel");
  return state;
}
