# CrediAPP

Aplicación móvil Flutter para el **Sistema de Gestión y Control de Préstamos (SGCP)** de
pequeños prestamistas. Usa **Supabase** (autenticación, base de datos y funciones) como backend.

Proyecto del curso Integrador I: Sistemas - Software, Universidad Tecnológica del Perú (Grupo 2).

## Roles

| Rol | Qué hace |
|---|---|
| **Prestamista** | Registra clientes, da préstamos, cobra cuotas, firma el compromiso de pago y guarda capturas de pago. Solo ve lo suyo. |
| **Administrador** | Supervisa a todos los prestamistas, revisa el documento de cada cliente, define los límites del sistema y ve el historial de acciones. Entra desde la pestaña «Administrador» del login. |

Una cuenta de administrador no puede entrar por la pestaña «Prestamista». Las cuentas las elimina
solo el administrador (los prestamistas no pueden borrar la suya).

## Qué incluye

**Prestamista**
- Login, crear cuenta, recuperar contraseña y verificación por correo.
- Clientes con documento (DNI o carné de extranjería) y fotos del documento.
- Préstamos numerados por prestamista (#1, #2, …) con frecuencia diaria, semanal, quincenal o mensual.
- Cronograma de cuotas, cobros, recargos, historial de pagos y capturas de pago.
- Compromiso de pago: se firma en pantalla o se imprime (PDF/Word).
- Recordatorios y notificaciones de cuotas por vencer.
- Anotaciones que quedan pendientes y se suben cuando vuelve la conexión.

**Administrador**
- Dashboard de decisión: gráficos (cobrado por mes, puntualidad, mora y colocado), alertas y ranking de riesgo.
- Cartera e indicadores: créditos en curso, mora, letras a tiempo/con retraso y KPIs por prestamista.
- Prestamistas: suspender, reactivar, eliminar la cuenta o editar su nombre y teléfono (por ejemplo, si la cuenta pasa a otra persona).
- Clientes de cualquier prestamista: puede eliminar cualquiera. Si el cliente tiene préstamos, se borran también sus cuotas, pagos y comprobantes. Queda en el historial.
- Clientes de todos los prestamistas, con su cronograma, pagos y capturas de pago.
- Revisión del documento de cada cliente (Pendiente / Verificado / Rechazado).
- Parámetros del sistema (monto, interés y cuotas máximos, intentos de login, recordatorios).
- Historial de acciones del administrador.

## Reglas del negocio

- Hasta **2 préstamos vigentes** por cliente a la vez.
- Máximo **S/ 10,000** por préstamo nuevo (el administrador puede bajarlo, no subirlo).
- Máximo de cuotas según la frecuencia (diaria 60, semanal 52, quincenal 24, mensual 12) y el tope del administrador.
- No se da un préstamo a un cliente con una cuota vencida sin pagar.
- No se da un préstamo a un cliente sin documento verificado.
- Los términos de un préstamo registrado (monto, interés, cuotas, frecuencia, fecha) no se pueden cambiar.

Estas reglas se aplican **en la app y también en la base de datos** (triggers de
`supabase/reglas_prestamos.sql`), así que no se pueden saltar usando la API directamente.

## Validación del documento del cliente

Cada cliente nuevo pasa por varias capas gratuitas. Ninguna prueba por sí sola que el documento
sea auténtico; juntas reducen el riesgo:

1. **Consulta de identidad (mock)**: por tipo y número de documento se obtiene el nombre desde el API Node / tabla `personas`.
2. **Lectura de la foto (OCR en el teléfono, Google ML Kit)**: la foto debe mostrar el mismo número que se escribió. La foto no sale del teléfono para esta revisión.
   - Si muestra otro número, no se guarda.
   - Si muestra el mismo, el cliente queda **verificado** automáticamente.
   - Si no se puede leer (borrosa, con reflejo), el cliente queda **pendiente** y lo revisa el administrador.
3. **Revisión del administrador**: ve las fotos y puede verificar, rechazar o dejar pendiente. Un cliente pendiente o rechazado no puede recibir préstamos.
4. **Consentimiento**: el prestamista confirma que el cliente autoriza guardar su documento; se guarda la fecha y hora.
5. **Constancia de acceso**: cada vez que el administrador abre el documento de un cliente queda en el historial.

Solo se aceptan **fotos** (no PDF), para que la lectura de la foto siempre se aplique.

## Pasar una cuenta a otra persona

Si un prestamista renuncia y su cuenta pasa a un empleado nuevo:

1. **Suspender** la cuenta (el antiguo empleado deja de ver datos).
2. **Editar datos**: nombre y teléfono. La próxima vez que se abra la app con esa cuenta, se copian al teléfono (menús, saludo y firma de los mensajes de cobro).
3. **Cambiar el correo de acceso** en Supabase → Authentication → Users. Esto no se puede hacer desde la app porque requiere la clave de servicio, que nunca va en el código.
4. **Restablecer contraseña** desde el panel, y luego **Reactivar**.

Los clientes y préstamos se quedan en la cuenta, así que el empleado nuevo continúa la cartera. Ojo: el historial seguirá a nombre de la misma cuenta; las acciones del administrador quedan registradas con el nombre anterior y el nuevo.

## Seguridad y límites conocidos

Lo que sí hay:
- Cada tabla de operación tiene RLS por usuario y la cuenta debe estar activa.
- Las funciones del administrador son `security definer` y exigen `es_administrador()`.
- Las reglas de préstamos, el aislamiento entre prestamistas y la protección del estado de verificación viven en la base de datos.
- Un prestamista puede eliminar un cliente solo si no tiene préstamos (por ejemplo, un registro hecho por error). Esta regla está en la base de datos, no solo en la pantalla.
- La clave publicable de Supabase va en el código por diseño; la protección real son las políticas RLS.

Lo que **no** hay (se declara como mejora futura):
- **No se verifica contra RENIEC.** La consulta oficial es de pago o por convenio. Un DNI falso con un número bien escrito y una foto coherente puede pasar los controles automáticos; por eso existe la revisión del administrador.
- **La verificación automática por OCR la aplica la app.** El servidor acepta el paso de «pendiente» a «verificado» para clientes propios con fotos guardadas, pero no repite la lectura de la foto.
- **Las fotos del documento se guardan como texto en la base de datos**, con el cifrado en reposo que ofrece Supabase, pero sin cifrado adicional propio. Falta una política formal de retención y la revisión legal bajo la Ley 29733 de Protección de Datos Personales.
- Los pagos se registran con las funciones `registrar_pago_cuota` y `sumar_recargo_cuota` de la base. Su código no está versionado en este repositorio y no se ha auditado desde aquí.
- El préstamo y sus cuotas se guardan en dos pasos. Si falla el segundo, la app borra el préstamo recién creado; no es una transacción única.
- La sincronización entre dispositivos y las anotaciones pendientes no tienen resolución de conflictos si dos dispositivos editan lo mismo.

## Requisitos

- Flutter 3.38.x (Dart 3.10.x) y Android SDK para generar el APK.
- Un proyecto de Supabase con el esquema y las funciones del equipo.

> El repositorio fija `image: 4.8.0` porque `pdf` 3.12 necesita `archive` menor a 4.1.
> Después de actualizar, ejecuta `flutter pub get` (el `pubspec.lock` del repositorio puede estar desfasado).

## Cómo ejecutar

```bash
flutter pub get
```

Modo desarrollo:

```bash
flutter run
```

Generar el APK:

```bash
flutter build apk --release
```

El APK queda en `build/app/outputs/flutter-apk/app-release.apk`.

## Simulador de identidad (mock RENIEC)

No es RENIEC real. Es un API Node que lee la tabla `personas` en el mismo Supabase
y autocompleta el nombre en el alta de cliente. Protegido con API key (`x-api-key`).

1. Ejecuta en SQL Editor: `supabase/personas_identidad.sql`.
2. Configura y levanta el API:

```bash
cd api-identidad
cp .env.example .env
# Usa la misma SUPABASE_URL / SUPABASE_KEY que lib/supabase_auth_service.dart
npm install
npm run dev
```

3. En la app (modo desarrollo), al registrar un cliente usa **Consultar documento**.
   El emulador Android apunta a `http://10.0.2.2:3001`. En un teléfono físico:

```bash
flutter run --dart-define=IDENTIDAD_API_URL=http://IP_DE_TU_PC:3001
```

Detalle del endpoint y datos de prueba: `api-identidad/README.md`.

## Base de datos (Supabase)

Los scripts están en `supabase/`. Se pegan en **SQL Editor** y se pueden volver a ejecutar.

| Script | Para qué |
|---|---|
| `personas_identidad.sql` | Catálogo mock de identidad (`personas`) para el API Node. Solo SELECT de filas activas con la publishable key. |
| `actualizacion_v1_12.sql` | **Lo último de la app**: eliminar clientes (prestamista solo sin préstamos; administrador cualquiera). Ejecutar después de la v1.11. |
| `actualizacion_v1_11.sql` | El administrador edita nombre y teléfono de un prestamista. Ejecutar después de la v1.10. |
| `actualizacion_v1_10.sql` | Verificación del documento, consentimiento y reglas de préstamos en la base. Ejecutar antes que la v1.11. |
| `verificacion_documento.sql`, `reglas_prestamos.sql` | Las dos partes de `actualizacion_v1_10.sql`, por separado (verificación primero). |
| `actualizacion_v1_7.sql` | Número de préstamo por prestamista, compromiso digital y cronograma del admin. |
| `clientes_admin.sql`, `historial_cliente_admin.sql`, `cronograma_admin.sql` | Consultas del administrador. `historial_cliente_admin.sql` incluye `fecha_vence` en pagos (puntualidad). |
| `indicadores_admin.sql` | Cartera del administrador: mora, puntualidad y KPIs por prestamista. |
| `comprobantes_admin.sql`, `comprobantes_pago.sql` | Capturas de pago. |
| `cuentas_solo_admin.sql` | Solo el administrador elimina cuentas. |
| `parametros_nube.sql` | Límites del sistema e historial del administrador. |
| `declaracion_jurada.sql` | PDF firmado de la declaración jurada por cliente + lectura admin. Ejecutar una vez en SQL Editor. |
| `contrato_prestamo.sql` | Tabla del contrato (PDF/Word), políticas, lectura admin y `pendiente_contrato`. Pegar una vez en SQL Editor. |
| `contrato_prestamo_pendiente.sql` | Solo si la tabla ya existía: amplía el tope para Word. Si corres el completo, no hace falta. |

No ejecutes scripts que reemplacen `es_administrador()`: en el proyecto del equipo esa función
define quién es administrador y no debe cambiarse.

### Declaración jurada

1. Ejecuta `supabase/declaracion_jurada.sql` en el SQL Editor.
2. En **nuevo cliente** descarga la declaración (Word), hazla firmar y sube el **PDF firmado** en el mismo formulario. **Sin ese PDF no se da de alta al cliente.**
3. En la ficha (pestaña Datos) también puedes volver a descargar el Word o reemplazar el PDF. El préstamo sigue bloqueado si faltara el PDF.
4. El administrador ve el PDF en la ficha del cliente (solo lectura).

## Pruebas

```bash
flutter analyze
flutter test
```

Las pruebas cubren la lectura de la foto, las reglas de préstamos y recargos, el rol de
administrador (con un repositorio falso en memoria), el compromiso de pago, el PDF y la
declaración jurada (validación de descarga y bloqueo de préstamo sin PDF firmado).

### TDD del curso

Misma idea que `tdd-cajero/flutter-dart`: servicio (control) con las reglas, repositorio (acceso a
datos) y un repositorio falso en memoria para las pruebas. Cada prueba corresponde a una fila del
Excel de casos de prueba.

```text
lib/
  auth_service.dart
  tdd/
    recuperacion_service.dart   # RF004-RF005
    cliente_service.dart        # RF006-RF011
    prestamo_service.dart       # RF012-RF024 + RF049-RF050
    pago_service.dart           # RF025-RF037
    recordatorio_service.dart   # RF038-RF043
    panel_service.dart          # RF044-RF048
test/
  auth_service_test.dart
  tdd/all_rf_tdd_test.dart
```

## Estructura principal

```text
lib/
  main.dart                  # entrada de la app
  acceso.dart                # al iniciar sesión decide: admin, prestamista o suspendido
  screens.dart               # pantallas del prestamista
  admin_screens.dart         # pantallas del administrador
  admin_data.dart            # modelos y acceso a datos del administrador
  data.dart                  # modelos y estado de la app
  recargo.dart               # reglas de préstamos vigentes y recargos
  validaciones.dart          # validaciones de montos, interés y cuotas
  ocr_documento.dart         # lectura de la foto del documento
  identidad_api.dart         # consulta mock de identidad (tipo + número)
  documentos_cliente.dart    # fotos del documento
  compromiso*.dart, pdf_compromiso.dart, docx_compromiso.dart  # compromiso de pago
  declaracion_jurada.dart    # DOCX rellenado + PDF firmado (bloqueo de préstamo)
supabase/                    # scripts SQL
assets/plantillas/           # plantilla Word de declaración jurada
test/                        # pruebas
```

## Curso

Universidad Tecnológica del Perú  
Curso Integrador I: Sistemas - Software  
Grupo 2
