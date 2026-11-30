-- =====================================================
--  INFOAUTO: tabla de precios leída con IA
-- =====================================================
alter table public.infoauto_paginas add column if not exists leida boolean not null default false;

create table if not exists public.infoauto_precios (
  id          uuid primary key default gen_random_uuid(),
  edicion     uuid not null references public.infoauto_ediciones(id) on delete cascade,
  pagina      int  not null,
  marca       text,
  modelo      text not null,
  precios     jsonb not null default '{}'::jsonb,
  busqueda    text not null default '',
  created_at  timestamptz not null default now()
);
create index if not exists infoauto_precios_ed_pag on public.infoauto_precios (edicion, pagina);

grant select, insert, update, delete on public.infoauto_precios to authenticated;
alter table public.infoauto_precios enable row level security;

drop policy if exists "ver precios"   on public.infoauto_precios;
drop policy if exists "admin precios" on public.infoauto_precios;
create policy "ver precios"   on public.infoauto_precios for select to authenticated using (public.is_member());
create policy "admin precios" on public.infoauto_precios for all    to authenticated using (public.is_admin()) with check (public.is_admin());
