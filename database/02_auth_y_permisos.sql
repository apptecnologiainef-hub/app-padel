-- Paso 2: inicio de sesión y permisos (Row Level Security)
-- Ya aplicado en el proyecto Supabase app-padel. Ejecutar después de schema.sql.

-- Vincular cada fila de usuario con su cuenta de Supabase Auth
alter table public.usuario
  add column auth_id uuid unique default auth.uid() references auth.users(id) on delete cascade;

-- Una pista no puede tener dos reservas que empiecen a la misma hora el mismo día
alter table public.reserva add constraint reserva_pista_hueco_unico unique (id_pista, fecha, hora_inicio);

-- id_usuario de quien está conectado
create or replace function public.mi_id()
returns bigint language sql stable security definer set search_path = ''
as $$ select id_usuario from public.usuario where auth_id = auth.uid() $$;
revoke execute on function public.mi_id() from public, anon;
grant execute on function public.mi_id() to authenticated;

-- Lectura para usuarios con sesión iniciada
create policy "leer" on public.usuario            for select to authenticated using (true);
create policy "leer" on public.perfil_deportivo   for select to authenticated using (true);
create policy "leer" on public.club               for select to authenticated using (true);
create policy "leer" on public.pista              for select to authenticated using (true);
create policy "leer" on public.reserva            for select to authenticated using (true);
create policy "leer" on public.division           for select to authenticated using (true);
create policy "leer" on public.temporada          for select to authenticated using (true);
create policy "leer" on public.liga               for select to authenticated using (true);
create policy "leer" on public.juega              for select to authenticated using (true);
create policy "leer" on public.compite            for select to authenticated using (true);
create policy "leer" on public.participa          for select to authenticated using (true);
create policy "leer" on public.temporada_division for select to authenticated using (true);
create policy "leer" on public.liga_temporada     for select to authenticated using (true);

-- USUARIO: cada uno crea y edita solo su propia ficha
create policy "crear propio" on public.usuario for insert to authenticated
  with check (auth_id = (select auth.uid()));
create policy "editar propio" on public.usuario for update to authenticated
  using (auth_id = (select auth.uid())) with check (auth_id = (select auth.uid()));

-- PERFIL DEPORTIVO: solo los propios
create policy "crear propio" on public.perfil_deportivo for insert to authenticated
  with check (id_usuario = (select public.mi_id()));
create policy "editar propio" on public.perfil_deportivo for update to authenticated
  using (id_usuario = (select public.mi_id())) with check (id_usuario = (select public.mi_id()));
create policy "borrar propio" on public.perfil_deportivo for delete to authenticated
  using (id_usuario = (select public.mi_id()));

-- RESERVA (+ partido): la crea quien reserva; el resultado lo puede apuntar quien reservó o quien juega
create policy "crear propia" on public.reserva for insert to authenticated
  with check (id_usuario = (select public.mi_id()));
create policy "editar si participa" on public.reserva for update to authenticated
  using (id_usuario = (select public.mi_id())
         or exists (select 1 from public.juega j where j.id_partido = reserva.id_partido and j.id_usuario = (select public.mi_id())))
  with check (true);
create policy "borrar propia" on public.reserva for delete to authenticated
  using (id_usuario = (select public.mi_id()));

-- JUEGA: quien reservó añade jugadores a su partido; cada uno puede apuntarse o borrarse
create policy "apuntar" on public.juega for insert to authenticated
  with check (id_usuario = (select public.mi_id())
    or exists (select 1 from public.reserva r where r.id_partido = juega.id_partido and r.id_usuario = (select public.mi_id())));
create policy "desapuntar" on public.juega for delete to authenticated
  using (id_usuario = (select public.mi_id())
    or exists (select 1 from public.reserva r where r.id_partido = juega.id_partido and r.id_usuario = (select public.mi_id())));

-- PARTICIPA y COMPITE: cada uno se inscribe o se da de baja a sí mismo
create policy "inscribirse" on public.participa for insert to authenticated with check (id_usuario = (select public.mi_id()));
create policy "darse de baja" on public.participa for delete to authenticated using (id_usuario = (select public.mi_id()));
create policy "inscribirse" on public.compite for insert to authenticated with check (id_usuario = (select public.mi_id()));
create policy "darse de baja" on public.compite for delete to authenticated using (id_usuario = (select public.mi_id()));
