-- Ejecutar UNA SOLA VEZ en Supabase: SQL Editor > New query > pegar todo > Run.
-- Habilita el formulario público de "Uso de carros" (uso-de-carros.html): los conductores registran
-- salida y entrada SIN iniciar sesión, usando un código de acceso, y todo queda en el historial.
-- Requiere haber ejecutado antes setup-uso-y-permisos.sql.
-- La página pública NO puede leer ni borrar nada: solo llama a dos funciones que validan cada dato.

create table if not exists public.uso_config (id text primary key, d jsonb not null default '{}');
alter table public.uso_config enable row level security;
revoke all on public.uso_config from anon;
grant select, insert, update, delete on public.uso_config to authenticated;
drop policy if exists admin_todo on public.uso_config;
create policy admin_todo on public.uso_config for all to authenticated
  using (public.rol_actual() = 'admin') with check (public.rol_actual() = 'admin');

-- Código de acceso inicial (el administrador puede cambiarlo en Configuración)
insert into public.uso_config (id, d)
values ('formulario', jsonb_build_object('activo', true, 'codigo', substr(md5(random()::text || clock_timestamp()::text), 1, 8)))
on conflict (id) do nothing;

-- Verifica el código (si falla, espera 1 segundo para frenar intentos masivos)
create or replace function public.uso_codigo_ok(c text) returns boolean
language plpgsql security definer set search_path = public as $$
declare cfg jsonb;
begin
  select d into cfg from public.uso_config where id = 'formulario';
  if cfg is null or coalesce((cfg ->> 'activo')::boolean, false) is not true
     or btrim(coalesce(c, '')) = '' or lower(btrim(c)) <> lower(coalesce(cfg ->> 'codigo', '')) then
    perform pg_sleep(1);
    return false;
  end if;
  return true;
end $$;
revoke all on function public.uso_codigo_ok(text) from public, anon, authenticated;

-- Vehículos que salieron y aún no tienen entrada
create or replace function public.uso_pendientes(codigo text) returns jsonb
language plpgsql security definer set search_path = public as $$
begin
  if not public.uso_codigo_ok(codigo) then
    raise exception 'Código incorrecto o formulario desactivado.' using errcode = '28000';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object('id', t.id, 'placa', t.d ->> 'placa', 'conductor', t.d ->> 'conductor',
             'fecha', t.d ->> 'fecha', 'hsalida', t.d ->> 'hsalida', 'kmsal', t.d ->> 'kmsal', 'combustible', t.d ->> 'combustible')
           order by t.d ->> 'fecha' desc, t.d ->> 'hsalida' desc)
    from (select * from public.uso
          where coalesce(d ->> 'hsalida', '') <> '' and coalesce(d ->> 'hregreso', '') = ''
          order by d ->> 'fecha' desc limit 60) t), '[]'::jsonb);
end $$;

-- Registra una salida o una entrada, validando cada campo
create or replace function public.uso_registrar(codigo text, accion text, datos jsonb) returns jsonb
language plpgsql security definer set search_path = public as $$
declare
  hoy date := (now() at time zone 'America/Costa_Rica')::date;
  rid text; rec public.uso%rowtype;
  f text; h text; cond text; ced text; pl text; km text; comb text; ob text; fi text;
  png text := '^data:image/png;base64,[A-Za-z0-9+/=]+$';
  combs text[] := array['', 'Lleno', '3/4', '1/2', '1/4', 'Reserva'];
begin
  if not public.uso_codigo_ok(codigo) then
    raise exception 'Código incorrecto o formulario desactivado.' using errcode = '28000';
  end if;
  if jsonb_typeof(datos) is distinct from 'object' then raise exception 'Datos no válidos.'; end if;

  if accion = 'salida' then
    f := coalesce(datos ->> 'fecha', ''); h := coalesce(datos ->> 'hsalida', '');
    cond := left(btrim(coalesce(datos ->> 'conductor', '')), 80);
    ced := left(btrim(coalesce(datos ->> 'cedula', '')), 30);
    pl := btrim(coalesce(datos ->> 'placa', ''));
    km := btrim(coalesce(datos ->> 'kmsal', ''));
    comb := coalesce(datos ->> 'combustible', '');
    ob := left(coalesce(datos ->> 'obs', ''), 500);
    fi := coalesce(datos ->> 'firma', '');
    if f !~ '^\d{4}-\d\d-\d\d$' then raise exception 'Fecha de salida no válida.'; end if;
    begin perform f::date; exception when others then raise exception 'Fecha de salida no válida.'; end;
    if abs(f::date - hoy) > 3 then raise exception 'La fecha de salida debe ser de hoy (o de los últimos días).'; end if;
    if h !~ '^([01]\d|2[0-3]):[0-5]\d$' then raise exception 'Hora de salida no válida.'; end if;
    if cond = '' then raise exception 'Escriba el nombre del conductor.'; end if;
    if pl = '' or length(pl) > 20 then raise exception 'Elija la placa.'; end if;
    if km <> '' and km !~ '^\d{1,7}(\.\d{1,2})?$' then raise exception 'Kilometraje no válido.'; end if;
    if not (comb = any (combs)) then raise exception 'Combustible no válido.'; end if;
    if fi <> '' and (fi !~ png or length(fi) > 150000) then raise exception 'Firma no válida.'; end if;
    rid := 'f' || substr(md5(random()::text || clock_timestamp()::text), 1, 11);
    insert into public.uso (id, d) values (rid, jsonb_build_object(
      'fecha', f, 'hsalida', h, 'conductor', cond, 'cedula', ced, 'placa', pl, 'kmsal', km,
      'combustible', comb, 'obs', ob, 'firma', fi, 'origen', 'formulario'));
    return jsonb_build_object('ok', true);

  elsif accion = 'entrada' then
    rid := coalesce(datos ->> 'id', '');
    select * into rec from public.uso where id = rid for update;
    if not found or coalesce(rec.d ->> 'hsalida', '') = '' or coalesce(rec.d ->> 'hregreso', '') <> '' then
      raise exception 'Ese vehículo ya no está pendiente de entrada. Actualice la lista.';
    end if;
    f := coalesce(datos ->> 'fregreso', ''); h := coalesce(datos ->> 'hregreso', '');
    km := btrim(coalesce(datos ->> 'kmreg', ''));
    comb := coalesce(datos ->> 'combustibler', '');
    ob := left(coalesce(datos ->> 'obsr', ''), 500);
    fi := coalesce(datos ->> 'firmar', '');
    if f !~ '^\d{4}-\d\d-\d\d$' then raise exception 'Fecha de entrada no válida.'; end if;
    begin perform f::date; exception when others then raise exception 'Fecha de entrada no válida.'; end;
    if abs(f::date - hoy) > 3 then raise exception 'La fecha de entrada debe ser de hoy (o de los últimos días).'; end if;
    if h !~ '^([01]\d|2[0-3]):[0-5]\d$' then raise exception 'Hora de entrada no válida.'; end if;
    if f < coalesce(rec.d ->> 'fecha', '') then raise exception 'La fecha de entrada no puede ser anterior a la de salida.'; end if;
    if f = coalesce(rec.d ->> 'fecha', '') and h < coalesce(rec.d ->> 'hsalida', '') then
      raise exception 'La hora de entrada no puede ser anterior a la de salida.'; end if;
    if km <> '' and km !~ '^\d{1,7}(\.\d{1,2})?$' then raise exception 'Kilometraje no válido.'; end if;
    if km <> '' and coalesce(rec.d ->> 'kmsal', '') ~ '^\d{1,7}(\.\d{1,2})?$' and km::numeric < (rec.d ->> 'kmsal')::numeric then
      raise exception 'El kilometraje de entrada no puede ser menor que el de salida (%).', rec.d ->> 'kmsal'; end if;
    if not (comb = any (combs)) then raise exception 'Combustible no válido.'; end if;
    if fi <> '' and (fi !~ png or length(fi) > 150000) then raise exception 'Firma no válida.'; end if;
    update public.uso set d = d || jsonb_build_object('fregreso', f, 'hregreso', h, 'kmreg', km,
      'combustibler', comb, 'obsr', ob, 'firmar', fi, 'origenr', 'formulario') where id = rid;
    return jsonb_build_object('ok', true);
  end if;
  raise exception 'Acción no válida.';
end $$;

revoke all on function public.uso_pendientes(text), public.uso_registrar(text, text, jsonb) from public;
grant execute on function public.uso_pendientes(text), public.uso_registrar(text, text, jsonb) to anon, authenticated;
