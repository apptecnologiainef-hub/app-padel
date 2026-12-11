-- Paso 4: fórmula de nivel individual con margen de juegos
-- Ya aplicado en el proyecto Supabase app-padel.

-- Cuánto nivel ganó o perdió cada jugador en cada partido
alter table public.juega add column variacion_nivel numeric(4,2);
revoke insert (variacion_nivel), update (variacion_nivel) on public.juega from anon, authenticated;

-- Fórmula, individual por jugador:
--   esperado_i  = 1 / (1 + 10^((media nivel rivales - nivel_i) / 1.5))
--   margen      = 1 + min(|diferencia de juegos|, 12) / 12        (de x1 a x2)
--   K_i         = 0.25 en sus 10 primeros partidos, después 0.12
--   variación_i = K_i * margen * (resultado_i - esperado_i)        (resultado 1 si gana, 0 si pierde)
-- Ejemplo: nivel 3 vs nivel 2, 6-4 6-3 -> si gana el de 3: +0.06 ; si gana el de 2: +0.29
create or replace function public.aplicar_resultado() returns trigger
language plpgsql security definer set search_path = '' as $$
declare dep text; g char; jug record; k numeric; e numeric; pj int; n int; riv numeric; margen numeric; delta numeric;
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

  margen := 1 + least(abs(public.dif_juegos(new.resultado, 'A')), 12) / 12.0;

  for jug in select j.id_usuario, j.lado, p.nivel
             from public.juega j join public.perfil_deportivo p on p.id_usuario = j.id_usuario and p.deporte = dep
             where j.id_partido = new.id_partido loop
    select avg(p.nivel) into riv from public.juega j join public.perfil_deportivo p on p.id_usuario = j.id_usuario and p.deporte = dep
     where j.id_partido = new.id_partido and j.lado <> jug.lado;
    select count(*) into pj from public.juega j2
      join public.reserva r2 on r2.id_partido = j2.id_partido
      join public.pista p2 on p2.id_pista = r2.id_pista
     where j2.id_usuario = jug.id_usuario and r2.resultado is not null and p2.deporte = dep and r2.id_partido <> new.id_partido;
    k := case when pj < 10 then 0.25 else 0.12 end;
    e := 1 / (1 + power(10, (riv - jug.nivel) / 1.5));
    delta := k * margen * ((case when jug.lado = g then 1 else 0 end) - e);
    delta := round(least(7, greatest(0, jug.nivel + delta)) - jug.nivel, 2);
    update public.juega set variacion_nivel = delta where id_partido = new.id_partido and id_usuario = jug.id_usuario;
  end loop;

  update public.perfil_deportivo p set nivel = p.nivel + j.variacion_nivel
    from public.juega j
   where j.id_partido = new.id_partido and j.id_usuario = p.id_usuario and p.deporte = dep;
  return new;
end $$;
