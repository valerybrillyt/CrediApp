import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'abrir_word_stub.dart' if (dart.library.io) 'abrir_word_io.dart';
import 'contrato_prestamo.dart';
import 'cronograma_preview.dart';
import 'data.dart';
import 'theme.dart';
import 'visor_foto.dart';
import 'widgets.dart';

/// Descarga el Word del contrato y sube el PDF o Word firmado.
/// Si el préstamo estaba incompleto, al subir el archivo se activan las cuotas.
class ContratoPrestamoPage extends StatefulWidget {
  const ContratoPrestamoPage({super.key, required this.prestamo});

  final Prestamo prestamo;

  @override
  State<ContratoPrestamoPage> createState() => _ContratoPrestamoPageState();
}

class _ContratoPrestamoPageState extends State<ContratoPrestamoPage> {
  ContratoPrestamoGuardado? _guardada;
  bool _cargando = true;
  bool _guardando = false;
  bool _descargando = false;

  Prestamo get p => widget.prestamo;
  Cliente get cliente => store.clienteDe(p.clienteId);

  bool get _incompleto => p.estado == EstadoPrestamo.pendienteContrato;

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      final actual = await leerContratoPrestamo(p.id);
      if (!mounted) return;
      setState(() {
        _guardada = actual;
        _cargando = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _cargando = false);
      aviso(context, 'No se pudo revisar si ya hay un contrato firmado.');
    }
  }

  Future<Uint8List> _armarDocx() async {
    final n = p.numeroCuotas > 0
        ? p.numeroCuotas
        : (p.cuotas.isEmpty ? 1 : p.cuotas.length);
    final emision = parseFecha(p.fecha) ?? DateTime.now();
    final letras = letrasDelPrestamo(
      monto: p.monto,
      tasa: p.tasa,
      cuotas: n,
      frecuencia: p.frecuencia,
      emision: emision,
    );
    final primera = letras.isEmpty ? emision : letras.first.fecha;
    final ultima = letras.isEmpty ? emision : letras.last.fecha;
    final meta = Supabase.instance.client.auth.currentUser?.userMetadata;
    final dniPrestamista = (meta?['dni'] ?? meta?['documento'] ?? '')
        .toString();
    final domicilioPrestamista =
        (meta?['direccion'] ?? meta?['domicilio'] ?? '').toString();

    return generarDocxContratoPrestamo(
      prestamistaNombre: store.nombre.trim().isEmpty
          ? 'Prestamista'
          : store.nombre.trim(),
      prestamistaDni: dniPrestamista,
      prestamistaDomicilio: domicilioPrestamista,
      prestamistaTelefono: store.telefono,
      clienteNombre: cliente.nombre,
      clienteDni: cliente.dni,
      clienteDomicilio: cliente.direccion,
      clienteTelefono: cliente.telefono,
      monto: p.monto,
      tasa: p.tasa,
      frecuencia: p.frecuencia,
      numeroCuotas: n,
      emision: emision,
      primeraCuota: primera,
      ultimaCuota: ultima,
    );
  }

  Future<void> _descargarWord() async {
    if (_descargando) return;
    setState(() => _descargando = true);
    try {
      final bytes = await _armarDocx();
      final abierto = await abrirDocx(
        bytes,
        nombre: 'CrediAPP-contrato-prestamo-${p.codigo}.docx',
      );
      if (!mounted) return;
      if (!abierto) {
        aviso(context, 'No se pudo abrir Word en este teléfono.');
      }
    } catch (_) {
      if (mounted) {
        aviso(context, 'No se pudo armar el contrato. Revisa los datos.');
      }
    } finally {
      if (mounted) setState(() => _descargando = false);
    }
  }

  Future<void> _elegirArchivo() async {
    if (_guardando) return;
    try {
      final resultado = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf', 'docx'],
        withData: true,
      );
      final bytes = resultado?.files.single.bytes;
      if (!mounted || bytes == null) return;
      final error = errorArchivoContratoFirmado(bytes);
      if (error != null) {
        aviso(context, error);
        return;
      }
      setState(() => _guardando = true);
      final eraIncompleto = p.estado == EstadoPrestamo.pendienteContrato;
      await completarPrestamoConContrato(prestamo: p, archivo: bytes);
      if (!mounted) return;
      await _cargar();
      if (!mounted) return;
      aviso(
        context,
        eraIncompleto
            ? 'Contrato guardado. El préstamo ya quedó activo con sus cuotas.'
            : 'El contrato firmado quedó guardado.',
      );
      if (mounted) setState(() {});
    } catch (_) {
      if (mounted) {
        aviso(
          context,
          'No se pudo guardar el contrato. Revisa tu internet e inténtalo de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final firmado = _guardada?.tieneArchivo == true || prestamoTieneContrato(p.id);
    return Scaffold(
      appBar: barra('Contrato privado'),
      body: _cargando
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Text(
                  'Préstamo #${p.codigo} · ${cliente.nombre}',
                  style: const TextStyle(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  firmado
                      ? (p.estado == EstadoPrestamo.pendienteContrato
                            ? 'Archivo recibido, activando el préstamo…'
                            : 'Contrato firmado registrado · préstamo activo')
                      : _incompleto
                      ? 'Pendiente de firma: sin el contrato adjunto no hay cuotas ni cobros.'
                      : 'Contrato pendiente de adjuntar.',
                  style: TextStyle(
                    color: firmado ? CrediColors.verde : CrediColors.ambar,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                Text(
                  '1) Descarga el contrato privado con los datos ya completados. '
                  '2) Firmado por las partes, adjúntalo en PDF o Word.',
                  style: TextStyle(color: CrediColors.muted, height: 1.35),
                ),
                const SizedBox(height: 16),
                OutlinedButton.icon(
                  onPressed: _descargando || _guardando ? null : _descargarWord,
                  icon: _descargando
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.description_outlined),
                  label: Text(
                    _descargando
                        ? 'Preparando contrato…'
                        : 'Descargar contrato privado',
                  ),
                ),
                const SizedBox(height: 10),
                BotonVino(
                  texto: firmado
                      ? 'Reemplazar contrato firmado'
                      : 'Adjuntar contrato firmado',
                  cargando: _guardando,
                  onPressed: _guardando ? null : _elegirArchivo,
                ),
                if (_guardada?.tieneArchivo == true) ...[
                  const SizedBox(height: 16),
                  Text(
                    _guardada!.esArchivoDocx
                        ? 'Contrato en Word guardado'
                        : 'Contrato en PDF guardado',
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  if (_guardada!.esArchivoPdf)
                    FotoGuardada(
                      bytes: _guardada!.bytesPdf,
                      titulo: 'Contrato firmado',
                      nombreArchivo: 'crediapp-contrato-${p.codigo}',
                    )
                  else
                    Tarjeta(
                      color: CrediColors.superficieAlt,
                      child: Row(
                        children: [
                          Icon(
                            Icons.description_outlined,
                            color: CrediColors.vino,
                          ),
                          const SizedBox(width: 10),
                          const Expanded(
                            child: Text(
                              'Documento Word del contrato firmado',
                              style: TextStyle(fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ],
            ),
    );
  }
}

class TarjetaContratoPrestamo extends StatelessWidget {
  const TarjetaContratoPrestamo({super.key, required this.prestamo});

  final Prestamo prestamo;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: prestamosConContrato,
      builder: (context, ids, _) {
        final firmado = ids.contains(prestamo.id);
        final incompleto =
            prestamo.estado == EstadoPrestamo.pendienteContrato;
        void abrir() {
          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (_) => ContratoPrestamoPage(prestamo: prestamo),
            ),
          );
        }

        return Tarjeta(
          color: firmado && !incompleto
              ? CrediColors.verdeSuave
              : CrediColors.ambarSuave,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                incompleto
                    ? 'Contrato privado pendiente'
                    : firmado
                    ? 'Contrato privado firmado'
                    : 'Contrato privado pendiente',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                incompleto
                    ? 'Adjunta el contrato firmado (PDF o Word) para activar las cuotas.'
                    : firmado
                    ? 'Documento registrado. Puedes volver a descargarlo o reemplazarlo.'
                    : 'Descarga el contrato privado y adjunta la versión firmada.',
                style: TextStyle(color: CrediColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 10),
              if (incompleto || !firmado)
                BotonVino(
                  texto: 'Adjuntar contrato firmado',
                  onPressed: abrir,
                )
              else
                OutlinedButton(
                  onPressed: abrir,
                  child: const Text('Ver contrato'),
                ),
            ],
          ),
        );
      },
    );
  }
}
