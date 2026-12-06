import 'package:flutter/material.dart';

enum EstadoPrestamo {
  pendienteContrato,
  activo,
  atrasado,
  cancelado,
  finalizado,
}

enum EstadoCuota { pendiente, pagada, vencida }

enum TipoAviso { vencida, porVencer, pago }

class Aviso {
  Aviso({
    required this.tipo,
    required this.texto,
    required this.fecha,
    this.leido = false,
  });

  final TipoAviso tipo;
  final String texto;
  final String fecha;
  bool leido;
}

class Cliente {
  Cliente({
    required this.id,
    required this.nombre,
    required this.dni,
    required this.telefono,
    required this.direccion,
    this.verificacion = 'verificado',
  });

  final String id;
  String nombre;
  final String dni;
  String telefono;
  String direccion;

  /// Revisión del documento hecha por el administrador:
  /// 'pendiente', 'verificado' o 'rechazado'. Sin esa revisión no se da préstamo.
  String verificacion;

  String get iniciales {
    final texto = nombre.trim();

    if (texto.isEmpty) return '?';

    final partes = texto.split(RegExp(r'\s+'));

    if (partes.length == 1) {
      return partes.first[0].toUpperCase();
    }

    return (partes[0][0] + partes[1][0]).toUpperCase();
  }
}

class Cuota {
  Cuota({
    required this.numero,
    required this.fecha,
    required this.monto,
    required this.estado,
    this.id,
    this.montoPagado = 0,
  });

  final String? id;
  final int numero;
  final String fecha;
  double monto;
  double montoPagado;
  EstadoCuota estado;

  double get saldoPendiente =>
      (monto - montoPagado).clamp(0.0, monto).toDouble();
}

class Prestamo {
  Prestamo({
    required this.id,
    required this.codigo,
    required this.clienteId,
    required this.monto,
    required this.tasa,
    required this.frecuencia,
    required this.fecha,
    required this.estado,
    required this.cuotas,
    int? numeroCuotas,
    List<String>? observaciones,
  }) : numeroCuotas = numeroCuotas ??
           (cuotas.isEmpty ? 0 : cuotas.length),
       observaciones = observaciones ?? [];

  final String id;
  final String codigo;
  final String clienteId;
  final double monto;
  final double tasa;
  final String frecuencia;
  final String fecha;
  EstadoPrestamo estado;
  final List<Cuota> cuotas;

  /// Cantidad de letras previstas. Sirve cuando el préstamo aún no tiene cuotas
  /// (pendiente de contrato) y después de activarlo coincide con [cuotas].length.
  final int numeroCuotas;
  final List<String> observaciones;

  double get saldo => cuotas.fold<double>(0, (s, c) => s + c.saldoPendiente);

  int get pagadas => cuotas.where((c) => c.estado == EstadoCuota.pagada).length;
}

/// La cuota que toca anotar: la de menor número que todavía tiene saldo.
Cuota? cuotaEnTurno(Prestamo prestamo) {
  final pendientes =
      prestamo.cuotas.where((c) => c.saldoPendiente > 0.001).toList()
        ..sort((a, b) => a.numero.compareTo(b.numero));
  if (pendientes.isEmpty) return null;
  return pendientes.first;
}

/// Un aviso por préstamo: la cuota que sigue y si ya venció.
class VencimientoPrestamo {
  const VencimientoPrestamo({
    required this.prestamo,
    required this.cuota,
    required this.vencido,
  });

  final Prestamo prestamo;
  final Cuota cuota;
  final bool vencido;
}

List<VencimientoPrestamo> vencimientosPorPrestamo(
  Iterable<Prestamo> prestamos,
) {
  final ahora = DateTime.now();
  final lista = <VencimientoPrestamo>[];
  for (final prestamo in prestamos) {
    if (prestamo.estado == EstadoPrestamo.cancelado ||
        prestamo.estado == EstadoPrestamo.finalizado ||
        prestamo.estado == EstadoPrestamo.pendienteContrato) {
      continue;
    }
    final cuota = cuotaEnTurno(prestamo);
    if (cuota == null) continue;
    final fecha = parseFecha(cuota.fecha);
    final vencido =
        cuota.estado == EstadoCuota.vencida ||
        (fecha != null && fecha.isBefore(ahora));
    lista.add(
      VencimientoPrestamo(prestamo: prestamo, cuota: cuota, vencido: vencido),
    );
  }
  lista.sort((a, b) {
    final fa = parseFecha(a.cuota.fecha) ?? DateTime(2100);
    final fb = parseFecha(b.cuota.fecha) ?? DateTime(2100);
    return fa.compareTo(fb);
  });
  return lista;
}

class Pago {
  Pago({
    required this.clienteNombre,
    required this.detalle,
    required this.fecha,
    required this.monto,
    this.prestamoId,
    this.cuotaNumero,
  });

  final String clienteNombre;
  final String detalle;
  final String fecha;
  final double monto;
  final String? prestamoId;
  final int? cuotaNumero;
}

class Recordatorio {
  Recordatorio({
    required this.titulo,
    required this.motivo,
    required this.fecha,
    required this.hora,
    this.cumplido = false,
    this.id,
    this.prestamoId,
  });

  final String? id;
  final String? prestamoId;
  final String titulo;
  final String motivo;
  final String fecha;
  final String hora;
  bool cumplido;
}

class AppStore extends ChangeNotifier {
  AppStore({
    this.nombre = '',
    this.correo = '',
    this.telefono = '',
    this.clave = '',
    bool datosDemo = false,
  }) {
    if (!datosDemo) {
      clientes.clear();
      prestamos.clear();
      pagos.clear();
      recordatorios.clear();
      avisos.clear();
    }
  }

  String nombre;
  String correo;
  String telefono;
  String clave;
  bool claveCorrecta(String v) => v == clave;

  void cambiarClave(String nueva) {
    clave = nueva;
    notifyListeners();
  }

  void cambiarCorreo(String nuevo) {
    correo = nuevo;
    notifyListeners();
  }

  final clientes = <Cliente>[
    Cliente(
      id: 'c1',
      nombre: 'Rosa Delgado Chávez',
      dni: '41782903',
      telefono: '+51 987 111 222',
      direccion: 'Jr. Los Pinos 120, Lima',
    ),
    Cliente(
      id: 'c2',
      nombre: 'Jorge Ramos Silva',
      dni: '45128911',
      telefono: '+51 999 220 110',
      direccion: 'Av. Colonial 450, Lima',
    ),
    Cliente(
      id: 'c3',
      nombre: 'Ana Quispe Mamani',
      dni: '40559812',
      telefono: '+51 988 300 441',
      direccion: 'Calle Unión 18, Callao',
    ),
    Cliente(
      id: 'c4',
      nombre: 'Luis Flores Paredes',
      dni: '43311220',
      telefono: '+51 977 654 009',
      direccion: 'Mz. B Lt. 4, San Juan',
    ),
  ];

  late final prestamos = <Prestamo>[
    Prestamo(
      id: 'p1',
      codigo: '0781',
      clienteId: 'c1',
      monto: 800,
      tasa: 5,
      frecuencia: 'Semanal',
      fecha: '21/09/2026',
      estado: EstadoPrestamo.activo,
      cuotas: [
        Cuota(
          numero: 5,
          fecha: '18/09',
          monto: 200,
          estado: EstadoCuota.pagada,
        ),
        Cuota(
          numero: 6,
          fecha: '25/09',
          monto: 200,
          estado: EstadoCuota.pendiente,
        ),
        Cuota(
          numero: 7,
          fecha: '02/10',
          monto: 200,
          estado: EstadoCuota.pendiente,
        ),
        Cuota(
          numero: 8,
          fecha: '09/10',
          monto: 200,
          estado: EstadoCuota.pendiente,
        ),
      ],
    ),
    Prestamo(
      id: 'p2',
      codigo: '0142',
      clienteId: 'c2',
      monto: 150,
      tasa: 8,
      frecuencia: 'Quincenal',
      fecha: '01/09/2026',
      estado: EstadoPrestamo.atrasado,
      cuotas: [
        Cuota(
          numero: 1,
          fecha: '15/09',
          monto: 80,
          estado: EstadoCuota.vencida,
        ),
        Cuota(
          numero: 2,
          fecha: '30/09',
          monto: 70,
          estado: EstadoCuota.pendiente,
        ),
      ],
    ),
    Prestamo(
      id: 'p3',
      codigo: '0090',
      clienteId: 'c3',
      monto: 500,
      tasa: 4,
      frecuencia: 'Mensual',
      fecha: '02/06/2026',
      estado: EstadoPrestamo.cancelado,
      cuotas: [
        Cuota(
          numero: 1,
          fecha: '02/07',
          monto: 250,
          estado: EstadoCuota.pagada,
        ),
        Cuota(
          numero: 2,
          fecha: '02/08',
          monto: 250,
          estado: EstadoCuota.pagada,
        ),
      ],
    ),
    Prestamo(
      id: 'p4',
      codigo: '0210',
      clienteId: 'c4',
      monto: 300,
      tasa: 6,
      frecuencia: 'Semanal',
      fecha: '10/09/2026',
      estado: EstadoPrestamo.atrasado,
      cuotas: [
        Cuota(
          numero: 1,
          fecha: '17/09',
          monto: 100,
          estado: EstadoCuota.vencida,
        ),
        Cuota(
          numero: 2,
          fecha: '24/09',
          monto: 100,
          estado: EstadoCuota.pendiente,
        ),
        Cuota(
          numero: 3,
          fecha: '01/10',
          monto: 100,
          estado: EstadoCuota.pendiente,
        ),
      ],
    ),
  ];

  final pagos = <Pago>[
    Pago(
      clienteNombre: 'Rosa Delgado Chávez',
      detalle: '21/09 · Cuota #05',
      fecha: '21/09/2026',
      monto: 200,
    ),
    Pago(
      clienteNombre: 'Ana Quispe Mamani',
      detalle: '02/08 · Cuota #02',
      fecha: '02/08/2026',
      monto: 250,
    ),
    Pago(
      clienteNombre: 'Ana Quispe Mamani',
      detalle: '02/07 · Cuota #01',
      fecha: '02/07/2026',
      monto: 250,
    ),
  ];

  final recordatorios = <Recordatorio>[
    Recordatorio(
      titulo: 'Rosa Delgado · #0781',
      motivo: 'Cuota próxima a vencer',
      fecha: '24/09/2026',
      hora: '09:00 a. m.',
    ),
    Recordatorio(
      titulo: 'Luis Flores · #0210',
      motivo: 'Cuota vencida',
      fecha: '22/09/2026',
      hora: '08:30 a. m.',
    ),
  ];

  final avisos = <Aviso>[
    Aviso(
      tipo: TipoAviso.porVencer,
      texto: 'Cuota #06 de Rosa Delgado vence el 25/09',
      fecha: '24/09/2026',
    ),
    Aviso(
      tipo: TipoAviso.vencida,
      texto: 'Cuota vencida de Luis Flores · préstamo #0210',
      fecha: '22/09/2026',
    ),
    Aviso(
      tipo: TipoAviso.pago,
      texto: 'Pago registrado: Jorge Ramos · S/ 150',
      fecha: '19/09/2026',
      leido: true,
    ),
  ];

  void marcarLeido(Aviso a) {
    a.leido = true;
    notifyListeners();
  }

  Cliente clienteDe(String id) => clientes.firstWhere((c) => c.id == id);

  List<Prestamo> prestamosDe(String clienteId) =>
      prestamos.where((p) => p.clienteId == clienteId).toList();

  String estadoCliente(Cliente c) {
    final lista = prestamosDe(c.id);
    if (lista.any((p) => p.estado == EstadoPrestamo.atrasado)) {
      return 'ATRASADO';
    }
    if (lista.any((p) => p.estado == EstadoPrestamo.activo)) return 'ACTIVO';
    if (lista.any((p) => p.estado == EstadoPrestamo.pendienteContrato)) {
      return 'INCOMPLETO';
    }
    if (lista.isEmpty ||
        lista.every(
          (p) =>
              p.estado == EstadoPrestamo.cancelado ||
              p.estado == EstadoPrestamo.finalizado,
        )) {
      return 'SIN PRÉST.';
    }
    return 'ACTIVO';
  }

  List<Pago> pagosEntre(DateTime? desde, DateTime? hasta) {
    final l = pagos.where((p) {
      if (desde == null && hasta == null) return true;
      final d = parseFecha(p.fecha);
      if (d == null) return false;
      if (desde != null && d.isBefore(desde)) return false;
      if (hasta != null && d.isAfter(hasta)) return false;
      return true;
    }).toList();
    l.sort(
      (a, b) => (parseFecha(b.fecha) ?? DateTime(2000)).compareTo(
        parseFecha(a.fecha) ?? DateTime(2000),
      ),
    );
    return l;
  }

  double get cobradoMes {
    final h = DateTime.now();
    return pagosEntre(
      DateTime(h.year, h.month, 1),
      DateTime(h.year, h.month + 1, 0),
    ).fold<double>(0, (s, p) => s + p.monto);
  }

  double get totalCobrado => pagos.fold<double>(0, (s, p) => s + p.monto);

  String get iniciales {
    final texto = nombre.trim();

    if (texto.isEmpty) return '?';

    final partes = texto
        .split(RegExp(r'\s+'))
        .where((parte) => parte.isNotEmpty)
        .toList();

    if (partes.isEmpty) return '?';

    if (partes.length == 1) {
      return partes.first[0].toUpperCase();
    }

    return (partes[0][0] + partes[1][0]).toUpperCase();
  }

  double get porCobrar => prestamos.fold(0, (s, p) => s + p.saldo);

  /// Máximo de un préstamo nuevo. No es un tope de toda la cartera.
  static const maximoPorPrestamo = 10000.0;

  int get cuotasVencidas => cuotasPorCobrar
      .where((e) => e.value.estado == EstadoCuota.vencida)
      .length;

  bool copiaLocal = false;
  int anotacionesPorSubir = 0;

  /// Cuotas de hoy o atrasadas. Es la lista que el prestamista anota en la calle.
  List<MapEntry<Prestamo, Cuota>> get paraAnotarHoy {
    final ahora = DateTime.now();
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    return cuotasPorCobrar.where((e) {
      final fecha = parseFecha(e.value.fecha);
      if (fecha == null) return false;
      final dia = DateTime(fecha.year, fecha.month, fecha.day);
      return !dia.isAfter(hoy);
    }).toList();
  }

  /// Saldo de cuotas que vencen hoy o que ya vencieron.
  double get porCobrarHoy {
    final ahora = DateTime.now();
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    var total = 0.0;
    for (final entrada in cuotasPorCobrar) {
      final fecha = parseFecha(entrada.value.fecha);
      if (fecha == null) continue;
      final dia = DateTime(fecha.year, fecha.month, fecha.day);
      if (!dia.isAfter(hoy)) total += entrada.value.saldoPendiente;
    }
    return double.parse(total.toStringAsFixed(2));
  }

  List<MapEntry<Prestamo, Cuota>> get cuotasPorCobrar {
    final l = <MapEntry<Prestamo, Cuota>>[];
    for (final p in prestamos.where(
      (p) => p.estado != EstadoPrestamo.cancelado,
    )) {
      for (final c in p.cuotas.where((c) => c.estado != EstadoCuota.pagada)) {
        l.add(MapEntry(p, c));
      }
    }
    l.sort((a, b) {
      final va = a.value.estado == EstadoCuota.vencida ? 0 : 1;
      final vb = b.value.estado == EstadoCuota.vencida ? 0 : 1;
      if (va != vb) return va.compareTo(vb);
      return ordenFecha(a.value.fecha).compareTo(ordenFecha(b.value.fecha));
    });
    return l;
  }

  List<MapEntry<Prestamo, Cuota>> get proximasCuotas {
    final vistos = <String>{};
    return cuotasPorCobrar.where((e) => vistos.add(e.key.id)).toList();
  }

  void actualizarPerfil({required String nombre, required String telefono}) {
    this.nombre = nombre;
    this.telefono = telefono;
    notifyListeners();
  }

  void agregarCliente(Cliente c) {
    clientes.insert(0, c);
    notifyListeners();
  }

  void quitarCliente(String id) {
    clientes.removeWhere((c) => c.id == id);
    notifyListeners();
  }

  void editarCliente(
    Cliente c, {
    required String telefono,
    required String direccion,
  }) {
    c.telefono = telefono;
    c.direccion = direccion;
    notifyListeners();
  }

  Prestamo registrarPrestamo({
    required String clienteId,
    required double monto,
    required double tasa,
    required int nCuotas,
    required String frecuencia,
    required String fecha,
    String? id,
    String? codigo,
    List<Cuota>? cuotasGeneradas,
    EstadoPrestamo estado = EstadoPrestamo.activo,
  }) {
    final cuota = nCuotas > 0 ? (monto * (1 + tasa / 100)) / nCuotas : 0.0;
    final cuotas = cuotasGeneradas ??
        (estado == EstadoPrestamo.pendienteContrato
            ? <Cuota>[]
            : List.generate(
                nCuotas,
                (i) => Cuota(
                  numero: i + 1,
                  fecha: 'C${i + 1}',
                  monto: double.parse(cuota.toStringAsFixed(2)),
                  estado: EstadoCuota.pendiente,
                ),
              ));
    final p = Prestamo(
      id: id ?? 'p${prestamos.length + 1}',
      codigo: codigo ?? (700 + prestamos.length).toString().padLeft(4, '0'),
      clienteId: clienteId,
      monto: monto,
      tasa: tasa,
      frecuencia: frecuencia,
      fecha: fecha,
      estado: estado,
      cuotas: cuotas,
      numeroCuotas: nCuotas,
    );
    prestamos.insert(0, p);
    notifyListeners();
    return p;
  }

  void refrescarPrestamos() => notifyListeners();

  void aplicarAbono(Cuota cuota, double monto) {
    cuota.montoPagado = (cuota.montoPagado + monto)
        .clamp(0.0, cuota.monto)
        .toDouble();
    if (cuota.saldoPendiente <= 0.001) cuota.estado = EstadoCuota.pagada;
    notifyListeners();
  }

  void registrarPago(
    Prestamo prestamo,
    Cuota cuota,
    double monto,
    String fecha,
  ) {
    cuota.estado = EstadoCuota.pagada;
    if (prestamo.cuotas.every((c) => c.estado == EstadoCuota.pagada)) {
      prestamo.estado = EstadoPrestamo.cancelado;
    } else if (prestamo.cuotas.any((c) => c.estado == EstadoCuota.vencida)) {
      prestamo.estado = EstadoPrestamo.atrasado;
    } else {
      prestamo.estado = EstadoPrestamo.activo;
    }
    pagos.insert(
      0,
      Pago(
        clienteNombre: clienteDe(prestamo.clienteId).nombre,
        detalle: '$fecha · Cuota #${cuota.numero.toString().padLeft(2, '0')}',
        fecha: fecha,
        monto: monto,
      ),
    );

    avisos.insert(
      0,
      Aviso(
        tipo: TipoAviso.pago,
        texto:
            'Pago registrado: ${clienteDe(prestamo.clienteId).nombre} · ${soles(monto)}',
        fecha: fecha,
      ),
    );
    notifyListeners();
  }

  void agregarRecordatorio(Recordatorio r) {
    recordatorios.insert(0, r);
    notifyListeners();
  }

  void reemplazarRecordatorio(Recordatorio viejo, Recordatorio nuevo) {
    final i = recordatorios.indexOf(viejo);
    if (i < 0) {
      recordatorios.insert(0, nuevo);
    } else {
      recordatorios[i] = nuevo;
    }
    notifyListeners();
  }

  void eliminarRecordatorio(Recordatorio r) {
    recordatorios.remove(r);
    notifyListeners();
  }

  void alternarCumplido(Recordatorio r) {
    r.cumplido = !r.cumplido;
    notifyListeners();
  }

  void agregarObservacion(Prestamo p, String texto) {
    p.observaciones.insert(0, texto);
    notifyListeners();
  }

  void notificarCambios() {
    notifyListeners();
  }

  IndicadoresCartera get indicadoresCartera => IndicadoresCartera.desde(this);
}

/// true = pagó después del vencimiento de la cuota; false = a tiempo; null = no comparable.
bool? pagoFueConRetraso(Pago pago, Prestamo? prestamo) {
  if (prestamo == null || pago.cuotaNumero == null) return null;
  Cuota? cuota;
  for (final c in prestamo.cuotas) {
    if (c.numero == pago.cuotaNumero) {
      cuota = c;
      break;
    }
  }
  if (cuota == null) return null;
  final fechaPago = parseFecha(pago.fecha);
  final fechaVence = parseFecha(cuota.fecha);
  if (fechaPago == null || fechaVence == null) return null;
  final diaPago = DateTime(fechaPago.year, fechaPago.month, fechaPago.day);
  final diaVence = DateTime(fechaVence.year, fechaVence.month, fechaVence.day);
  return diaPago.isAfter(diaVence);
}

/// true = cerró a tiempo; false = con retraso; null = no comparable.
bool? cuotaPagadaATiempo(
  Cuota cuota,
  Prestamo prestamo,
  Iterable<Pago> pagos,
) {
  if (cuota.estado != EstadoCuota.pagada) return null;
  final vence = parseFecha(cuota.fecha);
  if (vence == null) return null;
  final abonos = pagos
      .where(
        (pg) => pg.prestamoId == prestamo.id && pg.cuotaNumero == cuota.numero,
      )
      .map((pg) => parseFecha(pg.fecha))
      .whereType<DateTime>();
  if (abonos.isEmpty) return null;
  final ultimo = abonos.reduce((a, b) => a.isAfter(b) ? a : b);
  final diaUltimo = DateTime(ultimo.year, ultimo.month, ultimo.day);
  final diaVence = DateTime(vence.year, vence.month, vence.day);
  return !diaUltimo.isAfter(diaVence);
}

/// Cifras de cartera para que el prestamista decida cobros y riesgo.
class IndicadoresCartera {
  const IndicadoresCartera({
    required this.creditosEnCurso,
    required this.creditosAlDia,
    required this.creditosEnAtraso,
    required this.cuotasVencidasPendientes,
    required this.montoEnMora,
    required this.clientesEnMora,
    required this.letrasPagadasATiempo,
    required this.letrasPagadasConRetraso,
    required this.porCobrarHoy,
    required this.cobradoMes,
  });

  final int creditosEnCurso;
  final int creditosAlDia;
  final int creditosEnAtraso;
  final int cuotasVencidasPendientes;
  final double montoEnMora;
  final int clientesEnMora;
  final int letrasPagadasATiempo;
  final int letrasPagadasConRetraso;
  final double porCobrarHoy;
  final double cobradoMes;

  /// 0–100. Solo letras comparables (a tiempo + con retraso).
  double get porcentajePuntualidad {
    final total = letrasPagadasATiempo + letrasPagadasConRetraso;
    if (total == 0) return 0;
    return (letrasPagadasATiempo * 100) / total;
  }

  factory IndicadoresCartera.desde(AppStore store) {
    var enCurso = 0;
    var alDia = 0;
    var enAtraso = 0;
    var cuotasVencidas = 0;
    var mora = 0.0;
    final clientesMora = <String>{};
    var aTiempo = 0;
    var conRetraso = 0;

    for (final p in store.prestamos) {
      if (p.estado == EstadoPrestamo.cancelado) continue;

      final vigente =
          p.estado == EstadoPrestamo.activo ||
          p.estado == EstadoPrestamo.atrasado;
      if (vigente) {
        enCurso++;
        if (p.estado == EstadoPrestamo.atrasado) {
          enAtraso++;
          clientesMora.add(p.clienteId);
        } else {
          alDia++;
        }
      }

      for (final c in p.cuotas) {
        if (c.estado == EstadoCuota.vencida && c.saldoPendiente > 0.001) {
          cuotasVencidas++;
          mora += c.saldoPendiente;
          clientesMora.add(p.clienteId);
        }
        final puntual = cuotaPagadaATiempo(c, p, store.pagos);
        if (puntual == true) {
          aTiempo++;
        } else if (puntual == false) {
          conRetraso++;
        }
      }
    }

    return IndicadoresCartera(
      creditosEnCurso: enCurso,
      creditosAlDia: alDia,
      creditosEnAtraso: enAtraso,
      cuotasVencidasPendientes: cuotasVencidas,
      montoEnMora: double.parse(mora.toStringAsFixed(2)),
      clientesEnMora: clientesMora.length,
      letrasPagadasATiempo: aTiempo,
      letrasPagadasConRetraso: conRetraso,
      porCobrarHoy: store.porCobrarHoy,
      cobradoMes: store.cobradoMes,
    );
  }
}

String soles(num valor) {
  final texto = valor.toStringAsFixed(valor % 1 == 0 ? 0 : 2);
  final partes = texto.split('.');
  final entero = partes.first.replaceAllMapped(
    RegExp(r'(\d)(?=(\d{3})+(?!\d))'),
    (m) => '${m[1]},',
  );
  return partes.length == 1 ? 'S/ $entero' : 'S/ $entero.${partes[1]}';
}

final AppStore _storeRosa = AppStore(
  nombre: 'Rosa Delgado Chávez',
  correo: 'rosa.delgado@prestamosya.pe',
  telefono: '+51 987 654 321',
  clave: '12345678',
  datosDemo: true,
);

final Map<String, AppStore> _storesPorUsuario = {};

AppStore _storeActual = _storeRosa;

AppStore get store => _storeActual;

void seleccionarStoreParaUsuario(String correo) {
  final email = correo.trim().toLowerCase();

  if (email == 'rosa.delgado@prestamosya.pe') {
    _storeActual = _storeRosa;
  } else {
    _storeActual = _storesPorUsuario.putIfAbsent(
      email,
      () => AppStore(nombre: '', correo: email, telefono: '', clave: ''),
    );
  }
}

String etiquetaEstado(EstadoPrestamo e) {
  switch (e) {
    case EstadoPrestamo.pendienteContrato:
      return 'INCOMPLETO';

    case EstadoPrestamo.activo:
      return 'ACTIVO';

    case EstadoPrestamo.atrasado:
      return 'ATRASADO';

    case EstadoPrestamo.cancelado:
      return 'CANCELADO';

    case EstadoPrestamo.finalizado:
      return 'FINALIZADO';
  }
}

String? vNombre(String? v) {
  final nombre = (v ?? '').trim();

  if (nombre.isEmpty) {
    return 'Ingresa tu nombre completo';
  }

  if (nombre.length < 3) {
    return 'El nombre debe tener al menos 3 caracteres';
  }

  final nombreValido = RegExp(
    r"^[a-zA-ZáéíóúÁÉÍÓÚüÜñÑ]+(?:[\s'-][a-zA-ZáéíóúÁÉÍÓÚüÜñÑ]+)*$",
  ).hasMatch(nombre);

  if (!nombreValido) {
    return 'El nombre solo debe contener letras';
  }

  return null;
}

String? vTelefono(String? v) {
  final d = (v ?? '').replaceAll(RegExp(r'\D'), '');
  final ok = d.length == 9 || (d.length == 11 && d.startsWith('51'));
  return ok ? null : 'Teléfono inválido (9 dígitos)';
}

String? vCorreo(String? v) =>
    RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$').hasMatch((v ?? '').trim())
    ? null
    : 'Correo inválido';

String? vClaveNueva(String? v) {
  final t = v ?? '';
  if (t.length < 8) return 'Mínimo 8 caracteres';
  if (!RegExp(r'[A-Z]').hasMatch(t)) return 'Incluye una mayúscula';
  if (!RegExp(r'\d').hasMatch(t)) return 'Incluye un número';
  if (!RegExp(r'[^A-Za-z0-9]').hasMatch(t)) return 'Incluye un símbolo';
  return null;
}

int ordenFecha(String f) {
  final m = RegExp(r'^(\d{1,2})/(\d{1,2})').firstMatch(f);
  if (m == null) return 9999;
  return int.parse(m.group(2)!) * 100 + int.parse(m.group(1)!);
}

String hoyTexto() {
  final d = DateTime.now();
  return '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';
}

DateTime? parseFecha(String f) {
  final m = RegExp(
    r'^(\d{1,2})[/-](\d{1,2})[/-](\d{4})(?:[ T](\d{1,2}):(\d{2}))?',
  ).firstMatch(f.trim());
  if (m == null) return null;
  return DateTime(
    int.parse(m.group(3)!),
    int.parse(m.group(2)!),
    int.parse(m.group(1)!),
    m.group(4) == null ? 0 : int.parse(m.group(4)!),
    m.group(5) == null ? 0 : int.parse(m.group(5)!),
  );
}

/// El plazo cierra al terminar el día. La hora del préstamo solo recuerda.
bool plazoCerrado(DateTime vence, DateTime ahora) {
  final dia = DateTime(vence.year, vence.month, vence.day);
  final hoy = DateTime(ahora.year, ahora.month, ahora.day);
  return dia.isBefore(hoy);
}

String fechaTexto(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year}';

String fechaHoraTexto(DateTime d) =>
    '${fechaTexto(d)} ${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

/// Hora de Lima, para que el vencimiento no se corra al guardarse.
String fechaHoraSql(DateTime d) {
  final local = DateTime(d.year, d.month, d.day, d.hour, d.minute);
  final texto = local.toIso8601String().split('.').first;
  return '$texto-05:00';
}
