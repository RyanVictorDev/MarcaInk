"use client";

import { ReactNode, useEffect, useId, useState } from "react";
import { createPortal } from "react-dom";
import { useLiquidGlass } from "@/lib/liquid-glass";

type ModalProps = {
  open: boolean;
  title: string;
  onClose: () => void;
  children: ReactNode;
};

export function Modal({ open, title, onClose, children }: ModalProps) {
  const titleId = useId();
  const [mounted, setMounted] = useState(false);

  useEffect(() => setMounted(true), []);
  // Só monta o filtro quando a folha está na tela (ela não existe fechada).
  const sheetRef = useLiquidGlass<HTMLDivElement>({ radius: 28, bezel: 22, depth: 34, dispersion: 5, blur: 0.6 }, open && mounted);

  useEffect(() => {
    if (!open) return;
    const onKey = (event: KeyboardEvent) => {
      if (event.key === "Escape") onClose();
    };
    const previousBody = document.body.style.overflow;
    document.body.style.overflow = "hidden";
    const mains = Array.from(document.querySelectorAll("main"));
    const previousMains = mains.map((node) => node.style.overflow);
    mains.forEach((node) => {
      node.style.overflow = "hidden";
    });
    window.addEventListener("keydown", onKey);
    return () => {
      document.body.style.overflow = previousBody;
      mains.forEach((node, index) => {
        node.style.overflow = previousMains[index];
      });
      window.removeEventListener("keydown", onKey);
    };
  }, [open, onClose]);

  if (!open || !mounted) return null;

  return createPortal(
    <div className="fixed inset-0 z-[85] flex items-end justify-center sm:items-center sm:p-4">
      <div className="absolute inset-0 bg-black/40 backdrop-blur-[2px] light:bg-[rgb(28_20_16/0.22)]" onClick={onClose} />
      <div
        role="dialog"
        aria-modal="true"
        aria-labelledby={titleId}
        ref={sheetRef}
        className="glass-in liquid liquid-strong relative z-10 mx-2 mb-[max(0.5rem,env(safe-area-inset-bottom))] max-h-[min(90dvh,100%)] w-full overflow-y-auto overscroll-contain rounded-[28px] p-5 sm:m-0 sm:max-h-[90vh] sm:max-w-lg sm:p-6"
      >
        <div className="mb-4 flex items-start justify-between gap-4 sm:mb-5">
          <h2 id={titleId} className="text-lg font-semibold">
            {title}
          </h2>
          <button
            type="button"
            aria-label="Fechar"
            className="-mr-2 -mt-1 flex h-11 w-11 shrink-0 items-center justify-center rounded-xl text-2xl leading-none text-muted transition hover:bg-hover hover:text-foreground active:scale-95"
            onClick={onClose}
          >
            ×
          </button>
        </div>
        {children}
      </div>
    </div>,
    document.body
  );
}
