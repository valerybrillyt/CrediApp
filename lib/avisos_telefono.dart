import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:timezone/data/latest.dart' as datos_zona;
import 'package:timezone/timezone.dart' as tz;

import 'data.dart';

/// Aviso del teléfono. No lleva nombre del cliente ni monto.
enum TonoAviso { vencida, hoy, pronto }

class AvisoProgramado {
  const AvisoProgramado({required this.dia, required this.tono});

  final DateTime dia;
  final TonoAviso tono;

  int get id => dia.year * 10000 + dia.month * 100 + dia.day;

  String get titulo {
    switch (tono) {
      case TonoAviso.vencida:
        return 'Cuotas vencidas';
      case TonoAviso.hoy:
        return 'Cuotas de hoy';
      case TonoAviso.pronto:
        return 'Cuotas por vencer';
    }
  }

  String get cuerpo {
    switch (tono) {
      case TonoAviso.vencida:
        return 'Tienes cuotas vencidas por anotar.';
      case TonoAviso.hoy:
        return 'Hoy tienes cuotas por anotar.';
      case TonoAviso.pronto:
        return 'Hay cuotas que vencen pronto.';
    }
  }
}

int _rango(TonoAviso tono) {
  switch (tono) {
    case TonoAviso.vencida:
      return 3;
    case TonoAviso.hoy:
      return 2;
    case TonoAviso.pronto:
      return 1;
  }
}

/// Un aviso por día, a partir de la cuota que toca cobrar en cada préstamo.
List<AvisoProgramado> planAvisosTelefono({
  required Iterable<Prestamo> prestamos,
  required DateTime ahora,
  required int diasAviso,
}) {
  final hoy = DateTime(ahora.year, ahora.month, ahora.day);
  if (diasAviso < 0) return const [];
  final tonos = <DateTime, TonoAviso>{};

  void poner(DateTime dia, TonoAviso tono) {
    final clave = DateTime(dia.year, dia.month, dia.day);
    final previo = tonos[clave];
    if (previo == null || _rango(tono) > _rango(previo)) {
      tonos[clave] = tono;
    }
  }

  for (final prestamo in prestamos) {
    if (prestamo.estado == EstadoPrestamo.cancelado ||
        prestamo.estado == EstadoPrestamo.finalizado ||
        prestamo.estado == EstadoPrestamo.pendienteContrato) {
      continue;
    }
    final cuota = cuotaEnTurno(prestamo);
    if (cuota == null) continue;
    final fecha = parseFecha(cuota.fecha);
    if (fecha == null) continue;
    final dia = DateTime(fecha.year, fecha.month, fecha.day);
    final vencida = plazoCerrado(fecha, ahora);
    if (vencida) {
      for (var i = 0; i < 3; i++) {
        poner(hoy.add(Duration(days: i)), TonoAviso.vencida);
      }
      continue;
    }
    if (!dia.isBefore(hoy)) poner(dia, TonoAviso.hoy);
  }

  final lista =
      tonos.entries
          .map((e) => AvisoProgramado(dia: e.key, tono: e.value))
          .toList()
        ..sort((a, b) => a.dia.compareTo(b.dia));
  return lista;
}

final _plugin = FlutterLocalNotificationsPlugin();
bool _listo = false;

Future<void> prepararAvisosTelefono() async {
  if (kIsWeb || _listo) return;
  datos_zona.initializeTimeZones();
  tz.setLocalLocation(tz.getLocation('America/Lima'));
  await _plugin.initialize(
    settings: const InitializationSettings(
      android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      iOS: DarwinInitializationSettings(),
    ),
  );
  final android = _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  await android?.requestNotificationsPermission();
  await android?.requestExactAlarmsPermission();
  try {
    // Android fija la importancia de un canal cuando se crea y una
    // actualización no la cambia. Por eso hay un canal nuevo con
    // importancia máxima (el que hace que el aviso emerja) y se borra
    // el anterior para que no quede duplicado en los ajustes.
    await android?.deleteNotificationChannel(channelId: _canalAnterior);
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        _canalAvisos,
        'Cuotas',
        description: 'Aviso cuando hay cuotas por anotar',
        importance: Importance.max,
        playSound: true,
        enableVibration: true,
      ),
    );
  } catch (e) {
    debugPrint('No se pudo preparar el canal de avisos: $e');
  }
  _listo = true;
}

/// Fecha y hora elegidas en «Programar recordatorio».
DateTime? momentoRecordatorio(String fecha, String hora) {
  final dia = parseFecha(fecha);
  if (dia == null) return null;
  final match = RegExp(r'(\d{1,2}):(\d{2})(?::(\d{2}))?').firstMatch(hora);
  if (match == null) return null;
  var h = int.parse(match.group(1)!);
  final min = int.parse(match.group(2)!);
  final seg = match.group(3) == null ? 0 : int.parse(match.group(3)!);
  if (h > 23 || min > 59 || seg > 59) return null;
  final texto = hora.toLowerCase();
  final pm =
      texto.contains('p. m.') || texto.contains('p.m.') || texto.contains('pm');
  final am =
      texto.contains('a. m.') ||
      texto.contains('a.m.') ||
      RegExp(r'\bam\b').hasMatch(texto);
  if (pm && h < 12) h += 12;
  if (am && h == 12) h = 0;
  if (h > 23) return null;
  return DateTime(dia.year, dia.month, dia.day, h, min, seg);
}

int idDeRecordatorio(String id) {
  var hash = 0;
  for (final codigo in id.codeUnits) {
    hash = (hash * 31 + codigo) & 0x7fffffff;
  }
  return 500000000 + (hash % 100000000);
}

class AvisoEnHora {
  const AvisoEnHora({
    required this.id,
    required this.cuando,
    required this.titulo,
    required this.cuerpo,
  });

  final int id;
  final DateTime cuando;
  final String titulo;
  final String cuerpo;
}

/// Atajo para elegir cuándo suena un recordatorio.
class OpcionMomento {
  const OpcionMomento(this.etiqueta, this.cuando);

  final String etiqueta;
  final DateTime cuando;
}

DateTime _alMinuto(DateTime d) =>
    DateTime(d.year, d.month, d.day, d.hour, d.minute);

/// Momentos que se ofrecen con un toque. Solo salen los que todavía no pasaron.
/// Con [vence] (el vencimiento de una cuota) también se ofrece avisar antes.
List<OpcionMomento> opcionesDeMomento({
  required DateTime ahora,
  DateTime? vence,
}) {
  final lista = <OpcionMomento>[];
  void poner(String etiqueta, DateTime cuando, {bool exacto = false}) {
    final momento = exacto ? cuando : _alMinuto(cuando);
    if (momento.isAfter(ahora)) lista.add(OpcionMomento(etiqueta, momento));
  }

  if (vence != null) {
    poner('A la hora del préstamo', vence);
    poner('1 hora antes', vence.subtract(const Duration(hours: 1)));
    poner('3 horas antes', vence.subtract(const Duration(hours: 3)));
    poner('1 día antes', vence.subtract(const Duration(days: 1)));
    poner('2 días antes', vence.subtract(const Duration(days: 2)));
  }
  // El plazo puede ser dentro de una semana: igual se puede avisar enseguida.
  poner('En 5 segundos', ahora.add(const Duration(seconds: 5)), exacto: true);
  poner('En 2 minutos', ahora.add(const Duration(minutes: 2)), exacto: true);
  poner('En 1 hora', ahora.add(const Duration(hours: 1)));
  poner('Mañana 8:00', DateTime(ahora.year, ahora.month, ahora.day + 1, 8));
  return lista;
}

/// Los recordatorios pendientes se disparan a la hora guardada.
List<AvisoEnHora> avisosDeRecordatorios(
  Iterable<Recordatorio> lista,
  DateTime ahora,
) {
  final salida = <AvisoEnHora>[];
  for (final recordatorio in lista) {
    final id = recordatorio.id;
    if (recordatorio.cumplido || id == null || id.isEmpty) continue;
    final cuando = momentoRecordatorio(recordatorio.fecha, recordatorio.hora);
    if (cuando == null) continue;
    final recienPasado =
        !cuando.isAfter(ahora) &&
        ahora.difference(cuando) <= const Duration(minutes: 2);
    if (!cuando.isAfter(ahora) && !recienPasado) continue;
    final motivo = recordatorio.motivo.trim();
    salida.add(
      AvisoEnHora(
        id: idDeRecordatorio(id),
        cuando: cuando,
        titulo: motivo.isEmpty ? 'Recordatorio' : motivo,
        cuerpo: 'Es la hora del aviso que programaste.',
      ),
    );
  }
  return salida;
}

class _LetraDelDia {
  const _LetraDelDia({
    required this.prestamo,
    required this.cuota,
    required this.dia,
  });

  final Prestamo prestamo;
  final Cuota cuota;
  final DateTime dia;
}

/// Un solo aviso por día con todas las letras que vencen ese día (a las 8:00).
List<AvisoEnHora> avisosPorCuota(
  Iterable<Prestamo> prestamos,
  DateTime ahora, {
  Map<String, String> nombresClientes = const {},
}) {
  final hoy = DateTime(ahora.year, ahora.month, ahora.day);
  final porDia = <DateTime, List<_LetraDelDia>>{};

  for (final prestamo in prestamos) {
    if (prestamo.estado == EstadoPrestamo.cancelado ||
        prestamo.estado == EstadoPrestamo.finalizado ||
        prestamo.estado == EstadoPrestamo.pendienteContrato) {
      continue;
    }
    for (final cuota in prestamo.cuotas) {
      if (cuota.saldoPendiente <= 0.001) continue;
      final vence = parseFecha(cuota.fecha);
      if (vence == null || plazoCerrado(vence, ahora)) continue;
      final dia = DateTime(vence.year, vence.month, vence.day);
      porDia
          .putIfAbsent(dia, () => [])
          .add(_LetraDelDia(prestamo: prestamo, cuota: cuota, dia: dia));
    }
  }

  final dias = porDia.keys.toList()..sort();
  final salida = <AvisoEnHora>[];
  for (final dia in dias) {
    final cuando = DateTime(dia.year, dia.month, dia.day, 8);
    if (!cuando.isAfter(ahora)) continue;
    final letras = porDia[dia]!
      ..sort((a, b) {
        final porCodigo = a.prestamo.codigo.compareTo(b.prestamo.codigo);
        if (porCodigo != 0) return porCodigo;
        return a.cuota.numero.compareTo(b.cuota.numero);
      });
    final esHoy = dia == hoy;
    final lineas = letras.map((l) {
      final nombre =
          (nombresClientes[l.prestamo.clienteId] ?? 'Cliente').trim();
      return '$nombre · #${l.prestamo.codigo} · Cuota ${l.cuota.numero}';
    }).toList();
    final n = lineas.length;
    salida.add(
      AvisoEnHora(
        id: idDeDiaLetras(dia),
        cuando: cuando,
        titulo: esHoy ? 'Letras de hoy' : 'Letras del ${fechaTexto(dia)}',
        cuerpo: n == 1
            ? '1 letra: ${lineas.first}'
            : '$n letras: ${lineas.join('; ')}',
      ),
    );
  }
  return salida;
}

/// Id estable de la notificación diaria de letras (una por fecha).
int idDeDiaLetras(DateTime dia) =>
    700000000 + dia.year * 10000 + dia.month * 100 + dia.day;

/// Conservado por compatibilidad con pruebas/códigos antiguos.
int idDeCuota(String prestamoId, int numero, [String marca = '']) {
  var hash = 0;
  for (final codigo in '$prestamoId:$numero:$marca'.codeUnits) {
    hash = (hash * 31 + codigo) & 0x7fffffff;
  }
  return 600000000 + (hash % 100000000);
}

/// Hora a la que sale el aviso diario de cuotas (por defecto 8:00).
class HoraAviso {
  const HoraAviso(this.hora, this.minuto);

  final int hora;
  final int minuto;

  static const predeterminada = HoraAviso(8, 0);
}

const _claveHoraAviso = 'crediapp_hora_aviso';

Future<HoraAviso> leerHoraAviso() async {
  try {
    final prefs = await SharedPreferences.getInstance();
    final texto = prefs.getString(_claveHoraAviso);
    if (texto == null) return HoraAviso.predeterminada;
    final partes = texto.split(':');
    final h = int.tryParse(partes.first);
    final m = int.tryParse(partes.length > 1 ? partes[1] : '');
    if (h == null || m == null || h < 0 || h > 23 || m < 0 || m > 59) {
      return HoraAviso.predeterminada;
    }
    return HoraAviso(h, m);
  } catch (_) {
    return HoraAviso.predeterminada;
  }
}

Future<void> guardarHoraAviso(HoraAviso hora) async {
  final prefs = await SharedPreferences.getInstance();
  await prefs.setString(_claveHoraAviso, '${hora.hora}:${hora.minuto}');
}

const _canalAnterior = 'crediapp_cuotas';
const _canalAvisos = 'crediapp_avisos_emergentes';

const _detalles = NotificationDetails(
  android: AndroidNotificationDetails(
    _canalAvisos,
    'Cuotas',
    channelDescription: 'Aviso cuando hay cuotas por anotar',
    importance: Importance.max,
    priority: Priority.max,
    playSound: true,
    enableVibration: true,
    category: AndroidNotificationCategory.reminder,
    visibility: NotificationVisibility.public,
  ),
  iOS: DarwinNotificationDetails(),
);

Future<void> cancelarAvisosTelefono() async {
  if (kIsWeb) return;
  try {
    await prepararAvisosTelefono();
    await _plugin.cancelAll();
  } catch (_) {}
}

Future<AndroidScheduleMode> _modoExacto() async {
  final android = _plugin
      .resolvePlatformSpecificImplementation<
        AndroidFlutterLocalNotificationsPlugin
      >();
  final puede = await android?.canScheduleExactNotifications();
  if (puede == false) return AndroidScheduleMode.inexactAllowWhileIdle;
  return AndroidScheduleMode.exactAllowWhileIdle;
}

Future<void> _agendar({
  required int id,
  required String titulo,
  required String cuerpo,
  required tz.TZDateTime cuando,
  required AndroidScheduleMode modo,
}) async {
  try {
    await _plugin.zonedSchedule(
      id: id,
      title: titulo,
      body: cuerpo,
      scheduledDate: cuando,
      notificationDetails: _detalles,
      androidScheduleMode: modo,
    );
  } catch (_) {
    if (modo == AndroidScheduleMode.inexactAllowWhileIdle) rethrow;
    await _plugin.zonedSchedule(
      id: id,
      title: titulo,
      body: cuerpo,
      scheduledDate: cuando,
      notificationDetails: _detalles,
      androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
    );
  }
}

/// Aviso del administrador. No nombra clientes ni montos.
class AvisoAdmin {
  const AvisoAdmin({required this.dia});

  final DateTime dia;

  int get id => 800000000 + dia.year * 10000 + dia.month * 100 + dia.day;

  String get titulo => 'Cuotas vencidas';

  String get cuerpo => 'Hay prestamistas con cuotas vencidas.';
}

/// Tres mañanas seguidas si algún prestamista tiene cuotas vencidas.
List<AvisoAdmin> planAvisosAdmin({
  required bool hayVencidas,
  required DateTime ahora,
}) {
  if (!hayVencidas) return const [];
  final hoy = DateTime(ahora.year, ahora.month, ahora.day);
  return [
    for (var i = 0; i < 3; i++) AvisoAdmin(dia: hoy.add(Duration(days: i))),
  ];
}

Future<void> programarAvisosAdmin({
  required bool hayVencidas,
  DateTime? ahora,
}) async {
  if (kIsWeb) return;
  try {
    await prepararAvisosTelefono();
    await _plugin.cancelAll();
    final momento = ahora ?? DateTime.now();
    final plan = planAvisosAdmin(hayVencidas: hayVencidas, ahora: momento);
    if (plan.isEmpty) return;
    final lima = tz.local;
    final modo = await _modoExacto();
    final prefs = await SharedPreferences.getInstance();
    for (final aviso in plan) {
      final cuando = tz.TZDateTime(
        lima,
        aviso.dia.year,
        aviso.dia.month,
        aviso.dia.day,
        8,
      );
      if (!cuando.isAfter(tz.TZDateTime.now(lima))) {
        final marca = 'crediapp_aviso_admin_${aviso.id}';
        if (prefs.getBool(marca) == true) continue;
        await _plugin.show(
          id: aviso.id,
          title: aviso.titulo,
          body: aviso.cuerpo,
          notificationDetails: _detalles,
        );
        await prefs.setBool(marca, true);
        continue;
      }
      await _agendar(
        id: aviso.id,
        titulo: aviso.titulo,
        cuerpo: aviso.cuerpo,
        cuando: cuando,
        modo: modo,
      );
    }
  } catch (e) {
    debugPrint('No se pudo programar el aviso del administrador: $e');
  }
}

Future<void> programarAvisosTelefono({
  required Iterable<Prestamo> prestamos,
  required int diasAviso,
  Iterable<Recordatorio> recordatorios = const [],
  Map<String, String> nombresClientes = const {},
  DateTime? ahora,
}) async {
  if (kIsWeb) return;
  try {
    await prepararAvisosTelefono();
    await _plugin.cancelAll();
    final momento = ahora ?? DateTime.now();
    final detallados = avisosPorCuota(
      prestamos,
      momento,
      nombresClientes: nombresClientes,
    );
    final diasConDetalle = {
      for (final a in detallados)
        DateTime(a.cuando.year, a.cuando.month, a.cuando.day),
    };
    final plan = planAvisosTelefono(
      prestamos: prestamos,
      ahora: momento,
      diasAviso: diasAviso,
    ).where(
      (a) =>
          a.tono != TonoAviso.hoy ||
          !diasConDetalle.contains(
            DateTime(a.dia.year, a.dia.month, a.dia.day),
          ),
    );
    final lima = tz.local;
    final modo = await _modoExacto();
    final prefs = await SharedPreferences.getInstance();
    final horaAviso = await leerHoraAviso();
    for (final aviso in plan) {
      final cuando = tz.TZDateTime(
        lima,
        aviso.dia.year,
        aviso.dia.month,
        aviso.dia.day,
        horaAviso.hora,
        horaAviso.minuto,
      );
      if (!cuando.isAfter(tz.TZDateTime.now(lima))) {
        final marca =
            'crediapp_aviso_${aviso.id}_${horaAviso.hora}_${horaAviso.minuto}';
        if (prefs.getBool(marca) == true) continue;
        await _plugin.show(
          id: aviso.id,
          title: aviso.titulo,
          body: aviso.cuerpo,
          notificationDetails: _detalles,
        );
        await prefs.setBool(marca, true);
        continue;
      }
      await _agendar(
        id: aviso.id,
        titulo: aviso.titulo,
        cuerpo: aviso.cuerpo,
        cuando: cuando,
        modo: modo,
      );
    }
    for (final aviso in [
      ...detallados,
      ...avisosDeRecordatorios(recordatorios, momento),
    ]) {
      final ahoraReal = DateTime.now();
      if (!aviso.cuando.isAfter(ahoraReal)) {
        if (ahoraReal.difference(aviso.cuando) > const Duration(minutes: 2)) {
          continue;
        }
        final marca = 'crediapp_ya_${aviso.id}';
        if (prefs.getBool(marca) == true) continue;
        await _plugin.show(
          id: aviso.id,
          title: aviso.titulo,
          body: aviso.cuerpo,
          notificationDetails: _detalles,
        );
        await prefs.setBool(marca, true);
        continue;
      }
      final cuando = tz.TZDateTime(
        lima,
        aviso.cuando.year,
        aviso.cuando.month,
        aviso.cuando.day,
        aviso.cuando.hour,
        aviso.cuando.minute,
        aviso.cuando.second,
      );
      await _agendar(
        id: aviso.id,
        titulo: aviso.titulo,
        cuerpo: aviso.cuerpo,
        cuando: cuando,
        modo: modo,
      );
    }
  } catch (e) {
    debugPrint('No se pudieron programar los avisos: $e');
  }
}
