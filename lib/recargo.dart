import 'data.dart';

/// S/ 10 por cada semana de atraso. El primer día ya cuenta como una semana.
const double recargoPorSemana = 10;

int semanasDeAtraso(DateTime vence, DateTime pago) {
  final dias = DateTime(
    pago.year,
    pago.month,
    pago.day,
  ).difference(DateTime(vence.year, vence.month, vence.day)).inDays;
  // El mismo día no hay atraso: el plazo cierra al terminar el día.
  if (dias <= 0) return 0;
  final semanas = dias ~/ 7;
  if (semanas == 0) return 1;
  return semanas;
}

double recargoSugerido(DateTime vence, DateTime pago) =>
    semanasDeAtraso(vence, pago) * recargoPorSemana;

/// La fecha del cobro no trae hora. El mismo día se compara con ahora;
/// un día posterior se toma al final de esa fecha.
DateTime momentoDelCobro({
  required DateTime vence,
  required DateTime diaPago,
  required DateTime ahora,
}) {
  final dia = DateTime(diaPago.year, diaPago.month, diaPago.day);
  final diaVence = DateTime(vence.year, vence.month, vence.day);
  final hoy = DateTime(ahora.year, ahora.month, ahora.day);
  if (dia.isAtSameMomentAs(hoy)) return ahora;
  if (dia.isAfter(diaVence))
    return DateTime(dia.year, dia.month, dia.day, 23, 59);
  return vence;
}

bool clienteConCuotaVencida(
  Iterable<Prestamo> prestamos,
  String clienteId,
  DateTime ahora,
) {
  for (final prestamo in prestamos) {
    if (prestamo.clienteId != clienteId) continue;
    if (prestamo.estado == EstadoPrestamo.cancelado ||
        prestamo.estado == EstadoPrestamo.finalizado ||
        prestamo.estado == EstadoPrestamo.pendienteContrato) {
      continue;
    }
    for (final cuota in prestamo.cuotas) {
      if (cuota.saldoPendiente <= 0.001) continue;
      final fecha = parseFecha(cuota.fecha);
      if (fecha != null) {
        if (plazoCerrado(fecha, ahora)) return true;
        continue;
      }
      if (cuota.estado == EstadoCuota.vencida) return true;
    }
  }
  return false;
}

/// Un cliente puede tener a lo sumo dos préstamos vigentes a la vez.
const int maximoPrestamosPorCliente = 2;

bool prestamoVigente(Prestamo p) =>
    p.estado == EstadoPrestamo.activo || p.estado == EstadoPrestamo.atrasado;

/// Ocupa cupo del máximo (2): vigentes o aún sin contrato.
bool prestamoOcupaCupo(Prestamo p) =>
    prestamoVigente(p) || p.estado == EstadoPrestamo.pendienteContrato;

/// Préstamos vigentes del cliente, del primero que se le dio al último.
/// La lista de la app viene del más nuevo al más viejo, por eso se invierte.
List<Prestamo> prestamosVigentesDe(
  Iterable<Prestamo> prestamos,
  String clienteId,
) => prestamos
    .where((p) => p.clienteId == clienteId && prestamoVigente(p))
    .toList()
    .reversed
    .toList();

List<Prestamo> prestamosQueOcupanCupoDe(
  Iterable<Prestamo> prestamos,
  String clienteId,
) => prestamos
    .where((p) => p.clienteId == clienteId && prestamoOcupaCupo(p))
    .toList();

/// 1 para el primero, 2 para el segundo. 0 si ya no está vigente.
int ordenDelPrestamo(Iterable<Prestamo> prestamos, Prestamo prestamo) {
  final i = prestamosVigentesDe(
    prestamos,
    prestamo.clienteId,
  ).indexOf(prestamo);
  return i < 0 ? 0 : i + 1;
}

/// Mensaje si el administrador todavía no verificó el documento del cliente.
/// null si ya está verificado.
String? errorVerificacionCliente(String verificacion) {
  if (verificacion == 'verificado') return null;
  if (verificacion == 'rechazado') {
    return 'El administrador rechazó el documento de este cliente. No se le puede dar un préstamo.';
  }
  return 'Este cliente todavía no está verificado. El administrador debe revisar su documento antes de darle un préstamo.';
}

/// Mensaje si ya no se le puede dar otro préstamo; null si puede.
String? errorLimitePrestamos(Iterable<Prestamo> prestamos, String clienteId) {
  final ocupados = prestamosQueOcupanCupoDe(prestamos, clienteId).length;
  if (ocupados < maximoPrestamosPorCliente) return null;
  return 'Este cliente ya tiene $ocupados préstamos en curso o incompletos (el máximo es $maximoPrestamosPorCliente). Completa el contrato o termina de cobrar uno antes de dar otro.';
}
