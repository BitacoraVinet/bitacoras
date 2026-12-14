-- Ejecutar una sola vez en Supabase: SQL Editor > New query > pegar > Run.
-- Administrador: crodriguez@vinet.co.cr

create table if not exists public.planta  (id text primary key, d jsonb not null default '{}');
create table if not exists public.carros  (id text primary key, d jsonb not null default '{}');
create table if not exists public.dekra   (id text primary key, d jsonb not null default '{}');
create table if not exists public.accesos (id text primary key, d jsonb not null default '{}'); -- id = correo en minúsculas

alter table public.planta  enable row level security;
alter table public.carros  enable row level security;
alter table public.dekra   enable row level security;
alter table public.accesos enable row level security;

-- Rol de quien está conectado: 'admin', 'editor', 'lector' o null (sin acceso)
create or replace function public.rol_actual() returns text
language sql stable security definer set search_path = public as $$
  select case
    when lower(coalesce(auth.jwt() ->> 'email','')) = 'crodriguez@vinet.co.cr' then 'admin'
    else (select a.d ->> 'rol' from public.accesos a
          where a.id = lower(coalesce(auth.jwt() ->> 'email','')))
  end
$$;

-- Registros: leen admin, editor y lector; escriben admin y editor
do $$
declare t text;
begin
  foreach t in array array['planta','carros','dekra'] loop
    execute format('drop policy if exists leer on public.%I', t);
    execute format('drop policy if exists escribir on public.%I', t);
    execute format('create policy leer on public.%I for select to authenticated using (public.rol_actual() is not null)', t);
    execute format('create policy escribir on public.%I for all to authenticated using (public.rol_actual() in (''admin'',''editor'')) with check (public.rol_actual() in (''admin'',''editor''))', t);
  end loop;
end $$;

-- Accesos: el administrador ve y cambia todo; cada persona solo ve su propia fila
drop policy if exists leer on public.accesos;
drop policy if exists escribir on public.accesos;
create policy leer on public.accesos for select to authenticated
  using (public.rol_actual() = 'admin' or id = lower(coalesce(auth.jwt() ->> 'email','')));
create policy escribir on public.accesos for all to authenticated
  using (public.rol_actual() = 'admin') with check (public.rol_actual() = 'admin');

-- Actualización en vivo
alter publication supabase_realtime add table public.planta, public.carros, public.dekra, public.accesos;
