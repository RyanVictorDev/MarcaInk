import { Button } from "@/components/ui/button";

export default function NotFound() {
  return (
    <main className="flex min-h-dvh flex-col items-center justify-center gap-4 p-6 text-center">
      <h1 className="text-2xl font-semibold">Página não encontrada</h1>
      <p className="max-w-sm text-sm text-muted">Confira se o link está completo. Se veio de um estúdio, peça o link de novo.</p>
      <Button href="/">Ir para o início</Button>
    </main>
  );
}
