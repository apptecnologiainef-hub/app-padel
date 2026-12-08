# App de pádel y tenis

App para reservar pistas, organizar partidos y competir en ligas y divisiones con ranking, al estilo de Playtomic y Liga Focus.

## Contenido del repositorio

| Archivo | Qué es |
|---|---|
| `database/schema.sql` | Script SQL que crea la base de datos (13 tablas) en Supabase / PostgreSQL |
| `docs/modelo-er.json` | Modelo entidad-correspondencia en el formato del Editor E-R (se abre con «Abrir archivo») |

## Base de datos

Alojada en Supabase, proyecto **app-padel** (región eu-west-3, París).

### Tablas de entidades

| Tabla | Descripción | Claves foráneas |
|---|---|---|
| `usuario` | Jugadores registrados | — |
| `perfil_deportivo` | Nivel, posición y ranking de un usuario en un deporte | `id_usuario` |
| `club` | Clubes con pistas | — |
| `pista` | Pistas de pádel o tenis de un club | `id_club` |
| `reserva` | Reserva de pista **y** partido que se juega en ella (fusionadas: ALBERGA es 1:1 obligatoria por ambos lados) | `id_usuario`, `id_pista` |
| `division` | Divisiones del ranking, con ascensos y descensos | — |
| `temporada` | Temporadas de competición | — |
| `liga` | Ligas organizadas por un club | `id_club` |

### Tablas de correspondencias

| Tabla | Correspondencia | Clave primaria |
|---|---|---|
| `juega` | USUARIO N – M PARTIDO | `id_usuario` + `id_partido` |
| `compite` | USUARIO N – M DIVISIÓN (por periodo) | `id_usuario` + `id_division` + `fecha_inicio` |
| `participa` | USUARIO N – M LIGA | `id_usuario` + `id_liga` |
| `temporada_division` | DIVISIÓN N – M TEMPORADA | `id_temporada` + `id_division` |
| `liga_temporada` | LIGA 1 – N TEMPORADA (lado N opcional) | `id_temporada` |

### Reglas de paso a tablas aplicadas

- **1:N con el lado N obligatorio:** la clave del lado 1 pasa como clave foránea a la entidad N.
- **1:N con el lado N opcional:** la correspondencia se convierte en tabla; su clave primaria es la del lado N.
- **N:M:** la correspondencia se convierte en tabla; su clave primaria son las dos claves foráneas.
- **1:1 obligatoria por ambos lados:** las dos entidades se fusionan en una sola tabla.

### Seguridad

Todas las tablas tienen Row Level Security (RLS) activada y todavía **sin políticas**: desde la API pública no se puede leer ni escribir hasta que se definan las políticas de acceso.
