"use client";

import { useEffect, useRef } from "react";

// Liquid glass de verdade: em vez de só borrar o fundo (o "cinza lavado" do
// backdrop-blur), a borda do vidro funciona como uma lente e entorta o que
// está atrás, com uma leve separação de cores (aberração cromática).
//
// Como funciona: para cada elemento geramos um mapa de deslocamento do
// tamanho exato dele (um retângulo arredondado em que só a faixa da borda
// desloca o fundo) e usamos esse mapa num filtro SVG aplicado via
// backdrop-filter. Só o Chrome (e o Chrome do Android) aceita filtro SVG em
// backdrop-filter; Safari e Firefox ficam com o vidro fosco do CSS.

export type LiquidGlassOptions = {
  /** Raio da borda em px (igual ao border-radius do elemento). */
  radius?: number;
  /** Largura da faixa que refrata, em px. */
  bezel?: number;
  /** Força da refração, em px de deslocamento. */
  depth?: number;
  /** Separação entre os canais de cor na borda, em px. */
  dispersion?: number;
  /** Desfoque leve depois da refração (0 deixa o centro nítido). */
  blur?: number;
  /** Saturação aplicada ao fundo. */
  saturate?: number;
};

const SVG_NS = "http://www.w3.org/2000/svg";
let host: SVGSVGElement | null = null;
let counter = 0;

export function supportsLiquidGlass() {
  if (typeof window === "undefined") return false;
  if (window.matchMedia?.("(prefers-reduced-transparency: reduce)").matches) return false;
  const brands = (navigator as Navigator & { userAgentData?: { brands?: { brand: string }[] } }).userAgentData?.brands;
  return Boolean(brands?.some((item) => /Chromium/i.test(item.brand)));
}

function filterHost() {
  if (host && document.body.contains(host)) return host;
  host = document.createElementNS(SVG_NS, "svg");
  host.setAttribute("aria-hidden", "true");
  host.setAttribute("width", "0");
  host.setAttribute("height", "0");
  host.style.position = "absolute";
  host.style.pointerEvents = "none";
  document.body.appendChild(host);
  return host;
}

// Mapa de deslocamento: R e G guardam para onde puxar o fundo em x e y.
// 128 = parado. Perto da borda, o fundo é puxado de dentro para fora,
// como numa lente convexa; no meio, nada muda e o vidro fica limpo.
function displacementMap(width: number, height: number, radius: number, bezel: number) {
  const scale = Math.min(1, 320 / Math.max(width, height)); // mapa menor basta: o filtro estica
  const w = Math.max(8, Math.round(width * scale));
  const h = Math.max(8, Math.round(height * scale));
  const r = Math.min(radius, width / 2, height / 2) * scale;
  const b = Math.max(1, Math.min(bezel, width / 2, height / 2) * scale);
  const canvas = document.createElement("canvas");
  canvas.width = w;
  canvas.height = h;
  const context = canvas.getContext("2d");
  if (!context) return null;
  const image = context.createImageData(w, h);
  const halfW = w / 2;
  const halfH = h / 2;

  for (let y = 0; y < h; y += 1) {
    for (let x = 0; x < w; x += 1) {
      const px = x + 0.5 - halfW;
      const py = y + 0.5 - halfH;
      const qx = Math.abs(px) - (halfW - r);
      const qy = Math.abs(py) - (halfH - r);
      let nx = 0;
      let ny = 0;
      let inside: number;
      if (qx > 0 && qy > 0) {
        const length = Math.hypot(qx, qy) || 1;
        inside = r - length;
        nx = (qx / length) * Math.sign(px);
        ny = (qy / length) * Math.sign(py);
      } else if (qx > qy) {
        inside = r - qx;
        nx = Math.sign(px);
      } else {
        inside = r - qy;
        ny = Math.sign(py);
      }
      let dx = 0;
      let dy = 0;
      if (inside >= 0 && inside < b) {
        const t = 1 - inside / b;
        const strength = t * t * (3 - 2 * t); // suave no começo, forte na quina
        dx = -nx * strength;
        dy = -ny * strength;
      }
      const index = (y * w + x) * 4;
      image.data[index] = Math.round(128 + dx * 127);
      image.data[index + 1] = Math.round(128 + dy * 127);
      image.data[index + 2] = 128;
      image.data[index + 3] = 255;
    }
  }
  context.putImageData(image, 0, 0);
  return canvas.toDataURL();
}

function buildFilter(id: string, width: number, height: number, map: string, options: Required<LiquidGlassOptions>) {
  const filter = document.createElementNS(SVG_NS, "filter");
  filter.setAttribute("id", id);
  filter.setAttribute("x", "0");
  filter.setAttribute("y", "0");
  filter.setAttribute("width", String(width));
  filter.setAttribute("height", String(height));
  filter.setAttribute("filterUnits", "userSpaceOnUse");
  filter.setAttribute("primitiveUnits", "userSpaceOnUse");
  filter.setAttribute("color-interpolation-filters", "sRGB");

  const image = document.createElementNS(SVG_NS, "feImage");
  image.setAttribute("href", map);
  image.setAttribute("x", "0");
  image.setAttribute("y", "0");
  image.setAttribute("width", String(width));
  image.setAttribute("height", String(height));
  image.setAttribute("preserveAspectRatio", "none");
  image.setAttribute("result", "map");
  filter.appendChild(image);

  // Cada canal de cor é deslocado com força um pouco diferente: é isso que
  // cria o arco-íris fino na borda.
  const channels: [string, number, string][] = [
    ["red", options.depth, "1 0 0 0 0  0 0 0 0 0  0 0 0 0 0  0 0 0 1 0"],
    ["green", options.depth - options.dispersion, "0 0 0 0 0  0 1 0 0 0  0 0 0 0 0  0 0 0 1 0"],
    ["blue", options.depth - options.dispersion * 2, "0 0 0 0 0  0 0 0 0 0  0 0 1 0 0  0 0 0 1 0"],
  ];
  for (const [name, scale, matrix] of channels) {
    const displace = document.createElementNS(SVG_NS, "feDisplacementMap");
    displace.setAttribute("in", "SourceGraphic");
    displace.setAttribute("in2", "map");
    displace.setAttribute("scale", String(scale));
    displace.setAttribute("xChannelSelector", "R");
    displace.setAttribute("yChannelSelector", "G");
    displace.setAttribute("result", `${name}-shift`);
    filter.appendChild(displace);
    const isolate = document.createElementNS(SVG_NS, "feColorMatrix");
    isolate.setAttribute("in", `${name}-shift`);
    isolate.setAttribute("type", "matrix");
    isolate.setAttribute("values", matrix);
    isolate.setAttribute("result", name);
    filter.appendChild(isolate);
  }
  const mixRG = document.createElementNS(SVG_NS, "feBlend");
  mixRG.setAttribute("in", "red");
  mixRG.setAttribute("in2", "green");
  mixRG.setAttribute("mode", "screen");
  mixRG.setAttribute("result", "rg");
  filter.appendChild(mixRG);
  const mixRGB = document.createElementNS(SVG_NS, "feBlend");
  mixRGB.setAttribute("in", "rg");
  mixRGB.setAttribute("in2", "blue");
  mixRGB.setAttribute("mode", "screen");
  mixRGB.setAttribute("result", "glass");
  filter.appendChild(mixRGB);

  if (options.blur > 0) {
    const soften = document.createElementNS(SVG_NS, "feGaussianBlur");
    soften.setAttribute("in", "glass");
    soften.setAttribute("stdDeviation", String(options.blur));
    filter.appendChild(soften);
  }
  return filter;
}

const DEFAULTS: Required<LiquidGlassOptions> = {
  radius: 24,
  bezel: 18,
  depth: 36,
  dispersion: 4,
  blur: 0.4,
  saturate: 1.6,
};

/**
 * Liga o liquid glass num elemento. O elemento deve ter a classe `.liquid`
 * (que cuida do brilho da borda e do fallback fosco).
 */
export function useLiquidGlass<T extends HTMLElement>(options: LiquidGlassOptions = {}, enabled = true) {
  const ref = useRef<T>(null);
  const { radius, bezel, depth, dispersion, blur, saturate } = { ...DEFAULTS, ...options };

  useEffect(() => {
    const element = ref.current;
    if (!element || !enabled || !supportsLiquidGlass()) return;
    const id = `liquid-${(counter += 1)}`;
    const settings = { radius, bezel, depth, dispersion, blur, saturate };
    let filter: SVGFilterElement | null = null;
    let lastSize = "";

    const render = () => {
      const width = Math.round(element.offsetWidth);
      const height = Math.round(element.offsetHeight);
      const size = `${width}x${height}`;
      if (!width || !height || size === lastSize) return;
      lastSize = size;
      const map = displacementMap(width, height, settings.radius, settings.bezel);
      if (!map) return;
      const next = buildFilter(id, width, height, map, settings);
      if (filter) filter.replaceWith(next);
      else filterHost().appendChild(next);
      filter = next;
      const value = `url(#${id}) saturate(${settings.saturate})`;
      element.style.backdropFilter = value;
      element.style.setProperty("-webkit-backdrop-filter", value);
      element.dataset.liquid = "on";
    };

    render();
    const observer = new ResizeObserver(render);
    observer.observe(element);
    return () => {
      observer.disconnect();
      filter?.remove();
      element.style.backdropFilter = "";
      element.style.removeProperty("-webkit-backdrop-filter");
      delete element.dataset.liquid;
    };
  }, [enabled, radius, bezel, depth, dispersion, blur, saturate]);

  return ref;
}
