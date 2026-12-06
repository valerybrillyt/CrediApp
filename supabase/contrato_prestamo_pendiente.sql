-- Ya incluido en contrato_prestamo.sql.
-- Si ya corriste el archivo completo, NO hace falta este.
-- Solo úsalo si la tabla contratos_prestamo ya existía con tope viejo.

alter table public.contratos_prestamo
  drop constraint if exists contratos_prestamo_archivo_pdf_check;

alter table public.contratos_prestamo
  add constraint contratos_prestamo_archivo_pdf_check
  check (char_length(archivo_pdf) between 100 and 2800000);

comment on column public.contratos_prestamo.archivo_pdf is
  'Base64 del contrato firmado: PDF o Word (.docx).';

comment on column public.prestamos.estado_prestamo is
  'activo | atrasado | cancelado | finalizado | pendiente_contrato';
