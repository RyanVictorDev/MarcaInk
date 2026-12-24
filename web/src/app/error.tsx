"use client";

import { Button } from "@/components/ui/button";

export default function ErrorPage() {
  return (
    <main role="alert" className="flex min-h-dvh flex-col items-center justify-center gap-4 p-6 text-center">
      <h1 className="text-2xl font-semibold">Algo deu errado por aqui</h1>
      <p className="max-w-sm text-sm text-muted">Seus dados salvos não foram perdidos. Recarregue a página para continuar.</p>
      <Button onClick={() => window.location.reload()}>Recarregar</Button>
    </main>
  );
}
