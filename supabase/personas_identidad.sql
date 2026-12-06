-- CrediAPP: catálogo mock de identidad (similar a RENIEC) para el API Node.
-- El API usa la misma URL + publishable key que la app Flutter (Supabase REST).
-- Idempotente: se puede volver a ejecutar.
--
-- Incluye ~200 DNIs + algunos carnés de prueba.

create table if not exists public.personas (
  id uuid primary key default gen_random_uuid(),
  tipo_documento text not null,
  numero_documento text not null,
  nombres text not null,
  apellido_paterno text not null,
  apellido_materno text not null,
  telefono text not null default '',
  direccion text not null default '',
  estado text not null default 'activo',
  creado_en timestamptz not null default now(),
  constraint personas_tipo_documento_check
    check (tipo_documento in ('dni', 'carnet')),
  constraint personas_estado_check
    check (estado in ('activo', 'baja')),
  constraint personas_tipo_numero_unique
    unique (tipo_documento, numero_documento)
);

alter table public.personas
  add column if not exists telefono text not null default '';
alter table public.personas
  add column if not exists direccion text not null default '';

create index if not exists personas_tipo_numero_idx
  on public.personas (tipo_documento, numero_documento);

alter table public.personas enable row level security;

revoke all on table public.personas from public;
grant select on table public.personas to anon, authenticated;
grant all on table public.personas to service_role;

drop policy if exists personas_select_activo on public.personas;
create policy personas_select_activo
  on public.personas
  for select
  to anon, authenticated
  using (estado = 'activo');

-- Semilla fija (los DNIs que ya usabas en demos).
insert into public.personas (
  tipo_documento, numero_documento, nombres, apellido_paterno, apellido_materno,
  telefono, direccion, estado
) values
  ('dni', '12345678', 'MARIA ELENA', 'LOPEZ', 'QUISPE',
   '987654321', 'Av. Arequipa 1230, Lima', 'activo'),
  ('dni', '87654321', 'JUAN CARLOS', 'PEREZ', 'GOMEZ',
   '912345678', 'Jr. Cusco 450, Lima', 'activo'),
  ('dni', '45678912', 'ANA ROSA', 'TORRES', 'HUAMAN',
   '998877665', 'Calle Los Olivos 88, San Juan de Lurigancho', 'activo'),
  ('dni', '71234567', 'LUIS ALBERTO', 'RAMIREZ', 'SALAS',
   '955443322', 'Av. Brasil 210, Magdalena', 'activo'),
  ('dni', '48151623', 'PEDRO JOSE', 'CASTRO', 'DIAZ',
   '900111222', 'Av. Colonial 15, Callao', 'baja'),
  ('carnet', '001234567', 'SOFIA', 'MARTINEZ', 'RUIZ',
   '977665544', 'Av. Javier Prado 1500, San Isidro', 'activo'),
  ('carnet', '002345678', 'CARLOS ANDRES', 'GUTIERREZ', 'FLORES',
   '966554433', 'Av. La Marina 800, San Miguel', 'activo'),
  ('carnet', '003456789', 'VALERIA', 'MENDOZA', 'ROJAS',
   '944332211', 'Jr. Lampa 120, Cercado de Lima', 'activo')
on conflict (tipo_documento, numero_documento) do update set
  nombres = excluded.nombres,
  apellido_paterno = excluded.apellido_paterno,
  apellido_materno = excluded.apellido_materno,
  telefono = excluded.telefono,
  direccion = excluded.direccion,
  estado = excluded.estado;

-- Muchos DNIs más (200): números 70000001 … 70000200.
insert into public.personas (
  tipo_documento, numero_documento, nombres, apellido_paterno, apellido_materno,
  telefono, direccion, estado
)
select
  'dni',
  lpad((70000000 + g)::text, 8, '0'),
  (array[
    'MARIA', 'JUAN', 'ANA', 'LUIS', 'PEDRO', 'ROSA', 'CARLOS', 'LUCIA',
    'JORGE', 'ELENA', 'MIGUEL', 'PATRICIA', 'JOSE', 'CARMEN', 'ANDRES',
    'SOFIA', 'DIEGO', 'VALERIA', 'RICARDO', 'GABRIELA', 'FERNANDO', 'PAOLA',
    'ALBERTO', 'CLAUDIA', 'HECTOR', 'MONICA', 'RAUL', 'DIANA', 'OSCAR', 'SILVIA'
  ])[1 + ((g - 1) % 30)]
  || ' '
  || (array[
    'ELENA', 'CARLOS', 'ROSA', 'ALBERTO', 'JOSE', 'ANDREA', 'ANTONIO', 'LUZ',
    'MANUEL', 'ISABEL', 'ENRIQUE', 'BEATRIZ', 'FRANCISCO', 'NATALIA', 'EDUARDO'
  ])[1 + ((g - 1) % 15)],
  (array[
    'LOPEZ', 'PEREZ', 'TORRES', 'RAMIREZ', 'CASTRO', 'QUISPE', 'HUAMAN',
    'GOMEZ', 'SALAS', 'DIAZ', 'FLORES', 'ROJAS', 'MENDOZA', 'VARGAS',
    'CHAVEZ', 'RUIZ', 'SILVA', 'CRUZ', 'MORALES', 'ORTIZ', 'REYES',
    'AGUILAR', 'MEDINA', 'GUERRERO', 'PONCE', 'NAVARRO', 'SOTO', 'DELGADO',
    'CAMPOS', 'HERRERA'
  ])[1 + ((g - 1) % 30)],
  (array[
    'QUISPE', 'GOMEZ', 'HUAMAN', 'SALAS', 'DIAZ', 'RUIZ', 'FLORES', 'ROJAS',
    'VARGAS', 'CHAVEZ', 'SILVA', 'CRUZ', 'MORALES', 'ORTIZ', 'REYES',
    'AGUILAR', 'MEDINA', 'GUERRERO', 'PONCE', 'NAVARRO', 'SOTO', 'DELGADO',
    'CAMPOS', 'HERRERA', 'LOPEZ', 'PEREZ', 'TORRES', 'RAMIREZ', 'CASTRO',
    'MENDOZA'
  ])[1 + ((g * 3 - 1) % 30)],
  '9' || lpad(((10000000 + g * 17) % 100000000)::text, 8, '0'),
  (array[
    'Av. Arequipa', 'Jr. Cusco', 'Av. Brasil', 'Av. Colonial', 'Av. Javier Prado',
    'Av. La Marina', 'Jr. Lampa', 'Av. Universitaria', 'Calle Los Olivos',
    'Av. Angamos', 'Jr. Huancavelica', 'Av. Benavides', 'Calle Las Gardenias',
    'Av. Primavera', 'Jr. Ayacucho'
  ])[1 + ((g - 1) % 15)]
  || ' '
  || ((g * 7) % 900 + 100)::text
  || ', '
  || (array[
    'Lima', 'San Juan de Lurigancho', 'Magdalena', 'Callao', 'San Isidro',
    'San Miguel', 'Cercado de Lima', 'Los Olivos', 'Surco', 'Miraflores',
    'Comas', 'Independencia', 'Ate', 'La Victoria', 'Rimac'
  ])[1 + ((g - 1) % 15)],
  'activo'
from generate_series(1, 200) as g
on conflict (tipo_documento, numero_documento) do update set
  nombres = excluded.nombres,
  apellido_paterno = excluded.apellido_paterno,
  apellido_materno = excluded.apellido_materno,
  telefono = excluded.telefono,
  direccion = excluded.direccion,
  estado = excluded.estado;
