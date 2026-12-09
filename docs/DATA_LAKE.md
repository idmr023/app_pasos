# Data lake anonimizado (S3 + Glue + Athena)

`backend/scripts/export-datalake.js` exporta las carreras y los pasos a JSONL comprimido con gzip. Usa particiones estilo Hive (`dt=YYYY-MM-DD`) para que Athena consulte el data lake sin tocar la base de producción.

## Reglas de anonimización (`backend/utils/anonymize.js`)

- **Sin datos personales**: no se exportan nombre, email, teléfono, contactos SOS, chat ni nombres de espectadores.
- **IDs seudónimos**: `user_id = HMAC-SHA256("user:<id>", DATALAKE_SALT)`, recortado a 24 hex; `run_id` usa `"run:<código>"`. Con la misma sal, el mismo usuario recibe el mismo id entre exportaciones (permite joins). Sin la sal no se puede revertir.
- **Zona de privacidad**: se quitan los primeros y los últimos 300 m de cada recorrido (casa y trabajo). Las carreras de 600 m o menos no exportan puntos.
- **Ubicación gruesa**:
  - `runs` solo guarda la celda de ~1 km (`cell_lat` y `cell_lng`, redondeadas a 0,01°) del punto medio del recorrido.
  - `run_points` redondea a 0,001° (~110 m) y elimina los puntos consecutivos que caen en la misma celda.
- **Tiempo relativo**: los puntos solo llevan `t_offset_s` desde el inicio, no la hora absoluta. Las carreras guardan fecha, día de la semana y hora local de inicio.

## Uso

```bash
cd backend
DATALAKE_SALT='una-sal-larga-y-secreta' node scripts/export-datalake.js --since 2026-01-01 --until 2026-12-31 --points
```

| Opción / variable | Significado |
|---|---|
| `--since` (obligatoria) / `--until` | Rango de fechas de inicio de las carreras |
| `--points` | Exporta también `run_points` (más volumen) |
| `--out` | Carpeta local cuando no hay bucket (por defecto `./datalake-export`, ignorada por git) |
| `--tz` | Offset en minutos para la fecha y hora local (por defecto `-300`, Lima) |
| `DATALAKE_SALT` | **Obligatoria**, ≥ 16 caracteres. Guárdala en Secrets Manager y **no la cambies**: si cambia, los ids ya no coinciden con los de exportaciones anteriores |
| `DATALAKE_S3_BUCKET` | Si está definida, sube a S3 con las credenciales estándar de AWS (rol IAM, perfil o variables) |
| `DATALAKE_S3_PREFIX` | Prefijo de las claves (por defecto `app-pasos`) |
| `MONGODB_URI` | Base de origen (mejor un secundario o una réplica de lectura) |

Solo se exportan sesiones `completed`, no eliminadas y de más de 50 m. Cada exportación sobrescribe `part-0000` de cada partición, así que repetir un rango es idempotente.

## Estructura en S3

```
s3://<bucket>/app-pasos/runs/dt=2026-03-14/part-0000.jsonl.gz
s3://<bucket>/app-pasos/run_points/dt=2026-03-14/part-0000.jsonl.gz
s3://<bucket>/app-pasos/daily_steps/dt=2026-03-14/part-0000.jsonl.gz
```

Columnas de cada tabla:

- **runs**: `run_id, user_id, year, month, weekday, start_hour, distance_km, duration_s, avg_pace_min_km, max_speed_kmh, elevation_gain_m, point_count, cheers, cell_lat, cell_lng, auto_closed`.
- **run_points**: `run_id, seq, t_offset_s, lat, lng, speed_ms, altitude_m`.
- **daily_steps**: `user_id, steps`.

`dt` no va dentro de las filas: viene de la ruta (partición).

## Glue / Athena

```sql
CREATE DATABASE IF NOT EXISTS app_pasos_lake;

CREATE EXTERNAL TABLE app_pasos_lake.runs (
  run_id string, user_id string, year int, month int, weekday int, start_hour int,
  distance_km double, duration_s int, avg_pace_min_km double, max_speed_kmh double,
  elevation_gain_m double, point_count int, cheers int,
  cell_lat double, cell_lng double, auto_closed boolean
)
PARTITIONED BY (dt string)
ROW FORMAT SERDE 'org.openx.data.jsonserde.JsonSerDe'
LOCATION 's3://<bucket>/app-pasos/runs/';

CREATE EXTERNAL TABLE app_pasos_lake.run_points (
  run_id string, seq int, t_offset_s int, lat double, lng double,
  speed_ms double, altitude_m int
)
PARTITIONED BY (dt string)
ROW FORMAT SERDE 'org.openx.data.jsonserde.JsonSerDe'
LOCATION 's3://<bucket>/app-pasos/run_points/';

CREATE EXTERNAL TABLE app_pasos_lake.daily_steps (
  user_id string, steps int
)
PARTITIONED BY (dt string)
ROW FORMAT SERDE 'org.openx.data.jsonserde.JsonSerDe'
LOCATION 's3://<bucket>/app-pasos/daily_steps/';

-- Tras cada export (o usa un crawler de Glue / partition projection):
MSCK REPAIR TABLE app_pasos_lake.runs;
MSCK REPAIR TABLE app_pasos_lake.run_points;
MSCK REPAIR TABLE app_pasos_lake.daily_steps;
```

Athena lee el `.gz` directamente. Para volúmenes grandes conviene convertir a Parquet con un CTAS o un job de Glue particionado por `dt`.

### Consultas de ejemplo

```sql
-- Km y corredores activos por mes
SELECT year, month, round(sum(distance_km), 1) AS km, count(DISTINCT user_id) AS corredores
FROM app_pasos_lake.runs GROUP BY year, month ORDER BY year, month;

-- ¿A qué hora se corre más y más rápido?
SELECT start_hour, count(*) AS carreras, round(avg(avg_pace_min_km), 2) AS ritmo_medio
FROM app_pasos_lake.runs WHERE distance_km >= 3 GROUP BY start_hour ORDER BY start_hour;

-- Zonas (celdas de ~1 km) con más carreras: mapa de calor para rutas seguras
SELECT cell_lat, cell_lng, count(*) AS carreras
FROM app_pasos_lake.runs GROUP BY cell_lat, cell_lng ORDER BY carreras DESC LIMIT 50;

-- ¿Más ánimos en vivo = carreras más largas?
SELECT CASE WHEN cheers = 0 THEN '0' WHEN cheers < 10 THEN '1-9' ELSE '10+' END AS animos,
       round(avg(distance_km), 2) AS km_promedio, count(*) AS n
FROM app_pasos_lake.runs GROUP BY 1 ORDER BY 1;
```

## Recomendaciones

- Usa un bucket con cifrado SSE-KMS, sin acceso público, y un rol IAM que solo tenga `s3:PutObject` sobre el prefijo.
- Programa la exportación diaria (por ejemplo `--since` de ayer) con un cron de Render, EventBridge + ECS/Lambda o GitHub Actions.
- Antes de publicar agregados, filtra los grupos pequeños (por ejemplo, celdas con menos de 5 usuarios) para evitar la reidentificación.
