// Lee una página escaneada de la guía de precios con Claude y devuelve las filas en JSON.
// Solo la puede usar el administrador de Stock Colegas. La API key queda guardada en
// Supabase (Edge Functions → Secrets → ANTHROPIC_API_KEY), nunca en la app.
import { createClient } from 'npm:@supabase/supabase-js@2';

const cors = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};
const json = (b: unknown, status = 200) =>
  new Response(JSON.stringify(b), { status, headers: { ...cors, 'Content-Type': 'application/json' } });

const PROMPT = `Esta imagen es una página escaneada de una guía de precios de autos/motos usados de Argentina (tipo InfoAuto).
La página tiene una o varias tablas, a veces varias una al lado de la otra. Cada tabla empieza con la MARCA (texto blanco sobre fondo negro) y tiene columnas de precio: "0KM" y años abreviados ('24, '23, '22...).

Transcribí TODAS las filas de TODAS las tablas, en orden: primero la tabla de más a la izquierda de arriba hacia abajo, después la siguiente columna, etc.

Respondé SOLO con JSON, sin texto antes ni después, con este formato:
{"filas":[{"col":1,"marca":"BMW","modelo":"F 850 GS","precios":{"0km":31944,"2024":27314,"2022":25155}}]}

Reglas:
- "col": número de columna de la página donde está la tabla (1 = la de más a la izquierda).
- "marca": la marca de la tabla. Si la tabla viene de la página anterior y no se ve su marca, poné null.
- "modelo": el texto de la fila tal como figura (modelo y versión), en mayúsculas.
- "precios": solo las celdas que tienen número. Clave "0km" para 0KM, y el año en 4 dígitos para los años ('24 = 2024, '98 = 1998). Valor: el número entero tal como está impreso, sin puntos.
- Si una celda no se lee con seguridad, no la pongas. No inventes valores.
- Ignorá publicidades, títulos y números de página.`;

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

    const { image, media_type } = await req.json();
    if (!image) return json({ error: 'Falta la imagen.' }, 400);

    const r = await fetch('https://api.anthropic.com/v1/messages', {
      method: 'POST',
      headers: { 'x-api-key': key, 'anthropic-version': '2023-06-01', 'content-type': 'application/json' },
      body: JSON.stringify({
        model: Deno.env.get('INFOAUTO_MODEL') || 'claude-sonnet-5-5',
        max_tokens: 16000,
        messages: [{
          role: 'user',
          content: [
            { type: 'image', source: { type: 'base64', media_type: media_type || 'image/jpeg', data: image } },
            { type: 'text', text: PROMPT },
          ],
        }],
      }),
    });
    const j = await r.json();
    if (!r.ok) return json({ error: j?.error?.message || `Error ${r.status} de la API` }, 502);

    const text = (j.content || []).map((c: { text?: string }) => c.text || '').join('');
    const m = text.match(/\{[\s\S]*\}/);
    let data: { filas?: unknown[] } = { filas: [] };
    try { data = m ? JSON.parse(m[0]) : { filas: [] }; } catch { return json({ error: 'La respuesta no vino en el formato esperado. Probá de nuevo.' }, 502); }
    return json({ filas: data.filas || [], usage: j.usage, truncada: j.stop_reason === 'max_tokens' });
  } catch (e) {
    return json({ error: String((e as Error).message || e) }, 500);
  }
});
