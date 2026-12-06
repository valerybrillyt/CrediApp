import 'dart:convert';
import 'dart:typed_data';

import 'package:supabase_flutter/supabase_flutter.dart';

/// Foto del DNI o del carné de extranjería, guardada en Supabase.
class DocumentoCliente {
  const DocumentoCliente({
    required this.id,
    required this.tipo,
    required this.contenido,
  });

  final String id;
  final String tipo;
  final String contenido;

  Uint8List get bytes => base64Decode(contenido);

  String get etiqueta => tipo == 'carnet' ? 'Carné de extranjería' : 'DNI';
}

String etiquetaDocumento(String valor) {
  final texto = valor.trim();
  if (RegExp(r'^\d{8}$').hasMatch(texto)) return 'DNI $texto';
  if (texto.isEmpty) return 'Sin documento';
  return 'Carné $texto';
}

String? validarNumeroDocumento(
  String tipo,
  String valor, {
  bool repetido = false,
}) {
  final texto = valor.trim();
  if (tipo == 'carnet') {
    if (!RegExp(r'^[A-Za-z0-9]{9}$').hasMatch(texto)) {
      return 'El carné de extranjería tiene 9 caracteres';
    }
  } else if (!RegExp(r'^\d{8}$').hasMatch(texto)) {
    return 'El DNI debe tener 8 dígitos';
  }
  if (repetido) return 'Ese documento ya está registrado';
  return null;
}

const fotosDocumentoMinimo = 2;
const fotosDocumentoMaximo = 2;

/// Solo las dos caras del documento: cara 1 y cara 2.
String? validarArchivosDocumento({required int fotos}) {
  if (fotos < fotosDocumentoMinimo) {
    return 'Faltan las dos caras del documento: cara 1 y cara 2.';
  }
  if (fotos > fotosDocumentoMaximo) {
    return 'Solo dos fotos: cara 1 y cara 2 del documento.';
  }
  return null;
}

bool esPdf(Uint8List bytes) =>
    bytes.length >= 4 &&
    bytes[0] == 0x25 &&
    bytes[1] == 0x50 &&
    bytes[2] == 0x44 &&
    bytes[3] == 0x46;

Future<void> guardarDocumentoCliente({
  required String clienteId,
  required String tipo,
  required Uint8List bytes,
}) async {
  if (bytes.length < 100 || bytes.length > (esPdf(bytes) ? 1400000 : 900000)) {
    throw StateError('foto');
  }
  await Supabase.instance.client.from('documentos_cliente').insert({
    'cliente_id': clienteId,
    'tipo': tipo == 'carnet' ? 'carnet' : 'dni',
    'contenido': base64Encode(bytes),
  });
}

Future<List<DocumentoCliente>> leerDocumentosCliente(String clienteId) async {
  final filas = await Supabase.instance.client
      .from('documentos_cliente')
      .select('id, tipo, contenido')
      .eq('cliente_id', clienteId)
      .order('creado_en');
  return (filas as List)
      .map(
        (fila) => DocumentoCliente(
          id: fila['id'].toString(),
          tipo: (fila['tipo'] ?? 'dni').toString(),
          contenido: (fila['contenido'] ?? '').toString(),
        ),
      )
      .where((documento) => documento.contenido.isNotEmpty)
      .toList();
}
