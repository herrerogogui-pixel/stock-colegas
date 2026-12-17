-- =====================================================================
--  STOCK COLEGAS - Ingresos, peritaje y gastos de preparación
--  Pegá TODO este archivo en Supabase > SQL Editor > New query > Run
--  Se puede correr más de una vez sin romper nada.
-- =====================================================================

-- ---------- LISTA DE TRABAJOS ----------
create table if not exists public.peritaje_tarifas (
  id          uuid primary key default gen_random_uuid(),
  rubro       text not null,
  nombre      text not null,
  unidad      text not null default 'trabajo',   -- paño, cubierta, trabajo...
  precio      numeric not null default 0 check (precio >= 0),   -- la app no lo usa
  orden       int not null default 100,
  created_at  timestamptz not null default now()
);

-- ---------- INGRESOS (un registro por auto que entra) ----------
create table if not exists public.ingresos (
  id          uuid primary key default gen_random_uuid(),
  created_by  uuid references public.profiles(id) on delete set null default auth.uid(),
  car_id      uuid references public.cars(id) on delete set null,   -- si está en el stock
  brand       text not null,
  model       text not null,
  version     text,
  year        int  not null,
  km          int  not null default 0,
  patente     text,
  color       text,
  origen      text not null default 'Permuta' check (origen in ('Permuta','Compra','Consignación')),
  fecha       date not null default current_date,
  estado      text not null default 'Peritaje' check (estado in ('Peritaje','En preparación','Listo','Cerrado')),
  toma        numeric,                              -- a cuánto se tomó (pesos)
  venta       numeric,                              -- a cuánto se piensa vender (pesos)
  items       jsonb not null default '[]'::jsonb,   -- trabajos: cantidad, precio, hecho, costo real
  rubros_ok   jsonb not null default '[]'::jsonb,   -- rubros revisados sin nada para hacer
  notas       text,
  rev         int not null default 1,               -- evita que dos personas se pisen los cambios
  created_at  timestamptz not null default now(),
  updated_at  timestamptz not null default now()
);
create index if not exists ingresos_fecha_idx on public.ingresos (fecha desc);

create or replace function public.ingresos_rev() returns trigger
language plpgsql set search_path = public as $$
begin
  -- si el auto se quitó del stock, no cuenta como un cambio de la planilla
  if new.car_id is null and old.car_id is not null and new.items = old.items and new.rev = old.rev
     and not exists (select 1 from cars where id = old.car_id) then
    return new;
  end if;
  new.rev := old.rev + 1;
  new.updated_at := now();
  return new;
end $$;
drop trigger if exists ingresos_rev on public.ingresos;
create trigger ingresos_rev before update on public.ingresos
  for each row execute function public.ingresos_rev();

-- ---------- PERMISOS: solo el admin (los colegas no ven costos ni gastos) ----------
grant select, insert, update, delete on public.ingresos, public.peritaje_tarifas to authenticated;
alter table public.ingresos         enable row level security;
alter table public.peritaje_tarifas enable row level security;

drop policy if exists "admin ingresos" on public.ingresos;
create policy "admin ingresos" on public.ingresos
  for all to authenticated using (public.is_admin()) with check (public.is_admin());
drop policy if exists "admin tarifas" on public.peritaje_tarifas;
create policy "admin tarifas" on public.peritaje_tarifas
  for all to authenticated using (public.is_admin()) with check (public.is_admin());

-- ---------- TRABAJOS INICIALES (solo si la lista está vacía) ----------
-- Sin precios: se cargan a mano en cada auto, porque cada proveedor cobra distinto.
insert into public.peritaje_tarifas (rubro, nombre, unidad, precio, orden)
select * from (values
  ('Chapa y pintura',          'Paño de chapa',                 'paño',     0::numeric, 10),
  ('Chapa y pintura',          'Sacabollos',                    'bollo',    0, 20),
  ('Chapa y pintura',          'Reparar paragolpes',            'unidad',   0, 30),
  ('Mecánica',                 'Service (aceite y filtros)',    'trabajo',  0, 10),
  ('Mecánica',                 'Distribución',                  'trabajo',  0, 20),
  ('Mecánica',                 'Embrague',                      'trabajo',  0, 30),
  ('Mecánica',                 'Batería',                       'unidad',   0, 40),
  ('Mecánica',                 'Escaneo',                       'trabajo',  0, 50),
  ('Tren delantero y frenos',  'Alineación y balanceo',         'trabajo',  0, 10),
  ('Tren delantero y frenos',  'Pastillas de freno',            'juego',    0, 20),
  ('Tren delantero y frenos',  'Discos de freno',               'juego',    0, 30),
  ('Tren delantero y frenos',  'Amortiguador',                  'unidad',   0, 40),
  ('Cubiertas y llantas',      'Cubierta',                      'cubierta', 0, 10),
  ('Cubiertas y llantas',      'Reparar llanta',                'llanta',   0, 20),
  ('Electricidad y aire',      'Carga de aire acondicionado',   'trabajo',  0, 10),
  ('Electricidad y aire',      'Levantavidrios',                'unidad',   0, 20),
  ('Electricidad y aire',      'Luces / lámparas',              'unidad',   0, 30),
  ('Vidrios y ópticas',        'Parabrisas',                    'unidad',   0, 10),
  ('Vidrios y ópticas',        'Pulir óptica',                  'óptica',   0, 20),
  ('Vidrios y ópticas',        'Cambiar óptica',                'óptica',   0, 30),
  ('Interior',                 'Limpieza de tapizado',          'trabajo',  0, 10),
  ('Interior',                 'Retapizar butaca',              'butaca',   0, 20),
  ('Estética y limpieza',      'Lavado completo',               'trabajo',  0, 10),
  ('Estética y limpieza',      'Pulido y lustrado',             'trabajo',  0, 20),
  ('Papeles y otros',          'Verificación policial',         'trabajo',  0, 10),
  ('Papeles y otros',          'Informe de dominio',            'trabajo',  0, 20),
  ('Papeles y otros',          'Copia de llave',                'llave',    0, 30)
) as t(rubro, nombre, unidad, precio, orden)
where not exists (select 1 from public.peritaje_tarifas);

-- Listo ✔
