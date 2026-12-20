export const TATTOO_PLACEMENTS = [
  { value: "braco", label: "Braço" },
  { value: "antebraco", label: "Antebraço" },
  { value: "mao", label: "Mão" },
  { value: "perna", label: "Perna" },
  { value: "panturrilha", label: "Panturrilha" },
  { value: "costas", label: "Costas" },
  { value: "peito", label: "Peito" },
  { value: "costela", label: "Costela" },
  { value: "pescoco", label: "Pescoço" },
  { value: "outro", label: "Outro" },
] as const;

export const TATTOO_SIZES = [
  { value: "pequena", label: "Pequena", hint: "até 10 cm" },
  { value: "media", label: "Média", hint: "10 a 20 cm" },
  { value: "grande", label: "Grande", hint: "mais de 20 cm" },
  { value: "fechamento", label: "Fechamento", hint: "braço, perna ou costas" },
] as const;

export function placementLabel(value?: string | null) {
  return TATTOO_PLACEMENTS.find((item) => item.value === value)?.label ?? null;
}

export function sizeLabel(value?: string | null) {
  const size = TATTOO_SIZES.find((item) => item.value === value);
  return size ? `${size.label} (${size.hint})` : null;
}
