import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

/// API de identidad desplegado. Override: `--dart-define=IDENTIDAD_API_URL=...`
const identidadApiUrlDesplegada = 'http://34.237.18.97:4600';
const _identidadApiUrlDefine = String.fromEnvironment('IDENTIDAD_API_URL');

/// Misma publishable key de Supabase / `API_KEY` en `api-identidad/.env`.
const identidadApiKey = String.fromEnvironment(
  'IDENTIDAD_API_KEY',
  defaultValue: 'sb_publishable_7krO34CKxmKQxdYeQwtbxQ_DOnd1xrG',
);

String identidadApiBaseUrl() {
  if (_identidadApiUrlDefine.isNotEmpty) return _identidadApiUrlDefine;
  return identidadApiUrlDesplegada;
}

class PersonaIdentidad {
  const PersonaIdentidad({
    required this.tipo,
    required this.numero,
    required this.nombres,
    required this.apellidoPaterno,
    required this.apellidoMaterno,
    required this.nombreCompleto,
    required this.telefono,
    required this.direccion,
    required this.estado,
  });

  final String tipo;
  final String numero;
  final String nombres;
  final String apellidoPaterno;
  final String apellidoMaterno;
  final String nombreCompleto;
  final String telefono;
  final String direccion;
  final String estado;

  factory PersonaIdentidad.fromJson(Map<String, dynamic> json) {
    return PersonaIdentidad(
      tipo: (json['tipo'] ?? '').toString(),
      numero: (json['numero'] ?? '').toString(),
      nombres: (json['nombres'] ?? '').toString(),
      apellidoPaterno: (json['apellidoPaterno'] ?? '').toString(),
      apellidoMaterno: (json['apellidoMaterno'] ?? '').toString(),
      nombreCompleto: (json['nombreCompleto'] ?? '').toString(),
      telefono: (json['telefono'] ?? '').toString(),
      direccion: (json['direccion'] ?? '').toString(),
      estado: (json['estado'] ?? '').toString(),
    );
  }
}

class IdentidadApiException implements Exception {
  IdentidadApiException(this.mensaje, {this.codigo});

  final String mensaje;
  final int? codigo;

  @override
  String toString() => mensaje;
}

/// Consulta el mock de identidad (tipo + número de documento).
Future<PersonaIdentidad> consultarIdentidad({
  required String tipo,
  required String numero,
  http.Client? client,
}) async {
  final httpClient = client ?? http.Client();
  final cerrar = client == null;
  final uri = Uri.parse(
    '${identidadApiBaseUrl()}/api/v1/identidad',
  ).replace(
    queryParameters: {
      'tipo': tipo.trim().toLowerCase(),
      'numero': numero.trim(),
    },
  );

  try {
    final respuesta = await httpClient
        .get(
          uri,
          headers: {
            'Accept': 'application/json',
            'x-api-key': identidadApiKey,
          },
        )
        .timeout(const Duration(seconds: 12));

    Map<String, dynamic> cuerpo = {};
    if (respuesta.body.isNotEmpty) {
      try {
        final decodificado = jsonDecode(respuesta.body);
        if (decodificado is Map<String, dynamic>) {
          cuerpo = decodificado;
        }
      } catch (_) {}
    }

    final mensajeApi = (cuerpo['mensaje'] ?? '').toString().trim();

    if (respuesta.statusCode == 200 && cuerpo['encontrado'] == true) {
      return PersonaIdentidad.fromJson(cuerpo);
    }
    if (respuesta.statusCode == 404) {
      throw IdentidadApiException(
        mensajeApi.isEmpty
            ? 'No se encontró una persona con ese documento'
            : mensajeApi,
        codigo: 404,
      );
    }
    if (respuesta.statusCode == 401) {
      throw IdentidadApiException(
        mensajeApi.isEmpty
            ? 'La clave del servicio de identidad no es válida'
            : mensajeApi,
        codigo: 401,
      );
    }
    if (respuesta.statusCode == 400) {
      throw IdentidadApiException(
        mensajeApi.isEmpty
            ? 'Revisa el tipo y el número de documento'
            : mensajeApi,
        codigo: 400,
      );
    }
    throw IdentidadApiException(
      mensajeApi.isEmpty
          ? 'No se pudo consultar el servicio de identidad'
          : mensajeApi,
      codigo: respuesta.statusCode,
    );
  } on IdentidadApiException {
    rethrow;
  } on SocketException {
    throw IdentidadApiException(
      'No hay conexión con el servicio de identidad. ¿Está corriendo el API?',
    );
  } on http.ClientException {
    throw IdentidadApiException(
      'No hay conexión con el servicio de identidad. ¿Está corriendo el API?',
    );
  } on TimeoutException {
    throw IdentidadApiException(
      'El servicio de identidad tardó demasiado en responder',
    );
  } catch (_) {
    throw IdentidadApiException(
      'No se pudo consultar el servicio de identidad',
    );
  } finally {
    if (cerrar) httpClient.close();
  }
}
