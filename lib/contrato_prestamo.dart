import 'dart:convert';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'cronograma_preview.dart';
import 'data.dart';
import 'documentos_cliente.dart';

const _assetPlantilla =
    'assets/plantillas/contrato_privado_prestamo_marcadores.docx';

/// Préstamos que ya tienen el PDF del contrato privado firmado.
final prestamosConContrato = ValueNotifier<Set<String>>(<String>{});

String _escaparXml(String texto) => texto
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

const _unidades = [
  'cero',
  'uno',
  'dos',
  'tres',
  'cuatro',
  'cinco',
  'seis',
  'siete',
  'ocho',
  'nueve',
  'diez',
  'once',
  'doce',
  'trece',
  'catorce',
  'quince',
  'dieciséis',
  'diecisiete',
  'dieciocho',
  'diecinueve',
];
const _decenas = [
  '',
  '',
  'veinte',
  'treinta',
  'cuarenta',
  'cincuenta',
  'sesenta',
  'setenta',
  'ochenta',
  'noventa',
];
const _centenas = [
  '',
  'ciento',
  'doscientos',
  'trescientos',
  'cuatrocientos',
  'quinientos',
  'seiscientos',
  'setecientos',
  'ochocientos',
  'novecientos',
];

String _menorMil(int n) {
  if (n < 20) return _unidades[n];
  if (n < 30) {
    return n == 20 ? 'veinte' : 'veinti${_unidades[n - 20]}';
  }
  if (n < 100) {
    final d = n ~/ 10;
    final u = n % 10;
    return u == 0 ? _decenas[d] : '${_decenas[d]} y ${_unidades[u]}';
  }
  if (n == 100) return 'cien';
  final c = n ~/ 100;
  final r = n % 100;
  return r == 0 ? _centenas[c] : '${_centenas[c]} ${_menorMil(r)}';
}

/// Convierte un monto en soles a texto, para el contrato.
String montoEnLetras(double monto) {
  if (!monto.isFinite || monto < 0) return 'cero';
  final entero = monto.floor();
  final centavos = ((monto - entero) * 100).round().clamp(0, 99);
  String cuerpo;
  if (entero == 0) {
    cuerpo = 'cero';
  } else if (entero < 1000) {
    cuerpo = _menorMil(entero);
  } else if (entero < 1000000) {
    final miles = entero ~/ 1000;
    final resto = entero % 1000;
    final prefijo = miles == 1 ? 'mil' : '${_menorMil(miles)} mil';
    cuerpo = resto == 0 ? prefijo : '$prefijo ${_menorMil(resto)}';
  } else {
    final millones = entero ~/ 1000000;
    final resto = entero % 1000000;
    final prefijo = millones == 1
        ? 'un millón'
        : '${_menorMil(millones)} millones';
    if (resto == 0) {
      cuerpo = prefijo;
    } else if (resto < 1000) {
      cuerpo = '$prefijo ${_menorMil(resto)}';
    } else {
      final miles = resto ~/ 1000;
      final unidades = resto % 1000;
      final bloque = miles == 1 ? 'mil' : '${_menorMil(miles)} mil';
      cuerpo = unidades == 0
          ? '$prefijo $bloque'
          : '$prefijo $bloque ${_menorMil(unidades)}';
    }
  }
  final cola = centavos.toString().padLeft(2, '0');
  return '$cuerpo con $cola/100';
}

bool esDocx(Uint8List bytes) {
  if (bytes.length < 4) return false;
  final zip =
      bytes[0] == 0x50 &&
      bytes[1] == 0x4B &&
      (bytes[2] == 0x03 || bytes[2] == 0x05 || bytes[2] == 0x07);
  if (!zip) return false;
  try {
    final archivo = ZipDecoder().decodeBytes(bytes, verify: false);
    return archivo.any((e) => e.name == 'word/document.xml');
  } catch (_) {
    return false;
  }
}

/// Acepta PDF o Word (.docx) firmado / escaneado del contrato.
String? errorArchivoContratoFirmado(Uint8List? archivo) {
  if (archivo == null) {
    return 'Sube el contrato firmado en PDF o Word (.docx).';
  }
  final okPdf = esPdf(archivo);
  final okDocx = !okPdf && esDocx(archivo);
  if (!okPdf && !okDocx) {
    return 'El archivo debe ser un PDF o un Word (.docx) válido.';
  }
  final tope = okPdf ? 1400000 : 2000000;
  if (archivo.length < 100 || archivo.length > tope) {
    return okPdf
        ? 'El PDF debe pesar menos de 1.4 MB.'
        : 'El Word debe pesar menos de 2 MB.';
  }
  return null;
}

/// Compatibilidad con llamadas antiguas: solo PDF.
String? errorPdfContratoFirmado(Uint8List? pdf) {
  if (pdf == null) {
    return 'Sube el PDF firmado del contrato privado de préstamo.';
  }
  if (!esPdf(pdf) || pdf.length < 100 || pdf.length > 1400000) {
    return 'El PDF firmado debe ser un archivo válido de menos de 1.4 MB.';
  }
  return null;
}

String? errorContratoPrestamo(String prestamoId) {
  if (prestamoId.isEmpty) return 'Falta el préstamo del contrato.';
  if (prestamosConContrato.value.contains(prestamoId)) return null;
  return 'El contrato privado está pendiente: falta subir el PDF o Word firmado.';
}

bool prestamoTieneContrato(String prestamoId) =>
    prestamosConContrato.value.contains(prestamoId);

Future<void> cargarContratosFirmados() async {
  try {
    final filas = await Supabase.instance.client
        .from('contratos_prestamo')
        .select('prestamo_id');
    prestamosConContrato.value = {
      for (final f in (filas as List)) (f['prestamo_id'] ?? '').toString(),
    };
  } catch (e) {
    debugPrint('No se pudieron leer los contratos de préstamo: $e');
  }
}

/// Rellena el contrato Word con datos del prestamista, del cliente y del préstamo.
Future<Uint8List> generarDocxContratoPrestamo({
  required String prestamistaNombre,
  required String prestamistaDni,
  required String prestamistaDomicilio,
  required String prestamistaTelefono,
  required String clienteNombre,
  required String clienteDni,
  required String clienteDomicilio,
  required String clienteTelefono,
  required double monto,
  required double tasa,
  required String frecuencia,
  required int numeroCuotas,
  required DateTime emision,
  required DateTime primeraCuota,
  required DateTime ultimaCuota,
  String medioEntrega = 'efectivo',
}) async {
  final total = double.parse((monto * (1 + tasa / 100)).toStringAsFixed(2));
  final intereses = double.parse((total - monto).toStringAsFixed(2));
  final bytes = await rootBundle.load(_assetPlantilla);
  final archivo = ZipDecoder().decodeBytes(bytes.buffer.asUint8List());
  final salida = Archive();
  final reemplazos = <String, String>{
    '{{PRESTAMISTA_NOMBRE}}': _escaparXml(prestamistaNombre.trim()),
    '{{PRESTAMISTA_DNI}}': _escaparXml(
      prestamistaDni.trim().isEmpty ? '—' : prestamistaDni.trim(),
    ),
    '{{PRESTAMISTA_DOMICILIO}}': _escaparXml(
      prestamistaDomicilio.trim().isEmpty ? '—' : prestamistaDomicilio.trim(),
    ),
    '{{PRESTAMISTA_TELEFONO}}': _escaparXml(
      prestamistaTelefono.trim().isEmpty ? '—' : prestamistaTelefono.trim(),
    ),
    '{{CLIENTE_NOMBRE}}': _escaparXml(clienteNombre.trim()),
    '{{CLIENTE_DNI}}': _escaparXml(clienteDni.trim()),
    '{{CLIENTE_DOMICILIO}}': _escaparXml(clienteDomicilio.trim()),
    '{{CLIENTE_TELEFONO}}': _escaparXml(clienteTelefono.trim()),
    '{{MONTO}}': _escaparXml(monto.toStringAsFixed(2)),
    '{{MONTO_LETRAS}}': _escaparXml(montoEnLetras(monto)),
    '{{MEDIO_ENTREGA}}': _escaparXml(medioEntrega.trim()),
    '{{FECHA_DESEMBOLSO}}': _escaparXml(fechaTexto(emision)),
    '{{TASA}}': _escaparXml(tasa.toStringAsFixed(0)),
    '{{PERIODICIDAD}}': _escaparXml(frecuencia.trim().toLowerCase()),
    '{{INTERESES_TOTALES}}': _escaparXml(intereses.toStringAsFixed(2)),
    '{{MONTO_TOTAL}}': _escaparXml(total.toStringAsFixed(2)),
    '{{MONTO_TOTAL_LETRAS}}': _escaparXml(montoEnLetras(total)),
    '{{NUMERO_CUOTAS}}': _escaparXml('$numeroCuotas'),
    '{{FRECUENCIA}}': _escaparXml(frecuencia.trim().toLowerCase()),
    '{{FECHA_PRIMERA_CUOTA}}': _escaparXml(fechaTexto(primeraCuota)),
    '{{FECHA_ULTIMA_CUOTA}}': _escaparXml(fechaTexto(ultimaCuota)),
    '{{FECHA_CONTRATO}}': _escaparXml(fechaTexto(emision)),
  };

  for (final entry in archivo) {
    if (!entry.isFile) {
      final dir = ArchiveFile(entry.name, 0, <int>[])..isFile = false;
      salida.add(dir);
      continue;
    }
    if (entry.name == 'word/document.xml') {
      var xml = utf8.decode(entry.content);
      reemplazos.forEach((marca, valor) {
        xml = xml.replaceAll(marca, valor);
      });
      final datos = utf8.encode(xml);
      salida.add(ArchiveFile.bytes(entry.name, datos));
    } else {
      salida.add(ArchiveFile.bytes(entry.name, entry.content));
    }
  }

  return ZipEncoder().encodeBytes(salida);
}

class ContratoPrestamoGuardado {
  const ContratoPrestamoGuardado({
    required this.id,
    required this.pdf,
    this.creadoEn = '',
  });

  final String id;

  /// Base64 del archivo (PDF o DOCX). El nombre histórico es pdf.
  final String pdf;
  final String creadoEn;

  bool get tieneArchivo => pdf.length >= 100;
  bool get tienePdf => tieneArchivo;
  Uint8List get bytesPdf => base64Decode(pdf);
  bool get esArchivoPdf => esPdf(bytesPdf);
  bool get esArchivoDocx => esDocx(bytesPdf);
}

Future<ContratoPrestamoGuardado?> leerContratoPrestamo(
  String prestamoId,
) async {
  final filas = await Supabase.instance.client
      .from('contratos_prestamo')
      .select('id, archivo_pdf, creado_en')
      .eq('prestamo_id', prestamoId)
      .limit(1);
  if ((filas as List).isEmpty) return null;
  final f = filas.first;
  return ContratoPrestamoGuardado(
    id: (f['id'] ?? '').toString(),
    pdf: (f['archivo_pdf'] ?? '').toString(),
    creadoEn: (f['creado_en'] ?? '').toString(),
  );
}

Future<void> guardarContratoPrestamoPdf({
  required String prestamoId,
  required Uint8List pdf,
}) => guardarContratoPrestamoArchivo(prestamoId: prestamoId, archivo: pdf);

Future<void> guardarContratoPrestamoArchivo({
  required String prestamoId,
  required Uint8List archivo,
}) async {
  final error = errorArchivoContratoFirmado(archivo);
  if (error != null) throw StateError(error);
  final contenido = base64Encode(archivo);
  final existente = await leerContratoPrestamo(prestamoId);
  if (existente == null) {
    await Supabase.instance.client.from('contratos_prestamo').insert({
      'prestamo_id': prestamoId,
      'archivo_pdf': contenido,
    });
  } else {
    await Supabase.instance.client
        .from('contratos_prestamo')
        .update({'archivo_pdf': contenido})
        .eq('id', existente.id);
  }
  final actual = {...prestamosConContrato.value, prestamoId};
  prestamosConContrato.value = actual;
}

/// Guarda el contrato (PDF/Word). Si el préstamo estaba incompleto, crea las
/// cuotas y lo pasa a activo.
Future<void> completarPrestamoConContrato({
  required Prestamo prestamo,
  required Uint8List archivo,
}) async {
  await guardarContratoPrestamoArchivo(
    prestamoId: prestamo.id,
    archivo: archivo,
  );

  if (prestamo.estado != EstadoPrestamo.pendienteContrato) {
    return;
  }

  final usuario = Supabase.instance.client.auth.currentUser;
  if (usuario == null) {
    throw StateError('Inicia sesión para completar el préstamo.');
  }

  final emision = parseFecha(prestamo.fecha) ?? DateTime.now();
  final n = prestamo.numeroCuotas > 0
      ? prestamo.numeroCuotas
      : prestamo.cuotas.length;
  final letras = letrasDelPrestamo(
    monto: prestamo.monto,
    tasa: prestamo.tasa,
    cuotas: n,
    frecuencia: prestamo.frecuencia,
    emision: emision,
  );
  if (letras.isEmpty) {
    throw StateError('No se pudieron armar las cuotas del préstamo.');
  }

  final db = Supabase.instance.client;
  if (prestamo.cuotas.isEmpty) {
    final filasCuotas = [
      for (final letra in letras)
        {
          'usuario_id': usuario.id,
          'prestamo_id': prestamo.id,
          'numero_cuota': letra.numero,
          'fecha_vencimiento': fechaHoraSql(letra.fecha),
          'monto_programado': letra.monto,
          'estado_cuota': 'pendiente',
        },
    ];
    final guardadas = await db
        .from('cuotas')
        .insert(filasCuotas)
        .select('id, numero_cuota');
    final idPorNumero = <int, String>{
      for (final fila in (guardadas as List))
        (fila['numero_cuota'] as num).toInt(): fila['id'].toString(),
    };
    prestamo.cuotas
      ..clear()
      ..addAll([
        for (final letra in letras)
          Cuota(
            id: idPorNumero[letra.numero],
            numero: letra.numero,
            fecha: fechaHoraTexto(letra.fecha),
            monto: letra.monto,
            estado: EstadoCuota.pendiente,
          ),
      ]);
  }

  await db
      .from('prestamos')
      .update({'estado_prestamo': 'activo'})
      .eq('id', prestamo.id)
      .eq('usuario_id', usuario.id);

  prestamo.estado = EstadoPrestamo.activo;
  store.refrescarPrestamos();
}

Future<ContratoPrestamoGuardado?> leerContratoPrestamoAdmin(
  String prestamoId,
) async {
  try {
    final r = await Supabase.instance.client.rpc(
      'contrato_prestamo_admin',
      params: {'p_prestamo_id': prestamoId},
    );
    if (r == null || r == 'null') return null;
    final mapa = r is String ? jsonDecode(r) : r;
    if (mapa is! Map) return null;
    final pdf = (mapa['archivo_pdf'] ?? '').toString();
    if (pdf.length < 100) return null;
    return ContratoPrestamoGuardado(
      id: (mapa['id'] ?? '').toString(),
      pdf: pdf,
      creadoEn: (mapa['creado_en'] ?? '').toString(),
    );
  } catch (e) {
    debugPrint('No se pudo leer el contrato (admin): $e');
    return null;
  }
}
