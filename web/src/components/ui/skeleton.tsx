import { ReactNode } from "react";
import { cn } from "@/lib/utils";

export function Skeleton({ className }: { className?: string }) {
  return <div aria-hidden="true" className={cn("animate-pulse rounded-xl bg-track", className)} />;
}

export function LoadingBlock({ children, label = "Carregando" }: { children: ReactNode; label?: string }) {
  return (
    <div aria-busy="true" aria-live="polite" className="space-y-6">
      <span className="sr-only">{label}</span>
      {children}
    </div>
  );
}

const ROW_WIDTHS = ["w-40", "w-52", "w-36", "w-48", "w-44"];

export function SkeletonRows({ count = 4 }: { count?: number }) {
  return (
    <div className="space-y-2">
      {Array.from({ length: count }, (_, index) => (
        <div key={index} className="flex items-center gap-3 rounded-xl bg-surface-muted px-4 py-3">
          <Skeleton className="h-10 w-12 shrink-0" />
          <div className="min-w-0 flex-1 space-y-2">
            <Skeleton className={cn("h-4", ROW_WIDTHS[index % ROW_WIDTHS.length])} />
            <Skeleton className="h-3 w-56 max-w-full" />
          </div>
          <Skeleton className="h-6 w-16 shrink-0" />
        </div>
      ))}
    </div>
  );
}

export function ShellSkeleton() {
  return (
    <div className="flex h-dvh gap-4 overflow-hidden p-3 sm:p-4" aria-busy="true" aria-live="polite">
      <span className="sr-only">Carregando painel</span>
      <aside className="hidden h-full w-64 shrink-0 flex-col gap-3 rounded-2xl border border-card-border bg-card/60 p-4 md:flex">
        <Skeleton className="h-8 w-32" />
        <Skeleton className="h-16 w-full" />
        <div className="mt-4 space-y-2">
          {Array.from({ length: 6 }, (_, index) => (
            <Skeleton key={index} className="h-9 w-full" />
          ))}
        </div>
      </aside>
      <div className="min-w-0 flex-1 space-y-6 overflow-hidden pt-2">
        <div className="space-y-2">
          <Skeleton className="h-9 w-48" />
          <Skeleton className="h-4 w-56" />
        </div>
        <div className="grid gap-4 sm:grid-cols-2">
          <Skeleton className="h-28" />
          <Skeleton className="h-28" />
        </div>
        <Skeleton className="h-64" />
      </div>
    </div>
  );
}
