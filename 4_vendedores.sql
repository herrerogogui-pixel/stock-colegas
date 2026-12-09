-- =====================================================================
--  STOCK COLEGAS - Usuarios "vendedor satélite" (solo lectura)
--  Pegá TODO este archivo en Supabase > SQL Editor > New query > Run
--  Se puede correr más de una vez sin romper nada.
--
--  Un vendedor:
--   - ve todos los autos, precios, fotos y la financiación (lista de precios)
--   - NO puede cargar, editar, reservar, borrar autos ni subir fotos
--   - NO ve qué colega tiene cada auto ni sus datos de contacto
--   - NO ve la guía InfoAuto
-- =====================================================================

-- 1) Permitir el rol 'vendedor'
do $$
declare r record;
begin
  for r in
    select conname from pg_constraint
     where conrelid = 'public.profiles'::regclass and contype = 'c'
       and pg_get_constraintdef(oid) ilike '%role%'
  loop
    execute format('alter table public.profiles drop constraint %I', r.conname);
  end loop;
end $$;
alter table public.profiles
  add constraint profiles_role_check check (role in ('admin','colega','vendedor','pendiente'));

-- 2) ¿Puede VER el stock? (admin, colega o vendedor)
create or replace function public.can_view() returns boolean
language sql security definer stable set search_path = public as $$
  select exists (select 1 from profiles where id = auth.uid() and role in ('admin','colega','vendedor'));
$$;
grant execute on function public.can_view() to authenticated;

-- 3) Ver autos: también los vendedores.
--    Cargar / editar / borrar autos y fotos siguen siendo solo de admin y colegas
--    (esas reglas usan is_admin() / is_member(), que NO incluyen al vendedor).
drop policy if exists "ver autos" on public.cars;
create policy "ver autos" on public.cars
  for select to authenticated using (public.can_view());

-- Los perfiles de los colegas (agencia, teléfono, zona) siguen visibles solo
-- para admin y colegas: el vendedor solo ve su propio perfil.

-- Listo ✔
