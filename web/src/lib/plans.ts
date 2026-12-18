export type PlanId = "solo" | "studio" | "pro";

export const PLANS: { id: PlanId; name: string; price: string; artists: string; highlight: boolean }[] = [
  { id: "solo", name: "Solo", price: "R$ 69", artists: "1 tatuador", highlight: false },
  { id: "studio", name: "Studio", price: "R$ 129", artists: "Até 5 tatuadores", highlight: true },
  { id: "pro", name: "Pro", price: "R$ 199", artists: "Equipe ilimitada", highlight: false },
];

export function planName(id: string) {
  return PLANS.find((plan) => plan.id === id)?.name ?? id;
}
