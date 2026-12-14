-- =====================================================================
--  STOCK COLEGAS - Bitácora de pedidos a colegas
--  Pegá TODO este archivo en Supabase > SQL Editor > New query > Run
--  Se puede correr más de una vez sin romper nada.
-- =====================================================================

create table if not exists public.pedidos (
  id          uuid primary key default gen_random_uuid(),
  created_by  uuid references public.profiles(id) on delete set null default auth.uid(),
  texto       text not null,
  saludo      boolean not null default true,       -- empieza con "Hola {nombre}!"
  envios      jsonb not null default '[]'::jsonb,  -- a quién se mandó, cuándo y qué respondió
  cerrado     boolean not null default false,
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists pedidos_created_idx on public.pedidos (created_at desc);

grant select, insert, update, delete on public.pedidos to authenticated;
alter table public.pedidos enable row level security;

-- Solo el admin ve y maneja los pedidos (los colegas no ven la bitácora).
drop policy if exists "admin pedidos" on public.pedidos;
create policy "admin pedidos" on public.pedidos
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- Listo ✔
