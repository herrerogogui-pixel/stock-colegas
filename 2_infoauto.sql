-- =====================================================
--  INFOAUTO: guía de precios escaneada, con buscador
--  (usa los mismos usuarios y roles de Stock Colegas)
-- =====================================================

create table if not exists public.infoauto_ediciones (
  id          uuid primary key default gen_random_uuid(),
  nombre      text not null,
  fecha       date,
  paginas     int  not null default 0,
  created_at  timestamptz not null default now()
);

create table if not exists public.infoauto_paginas (
  id          uuid primary key default gen_random_uuid(),
  edicion     uuid not null references public.infoauto_ediciones(id) on delete cascade,
  nro         int  not null,
  imagen      text,
  texto       text not null default '',
  texto_norm  text not null default '',
  created_at  timestamptz not null default now(),
  unique (edicion, nro)
);
create index if not exists infoauto_paginas_edicion on public.infoauto_paginas (edicion, nro);

grant select, insert, update, delete on public.infoauto_ediciones, public.infoauto_paginas to authenticated;

alter table public.infoauto_ediciones enable row level security;
alter table public.infoauto_paginas   enable row level security;

drop policy if exists "ver ediciones"    on public.infoauto_ediciones;
drop policy if exists "admin ediciones"  on public.infoauto_ediciones;
drop policy if exists "ver paginas"      on public.infoauto_paginas;
drop policy if exists "admin paginas"    on public.infoauto_paginas;

create policy "ver ediciones"   on public.infoauto_ediciones for select to authenticated using (public.is_member());
create policy "admin ediciones" on public.infoauto_ediciones for all    to authenticated using (public.is_admin()) with check (public.is_admin());
create policy "ver paginas"     on public.infoauto_paginas   for select to authenticated using (public.is_member());
create policy "admin paginas"   on public.infoauto_paginas   for all    to authenticated using (public.is_admin()) with check (public.is_admin());

-- Carpeta PRIVADA para las páginas escaneadas (solo usuarios habilitados)
insert into storage.buckets (id, name, public) values ('infoauto', 'infoauto', false)
on conflict (id) do update set public = false;

drop policy if exists "infoauto ver"    on storage.objects;
drop policy if exists "infoauto subir"  on storage.objects;
drop policy if exists "infoauto editar" on storage.objects;
drop policy if exists "infoauto borrar" on storage.objects;

create policy "infoauto ver"    on storage.objects for select to authenticated using (bucket_id = 'infoauto' and public.is_member());
create policy "infoauto subir"  on storage.objects for insert to authenticated with check (bucket_id = 'infoauto' and public.is_admin());
create policy "infoauto editar" on storage.objects for update to authenticated using (bucket_id = 'infoauto' and public.is_admin());
create policy "infoauto borrar" on storage.objects for delete to authenticated using (bucket_id = 'infoauto' and public.is_admin());
