import { useEffect, useState } from "react";
import { CountUp } from "@/components/count-up";
import { cn, PAYMENT_LABELS } from "@/lib/utils";

export const METHOD_TONES: Record<string, { bar: string; chip: string }> = {
  pix: { bar: "bg-emerald-400", chip: "border-emerald-400/40 bg-emerald-400/15 text-emerald-300 light:text-emerald-900" },
  cash: { bar: "bg-amber-300", chip: "border-amber-300/50 bg-amber-300/15 text-amber-200 light:text-amber-950" },
  credit: { bar: "bg-sky-400", chip: "border-sky-400/40 bg-sky-400/15 text-sky-300 light:text-sky-950" },
  debit: { bar: "bg-violet-400", chip: "border-violet-400/40 bg-violet-400/15 text-violet-300 light:text-violet-950" },
  other: { bar: "bg-rose-400", chip: "border-rose-400/40 bg-rose-400/15 text-rose-300 light:text-rose-950" },
};

const FALLBACK_TONE = { bar: "bg-stone-400", chip: "border-stone-400/40 bg-stone-400/15 text-stone-300 light:text-stone-900" };

export function methodTone(method: string) {
  return METHOD_TONES[method] ?? FALLBACK_TONE;
}

export function MethodSplit({
  byMethod,
  totalCents,
  active = [],
  onToggle,
}: {
  byMethod: Record<string, number>;
  totalCents: number;
  active?: string[];
  onToggle?: (method: string) => void;
}) {
  const rows = Object.keys(PAYMENT_LABELS)
    .map((method) => ({
      method,
      cents: byMethod[method] || 0,
      tone: methodTone(method),
    }))
    .filter((row) => row.cents > 0);

  const signature = `${totalCents}:${rows.map((row) => `${row.method}:${row.cents}`).join(",")}`;
  const [grown, setGrown] = useState(false);

  useEffect(() => {
    if (window.matchMedia("(prefers-reduced-motion: reduce)").matches) {
      setGrown(true);
      return;
    }
    setGrown(false);
    let second = 0;
    const first = requestAnimationFrame(() => {
      second = requestAnimationFrame(() => setGrown(true));
    });
    return () => {
      cancelAnimationFrame(first);
      cancelAnimationFrame(second);
    };
  }, [signature]);

  if (rows.length === 0 || totalCents <= 0) return null;

  const filtering = active.length > 0;

  return (
    <div className="space-y-3">
      <div className="flex h-2 overflow-hidden rounded-full bg-track" aria-hidden="true">
        {rows.map((row) => (
          <div
            key={row.method}
            className={cn(
              "h-full transition-[width] duration-700 ease-out motion-reduce:transition-none",
              row.tone.bar,
              filtering && !active.includes(row.method) && "opacity-25"
            )}
            style={{ width: grown ? `${(row.cents / totalCents) * 100}%` : "0%" }}
          />
        ))}
      </div>
      <ul className="grid gap-1 sm:grid-cols-2">
        {rows.map((row) => {
          const share = Math.round((row.cents / totalCents) * 100);
          const pressed = active.includes(row.method);
          const body = (
            <>
              <span className="flex min-w-0 items-center gap-2">
                <span className={cn("h-2.5 w-2.5 shrink-0 rounded-full", row.tone.bar)} aria-hidden="true" />
                <span className="truncate">{PAYMENT_LABELS[row.method]}</span>
                <span className="tabular-nums text-muted">{share}%</span>
              </span>
              <span className="shrink-0 font-medium tabular-nums">
                <CountUp cents={row.cents} />
              </span>
            </>
          );
          return (
            <li key={row.method}>
              {onToggle ? (
                <button
                  type="button"
                  aria-pressed={pressed}
                  onClick={() => onToggle(row.method)}
                  className={cn(
                    "flex w-full items-center justify-between gap-3 rounded-lg px-2 py-1.5 text-left text-sm transition hover:bg-hover focus-visible:outline-none focus-visible:ring-2 focus-visible:ring-accent/50",
                    filtering && !pressed && "opacity-45"
                  )}
                >
                  {body}
                </button>
              ) : (
                <div className="flex items-center justify-between gap-3 px-2 py-1.5 text-sm">{body}</div>
              )}
            </li>
          );
        })}
      </ul>
    </div>
  );
}
