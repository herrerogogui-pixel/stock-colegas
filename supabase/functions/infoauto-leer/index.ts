// Lee una página escaneada de la guía de precios con Claude y devuelve las filas en JSON.
// Solo la puede usar el administrador de Stock Colegas. La API key queda guardada en
// Supabase (Edge Functions → Secrets → ANTHROPIC_API_KEY), nunca en la app.
//
// Para que sea rápido:
//  - La IA responde en un formato de texto compacto (una línea por fila, separada con "|"),
//    que es varias veces más corto que JSON. Acá se convierte al JSON de siempre.
//  - Se puede pedir solo una parte de la página ("impares" = columnas 1, 3, 5…; "pares" = 2, 4…),
//    así la app manda las dos partes a la vez y cada llamada tarda la mitad.
//  - Si la IA tarda más de LIMITE_MS se corta y se avisa (Supabase corta a los 150 s).
import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

const LIMITE_MS = 140_000;

const PARTES: Record<string, string> = {
  impares: `\nIMPORTANTE: transcribí SOLO las tablas que están en las columnas IMPARES de la página (columna 1, 3, 5…, contando desde la izquierda). Salteá las columnas pares. Si la página tiene una sola columna, transcribila.`,
  pares: `\nIMPORTANTE: transcribí SOLO las tablas que están en las columnas PARES de la página (columna 2, 4…, contando desde la izquierda). Salteá las columnas impares. Si la página tiene una sola columna, no escribas nada.`,
};

const PROMPT = `Esta imagen es una página escaneada de una guía de precios de autos/motos usados de Argentina (tipo InfoAuto).
La página tiene una o varias tablas, a veces en varias columnas una al lado de la otra. Cada tabla empieza con la MARCA (texto blanco sobre fondo negro) y tiene columnas de precio: "0KM" y años abreviados ('24, '23, '22...).

Transcribí las filas de las tablas, en orden: primero la columna de más a la izquierda de arriba hacia abajo, después la siguiente columna, etc.

Respondé SOLO con este formato de texto (sin JSON, sin markdown, sin explicaciones):
- Al empezar cada tabla, una línea que empieza con # : número de columna de la página, marca y los encabezados de las columnas de precio tal como están en la tabla, separados con |
- Después, una línea por fila: el modelo y los precios en el mismo orden que los encabezados, separados con |. Si una celda está vacía o no se lee con seguridad, dejala vacía (dos | seguidos). No hace falta poner los | del final si las últimas celdas están vacías.

Ejemplo:
#1|BMW|0KM|2024|2023|2022
F 850 GS|31944|27314||25155
G 310 R||9850|9100
#2|?|2024|2023
CB 500 X|12000|11500

Reglas:
- Número de columna: 1 = la columna de más a la izquierda de la página.
- Marca: la de la tabla. Si la tabla viene de la página anterior y no se ve su marca, poné ?.
- Encabezados: 0KM para cero kilómetro; los años en 4 dígitos ('24 = 2024, '98 = 1998).
- Modelo: el texto de la fila tal como figura (modelo y versión), en mayúsculas.
- Precios: el número entero tal como está impreso, sin puntos. No inventes valores.
- Ignorá publicidades, títulos y números de página.`;

function anio(h: string): string | null {
  const t = h.trim().toLowerCase().replace(/['’`´\s]/g, '');
  if (/^0?km$|^0km/.test(t)) return '0km';
  if (/^\d{4}$/.test(t)) return t;
  if (/^\d{2}$/.test(t)) { const n = +t; return String(n <= (new Date().getFullYear() % 100) + 1 ? 2000 + n : 1900 + n); }
  return null;
}

type Fila = { col: number; marca: string | null; modelo: string; precios: Record<string, number> };
export function parsear(texto: string, truncada = false): Fila[] {
  const lineas = texto.split(/\r?\n/);
  if (truncada) lineas.pop(); // la última línea puede haber quedado por la mitad
  const filas: Fila[] = [];
  let tabla: { col: number; marca: string | null; anios: (string | null)[] } | null = null;
  for (const raw of lineas) {
    const l = raw.trim();
    if (!l || l.startsWith('```')) continue;
    if (l.startsWith('#')) {
      const p = l.slice(1).split('|').map((s) => s.trim());
      const m = p[1] || '';
      tabla = { col: parseInt(p[0], 10) || 1, marca: !m || /^[?\-–]$|^null$/i.test(m) ? null : m, anios: p.slice(2).map(anio) };
      continue;
    }
    if (!tabla) continue;
    const p = l.split('|');
    const modelo = p[0].trim();
    if (!modelo) continue;
    const precios: Record<string, number> = {};
    p.slice(1).forEach((v, i) => {
      const k = tabla!.anios[i]; const n = parseInt(v.replace(/\D/g, ''), 10);
      if (k && n) precios[k] = n;
    });
    filas.push({ col: tabla.col, marca: tabla.marca, modelo: modelo.toUpperCase(), precios });
  }
  return filas;
}

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: cors });
  try {
    const sb = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_ANON_KEY')!, {
      global: { headers: { Authorization: req.headers.get('Authorization') ?? '' } },
    });
    const { data: isAdmin, error: e1 } = await sb.rpc('is_admin');
    if (e1 || !isAdmin) return json({ error: 'Solo el administrador puede leer la guía.' }, 403);

    const key = Deno.env.get('ANTHROPIC_API_KEY');
    if (!key) return json({ error: 'Falta la clave ANTHROPIC_API_KEY en Supabase (Edge Functions → Secrets).' }, 500);

    const { image, media_type, parte } = await req.json();
    if (!image) return json({ error: 'Falta la imagen.' }, 400);
    const extra = PARTES[parte as string] || '';

    const ctrl = new AbortController();
    const timer = setTimeout(() => ctrl.abort(), LIMITE_MS);
    let r: Response;
    try {
      r = await fetch('https://api.anthropic.com/v1/messages', {
        method: 'POST',
        signal: ctrl.signal,
        headers: { 'x-api-key': key, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
        body: JSON.stringify({
          model: Deno.env.get('INFOAUTO_MODEL') || 'claude-sonnet-5-5',
          max_tokens: 16000,
          messages: [{
            role: 'user',
            content: [
              { type: 'image', source: { type: 'base64', media_type: media_type || 'image/jpeg', data: image } },
              { type: 'text', text: PROMPT + extra },
            ],
          }],
        }),
      });
    } catch (e) {
      if ((e as Error).name === 'AbortError') return json({ error: 'La IA tardó demasiado con esta página.', timeout: true, parte: parte || null }, 504);
      throw e;
    } finally { clearTimeout(timer); }

    const j = await r.json();
    if (!r.ok) {
      const status = r.status === 429 || r.status === 529 ? 429 : 502;
      return json({ error: j?.error?.message || `Error ${r.status} de la API`, ocupado: status === 429 }, status);
    }

    const truncada = j.stop_reason === 'max_tokens';
    const text = (j.content || []).map((c: { text?: string }) => c.text || '').join('');
    const filas = parsear(text, truncada);
    return json({ filas, usage: j.usage, truncada, parte: parte || null, formato: 2 });
  } catch (e) {
    return json({ error: String((e as Error).message || e) }, 500);
  }
});
