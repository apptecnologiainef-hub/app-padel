-- Paso 3: nivel automático (tipo Elo), divisiones con ascensos y descensos, clasificaciones
-- Ya aplicado en el proyecto Supabase app-padel. Ejecutar después de 02_auth_y_permisos.sql.

alter table public.perfil_deportivo add constraint perfil_usuario_deporte_unico unique (id_usuario, deporte);
alter table public.liga add constraint liga_nombre_unico unique (nombre);
alter table public.perfil_deportivo alter column nivel type numeric(4,2);
alter table public.perfil_deportivo alter column nivel set default 2.00;
alter table public.perfil_deportivo alter column nivel set not null;

-- Tipo de partido (reserva.tipo): 'Abierto' | 'División' | 'Liga: <nombre de la liga>'

-- Quién gana un resultado ("6-4 3-6 6-2", juegos del lado A primero)
create or replace function public.ganador_lado(res text) returns char
language plpgsql immutable set search_path = '' as $$
declare m text[]; a int := 0; b int := 0;
begin
  if res is null then return null; end if;
  for m in select regexp_matches(res, '(\d+)\s*-\s*(\d+)', 'g') loop
    if m[1]::int > m[2]::int then a := a + 1; elsif m[2]::int > m[1]::int then b := b + 1; end if;
  end loop;
  return case when a > b then 'A' when b > a then 'B' end;
end $$;

create or replace function public.dif_juegos(res text, lado char) returns int
language sql immutable set search_path = '' as $$
  select coalesce(sum((m[1]::int - m[2]::int) * case when lado = 'A' then 1 else -1 end), 0)::int
  from regexp_matches(coalesce(res, ''), '(\d+)\s*-\s*(\d+)', 'g') as m
$$;

-- Periodos de 2 meses: ene-feb, mar-abr, may-jun, jul-ago, sep-oct, nov-dic
create or replace function public.periodo_inicio(d date) returns date
language sql immutable set search_path = '' as $$
  select make_date(extract(year from d)::int, extract(month from d)::int - ((extract(month from d)::int - 1) % 2), 1)
$$;
create or replace function public.periodo_fin(d date) returns date
language sql immutable set search_path = '' as $$
  select (public.periodo_inicio(d) + interval '2 months' - interval '1 day')::date
$$;

-- NIVEL: al apuntar el resultado de un partido completo, cada jugador gana o pierde nivel.
--   esperado = 1 / (1 + 10^((nivel rival - nivel propio) / 1.5))   (en pádel, media de la pareja)
--   nuevo nivel = nivel + K * (resultado - esperado),  K = 0.25 los 10 primeros partidos, luego 0.12
--   límites 0 y 7. Un resultado apuntado ya no se puede cambiar.
create or replace function public.aplicar_resultado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare dep text; g char; na numeric; nb numeric; jug record; k numeric; e numeric; pj int; n int;
begin
  if old.resultado is not null then
    if new.resultado is distinct from old.resultado then
      raise exception 'El resultado de este partido ya está apuntado y no se puede cambiar';
    end if;
    return new;
  end if;
  if new.resultado is null then return new; end if;
  g := public.ganador_lado(new.resultado);
  if g is null then raise exception 'El resultado no tiene un ganador claro'; end if;
  select deporte into dep from public.pista where id_pista = new.id_pista;
  select count(*) into n from public.juega where id_partido = new.id_partido;
  if n <> (case dep when 'padel' then 4 else 2 end) then
    raise exception 'Solo se puede apuntar el resultado cuando el partido está completo';
  end if;
  insert into public.perfil_deportivo (id_usuario, deporte)
  select j.id_usuario, dep from public.juega j where j.id_partido = new.id_partido
  on conflict (id_usuario, deporte) do nothing;
  select avg(p.nivel) into na from public.juega j join public.perfil_deportivo p on p.id_usuario = j.id_usuario and p.deporte = dep
   where j.id_partido = new.id_partido and j.lado = 'A';
  select avg(p.nivel) into nb from public.juega j join public.perfil_deportivo p on p.id_usuario = j.id_usuario and p.deporte = dep
   where j.id_partido = new.id_partido and j.lado = 'B';
  for jug in select j.id_usuario, j.lado, p.id_perfil, p.nivel
             from public.juega j join public.perfil_deportivo p on p.id_usuario = j.id_usuario and p.deporte = dep
             where j.id_partido = new.id_partido loop
    select count(*) into pj from public.juega j2
      join public.reserva r2 on r2.id_partido = j2.id_partido
      join public.pista p2 on p2.id_pista = r2.id_pista
     where j2.id_usuario = jug.id_usuario and r2.resultado is not null and p2.deporte = dep and r2.id_partido <> new.id_partido;
    k := case when pj < 10 then 0.25 else 0.12 end;
    e := case when jug.lado = 'A' then 1 / (1 + power(10, (nb - na) / 1.5)) else 1 / (1 + power(10, (na - nb) / 1.5)) end;
    update public.perfil_deportivo
       set nivel = least(7, greatest(0, round(jug.nivel + k * ((case when jug.lado = g then 1 else 0 end) - e), 2)))
     where id_perfil = jug.id_perfil;
  end loop;
  return new;
end $$;
create trigger reserva_aplicar_resultado before update of resultado on public.reserva
  for each row execute function public.aplicar_resultado();

-- ALTA: perfiles de pádel y tenis con nivel 2.00 y entrada en la división más baja de cada deporte
create or replace function public.alta_usuario() returns trigger
language plpgsql security definer set search_path = '' as $$
begin
  insert into public.perfil_deportivo (id_usuario, deporte) values (new.id_usuario, 'padel'), (new.id_usuario, 'tenis')
  on conflict (id_usuario, deporte) do nothing;
  insert into public.compite (id_usuario, id_division, fecha_inicio, fecha_fin)
  select new.id_usuario, d.id_division, public.periodo_inicio(current_date), public.periodo_fin(current_date)
  from public.division d
  where d.orden = (select max(d2.orden) from public.division d2 where d2.deporte = d.deporte)
  on conflict do nothing;
  return new;
end $$;
create trigger usuario_alta after insert on public.usuario
  for each row execute function public.alta_usuario();

-- CLASIFICACIÓN DE DIVISIÓN: partidos tipo 'División' del periodo en los que todos los jugadores son de la división.
-- Orden: victorias, diferencia de juegos, partidos jugados, nivel.
create or replace function public.clasificacion_division(p_division bigint, p_inicio date)
returns table (id_usuario bigint, nombre text, nivel numeric, pj int, pg int, pp int, dif int, puntos int, posicion int)
language sql stable set search_path = '' as $$
  with d as (select * from public.division where id_division = p_division),
  mi as (select c.id_usuario from public.compite c where c.id_division = p_division and c.fecha_inicio = p_inicio),
  pv as (select coalesce((select t.puntos_victoria from public.temporada_division td join public.temporada t on t.id_temporada = td.id_temporada
          where td.id_division = p_division and p_inicio between t.fecha_inicio and t.fecha_fin limit 1), 3) as v),
  par as (
    select r.id_partido, r.resultado from public.reserva r join public.pista p on p.id_pista = r.id_pista cross join d
    where r.tipo = 'División' and r.resultado is not null and p.deporte = d.deporte
      and r.fecha between p_inicio and public.periodo_fin(p_inicio)
      and not exists (select 1 from public.juega j where j.id_partido = r.id_partido
                      and j.id_usuario not in (select mi.id_usuario from mi))),
  est as (
    select j.id_usuario, count(*)::int as pj,
           (count(*) filter (where j.lado = public.ganador_lado(par.resultado)))::int as pg,
           sum(public.dif_juegos(par.resultado, j.lado))::int as dif
    from par join public.juega j on j.id_partido = par.id_partido group by j.id_usuario)
  select mi.id_usuario, u.nombre || ' ' || u.apellidos, pf.nivel,
         coalesce(e.pj, 0), coalesce(e.pg, 0), coalesce(e.pj - e.pg, 0), coalesce(e.dif, 0),
         coalesce(e.pg, 0) * (select v from pv),
         (row_number() over (order by coalesce(e.pg, 0) desc, coalesce(e.dif, 0) desc, coalesce(e.pj, 0) desc, pf.nivel desc nulls last, mi.id_usuario))::int
  from mi join public.usuario u on u.id_usuario = mi.id_usuario cross join d
  left join public.perfil_deportivo pf on pf.id_usuario = mi.id_usuario and pf.deporte = d.deporte
  left join est e on e.id_usuario = mi.id_usuario
  order by 9
$$;

-- CLASIFICACIÓN DE LIGA: partidos tipo 'Liga: <nombre>' de su temporada en los que todos los jugadores están inscritos.
create or replace function public.clasificacion_liga(p_liga bigint)
returns table (id_usuario bigint, nombre text, pj int, pg int, pp int, dif int, puntos int, posicion int)
language sql stable set search_path = '' as $$
  with l as (select * from public.liga where id_liga = p_liga),
  t as (select tm.* from public.liga_temporada lt join public.temporada tm on tm.id_temporada = lt.id_temporada where lt.id_liga = p_liga
        order by tm.fecha_inicio desc limit 1),
  mi as (select pa.id_usuario from public.participa pa where pa.id_liga = p_liga),
  par as (
    select r.id_partido, r.resultado from public.reserva r cross join l
    where r.tipo = 'Liga: ' || l.nombre and r.resultado is not null
      and (not exists (select 1 from t) or r.fecha between (select fecha_inicio from t) and (select fecha_fin from t))
      and not exists (select 1 from public.juega j where j.id_partido = r.id_partido
                      and j.id_usuario not in (select mi.id_usuario from mi))),
  est as (
    select j.id_usuario, count(*)::int as pj,
           (count(*) filter (where j.lado = public.ganador_lado(par.resultado)))::int as pg,
           sum(public.dif_juegos(par.resultado, j.lado))::int as dif
    from par join public.juega j on j.id_partido = par.id_partido group by j.id_usuario)
  select mi.id_usuario, u.nombre || ' ' || u.apellidos,
         coalesce(e.pj, 0), coalesce(e.pg, 0), coalesce(e.pj - e.pg, 0), coalesce(e.dif, 0),
         coalesce(e.pg, 0) * coalesce((select puntos_victoria from t), 3),
         (row_number() over (order by coalesce(e.pg, 0) desc, coalesce(e.dif, 0) desc, coalesce(e.pj, 0) desc, mi.id_usuario))::int
  from mi join public.usuario u on u.id_usuario = mi.id_usuario
  left join est e on e.id_usuario = mi.id_usuario
  order by 8
$$;

-- CIERRE DE PERIODOS (lo llama la app al entrar): guarda la posición final y crea el periodo siguiente.
--   Suben los «ascensos» primeros (con al menos 1 partido jugado); bajan los «descensos» últimos.
create or replace function public.actualizar_divisiones() returns void
language plpgsql security definer set search_path = '' as $$
declare per record; dv record; fila record; n int; arriba bigint; abajo bigint; destino bigint; ini date;
begin
  loop
    select c.id_division, c.fecha_inicio into per
    from public.compite c join public.division d0 on d0.id_division = c.id_division
    where c.fecha_fin < current_date
      and not exists (select 1 from public.compite c2 join public.division d2 on d2.id_division = c2.id_division
                      where c2.id_usuario = c.id_usuario and d2.deporte = d0.deporte and c2.fecha_inicio > c.fecha_inicio)
    order by c.fecha_inicio limit 1;
    exit when not found;
    select * into dv from public.division where id_division = per.id_division;
    select count(*) into n from public.compite where id_division = per.id_division and fecha_inicio = per.fecha_inicio;
    select id_division into arriba from public.division where deporte = dv.deporte and orden = dv.orden - 1;
    select id_division into abajo  from public.division where deporte = dv.deporte and orden = dv.orden + 1;
    ini := public.periodo_fin(per.fecha_inicio) + 1;
    for fila in select * from public.clasificacion_division(per.id_division, per.fecha_inicio) loop
      update public.compite set posicion_final = fila.posicion
       where id_usuario = fila.id_usuario and id_division = per.id_division and fecha_inicio = per.fecha_inicio;
      destino := case
        when arriba is not null and fila.posicion <= dv.ascensos and fila.pj > 0 then arriba
        when abajo is not null and fila.posicion > greatest(n - dv.descensos, dv.ascensos) then abajo
        else per.id_division end;
      insert into public.compite (id_usuario, id_division, fecha_inicio, fecha_fin)
      values (fila.id_usuario, destino, ini, public.periodo_fin(ini))
      on conflict do nothing;
    end loop;
  end loop;
  insert into public.compite (id_usuario, id_division, fecha_inicio, fecha_fin)
  select u.id_usuario, d.id_division, public.periodo_inicio(current_date), public.periodo_fin(current_date)
  from public.usuario u cross join public.division d
  where d.orden = (select max(d2.orden) from public.division d2 where d2.deporte = d.deporte)
    and not exists (select 1 from public.compite c join public.division dd on dd.id_division = c.id_division
                    where c.id_usuario = u.id_usuario and dd.deporte = d.deporte)
  on conflict do nothing;
end $$;
revoke execute on function public.actualizar_divisiones() from public, anon;
grant execute on function public.actualizar_divisiones() to authenticated;
revoke execute on function public.aplicar_resultado() from public, anon, authenticated;
revoke execute on function public.alta_usuario() from public, anon, authenticated;

-- PERMISOS: el nivel y las divisiones solo los cambia la base de datos
revoke insert, update, delete on public.perfil_deportivo from anon, authenticated;
grant update (posicion_preferida, genero) on public.perfil_deportivo to authenticated;
drop policy "crear propio" on public.perfil_deportivo;
drop policy "borrar propio" on public.perfil_deportivo;
revoke insert, update, delete on public.compite from anon, authenticated;
drop policy "inscribirse" on public.compite;
drop policy "darse de baja" on public.compite;

-- Ajuste estricto de reserva: quien edita debe seguir siendo el que reservó o un jugador
drop policy "editar si participa" on public.reserva;
create policy "editar si participa" on public.reserva for update to authenticated
  using (id_usuario = (select public.mi_id())
         or exists (select 1 from public.juega j where j.id_partido = reserva.id_partido and j.id_usuario = (select public.mi_id())))
  with check (id_usuario = (select public.mi_id())
         or exists (select 1 from public.juega j where j.id_partido = reserva.id_partido and j.id_usuario = (select public.mi_id())));
