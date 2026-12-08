-- Base de datos · App de pádel y tenis
-- Generado a partir del modelo E-R (Canva / Editor E-R)
-- Reglas de paso a tablas:
--   1:N con lado N obligatorio  -> clave foránea en la entidad N
--   1:N con lado N opcional     -> tabla propia para la correspondencia
--   N:M                         -> tabla propia, PK = las dos claves
--   1:1 obligatoria ambos lados -> una sola tabla (RESERVA + PARTIDO)

-- ========== ENTIDADES ==========

create table usuario (
  id_usuario       bigint generated always as identity primary key,
  nombre           text not null,
  apellidos        text not null,
  email            text not null unique,
  telefono         text,
  fecha_nacimiento date,
  genero           text
);

-- TIENE (PERFIL DEPORTIVO N obligatoria – USUARIO 1)
create table perfil_deportivo (
  id_perfil          bigint generated always as identity primary key,
  deporte            text not null check (deporte in ('padel','tenis')),
  nivel              numeric(3,1),
  posicion_preferida text,
  genero             text,
  ranking            integer,
  id_usuario         bigint not null references usuario(id_usuario) on delete cascade
);

create table club (
  id_club   bigint generated always as identity primary key,
  nombre    text not null,
  direccion text,
  ciudad    text,
  telefono  text
);

-- PERTENECE (PISTA N obligatoria – CLUB 1)
create table pista (
  id_pista        bigint generated always as identity primary key,
  nombre          text not null,
  deporte         text not null check (deporte in ('padel','tenis')),
  superficie      text,
  precio_por_hora numeric(8,2),
  id_club         bigint not null references club(id_club) on delete cascade
);

-- RESERVA + PARTIDO fusionadas (ALBERGA 1:1 obligatoria por ambos lados)
-- HACE (RESERVA N obligatoria – USUARIO 1) y OCUPA (RESERVA N obligatoria – PISTA 1)
create table reserva (
  id_reserva   bigint generated always as identity primary key,
  fecha        date not null,
  hora_inicio  time not null,
  hora_fin     time not null,
  precio       numeric(8,2),
  estado       text not null default 'pendiente',
  id_partido   bigint generated always as identity unique,
  tipo         text,
  fecha_hora   timestamptz,
  nivel_min    numeric(3,1),
  nivel_max    numeric(3,1),
  resultado    text,
  id_usuario   bigint not null references usuario(id_usuario),
  id_pista     bigint not null references pista(id_pista),
  check (hora_fin > hora_inicio)
);

create table division (
  id_division bigint generated always as identity primary key,
  nombre      text not null,
  orden       integer not null,
  ascensos    integer default 0,
  descensos   integer default 0,
  deporte     text not null check (deporte in ('padel','tenis'))
);

create table temporada (
  id_temporada    bigint generated always as identity primary key,
  nombre          text not null,
  fecha_inicio    date not null,
  fecha_fin       date not null,
  precio          numeric(8,2),
  puntos_victoria integer default 3,
  check (fecha_fin > fecha_inicio)
);

-- ORGANIZA (LIGA N obligatoria – CLUB 1)
create table liga (
  id_liga   bigint generated always as identity primary key,
  nombre    text not null,
  formato   text,
  genero    text,
  nivel_min numeric(3,1),
  nivel_max numeric(3,1),
  id_club   bigint not null references club(id_club) on delete cascade
);

-- ========== CORRESPONDENCIAS CON TABLA PROPIA ==========

-- JUEGA (USUARIO N – PARTIDO M)
create table juega (
  id_usuario bigint not null references usuario(id_usuario) on delete cascade,
  id_partido bigint not null references reserva(id_partido) on delete cascade,
  lado       char(1) check (lado in ('A','B')),
  posicion   text,
  primary key (id_usuario, id_partido)
);

-- COMPITE (USUARIO N – DIVISIÓN M), un registro por periodo
create table compite (
  id_usuario     bigint not null references usuario(id_usuario) on delete cascade,
  id_division    bigint not null references division(id_division) on delete cascade,
  fecha_inicio   date not null,
  fecha_fin      date not null,
  posicion_final integer,
  primary key (id_usuario, id_division, fecha_inicio)
);

-- PARTICIPA (USUARIO N – LIGA M)
create table participa (
  id_usuario bigint not null references usuario(id_usuario) on delete cascade,
  id_liga    bigint not null references liga(id_liga) on delete cascade,
  primary key (id_usuario, id_liga)
);

-- TIENE (DIVISIÓN N – TEMPORADA M)
create table temporada_division (
  id_temporada bigint not null references temporada(id_temporada) on delete cascade,
  id_division  bigint not null references division(id_division) on delete cascade,
  primary key (id_temporada, id_division)
);

-- TIENE (TEMPORADA N opcional – LIGA 1): PK = solo la clave del lado N
create table liga_temporada (
  id_temporada bigint primary key references temporada(id_temporada) on delete cascade,
  id_liga      bigint not null references liga(id_liga) on delete cascade
);

-- ========== SEGURIDAD (Supabase) ==========
-- Row Level Security activada en todas las tablas. Sin políticas, la API pública
-- no puede leer ni escribir; las políticas se añaden según cómo funcione la app.
alter table usuario            enable row level security;
alter table perfil_deportivo   enable row level security;
alter table club               enable row level security;
alter table pista              enable row level security;
alter table reserva            enable row level security;
alter table division           enable row level security;
alter table temporada          enable row level security;
alter table liga               enable row level security;
alter table juega              enable row level security;
alter table compite            enable row level security;
alter table participa          enable row level security;
alter table temporada_division enable row level security;
alter table liga_temporada     enable row level security;

-- ========== ÍNDICES EN CLAVES FORÁNEAS ==========
create index on compite (id_division);
create index on juega (id_partido);
create index on liga (id_club);
create index on liga_temporada (id_liga);
create index on participa (id_liga);
create index on perfil_deportivo (id_usuario);
create index on pista (id_club);
create index on reserva (id_pista);
create index on reserva (id_usuario);
create index on temporada_division (id_division);
