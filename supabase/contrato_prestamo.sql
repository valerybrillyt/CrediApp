-- Contrato privado de préstamo (PDF o Word firmado).
-- Pegar UNA vez en Supabase → SQL Editor. Se puede volver a ejecutar.
--
-- estado_prestamo = 'pendiente_contrato' = borrador sin cuotas.
-- Al subir el archivo firmado la app crea las cuotas y pasa a 'activo'.

create table if not exists public.contratos_prestamo (
  id          uuid primary key default gen_random_uuid(),
  prestamo_id uuid not null references public.prestamos (id) on delete cascade,
  usuario_id  uuid not null default auth.uid() references auth.users (id) on delete cascade,
  archivo_pdf text not null
    check (char_length(archivo_pdf) between 100 and 2800000),
  creado_en   timestamptz not null default now(),
  unique (prestamo_id)
);

create index if not exists contratos_prestamo_usuario_idx
  on public.contratos_prestamo (usuario_id, creado_en desc);

alter table public.contratos_prestamo enable row level security;

grant select, insert, update, delete on public.contratos_prestamo to authenticated;

drop policy if exists "contratos: ver propios" on public.contratos_prestamo;
create policy "contratos: ver propios"
  on public.contratos_prestamo for select to authenticated
  using (usuario_id = (select auth.uid()));

drop policy if exists "contratos: insertar propios" on public.contratos_prestamo;
create policy "contratos: insertar propios"
  on public.contratos_prestamo for insert to authenticated
  with check (
    usuario_id = (select auth.uid())
    and exists (
      select 1 from public.prestamos p
      where p.id = prestamo_id and p.usuario_id = (select auth.uid())
    )
  );

drop policy if exists "contratos: actualizar propios" on public.contratos_prestamo;
create policy "contratos: actualizar propios"
  on public.contratos_prestamo for update to authenticated
  using (usuario_id = (select auth.uid()))
  with check (usuario_id = (select auth.uid()));

drop policy if exists "contratos: borrar propios" on public.contratos_prestamo;
create policy "contratos: borrar propios"
  on public.contratos_prestamo for delete to authenticated
  using (usuario_id = (select auth.uid()));

-- Si la tabla ya existía con tope más chico, lo amplía para Word.
alter table public.contratos_prestamo
  drop constraint if exists contratos_prestamo_archivo_pdf_check;

alter table public.contratos_prestamo
  add constraint contratos_prestamo_archivo_pdf_check
  check (char_length(archivo_pdf) between 100 and 2800000);

comment on column public.contratos_prestamo.archivo_pdf is
  'Base64 del contrato firmado: PDF o Word (.docx).';

comment on column public.prestamos.estado_prestamo is
  'activo | atrasado | cancelado | finalizado | pendiente_contrato';

create or replace function public.contrato_prestamo_admin(p_prestamo_id uuid)
returns json
language plpgsql
stable
security definer
set search_path = pg_catalog, public
as $$
begin
  if not public.es_administrador() then
    raise exception 'No tienes permiso para ver este contrato';
  end if;

  return coalesce((
    select json_build_object(
      'id', d.id::text,
      'prestamo_id', d.prestamo_id::text,
      'archivo_pdf', d.archivo_pdf,
      'creado_en', to_char(d.creado_en at time zone 'America/Lima', 'DD/MM/YYYY HH24:MI')
    )
    from public.contratos_prestamo d
    where d.prestamo_id = p_prestamo_id
    limit 1
  ), 'null'::json);
end;
$$;

revoke all on function public.contrato_prestamo_admin(uuid) from public, anon;
grant execute on function public.contrato_prestamo_admin(uuid) to authenticated;
