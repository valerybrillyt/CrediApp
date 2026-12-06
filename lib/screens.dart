import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'acceso.dart';
import 'admin_data.dart';
import 'data.dart';
import 'theme.dart';
import 'widgets.dart';
import 'seguridad.dart';
import 'auth_repository.dart';
import 'auth_service.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'dart:async';
import 'dart:convert';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'abrir_word_stub.dart' if (dart.library.io) 'abrir_word_io.dart';
import 'compromiso.dart';
import 'declaracion_jurada.dart';
import 'contrato_prestamo.dart';
import 'contrato_prestamo_page.dart';
import 'ocr_documento.dart';
import 'compromiso_page.dart';
import 'comprobantes_pago.dart';
import 'cronograma_preview.dart';
import 'avisos_telefono.dart';
import 'cuaderno_local.dart';
import 'documentos_cliente.dart';
import 'identidad_api.dart';
import 'visor_foto.dart';
import 'recargo.dart';
import 'validaciones.dart';
import 'contacto.dart';
import 'menu_lateral.dart';
import 'exportar.dart';
import 'mensajes_cobro.dart';
import 'recuperacion_local.dart';
import 'supabase_auth_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class LoginPage extends StatefulWidget {
  const LoginPage({super.key});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _form = GlobalKey<FormState>();
  final correo = TextEditingController();
  final clave = TextEditingController();

  static const _correoAdmin = 'administrador@crediapp.pe';
  bool _modoAdmin = false;

  bool _ingresando = false;
  int _intentosFallidos = 0;
  int _segundosRestantes = 0;
  Timer? _timerBloqueo;

  /// Recuerda si la última vez entraste como administrador.
  static const _claveModoAdmin = 'login_modo_admin';

  Future<void> _recordarModo() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted || !(prefs.getBool(_claveModoAdmin) ?? false)) return;
    setState(() {
      _modoAdmin = true;
      correo.text = _correoAdmin;
    });
  }

  Future<void> _guardarModo(bool admin) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_claveModoAdmin, admin);
  }

  @override
  void initState() {
    super.initState();
    _recordarModo();
    final pendiente = avisoAlEntrar;
    if (pendiente == null) return;
    avisoAlEntrar = null;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) aviso(context, pendiente);
    });
  }

  void _iniciarBloqueo() {
    _timerBloqueo?.cancel();

    setState(() => _segundosRestantes = adminStore.parametros.segundosBloqueo);

    _timerBloqueo = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }

      if (_segundosRestantes <= 1) {
        timer.cancel();
        _timerBloqueo = null;
        _desbloquearCuenta();
      } else {
        setState(() => _segundosRestantes--);
      }
    });
  }

  Future<void> _desbloquearCuenta() async {
    final usuario = await authRepository.buscarPorCorreo(correo.text);

    if (usuario != null) {
      usuario.intentosFallidos = 0;
      usuario.estado = EstadoCuenta.activa;
      await authRepository.actualizar(usuario);
    }

    if (!mounted) return;

    setState(() {
      _intentosFallidos = 0;
      _segundosRestantes = 0;
    });

    aviso(context, 'Ya puedes volver a iniciar sesión');
  }

  void _cambiarModo(bool admin) {
    if (_ingresando || admin == _modoAdmin) return;
    setState(() {
      _modoAdmin = admin;
      clave.clear();
      if (admin) {
        correo.text = _correoAdmin;
      } else if (correo.text.trim().toLowerCase() == _correoAdmin) {
        correo.clear();
      }
    });
  }

  Future<void> _entrar() async {
    if (_ingresando || _segundosRestantes > 0) return;
    if (!_form.currentState!.validate()) return;

    // La cuenta de administrador solo entra por la pestaña «Administrador».
    if (!_modoAdmin && esCorreoAdmin(correo.text)) {
      clave.clear();
      aviso(
        context,
        'Esa cuenta es de administrador. Entra desde la pestaña «Administrador».',
      );
      return;
    }

    setState(() => _ingresando = true);

    try {
      await supabaseAuthService.iniciarSesion(
        correo: correo.text,
        clave: clave.text,
      );

      if (!mounted) return;

      if (!_modoAdmin &&
          await esAdmin(Supabase.instance.client.auth.currentUser)) {
        await supabaseAuthService.cerrarSesion();
        if (!mounted) return;
        clave.clear();
        aviso(
          context,
          'Esa cuenta es de administrador. Entra desde la pestaña «Administrador».',
        );
        return;
      }

      if (_modoAdmin &&
          !await esAdmin(Supabase.instance.client.auth.currentUser)) {
        await supabaseAuthService.cerrarSesion();
        if (!mounted) return;
        clave.clear();
        aviso(
          context,
          'Esa cuenta no es de administrador. Elige «Prestamista» para entrar.',
        );
        return;
      }

      _intentosFallidos = 0;
      _guardarModo(_modoAdmin);
      seleccionarStoreParaUsuario(correo.text);

      // PuertaSesion decide: admin, prestamista o cuenta suspendida.
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(
          builder: (_) => PuertaSesion(
            token:
                Supabase.instance.client.auth.currentSession?.accessToken ?? '',
          ),
        ),
      );
    } on AuthException catch (e) {
      if (!mounted) return;

      clave.clear();
      _intentosFallidos++;

      if (_intentosFallidos >= adminStore.parametros.intentosLogin) {
        _iniciarBloqueo();
        aviso(
          context,
          'Cuenta bloqueada por ${adminStore.parametros.segundosBloqueo} segundos',
        );
      } else if (e.statusCode == '400' || e.statusCode == '401') {
        aviso(context, 'Correo o contraseña incorrectos');
      } else {
        aviso(context, 'No se pudo iniciar sesión. Inténtalo nuevamente.');
      }
    } catch (_) {
      if (!mounted) return;
      aviso(context, 'Error de conexión. Inténtalo nuevamente.');
    } finally {
      if (mounted) setState(() => _ingresando = false);
    }
  }

  @override
  void dispose() {
    _timerBloqueo?.cancel();
    correo.dispose();
    clave.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
              children: [
                Center(
                  child: CircleAvatar(
                    radius: 36,
                    backgroundColor: CrediColors.vinoBoton,
                    child: Text(
                      'CA',
                      style: TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                        fontSize: 22,
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Center(
                  child: Text.rich(
                    TextSpan(
                      style: TextStyle(
                        fontSize: 30,
                        fontWeight: FontWeight.w800,
                        color: CrediColors.texto,
                      ),
                      children: [
                        TextSpan(text: 'Credi'),
                        TextSpan(
                          text: 'APP',
                          style: TextStyle(color: CrediColors.vino),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 6),
                Center(
                  child: Text(
                    'Gestión y control de préstamos',
                    style: TextStyle(color: CrediColors.muted),
                  ),
                ),
                const SizedBox(height: 22),
                SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(
                      value: false,
                      icon: Icon(Icons.person_outline),
                      label: Text('Prestamista'),
                    ),
                    ButtonSegment(
                      value: true,
                      icon: Icon(Icons.admin_panel_settings_outlined),
                      label: Text('Administrador'),
                    ),
                  ],
                  selected: {_modoAdmin},
                  onSelectionChanged: _ingresando
                      ? null
                      : (v) => _cambiarModo(v.first),
                ),
                if (_modoAdmin)
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Tu cuenta de administrador ya está puesta: solo escribe la contraseña.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: CrediColors.muted, fontSize: 13),
                    ),
                  ),
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
                  decoration: BoxDecoration(
                    color: CrediColors.superficie,
                    borderRadius: BorderRadius.circular(22),
                    border: Border.all(color: CrediColors.borde),
                  ),
                  child: Form(
                    key: _form,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Campo(
                          label: 'Correo electrónico',
                          controller: correo,
                          readOnly: _modoAdmin,
                          hint: 'nombre@correo.com',
                          keyboard: TextInputType.emailAddress,
                          autofillHints: const [AutofillHints.email],
                          prefixIcon: const Icon(Icons.mail_outline),
                          validator: vCorreo,
                        ),
                        CampoClave(
                          label: 'Contraseña',
                          controller: clave,
                          hint: 'Tu contraseña',
                          autofillHints: const [AutofillHints.password],
                          validator: (v) => (v == null || v.isEmpty)
                              ? 'Ingresa tu contraseña'
                              : null,
                        ),
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _ingresando
                                ? null
                                : () => Navigator.push(
                                    context,
                                    MaterialPageRoute(
                                      builder: (_) => RecuperarPage(
                                        correoInicial: correo.text.trim(),
                                      ),
                                    ),
                                  ),
                            child: Text(
                              '¿Olvidaste tu contraseña?',
                              style: TextStyle(color: CrediColors.vino),
                            ),
                          ),
                        ),
                        const SizedBox(height: 6),
                        BotonVino(
                          texto: _segundosRestantes > 0
                              ? 'Bloqueado (${_segundosRestantes}s)'
                              : (_modoAdmin
                                    ? 'Entrar como administrador'
                                    : 'Iniciar sesión'),
                          cargando: _ingresando,
                          onPressed: _segundosRestantes > 0 || _ingresando
                              ? null
                              : _entrar,
                        ),
                      ],
                    ),
                  ),
                ),

                if (!_modoAdmin) ...[
                  const SizedBox(height: 18),
                  Center(
                    child: Text(
                      '¿No tienes cuenta?',
                      style: TextStyle(color: CrediColors.muted),
                    ),
                  ),
                  const SizedBox(height: 10),
                  OutlinedButton(
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size.fromHeight(52),
                      backgroundColor: CrediColors.superficie,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onPressed: _ingresando
                        ? null
                        : () {
                            if (!adminStore.parametros.registroAbierto) {
                              aviso(
                                context,
                                'El administrador cerró el registro de cuentas nuevas.',
                              );
                              return;
                            }
                            Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) => const RegistroPage(),
                              ),
                            );
                          },
                    child: Text(
                      'Crear cuenta',
                      style: TextStyle(
                        color: CrediColors.texto,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class RegistroPage extends StatefulWidget {
  const RegistroPage({super.key});

  @override
  State<RegistroPage> createState() => _RegistroPageState();
}

class _RegistroPageState extends State<RegistroPage> {
  final _form = GlobalKey<FormState>();
  final nombre = TextEditingController();
  final correo = TextEditingController();
  final telefono = TextEditingController();
  final clave = TextEditingController();
  final confirma = TextEditingController();

  static const _claveNombre = 'registro_borrador_nombre';
  static const _claveCorreo = 'registro_borrador_correo';
  static const _claveTelefono = 'registro_borrador_telefono';
  static const _clavePendiente = 'registro_borrador_pendiente';

  bool _registrando = false;
  bool _recuperandoBorrador = true;
  bool _mostrarAvisoBorrador = false;

  @override
  void initState() {
    super.initState();
    _recuperarBorrador();
    nombre.addListener(_guardarBorrador);
    correo.addListener(_guardarBorrador);
    telefono.addListener(_guardarBorrador);
  }

  Future<void> _recuperarBorrador() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final pendiente = prefs.getBool(_clavePendiente) ?? false;

      if (!mounted) return;

      if (pendiente) {
        nombre.text = prefs.getString(_claveNombre) ?? '';
        correo.text = prefs.getString(_claveCorreo) ?? '';
        telefono.text = prefs.getString(_claveTelefono) ?? '';

        setState(() => _mostrarAvisoBorrador = true);
      }
    } catch (_) {
      // Si el almacenamiento no está disponible, el formulario sigue funcionando.
    } finally {
      if (mounted) {
        setState(() => _recuperandoBorrador = false);
      }
    }
  }

  Future<void> _guardarBorrador() async {
    if (_recuperandoBorrador) return;

    try {
      final prefs = await SharedPreferences.getInstance();
      final hayDatos =
          nombre.text.trim().isNotEmpty ||
          correo.text.trim().isNotEmpty ||
          telefono.text.trim().isNotEmpty;

      if (!hayDatos) {
        await _eliminarBorrador();
        return;
      }

      await prefs.setString(_claveNombre, nombre.text);
      await prefs.setString(_claveCorreo, correo.text);
      await prefs.setString(_claveTelefono, telefono.text);
      await prefs.setBool(_clavePendiente, true);
    } catch (_) {
      // El registro continúa disponible aunque falle el borrador.
    }
  }

  Future<void> _eliminarBorrador() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_claveNombre);
    await prefs.remove(_claveCorreo);
    await prefs.remove(_claveTelefono);
    await prefs.remove(_clavePendiente);
  }

  Future<void> _registrar() async {
    if (!_form.currentState!.validate() || _registrando) return;
    if (!adminStore.parametros.registroAbierto) {
      aviso(context, 'El administrador cerró el registro de cuentas nuevas.');
      return;
    }

    setState(() => _registrando = true);

    try {
      final resultado = await supabaseAuthService.registrar(
        nombre: nombre.text.trim(),
        correo: correo.text.trim(),
        telefono: telefono.text.trim(),
        clave: clave.text,
      );

      if (!mounted) return;

      if (resultado.user == null) {
        aviso(context, 'No se pudo crear la cuenta. Inténtalo nuevamente.');
        return;
      }

      try {
        await _eliminarBorrador();
      } catch (_) {
        // La cuenta ya se creó en Supabase.
      }

      if (!mounted) return;

      final messenger = ScaffoldMessenger.of(context);
      Navigator.pop(context);

      messenger.showSnackBar(
        const SnackBar(
          content: Text(
            'Cuenta creada. Si se solicita verificar el correo, revisa tu bandeja.',
          ),
        ),
      );
    } on AuthException catch (e) {
      if (!mounted) return;

      final mensaje = e.message.toLowerCase().contains('already registered')
          ? 'Este correo ya está registrado.'
          : 'No se pudo crear la cuenta. Verifica tus datos e inténtalo nuevamente.';

      aviso(context, mensaje);
    } catch (_) {
      if (!mounted) return;
      aviso(context, 'Error de conexión. Inténtalo nuevamente.');
    } finally {
      if (mounted) {
        setState(() => _registrando = false);
      }
    }
  }

  @override
  void dispose() {
    nombre.removeListener(_guardarBorrador);
    correo.removeListener(_guardarBorrador);
    telefono.removeListener(_guardarBorrador);
    nombre.dispose();
    correo.dispose();
    telefono.dispose();
    clave.dispose();
    confirma.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Crear cuenta'),
      body: _recuperandoBorrador
          ? const Center(child: CircularProgressIndicator())
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: Form(
                  key: _form,
                  autovalidateMode: AutovalidateMode.onUserInteraction,
                  child: ListView(
                    padding: const EdgeInsets.all(20),
                    children: [
                      if (_mostrarAvisoBorrador)
                        Padding(
                          padding: EdgeInsets.only(bottom: 12),
                          child: Text(
                            'Recuperamos lo que ya habías escrito. Por seguridad, la contraseña hay que escribirla otra vez.',
                            style: TextStyle(
                              color: CrediColors.muted,
                              height: 1.35,
                            ),
                          ),
                        ),
                      Campo(
                        label: 'Nombre completo',
                        controller: nombre,
                        hint: 'María López',
                        validator: vNombre,
                      ),
                      Campo(
                        label: 'Correo electrónico',
                        controller: correo,
                        hint: 'nombre@correo.com',
                        keyboard: TextInputType.emailAddress,
                        validator: vCorreo,
                      ),

                      Campo(
                        label: 'Celular',
                        controller: telefono,
                        hint: '987654321',
                        ayuda: '9 dígitos, empieza con 9. Es obligatorio.',
                        keyboard: TextInputType.phone,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(9),
                        ],
                        validator: (v) => errorCelular(v),
                      ),

                      CampoClave(
                        label: 'Contraseña',
                        controller: clave,
                        hint: 'Ej. Clave123!',
                        requisitos: true,
                        autofillHints: const [AutofillHints.newPassword],
                        validator: vClaveNueva,
                      ),
                      CampoClave(
                        label: 'Confirmar contraseña',
                        controller: confirma,
                        hint: 'Repite tu contraseña',
                        autofillHints: const [AutofillHints.newPassword],
                        validator: (v) => v != clave.text
                            ? 'Las contraseñas no coinciden'
                            : null,
                      ),
                      const SizedBox(height: 8),
                      BotonVino(
                        texto: _registrando
                            ? 'Registrando...'
                            : 'Registrar cuenta',
                        cargando: _registrando,
                        onPressed: _registrando ? null : _registrar,
                      ),
                    ],
                  ),
                ),
              ),
            ),
    );
  }
}

class RecuperarPage extends StatefulWidget {
  const RecuperarPage({super.key, this.correoInicial = ''});

  final String correoInicial;

  @override
  State<RecuperarPage> createState() => _RecuperarPageState();
}

class _RecuperarPageState extends State<RecuperarPage> {
  final _form = GlobalKey<FormState>();
  late final correo = TextEditingController(text: widget.correoInicial.trim());
  bool _enviando = false;
  bool _enviado = false;
  int _espera = 0;
  Timer? _timerEspera;
  String? _estado;
  bool _estadoEsError = false;

  Future<void> _enviar() async {
    if (_enviando || _espera > 0) return;
    if (!_form.currentState!.validate()) return;
    final destino = correo.text.trim().toLowerCase();
    setState(() {
      _enviando = true;
      _estado = null;
      _estadoEsError = false;
    });
    try {
      if (recuperacionEnElTelefono) {
        final listo = await iniciarReceptorRecuperacion(esperarCorreo: true);
        if (!listo) {
          if (!mounted) return;
          setState(() {
            _estadoEsError = true;
            _estado =
                motivoFalloRecuperacion ??
                'No se pudo preparar la app para recibir el enlace. Ciérrala, ábrela de nuevo y vuelve a intentarlo.';
          });
          return;
        }
      }
      await supabaseAuthService.recuperarClave(destino);
      if (!mounted) return;
      setState(() {
        _enviado = true;
        _espera = 60;
        _estado = recuperacionEnElTelefono
            ? 'Revisa $destino, también en spam. Deja el aviso de CrediAPP. Abre “Reset your password”, pulsa el botón y, en la página, pulsa “Abrir CrediAPP”.'
            : 'Revisa $destino, también en spam. Abre el mensaje “Reset your password” y pulsa el botón. Volverás a CrediAPP para elegir la nueva contraseña.';
      });
      _timerEspera?.cancel();
      _timerEspera = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (!mounted) {
          timer.cancel();
          return;
        }
        if (_espera <= 1) {
          timer.cancel();
          setState(() => _espera = 0);
        } else {
          setState(() => _espera--);
        }
      });
    } on AuthException catch (e) {
      if (!mounted) return;
      final texto = e.message.toLowerCase();
      setState(() {
        _estadoEsError = true;
        _estado =
            texto.contains('only request') ||
                texto.contains('rate') ||
                texto.contains('security purposes') ||
                texto.contains('after ')
            ? 'Ese correo ya tiene un mensaje en camino. Espera un minuto y revisa spam.'
            : 'No se pudo enviar el correo. Revisa la dirección e inténtalo otra vez.';
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _estadoEsError = true;
        _estado = 'No hubo conexión. Inténtalo otra vez.';
      });
    } finally {
      if (mounted) setState(() => _enviando = false);
    }
  }

  @override
  void dispose() {
    _timerEspera?.cancel();
    correo.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bloqueado = _enviando || _espera > 0;
    return Scaffold(
      appBar: barra('Recuperar contraseña'),
      body: Align(
        alignment: Alignment.topCenter,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              Text(
                recuperacionEnElTelefono
                    ? 'Escribe el correo de tu cuenta. Acepta el aviso de CrediAPP, abre el botón del correo y, en la página, pulsa “Abrir CrediAPP”.'
                    : 'Escribe el correo de tu cuenta. Te llegará un mensaje con un botón para elegir la nueva contraseña.',
                style: TextStyle(color: CrediColors.muted, height: 1.4),
              ),
              const SizedBox(height: 16),
              Form(
                key: _form,
                child: Campo(
                  label: 'Correo electrónico',
                  controller: correo,
                  hint: 'nombre@correo.com',
                  keyboard: TextInputType.emailAddress,
                  autofillHints: const [AutofillHints.email],
                  prefixIcon: const Icon(Icons.mail_outline),
                  locked: bloqueado,
                  validator: vCorreo,
                ),
              ),
              BotonVino(
                texto: _espera > 0
                    ? 'Espera el correo (${_espera}s)'
                    : _enviado
                    ? 'Reenviar correo'
                    : 'Enviar correo',
                cargando: _enviando,
                onPressed: bloqueado ? null : _enviar,
              ),
              if (_estado != null)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(top: 12),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: _estadoEsError
                        ? CrediColors.rojoSuave
                        : CrediColors.verdeSuave,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _estado!,
                    style: TextStyle(
                      color: _estadoEsError
                          ? CrediColors.rojo
                          : CrediColors.verde,
                      fontSize: 13,
                      height: 1.4,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class NuevaClaveRecuperadaPage extends StatefulWidget {
  const NuevaClaveRecuperadaPage({super.key});

  @override
  State<NuevaClaveRecuperadaPage> createState() =>
      _NuevaClaveRecuperadaPageState();
}

class _NuevaClaveRecuperadaPageState extends State<NuevaClaveRecuperadaPage> {
  final _form = GlobalKey<FormState>();
  final clave = TextEditingController();
  final confirma = TextEditingController();
  bool _guardando = false;

  Future<void> _guardar() async {
    if (_guardando || !_form.currentState!.validate()) return;
    setState(() => _guardando = true);
    try {
      await supabaseAuthService.actualizarClave(clave.text);
      await supabaseAuthService.cerrarSesion();
      await soltarRecuperacion();
      avisoAlEntrar = 'Contraseña actualizada. Ya puedes iniciar sesión.';
      recuperacionPorCorreo.value = false;
    } on AuthException catch (e) {
      if (!mounted) return;
      aviso(context, 'No se pudo guardar la contraseña: ${e.message}');
    } catch (_) {
      if (!mounted) return;
      aviso(context, 'Error de conexión. Inténtalo nuevamente.');
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  void dispose() {
    clave.dispose();
    confirma.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Form(
              key: _form,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(24, 48, 24, 24),
                children: [
                  const Text(
                    'Elige tu nueva contraseña',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'El enlace del correo ya se verificó. Escribe la contraseña que usarás para entrar.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: CrediColors.muted, height: 1.4),
                  ),
                  const SizedBox(height: 24),
                  CampoClave(
                    label: 'Nueva contraseña',
                    controller: clave,
                    hint: 'Ej. Clave123!',
                    requisitos: true,
                    autofillHints: const [AutofillHints.newPassword],
                    validator: vClaveNueva,
                  ),
                  CampoClave(
                    label: 'Confirmar nueva contraseña',
                    controller: confirma,
                    hint: 'Repite tu contraseña',
                    validator: (v) =>
                        v != clave.text ? 'Las contraseñas no coinciden' : null,
                  ),
                  const SizedBox(height: 8),
                  BotonVino(
                    texto: 'Guardar contraseña',
                    cargando: _guardando,
                    onPressed: _guardando ? null : _guardar,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// Carga los datos de la cuenta autenticada al entrar a la aplicación.
// Cada consulta se limita al usuario actual; si una tabla está vacía, se limpian
// los datos de ejemplo locales para que una cuenta nueva empiece en cero.
double _numero(dynamic valor) {
  if (valor is num) return valor.toDouble();
  return double.tryParse((valor ?? '').toString()) ?? 0;
}

String _mensajeErrorPago(Object error) {
  final red = _mensajeSinConexion(error);
  if (red != null) return red;
  if (error is PostgrestException) {
    final texto = error.message.trim();
    if (texto.isNotEmpty) return texto;
  }
  if (error is AuthException) {
    return 'La sesión expiró. Vuelve a iniciar sesión e inténtalo de nuevo.';
  }
  return 'No se pudo registrar el pago. Inténtalo de nuevo.';
}

String? _mensajeSinConexion(Object error) {
  if (esFalloDeRed(error)) {
    return 'No hay conexión. Revisa tu internet e inténtalo de nuevo.';
  }
  return null;
}

Future<void> _subirAnotacion(AnotacionPendiente anotacion) async {
  final db = Supabase.instance.client;
  final usuario = db.auth.currentUser;
  if (usuario == null) {
    throw Exception('SocketException');
  }
  if (anotacion.tipo == 'tachado') {
    final id = (anotacion.datos['prestamoId'] ?? '').toString();
    if (id.isEmpty) return;
    await db
        .from('prestamos')
        .update({'estado_prestamo': 'cancelado'})
        .eq('id', id)
        .eq('usuario_id', usuario.id);
    try {
      await db
          .from('recordatorios')
          .delete()
          .eq('prestamo_id', id)
          .eq('usuario_id', usuario.id);
    } catch (e) {
      if (esFalloDeRed(e)) rethrow;
    }
    return;
  }
  if (anotacion.tipo == 'comprobante') {
    final prestamoId = (anotacion.datos['prestamoId'] ?? '').toString();
    final cuotaId = (anotacion.datos['cuotaId'] ?? '').toString();
    final foto = (anotacion.datos['foto'] ?? '').toString();
    if (prestamoId.isEmpty || foto.length < 100) return;
    try {
      await guardarComprobanteTexto(
        prestamoId: prestamoId,
        cuotaId: cuotaId.isEmpty ? null : cuotaId,
        contenido: foto,
      );
    } catch (e) {
      if (esFalloDeRed(e)) rethrow;
    }
    return;
  }
  if (anotacion.tipo == 'recargo') {
    final cuotaId = (anotacion.datos['cuotaId'] ?? '').toString();
    final extra = (anotacion.datos['recargo'] as num?)?.toDouble() ?? 0;
    if (cuotaId.isEmpty || extra <= 0) return;
    await db.rpc(
      'sumar_recargo_cuota',
      params: {'p_cuota_id': cuotaId, 'p_recargo': extra},
    );
    return;
  }
  if (anotacion.tipo != 'cobro') return;
  final cuotaId = (anotacion.datos['cuotaId'] ?? '').toString();
  final monto = (anotacion.datos['monto'] as num?)?.toDouble() ?? 0;
  final fecha = (anotacion.datos['fecha'] ?? '').toString();
  if (cuotaId.isEmpty || monto <= 0 || fecha.isEmpty) return;
  final saldo = await _saldoRegistrado(cuotaId);
  if (saldo == null || saldo <= 0.001) return;
  final enviar = double.parse(
    (monto <= saldo ? monto : saldo).toStringAsFixed(2),
  );
  await db.rpc(
    'registrar_pago_cuota',
    params: {
      'p_cuota_id': cuotaId,
      'p_monto': enviar,
      'p_fecha_pago': fecha,
      'p_metodo_pago': 'efectivo',
      'p_tipo_movimiento': 'abono',
    },
  );
}

bool _dentroDelAviso(Cuota cuota) {
  if (cuota.saldoPendiente <= 0.001) return false;
  if (cuota.estado == EstadoCuota.vencida) return true;
  final fecha = parseFecha(cuota.fecha);
  if (fecha == null) return true;
  final hoy = DateTime.now();
  final dia = DateTime(hoy.year, hoy.month, hoy.day);
  final vencimiento = DateTime(fecha.year, fecha.month, fecha.day);
  final limite = dia.add(
    Duration(days: adminStore.parametros.diasAvisoVencimiento),
  );
  return !vencimiento.isAfter(limite);
}

Future<bool> confirmarOperacion(
  BuildContext context, {
  required String titulo,
  required String mensaje,
  String boton = 'Confirmar',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(titulo),
      content: Text(mensaje),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(c, false),
          child: const Text('Volver'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(c, true),
          child: Text(boton),
        ),
      ],
    ),
  );
  return ok == true;
}

/// Saldo que la base tiene ahora para esa cuota. `null` si no pertenece al usuario.
Future<double?> _saldoRegistrado(String cuotaId) async {
  final db = Supabase.instance.client;
  final usuario = db.auth.currentUser;
  if (usuario == null) return null;

  final filas = await db
      .from('cuotas')
      .select('monto_programado')
      .eq('id', cuotaId)
      .eq('usuario_id', usuario.id);
  if ((filas as List).isEmpty) return null;

  final programado = _numero(filas.first['monto_programado']);
  final pagos = await db
      .from('pagos')
      .select('monto_abonado')
      .eq('cuota_id', cuotaId)
      .eq('usuario_id', usuario.id);
  var pagado = 0.0;
  for (final pago in pagos as List) {
    pagado += _numero(pago['monto_abonado']);
  }
  final saldo = programado - pagado;
  return saldo < 0 ? 0 : double.parse(saldo.toStringAsFixed(2));
}

Future<void> _cargarDatosUsuarioIniciales() async {
  final db = Supabase.instance.client;
  final usuario = db.auth.currentUser;
  if (usuario == null) return;

  // Límites vigentes que definió el administrador (desde cualquier dispositivo).
  await adminStore.cargarParametros();

  try {
    await subirPendientes(usuario.id, _subirAnotacion);
  } catch (e, st) {
    debugPrint('No se pudieron subir las anotaciones: $e');
    debugPrintStack(stackTrace: st);
  }

  try {
    final filasClientes = await db
        .from('clientes')
        .select(
          'id, nombre_cliente, dni_cliente, telefono_cliente, direccion_cliente',
        )
        .eq('usuario_id', usuario.id);
    // La verificación va en una consulta aparte: si el SQL todavía no se
    // ejecutó, la lista de clientes igual carga (y no se bloquea a nadie).
    final verificaciones = <String, String>{};
    try {
      final filasVerificacion = await db
          .from('clientes')
          .select('id, verificacion_documento')
          .eq('usuario_id', usuario.id);
      for (final f in filasVerificacion as List) {
        verificaciones[f['id'].toString()] =
            (f['verificacion_documento'] ?? 'verificado').toString();
      }
    } catch (e) {
      debugPrint('No se pudo leer la verificación de los clientes: $e');
    }
    final clientes = (filasClientes as List)
        .map(
          (f) => Cliente(
            id: f['id'].toString(),
            nombre: (f['nombre_cliente'] ?? '').toString(),
            dni: (f['dni_cliente'] ?? '').toString(),
            telefono: (f['telefono_cliente'] ?? '').toString(),
            direccion: (f['direccion_cliente'] ?? '').toString(),
            verificacion: verificaciones[f['id'].toString()] ?? 'verificado',
          ),
        )
        .toList();

    final filasPrestamos = await db
        .from('prestamos')
        .select(
          'id, cliente_id, fecha_emision, monto_prestado, tasa_interes, numero_cuotas, frecuencia_pago, estado_prestamo',
        )
        .eq('usuario_id', usuario.id)
        .order('creado_en', ascending: false);

    final filasCuotas = await db
        .from('cuotas')
        .select(
          'id, prestamo_id, numero_cuota, fecha_vencimiento, monto_programado, estado_cuota',
        )
        .eq('usuario_id', usuario.id)
        .order('numero_cuota');

    final filasPagos = await db
        .from('pagos')
        .select(
          'cuota_id, fecha_pago, monto_abonado, tipo_movimiento, observacion',
        )
        .eq('usuario_id', usuario.id)
        .order('fecha_pago', ascending: false);

    String fecha(dynamic valor) {
      final texto = (valor ?? '').toString();
      final instante = DateTime.tryParse(texto);
      if (instante != null) {
        final local = instante.toLocal();
        final base = fechaTexto(local);
        if (!texto.contains('T') || (local.hour == 0 && local.minute == 0))
          return base;
        return fechaHoraTexto(local);
      }
      final partes = texto.split('-');
      return partes.length == 3
          ? '${partes[2]}/${partes[1]}/${partes[0]}'
          : texto;
    }

    DateTime? fechaSql(dynamic valor) {
      final texto = (valor ?? '').toString();
      final instante = DateTime.tryParse(texto);
      if (instante == null) return null;
      final local = instante.toLocal();
      if (!texto.contains('T')) {
        return DateTime(local.year, local.month, local.day);
      }
      return DateTime(
        local.year,
        local.month,
        local.day,
        local.hour,
        local.minute,
      );
    }

    final pagosPorCuota = <String, double>{};
    for (final pago in (filasPagos as List)) {
      final cuotaId = (pago['cuota_id'] ?? '').toString();
      final importe = (pago['monto_abonado'] as num?)?.toDouble() ?? 0;
      pagosPorCuota[cuotaId] = (pagosPorCuota[cuotaId] ?? 0) + importe;
    }

    final cuotasPorPrestamo = <String, List<Cuota>>{};
    final cuotaIdAPrestamo = <String, String>{};
    final fechaVencimientoPorCuota = <String, DateTime?>{};

    for (final fila in (filasCuotas as List)) {
      final pid = (fila['prestamo_id'] ?? '').toString();
      final cuotaId = (fila['id'] ?? '').toString();
      cuotaIdAPrestamo[cuotaId] = pid;
      final importe = (fila['monto_programado'] as num?)?.toDouble() ?? 0;
      final pagado = pagosPorCuota[cuotaId] ?? 0;
      final vencimiento = fechaSql(fila['fecha_vencimiento']);
      fechaVencimientoPorCuota[cuotaId] = vencimiento;
      final textoEstado = (fila['estado_cuota'] ?? 'pendiente')
          .toString()
          .toLowerCase();
      final cerrada =
          vencimiento != null && plazoCerrado(vencimiento, DateTime.now());
      final estado = pagado >= importe - 0.001
          ? EstadoCuota.pagada
          : (cerrada ||
                (vencimiento == null &&
                    (textoEstado == 'atrasada' || textoEstado == 'vencida')))
          ? EstadoCuota.vencida
          : EstadoCuota.pendiente;

      cuotasPorPrestamo
          .putIfAbsent(pid, () => [])
          .add(
            Cuota(
              id: cuotaId,
              numero: (fila['numero_cuota'] as num?)?.toInt() ?? 1,
              fecha: fecha(fila['fecha_vencimiento']),
              monto: importe,
              montoPagado: pagado.clamp(0.0, importe).toDouble(),
              estado: estado,
            ),
          );
    }

    // Número correlativo por prestamista (#1, #2...). Va aparte para que la
    // app siga funcionando si el script SQL todavía no se ejecutó.
    final numeroDePrestamo = <String, String>{};
    try {
      final filasNumero = await db
          .from('prestamos')
          .select('id, numero_prestamo')
          .eq('usuario_id', usuario.id);
      for (final fila in (filasNumero as List)) {
        final n = fila['numero_prestamo'];
        if (n != null) numeroDePrestamo[fila['id'].toString()] = n.toString();
      }
    } catch (_) {}

    final prestamos = <Prestamo>[];
    final estadoActualizado = <String, String>{};

    for (final fila in (filasPrestamos as List)) {
      final id = fila['id'].toString();
      final estadoOriginal = (fila['estado_prestamo'] ?? 'activo')
          .toString()
          .toLowerCase();
      final frecuenciaRaw = (fila['frecuencia_pago'] ?? '')
          .toString()
          .toLowerCase();
      final lista = cuotasPorPrestamo[id] ?? <Cuota>[];
      lista.sort((a, b) => a.numero.compareTo(b.numero));

      final monto = (fila['monto_prestado'] as num?)?.toDouble() ?? 0;
      final tasa = (fila['tasa_interes'] as num?)?.toDouble() ?? 0;
      final n = (fila['numero_cuotas'] as num?)?.toInt() ?? lista.length;
      final pendienteContrato =
          estadoOriginal == 'pendiente_contrato' ||
          estadoOriginal == 'pendiente';

      // Sin contrato: no se inventan cuotas ni se marca como activo.
      final List<Cuota> cuotasFinales;
      final String estadoNuevo;
      if (pendienteContrato) {
        cuotasFinales = lista;
        estadoNuevo = 'pendiente_contrato';
      } else {
        cuotasFinales = lista.isNotEmpty
            ? lista
            : List.generate(
                n,
                (i) => Cuota(
                  numero: i + 1,
                  fecha: '—',
                  monto: n > 0 ? monto * (1 + tasa / 100) / n : 0,
                  estado: EstadoCuota.pendiente,
                ),
              );

        final todasPagadas =
            cuotasFinales.isNotEmpty &&
            cuotasFinales.every((c) => c.saldoPendiente <= 0.001);
        final algunaVencida = cuotasFinales.any(
          (c) => c.estado == EstadoCuota.vencida && c.saldoPendiente > 0.001,
        );

        if (estadoOriginal == 'cancelado') {
          estadoNuevo = 'cancelado';
        } else if (todasPagadas) {
          estadoNuevo = 'finalizado';
        } else if (algunaVencida) {
          estadoNuevo = 'atrasado';
        } else {
          estadoNuevo = 'activo';
        }
        estadoActualizado[id] = estadoNuevo;
      }

      prestamos.add(
        Prestamo(
          id: id,
          codigo:
              numeroDePrestamo[id] ??
              (id.length >= 4 ? id.substring(id.length - 4).toUpperCase() : id),
          clienteId: (fila['cliente_id'] ?? '').toString(),
          monto: monto,
          tasa: tasa,
          frecuencia: frecuenciaRaw == 'diaria'
              ? 'Diaria'
              : frecuenciaRaw == 'semanal'
              ? 'Semanal'
              : frecuenciaRaw == 'quincenal'
              ? 'Quincenal'
              : 'Mensual',
          fecha: fecha(fila['fecha_emision']),
          estado: estadoNuevo == 'pendiente_contrato'
              ? EstadoPrestamo.pendienteContrato
              : estadoNuevo == 'finalizado'
              ? EstadoPrestamo.finalizado
              : estadoNuevo == 'cancelado'
              ? EstadoPrestamo.cancelado
              : estadoNuevo == 'atrasado'
              ? EstadoPrestamo.atrasado
              : EstadoPrestamo.activo,
          cuotas: cuotasFinales,
          numeroCuotas: n,
        ),
      );
    }

    // Observaciones guardadas en Supabase (aparte, para que un fallo aquí
    // no impida cargar el resto de la cartera).
    try {
      final filasObservaciones = await db
          .from('observaciones_prestamo')
          .select('prestamo_id, texto')
          .eq('usuario_id', usuario.id)
          .order('creado_en', ascending: false);
      final porId = {for (final p in prestamos) p.id: p};
      for (final fila in (filasObservaciones as List)) {
        porId[(fila['prestamo_id'] ?? '').toString()]?.observaciones.add(
          (fila['texto'] ?? '').toString(),
        );
      }
    } catch (e) {
      debugPrint('No se pudieron cargar las observaciones: $e');
    }

    cargarCompromisosFirmados();
    cargarDeclaracionesFirmadas();
    cargarContratosFirmados();

    // Persistir el estado calculado para que todas las pantallas y sesiones coincidan.
    for (final entry in estadoActualizado.entries) {
      final original = (filasPrestamos as List).firstWhere(
        (f) => f['id'].toString() == entry.key,
      );
      if ((original['estado_prestamo'] ?? '').toString().toLowerCase() !=
          entry.value) {
        await db
            .from('prestamos')
            .update({'estado_prestamo': entry.value})
            .eq('id', entry.key)
            .eq('usuario_id', usuario.id);
      }
    }

    final nombrePorPrestamo = <String, String>{};
    for (final p in prestamos) {
      final coincidencias = clientes.where((c) => c.id == p.clienteId);
      nombrePorPrestamo[p.id] = coincidencias.isEmpty
          ? 'Cliente'
          : coincidencias.first.nombre;
    }

    final pagos = <Pago>[];
    for (final fila in (filasPagos as List)) {
      final cuotaId = (fila['cuota_id'] ?? '').toString();
      final pid = cuotaIdAPrestamo[cuotaId];
      final coincidencias = prestamos.where((p) => p.id == pid);
      if (coincidencias.isEmpty) continue;
      final prestamo = coincidencias.first;
      final fechaPago = (fila['fecha_pago'] ?? '').toString();
      final numero = prestamo.cuotas.where((c) => c.id == cuotaId);
      final importe = (fila['monto_abonado'] as num?)?.toDouble() ?? 0;
      final textoFecha = fechaPago.length >= 10
          ? fecha(fechaPago.substring(0, 10))
          : fechaPago;
      pagos.add(
        Pago(
          clienteNombre: nombrePorPrestamo[prestamo.id] ?? 'Cliente',
          detalle: (fila['observacion'] ?? 'Pago de cuota').toString(),
          fecha: textoFecha,
          monto: importe,
          prestamoId: prestamo.id,
          cuotaNumero: numero.isEmpty ? null : numero.first.numero,
        ),
      );
    }

    // Los avisos se derivan de los datos reales; no dependen de una lista demo.
    final avisos = <Aviso>[];
    final hoy = DateTime.now();
    for (final p in prestamos) {
      if (p.estado == EstadoPrestamo.cancelado ||
          p.estado == EstadoPrestamo.finalizado)
        continue;
      final cliente = nombrePorPrestamo[p.id] ?? 'Cliente';
      for (final cuota in p.cuotas) {
        if (cuota.saldoPendiente <= 0.001 || cuota.id == null) continue;
        final v = fechaVencimientoPorCuota[cuota.id!];
        if (v == null) continue;
        final dias = DateTime(
          v.year,
          v.month,
          v.day,
        ).difference(DateTime(hoy.year, hoy.month, hoy.day)).inDays;
        if (dias < 0) {
          avisos.add(
            Aviso(
              tipo: TipoAviso.vencida,
              texto:
                  'Cuota vencida #${cuota.numero} de $cliente · préstamo #${p.codigo}',
              fecha: fecha(hoy.toIso8601String().substring(0, 10)),
            ),
          );
        } else if (dias <= 3) {
          avisos.add(
            Aviso(
              tipo: TipoAviso.porVencer,
              texto:
                  'Cuota #${cuota.numero} de $cliente vence el ${cuota.fecha}',
              fecha: fecha(hoy.toIso8601String().substring(0, 10)),
            ),
          );
        }
      }
    }
    for (final pago in pagos) {
      avisos.add(
        Aviso(
          tipo: TipoAviso.pago,
          texto:
              'Pago registrado: ${pago.clienteNombre} · ${soles(pago.monto)}',
          fecha: pago.fecha,
        ),
      );
    }

    // Recuperar recordatorios persistidos en la tabla existente.
    final filasRecordatorios = await db
        .from('recordatorios')
        .select(
          'id, prestamo_id, titulo, descripcion, fecha_recordatorio, estado',
        )
        .eq('usuario_id', usuario.id)
        .order('fecha_recordatorio', ascending: true);
    final recordatorios = (filasRecordatorios as List).map((r) {
      final dt =
          (DateTime.tryParse((r['fecha_recordatorio'] ?? '').toString()) ??
                  DateTime.now())
              .toLocal();
      final fechaTexto =
          '${dt.day.toString().padLeft(2, '0')}/${dt.month.toString().padLeft(2, '0')}/${dt.year}';
      final horaTexto = dt.second == 0
          ? '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}'
          : '${dt.hour.toString().padLeft(2, '0')}:${dt.minute.toString().padLeft(2, '0')}:${dt.second.toString().padLeft(2, '0')}';
      return Recordatorio(
        id: r['id']?.toString(),
        prestamoId: r['prestamo_id']?.toString(),
        titulo: (r['titulo'] ?? '').toString(),
        motivo: (r['descripcion'] ?? '').toString(),
        fecha: fechaTexto,
        hora: horaTexto,
        cumplido: (r['estado'] ?? '').toString().toLowerCase() == 'cumplido',
      );
    }).toList();

    store.clientes
      ..clear()
      ..addAll(clientes);
    store.prestamos
      ..clear()
      ..addAll(prestamos);
    store.pagos
      ..clear()
      ..addAll(pagos);
    store.avisos
      ..clear()
      ..addAll(avisos);
    store.recordatorios
      ..clear()
      ..addAll(recordatorios);
    store.copiaLocal = false;
    store.anotacionesPorSubir = await contarPendientes(usuario.id);
    await guardarCopia(usuario.id);
    store.notificarCambios();
    await _refrescarAvisosTelefono();
  } catch (e, st) {
    debugPrint('Error al cargar datos de Supabase para el usuario: $e');
    debugPrintStack(stackTrace: st);
    if (esFalloDeRed(e) || store.prestamos.isEmpty) {
      final ok = await restaurarCopia(usuario.id);
      store.copiaLocal = ok;
      store.anotacionesPorSubir = await contarPendientes(usuario.id);
      if (ok) store.notificarCambios();
      await _refrescarAvisosTelefono();
    }
  }
}

Future<void> _refrescarAvisosTelefono() async {
  if (!adminStore.parametros.recordatoriosAutomaticos) {
    await cancelarAvisosTelefono();
    return;
  }
  await programarAvisosTelefono(
    prestamos: store.prestamos,
    recordatorios: store.recordatorios,
    diasAviso: adminStore.parametros.diasAvisoVencimiento,
    nombresClientes: {for (final c in store.clientes) c.id: c.nombre},
  );
}

class ShellPage extends StatefulWidget {
  const ShellPage({super.key, this.inicial = 0, this.token});

  final int inicial;
  final String? token;

  @override
  State<ShellPage> createState() => _ShellPageState();
}

class _ShellPageState extends State<ShellPage> with WidgetsBindingObserver {
  late int index = widget.inicial.clamp(0, 3);
  final _llave = GlobalKey<ScaffoldState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cargarDatosUsuarioIniciales();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      _cargarDatosUsuarioIniciales();
    }
  }

  static const _titulos = ['Inicio', 'Clientes', 'Préstamos', 'Calendario'];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      key: _llave,
      // El ícono ☰ queda arriba a la izquierda, del lado que se abre el cajón.
      appBar: AppBar(
        title: Text(
          _titulos[index],
          style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
        ),
        centerTitle: true,
        elevation: 0,
        leading: IconButton(
          tooltip: 'Menú',
          icon: const Icon(Icons.menu),
          onPressed: () => _llave.currentState?.openDrawer(),
        ),
      ),
      drawer: MenuLateral(irAPestana: (i) => setState(() => index = i)),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) => [
          HomePage(),
          ClientesPage(),
          PrestamosPage(),
          CobrosPage(enPestana: true),
        ][index],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        height: 68,
        indicatorColor: CrediColors.rosaSuave,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (i) => setState(() => index = i),
        destinations: [
          NavigationDestination(
            icon: const Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home, color: CrediColors.vino),
            label: 'Inicio',
          ),
          NavigationDestination(
            icon: const Icon(Icons.people_outline),
            selectedIcon: Icon(Icons.people, color: CrediColors.vino),
            label: 'Clientes',
          ),
          NavigationDestination(
            icon: const Icon(Icons.credit_card_outlined),
            selectedIcon: Icon(Icons.credit_card, color: CrediColors.vino),
            label: 'Préstamos',
          ),
          NavigationDestination(
            icon: const Icon(Icons.calendar_month_outlined),
            selectedIcon: Icon(Icons.calendar_month, color: CrediColors.vino),
            label: 'Calendario',
          ),
        ],
      ),
    );
  }
}

Widget perfilPantalla() => Scaffold(appBar: AppBar(), body: const PerfilPage());

Widget abrirAvisosPantalla() =>
    Scaffold(appBar: AppBar(), body: const AvisosPage());

void abrirPerfil(BuildContext context) {
  Navigator.push(context, MaterialPageRoute(builder: (_) => perfilPantalla()));
}

void abrirAvisos(BuildContext context) {
  Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => abrirAvisosPantalla()),
  );
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    final nombreUsuario = store.nombre.trim().isNotEmpty
        ? store.nombre.trim()
        : Supabase.instance.client.auth.currentUser?.userMetadata?['nombre']
                  ?.toString()
                  .trim() ??
              '';

    final partesNombre = nombreUsuario
        .split(RegExp(r'\s+'))
        .where((parte) => parte.isNotEmpty)
        .toList();
    final primero = partesNombre.isEmpty ? 'bienvenido' : partesNombre.first;
    final inicialesUsuario = partesNombre.isEmpty
        ? '?'
        : partesNombre.length == 1
        ? partesNombre.first[0].toUpperCase()
        : (partesNombre[0][0] + partesNombre[1][0]).toUpperCase();

    final idsDeHoy = store.paraAnotarHoy
        .map((e) => e.value.id ?? '${e.key.id}-${e.value.numero}')
        .toSet();
    final proximas = adminStore.parametros.recordatoriosAutomaticos
        ? store.proximasCuotas
              .where(
                (e) =>
                    _dentroDelAviso(e.value) &&
                    !idsDeHoy.contains(
                      e.value.id ?? '${e.key.id}-${e.value.numero}',
                    ),
              )
              .take(3)
              .toList()
        : const <MapEntry<Prestamo, Cuota>>[];

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Hola, $primero',
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    Text(
                      'Esto es lo que toca cobrar',
                      style: TextStyle(color: CrediColors.muted),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'Notificaciones',
                onPressed: () => abrirAvisos(context),
                icon: Badge(
                  isLabelVisible: store.cuotasVencidas > 0,
                  label: Text('${store.cuotasVencidas}'),
                  child: const Icon(Icons.notifications_none, size: 26),
                ),
              ),
              InkWell(
                customBorder: const CircleBorder(),
                onTap: () => abrirPerfil(context),
                child: AvatarIni(texto: inicialesUsuario, radio: 22),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _resumen(
                  soles(store.porCobrarHoy),
                  'Por cobrar hoy',
                  CrediColors.vino,
                  icono: Icons.today_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _resumen(
                  '${store.cuotasVencidas}',
                  store.cuotasVencidas == 1
                      ? 'Cuota vencida'
                      : 'Cuotas vencidas',
                  store.cuotasVencidas == 0 ? CrediColors.verde : rojoAlerta,
                  icono: store.cuotasVencidas == 0
                      ? Icons.check_circle_outline
                      : Icons.warning_amber_rounded,
                  franja: store.cuotasVencidas == 0
                      ? CrediColors.verde
                      : rojoAlerta,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _resumen(
                  soles(store.porCobrar),
                  'Por cobrar en total',
                  CrediColors.texto,
                  icono: Icons.account_balance_wallet_outlined,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _resumen(
                  soles(store.cobradoMes),
                  'Cobrado este mes',
                  CrediColors.verde,
                  icono: Icons.trending_up,
                ),
              ),
            ],
          ),
          const SizedBox(height: 18),
          if (store.copiaLocal || store.anotacionesPorSubir > 0)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Tarjeta(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(Icons.cloud_off_outlined, color: CrediColors.muted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        store.copiaLocal
                            ? 'Sin señal: ves la lista guardada en este teléfono. Lo que anotes se sube al volver.'
                                  '${store.anotacionesPorSubir > 0 ? ' Hay ${store.anotacionesPorSubir} por subir.' : ''}'
                            : 'Hay ${store.anotacionesPorSubir} anotaciones por subir.',
                        style: const TextStyle(height: 1.35),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          const Text(
            'Para anotar hoy',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 8),
          if (store.paraAnotarHoy.isEmpty && store.prestamos.isEmpty)
            EstadoVacio(
              icono: Icons.request_quote_outlined,
              titulo: 'Empieza con tu primer préstamo',
              detalle: store.clientes.isEmpty
                  ? 'Primero registra a un cliente con su documento. Luego le armas el préstamo y aquí verás qué cobrar cada día.'
                  : 'Ya tienes clientes. Crea un préstamo y aquí verás qué cobrar cada día.',
              textoBoton: store.clientes.isEmpty
                  ? 'Registrar cliente'
                  : 'Nuevo préstamo',
              onBoton: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => store.clientes.isEmpty
                      ? const ClienteFormPage()
                      : const NuevoPrestamoPage(),
                ),
              ),
            )
          else if (store.paraAnotarHoy.isEmpty)
            Tarjeta(
              child: Row(
                children: [
                  Icon(Icons.check_circle_outline, color: CrediColors.verde),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Estás al día. Hoy no hay cuotas por anotar.',
                      style: TextStyle(color: CrediColors.muted, height: 1.35),
                    ),
                  ),
                ],
              ),
            ),
          ...store.paraAnotarHoy.map((e) => _filaCuota(context, e, hoy: true)),
          const SizedBox(height: 10),
          Text(
            '¿Qué quieres hacer?',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 10),
          CuadriculaAdaptable(
            proporcion: 1.45,
            altoMinimo: 142,
            children: [
              _acceso(
                Icons.payments_outlined,
                'Registrar pago',
                'Anota lo que te pagaron',
                () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => const ElegirPrestamoPagoPage(),
                  ),
                ),
                destacado: true,
              ),
              _acceso(
                Icons.add_card_outlined,
                'Nuevo préstamo',
                'Monto, interés y cuotas',
                () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const NuevoPrestamoPage()),
                ),
              ),
              _acceso(
                Icons.person_add_alt,
                'Nuevo cliente',
                'Con su documento',
                () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const ClienteFormPage()),
                ),
              ),
              _acceso(
                Icons.alarm,
                'Recordatorio',
                'Un aviso en tu teléfono',
                () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const RecordatoriosPage()),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Cuotas próximas a vencer',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CuotasPage()),
                ),
                child: const Text('Ver todas'),
              ),
            ],
          ),
          if (proximas.isEmpty)
            Tarjeta(
              child: Text(
                !adminStore.parametros.recordatoriosAutomaticos
                    ? 'El administrador desactivó los avisos de cuotas próximas.'
                    : store.prestamos.isEmpty
                    ? 'Cuando tengas préstamos, aquí verás las cuotas que se acercan.'
                    : 'No hay cuotas por avisar en los próximos ${adminStore.parametros.diasAvisoVencimiento} días.',
                style: TextStyle(color: CrediColors.muted, height: 1.35),
              ),
            ),
          ...proximas.map((e) => _filaCuota(context, e, hoy: false)),
        ],
      ),
    );
  }

  /// Una cuota con franja roja si está vencida, y botones para avisar al cliente.
  Widget _filaCuota(
    BuildContext context,
    MapEntry<Prestamo, Cuota> e, {
    required bool hoy,
  }) {
    final cliente = store.clienteDe(e.key.clienteId);
    final vencida = e.value.estado == EstadoCuota.vencida;
    final monto = hoy ? e.value.saldoPendiente : e.value.monto;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Tarjeta(
        franja: vencida ? rojoAlerta : (hoy ? CrediColors.vino : null),
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => RegistrarPagoPage(prestamo: e.key, cuota: e.value),
          ),
        ),
        child: Column(
          children: [
            Row(
              children: [
                AvatarIni(texto: cliente.iniciales),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        cliente.nombre,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      Text(
                        '#${e.key.codigo} · cuota ${e.value.numero} · ${e.value.fecha}',
                        style: TextStyle(
                          color: CrediColors.muted,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      soles(monto),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    ChipEstado(
                      texto: vencida ? 'VENCIDA' : (hoy ? 'HOY' : 'PENDIENTE'),
                    ),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 10),
            AccionesContacto(cliente: cliente, prestamo: e.key, cuota: e.value),
          ],
        ),
      ),
    );
  }

  Widget _resumen(
    String valor,
    String etiqueta,
    Color color, {
    IconData? icono,
    Color? franja,
  }) {
    return Tarjeta(
      franja: franja,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (icono != null) ...[
            Icon(icono, color: color, size: 20),
            const SizedBox(height: 6),
          ],
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              valor,
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Text(
            etiqueta,
            style: TextStyle(color: CrediColors.muted, fontSize: 13),
          ),
        ],
      ),
    );
  }

  Widget _acceso(
    IconData icon,
    String texto,
    String detalle,
    VoidCallback onTap, {
    bool destacado = false,
  }) {
    return Tarjeta(
      onTap: onTap,
      color: destacado ? CrediColors.rosaSuave : null,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(icon, color: CrediColors.vino, size: 26),
          const SizedBox(height: 8),
          Text(
            texto,
            style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 15),
          ),
          const SizedBox(height: 2),
          Text(
            detalle,
            style: TextStyle(color: CrediColors.muted, fontSize: 12),
          ),
        ],
      ),
    );
  }
}

class AccionBloqueadaPage extends StatelessWidget {
  const AccionBloqueadaPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Acción no permitida'),
      body: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          children: [
            const SizedBox(height: 24),
            CircleAvatar(
              radius: 36,
              backgroundColor: CrediColors.rosaSuave,
              child: Icon(Icons.block, color: CrediColors.vino, size: 36),
            ),
            const SizedBox(height: 16),
            const Text(
              'Esta operación está fuera del alcance',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 10),
            Text(
              'CrediAPP no transfiere dinero ni funciona como billetera. Solo permite registrar y controlar préstamos, cuotas y pagos.',
              textAlign: TextAlign.center,
              style: TextStyle(color: CrediColors.muted, height: 1.4),
            ),
            const Spacer(),
            BotonVino(
              texto: 'Volver al menú',
              onPressed: () => Navigator.pop(context),
            ),
          ],
        ),
      ),
    );
  }
}

class PerfilPage extends StatefulWidget {
  const PerfilPage({super.key, this.token});

  final String? token;

  @override
  State<PerfilPage> createState() => _PerfilPageState();
}

class _PerfilPageState extends State<PerfilPage> {
  final _form = GlobalKey<FormState>();

  late final nombre = TextEditingController(
    text: store.nombre.isNotEmpty
        ? store.nombre
        : Supabase.instance.client.auth.currentUser?.userMetadata?['nombre']
                  ?.toString() ??
              '',
  );

  late final telefono = TextEditingController(
    text: store.telefono.isNotEmpty
        ? store.telefono
        : Supabase.instance.client.auth.currentUser?.userMetadata?['telefono']
                  ?.toString() ??
              '',
  );

  late final correo = TextEditingController(
    text: Supabase.instance.client.auth.currentUser?.email ?? store.correo,
  );

  bool get _hayCambios =>
      nombre.text.trim() != store.nombre ||
      telefono.text.trim() != store.telefono;

  bool _cerrando = false;

  Future<void> _salir() async {
    if (_cerrando) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Cerrar sesión'),
        content: const Text('¿Seguro que deseas salir?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Salir'),
          ),
        ],
      ),
    );

    if (ok != true || !mounted) return;

    setState(() => _cerrando = true);
    try {
      await cancelarAvisosTelefono();
      await supabaseAuthService.cerrarSesion();

      if (!mounted) return;

      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginPage()),
        (_) => false,
      );
    } on AuthException {
      if (!mounted) return;
      aviso(context, 'No se pudo cerrar la sesión. Inténtalo nuevamente.');
    } catch (_) {
      if (!mounted) return;
      aviso(context, 'Error al cerrar sesión. Comprueba tu conexión.');
    } finally {
      if (mounted) setState(() => _cerrando = false);
    }
  }

  bool _guardandoPerfil = false;

  /// Guarda en la cuenta (nube), no solo en el teléfono, para que no se pierda al volver a entrar.
  Future<void> _guardarPerfil() async {
    if (!_form.currentState!.validate()) return;
    final nuevoNombre = nombre.text.trim();
    final nuevoTelefono = telefono.text.trim();
    setState(() => _guardandoPerfil = true);
    try {
      final db = Supabase.instance.client;
      await db.auth.updateUser(
        UserAttributes(
          data: {'nombre': nuevoNombre, 'telefono': nuevoTelefono},
        ),
      );
      try {
        // Que el administrador también vea el nombre y el teléfono nuevos.
        await db.rpc(
          'registrar_ficha_prestamista',
          params: {'p_nombre': nuevoNombre, 'p_telefono': nuevoTelefono},
        );
      } catch (_) {
        // La cuenta ya quedó guardada; la ficha se actualiza al volver a entrar.
      }
      store.actualizarPerfil(nombre: nuevoNombre, telefono: nuevoTelefono);
      if (!mounted) return;
      aviso(context, 'Perfil guardado');
    } catch (_) {
      if (!mounted) return;
      aviso(
        context,
        'No se pudo guardar. Revisa tu internet e inténtalo de nuevo.',
      );
    } finally {
      if (mounted) setState(() => _guardandoPerfil = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final nombrePerfil = store.nombre.trim().isNotEmpty
        ? store.nombre.trim()
        : (Supabase.instance.client.auth.currentUser?.userMetadata?['nombre']
                  ?.toString()
                  .trim() ??
              '');
    final ini = nombrePerfil
        .split(RegExp(r'\s+'))
        .where((parte) => parte.isNotEmpty)
        .toList();

    final sigla = ini.isEmpty
        ? '?'
        : ini.length > 1
        ? '${ini[0][0]}${ini[1][0]}'.toUpperCase()
        : ini[0][0].toUpperCase();

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          const Center(
            child: Text(
              'Mi perfil',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 16),
          Center(
            child: CircleAvatar(
              radius: 36,
              backgroundColor: CrediColors.vinoBoton,
              child: Text(
                sigla,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w800,
                  fontSize: 20,
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          Center(
            child: Text(
              store.nombre,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
          ),
          Center(
            child: Text(
              'Prestamista',
              style: TextStyle(color: CrediColors.muted),
            ),
          ),
          const SizedBox(height: 18),
          const _AvisosVencimiento(),
          const SizedBox(height: 8),
          Form(
            key: _form,
            autovalidateMode: AutovalidateMode.onUserInteraction,
            child: Column(
              children: [
                Campo(
                  label: 'Nombre completo',
                  controller: nombre,
                  validator: vNombre,
                  onChanged: (_) => setState(() {}),
                ),
                Campo(
                  label: 'Correo electrónico (protegido)',
                  controller: correo,
                  locked: true,
                ),
                Campo(
                  label: 'Celular',
                  controller: telefono,
                  hint: '987654321',
                  ayuda: '9 dígitos, empieza con 9. Es obligatorio.',
                  keyboard: TextInputType.phone,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(9),
                  ],
                  validator: (v) => errorCelular(v),
                  onChanged: (_) => setState(() {}),
                ),
              ],
            ),
          ),
          BotonVino(
            texto: 'Guardar cambios',
            cargando: _guardandoPerfil,
            onPressed: _hayCambios && !_guardandoPerfil ? _guardarPerfil : null,
          ),
          const SizedBox(height: 16),
          ListenableBuilder(
            listenable: temaOscuro,
            builder: (context, _) => SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text(
                'Modo oscuro',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text(
                'Colores suaves para usar la app de noche sin cansar la vista.',
              ),
              value: temaOscuro.value,
              activeThumbColor: CrediColors.vino,
              onChanged: (valor) async {
                cambiarModoOscuro(valor);
                final prefs = await SharedPreferences.getInstance();
                await prefs.setBool('tema_oscuro', valor);
              },
            ),
          ),
          Tarjeta(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const SeguridadPage()),
            ).then((_) => setState(() => correo.text = store.correo)),
            child: Row(
              children: [
                Icon(Icons.shield_outlined, color: CrediColors.vino),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Seguridad: contraseña y correo',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Icon(Icons.chevron_right),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Tarjeta(
            onTap: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const AccionBloqueadaPage()),
            ),
            child: Row(
              children: [
                Icon(Icons.lock_outline, color: CrediColors.muted),
                SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Transferencias y pagos reales (no disponible)',
                    style: TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
                Icon(Icons.chevron_right),
              ],
            ),
          ),
          TextButton(
            onPressed: _cerrando ? null : _salir,
            child: Text(
              _cerrando ? 'Cerrando sesión...' : 'Cerrar sesión',
              style: TextStyle(
                color: CrediColors.vino,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ClientesPage extends StatefulWidget {
  const ClientesPage({super.key});

  @override
  State<ClientesPage> createState() => _ClientesPageState();
}

class _ClientesPageState extends State<ClientesPage> {
  String q = '';
  String filtro = 'Todos';
  bool _cargando = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _cargarClientes();
  }

  Future<void> _cargarClientes() async {
    final usuario = Supabase.instance.client.auth.currentUser;
    if (usuario == null) {
      if (mounted)
        setState(() {
          _cargando = false;
          _error = 'Inicia sesión para ver tus clientes.';
        });
      return;
    }
    try {
      final filas = await Supabase.instance.client
          .from('clientes')
          .select(
            'id, nombre_cliente, dni_cliente, telefono_cliente, direccion_cliente',
          )
          .eq('usuario_id', usuario.id)
          .order('nombre_cliente');
      final cargados = (filas as List)
          .map(
            (fila) => Cliente(
              id: fila['id'].toString(),
              nombre: (fila['nombre_cliente'] ?? '').toString(),
              dni: (fila['dni_cliente'] ?? '').toString(),
              telefono: (fila['telefono_cliente'] ?? '').toString(),
              direccion: (fila['direccion_cliente'] ?? '').toString(),
            ),
          )
          .toList();
      if (!mounted) return;
      store.clientes
        ..clear()
        ..addAll(cargados);
      store.notificarCambios();
      setState(() {
        _cargando = false;
        _error = null;
      });
    } catch (e, stackTrace) {
      // Diagnóstico temporal: muestra en la terminal el error real de Supabase.
      debugPrint('ERROR REAL AL CARGAR CLIENTES DESDE SUPABASE: $e');
      debugPrintStack(stackTrace: stackTrace);
      if (!mounted) return;
      setState(() {
        _cargando = false;
        _error =
            _mensajeSinConexion(e) ??
            'No se pudieron cargar tus clientes. Inténtalo de nuevo.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final lista = store.clientes.where((c) {
      final t = q.toLowerCase();
      final okTexto = c.nombre.toLowerCase().contains(t) || c.dni.contains(t);
      final estado = store.estadoCliente(c);
      final okFiltro =
          filtro == 'Todos' ||
          (filtro == 'Atrasados' && estado == 'ATRASADO') ||
          (filtro == 'Al día' && estado == 'ACTIVO') ||
          (filtro == 'Sin préstamo' && estado == 'SIN PRÉST.');
      return okTexto && okFiltro;
    }).toList();
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        backgroundColor: CrediColors.vinoBoton,
        onPressed: () async {
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => const ClienteFormPage()),
          );
          if (mounted) _cargarClientes();
        },
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
          children: [
            TextField(
              onChanged: (v) => setState(() => q = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Buscar por nombre o DNI',
              ),
            ),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: ['Todos', 'Atrasados', 'Al día', 'Sin préstamo']
                    .map(
                      (f) => FiltroChip(
                        texto: f,
                        activo: filtro == f,
                        onTap: () => setState(() => filtro = f),
                      ),
                    )
                    .toList(),
              ),
            ),
            const SizedBox(height: 10),
            if (_cargando)
              const Center(
                child: Padding(
                  padding: EdgeInsets.all(24),
                  child: CircularProgressIndicator(),
                ),
              ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(_error!, style: TextStyle(color: CrediColors.rojo)),
              ),
            if (!_cargando && _error == null && lista.isEmpty)
              store.clientes.isEmpty
                  ? EstadoVacio(
                      icono: Icons.group_add_outlined,
                      titulo: 'Aún no tienes clientes',
                      detalle:
                          'Registra al primero con su DNI o carné y la foto de su documento.',
                      textoBoton: 'Registrar cliente',
                      onBoton: () async {
                        await Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => const ClienteFormPage(),
                          ),
                        );
                        if (mounted) _cargarClientes();
                      },
                    )
                  : const EstadoVacio(
                      icono: Icons.search_off,
                      titulo: 'No encontré clientes',
                      detalle:
                          'Prueba con otro nombre o DNI, o cambia el filtro de arriba.',
                    ),
            if (!_cargando && _error == null && lista.isNotEmpty)
              Text(
                '${lista.length} clientes',
                style: TextStyle(
                  color: CrediColors.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            const SizedBox(height: 8),
            if (!_cargando && _error == null)
              ...lista.map(
                (c) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tarjeta(
                    color:
                        prestamosVigentesDe(store.prestamos, c.id).length >=
                            maximoPrestamosPorCliente
                        ? CrediColors.ambarSuave
                        : null,
                    franja: store.estadoCliente(c) == 'ATRASADO'
                        ? rojoAlerta
                        : (prestamosVigentesDe(store.prestamos, c.id).length >=
                                  maximoPrestamosPorCliente
                              ? CrediColors.ambar
                              : null),
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => HistorialClientePage(cliente: c),
                      ),
                    ),
                    child: Row(
                      children: [
                        AvatarIni(texto: c.iniciales),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.nombre,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                etiquetaDocumento(c.dni),
                                style: TextStyle(
                                  color: CrediColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ChipEstado(texto: store.estadoCliente(c)),
                      ],
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AvisosVencimiento extends StatelessWidget {
  const _AvisosVencimiento();

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final avisos = vencimientosPorPrestamo(store.prestamos);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Vencimientos',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              avisos.isEmpty
                  ? 'No tienes préstamos con cuotas por anotar.'
                  : 'Cada préstamo avisa la cuota que sigue.',
              style: TextStyle(color: CrediColors.muted, height: 1.35),
            ),
            const SizedBox(height: 8),
            ...avisos.map((aviso) {
              final cliente = store.clienteDe(aviso.prestamo.clienteId);
              final texto = aviso.vencido
                  ? 'Cuota ${aviso.cuota.numero} venció el ${aviso.cuota.fecha}'
                  : 'Cuota ${aviso.cuota.numero} vence el ${aviso.cuota.fecha}';
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Tarjeta(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => RegistrarPagoPage(
                        prestamo: aviso.prestamo,
                        cuota: aviso.cuota,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        aviso.vencido
                            ? Icons.notification_important_outlined
                            : Icons.notifications_none,
                        color: aviso.vencido
                            ? CrediColors.rojo
                            : CrediColors.vino,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '${cliente.nombre} · #${aviso.prestamo.codigo}',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              texto,
                              style: TextStyle(
                                color: CrediColors.muted,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }
}

class _FotosCliente extends StatefulWidget {
  const _FotosCliente({required this.clienteId});

  final String clienteId;

  @override
  State<_FotosCliente> createState() => _FotosClienteState();
}

class _FotosClienteState extends State<_FotosCliente> {
  late Future<List<DocumentoCliente>> _fotos = leerDocumentosCliente(
    widget.clienteId,
  );

  String _tituloFoto(DocumentoCliente foto, int indice) {
    if (esPdf(foto.bytes)) return '${foto.etiqueta} PDF';
    final base = foto.tipo == 'carnet' ? 'Carné' : 'DNI';
    return '$base ${indice + 1}';
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<DocumentoCliente>>(
      future: _fotos,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(minHeight: 2),
          );
        }
        if (snap.hasError) {
          return Text(
            'No se pudieron cargar las fotos del documento.',
            style: TextStyle(color: CrediColors.muted),
          );
        }
        final fotos = snap.data ?? const <DocumentoCliente>[];
        if (fotos.isEmpty) {
          return Text(
            'Este cliente no tiene foto del DNI o del carné.',
            style: TextStyle(color: CrediColors.muted),
          );
        }

        Widget miniatura(DocumentoCliente foto, int indice) {
          final titulo = _tituloFoto(foto, indice);
          return Tarjeta(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  titulo,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 6),
                FotoGuardada(
                  bytes: foto.bytes,
                  titulo: titulo,
                  nombreArchivo: 'crediapp-${foto.tipo}-${indice + 1}',
                  alto: 120,
                ),
              ],
            ),
          );
        }

        if (fotos.length == 1) {
          return miniatura(fotos.first, 0);
        }

        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (var i = 0; i < fotos.length; i++) ...[
              if (i > 0) const SizedBox(width: 8),
              Expanded(child: miniatura(fotos[i], i)),
            ],
          ],
        );
      },
    );
  }
}

class ClienteFormPage extends StatefulWidget {
  const ClienteFormPage({super.key, this.cliente});

  final Cliente? cliente;

  @override
  State<ClienteFormPage> createState() => _ClienteFormPageState();
}

class _ClienteFormPageState extends State<ClienteFormPage> {
  late final nombre = TextEditingController(text: widget.cliente?.nombre ?? '');
  late final dni = TextEditingController(text: widget.cliente?.dni ?? '');
  late String _tipoDocumento =
      RegExp(r'^\d{8}$').hasMatch(widget.cliente?.dni ?? '12345678')
      ? 'dni'
      : 'carnet';
  final _fotos = <Uint8List>[];
  Uint8List? _pdfDeclaracion;
  int _fotosYaGuardadas = 0;
  bool _conteoFotosListo = false;
  bool _eligiendoFoto = false;
  bool _consentimiento = false;
  bool _identidadConsultada = false;
  bool _consultandoIdentidad = false;
  late final telefono = TextEditingController(
    text: widget.cliente?.telefono ?? '',
  );
  late final direccion = TextEditingController(
    text: widget.cliente?.direccion ?? '',
  );

  bool get _tienePrestamos =>
      editando && store.prestamos.any((p) => p.clienteId == widget.cliente!.id);

  Future<void> _eliminarCliente() async {
    final cliente = widget.cliente!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: const Text('Eliminar cliente'),
        content: Text(
          '${cliente.nombre} se borra con su foto del documento. No se puede deshacer.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: CrediColors.rojo),
            onPressed: () => Navigator.pop(d, true),
            child: const Text('Eliminar'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => _guardando = true);
    try {
      await Supabase.instance.client.rpc(
        'eliminar_cliente',
        params: {'p_id': cliente.id},
      );
      store.quitarCliente(cliente.id);
      if (!mounted) return;
      aviso(context, 'Cliente eliminado');
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      aviso(
        context,
        _mensajeSinConexion(e) ??
            mensajeReglaServidor(e) ??
            'No se pudo eliminar el cliente. Inténtalo de nuevo.',
      );
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  void initState() {
    super.initState();
    if (editando) {
      _cargarFotosGuardadas();
    } else {
      _conteoFotosListo = true;
    }
  }

  /// Las fotos que ya están en la nube cuentan para el tope de dos.
  Future<void> _cargarFotosGuardadas() async {
    try {
      final docs = await leerDocumentosCliente(widget.cliente!.id);
      if (!mounted) return;
      setState(() {
        _fotosYaGuardadas = docs.length;
        _conteoFotosListo = true;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _conteoFotosListo = true);
    }
  }

  int get _cupoFotos {
    final cupo = fotosDocumentoMaximo - _fotosYaGuardadas - _fotos.length;
    return cupo < 0 ? 0 : cupo;
  }

  bool get editando => widget.cliente != null;
  bool _guardando = false;
  final _form = GlobalKey<FormState>();

  String? _validarNombre(String? valor) {
    if (editando) return null;
    final texto = (valor ?? '').trim();
    if (texto.isEmpty) return 'Ingresa los nombres y apellidos';
    if (!RegExp(r"^[a-zA-ZáéíóúÁÉÍÓÚüÜñÑ'’\- ]+$").hasMatch(texto)) {
      return 'Solo letras y espacios';
    }
    return null;
  }

  String? _validarDni(String? valor) {
    if (editando) return null;
    final texto = (valor ?? '').trim();
    final repetido = store.clientes.any(
      (c) => c.dni.toLowerCase() == texto.toLowerCase(),
    );
    return validarNumeroDocumento(_tipoDocumento, texto, repetido: repetido);
  }

  String? get _faltaDocumento {
    if (!editando) return validarArchivosDocumento(fotos: _fotos.length);
    if (_fotos.isEmpty) return null;
    return validarArchivosDocumento(fotos: _fotosYaGuardadas + _fotos.length);
  }

  Future<void> _agregarFoto(ImageSource origen) async {
    final cupo = _cupoFotos;
    if (_eligiendoFoto || cupo == 0) return;
    setState(() => _eligiendoFoto = true);
    try {
      final elegidas = <Uint8List>[];
      if (origen == ImageSource.gallery) {
        final archivos = await ImagePicker().pickMultiImage(
          imageQuality: 50,
          maxWidth: 1280,
          limit: cupo,
        );
        for (final archivo in archivos) {
          elegidas.add(await archivo.readAsBytes());
        }
      } else {
        final archivo = await ImagePicker().pickImage(
          source: origen,
          imageQuality: 50,
          maxWidth: 1280,
        );
        if (archivo != null) elegidas.add(await archivo.readAsBytes());
      }
      if (!mounted || elegidas.isEmpty) return;
      final utiles = <Uint8List>[];
      for (final bytes in elegidas) {
        if (bytes.length < 100 || bytes.length > 900000) continue;
        utiles.add(bytes);
      }
      if (utiles.isEmpty) {
        aviso(
          context,
          'Esa foto no sirve. Tómala de nuevo, más cerca del documento.',
        );
        return;
      }
      final cupoAlVolver = _cupoFotos;
      if (utiles.length > cupoAlVolver && mounted) {
        aviso(
          context,
          'Solo se guardan dos fotos: cara 1 y cara 2 del documento.',
        );
      }
      setState(() {
        _fotos.addAll(utiles.take(cupoAlVolver));
      });
    } catch (_) {
      if (mounted) aviso(context, 'No se pudo abrir la cámara o la galería.');
    } finally {
      if (mounted) setState(() => _eligiendoFoto = false);
    }
  }

  String? _validarTelefono(String? valor) => errorCelular(valor);

  String? get _errorDeclaracionDescarga => errorListoParaDeclaracion(
    nombre: nombre.text,
    documento: dni.text,
    tipoDocumento: _tipoDocumento,
    direccion: direccion.text,
  );

  String? get _faltaDeclaracionAlta =>
      editando ? null : errorPdfDeclaracionParaAlta(_pdfDeclaracion);

  Future<void> _descargarDeclaracion() async {
    final error = _errorDeclaracionDescarga;
    if (error != null) {
      aviso(context, error);
      return;
    }
    try {
      final bytes = await generarDocxDeclaracion(
        nombre: nombre.text.trim(),
        documento: dni.text.trim(),
        direccion: direccion.text.trim(),
        tipoDocumento: _tipoDocumento,
      );
      final abierto = await abrirDocx(
        bytes,
        nombre: 'CrediAPP-declaracion-jurada.docx',
      );
      if (!mounted) return;
      if (!abierto) {
        aviso(context, 'No se pudo abrir Word en este teléfono.');
      }
    } catch (_) {
      if (mounted) {
        aviso(context, 'No se pudo armar la declaración jurada.');
      }
    }
  }

  Future<void> _elegirPdfDeclaracion() async {
    if (_guardando) return;
    try {
      final resultado = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        withData: true,
      );
      final bytes = resultado?.files.single.bytes;
      if (!mounted || bytes == null) return;
      final error = errorPdfDeclaracionParaAlta(bytes);
      if (error != null) {
        aviso(context, error);
        return;
      }
      setState(() => _pdfDeclaracion = bytes);
    } catch (_) {
      if (mounted) aviso(context, 'No se pudo abrir el PDF.');
    }
  }

  Future<void> _revertirAltaCliente(String clienteId, String usuarioId) async {
    try {
      await Supabase.instance.client
          .from('clientes')
          .delete()
          .eq('id', clienteId)
          .eq('usuario_id', usuarioId);
      store.quitarCliente(clienteId);
    } catch (_) {}
  }

  void _invalidarConsultaIdentidad() {
    if (editando ||
        (!_identidadConsultada &&
            nombre.text.isEmpty &&
            telefono.text.isEmpty &&
            direccion.text.isEmpty)) {
      return;
    }
    setState(() {
      _identidadConsultada = false;
      nombre.text = '';
      telefono.text = '';
      direccion.text = '';
    });
  }

  Future<void> _consultarIdentidad() async {
    if (editando || _consultandoIdentidad || _guardando) return;
    final errorDoc = _validarDni(dni.text);
    if (errorDoc != null) {
      aviso(context, errorDoc);
      return;
    }

    setState(() => _consultandoIdentidad = true);
    try {
      final persona = await consultarIdentidad(
        tipo: _tipoDocumento,
        numero: dni.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        nombre.text = persona.nombreCompleto;
        telefono.text = persona.telefono;
        direccion.text = persona.direccion;
        _identidadConsultada = true;
      });
      aviso(context, 'Datos obtenidos del servicio de identidad');
    } on IdentidadApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _identidadConsultada = false;
        nombre.text = '';
        telefono.text = '';
        direccion.text = '';
      });
      aviso(context, e.mensaje);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _identidadConsultada = false;
        nombre.text = '';
        telefono.text = '';
        direccion.text = '';
      });
      aviso(context, 'No se pudo consultar el servicio de identidad');
    } finally {
      if (mounted) setState(() => _consultandoIdentidad = false);
    }
  }

  /// La foto muestra el número escrito: el servidor pasa el cliente a verificado.
  /// Si falla (por ejemplo, el SQL todavía no está), queda pendiente.
  Future<void> _verificarPorFoto(String clienteId) async {
    try {
      await Supabase.instance.client.rpc(
        'verificar_cliente_por_foto',
        params: {'p_cliente_id': clienteId},
      );
      for (final c in store.clientes) {
        if (c.id == clienteId) c.verificacion = 'verificado';
      }
    } catch (e) {
      debugPrint('No se pudo verificar el cliente por la foto: $e');
    }
  }

  Future<void> _guardarCliente() async {
    if (_guardando) return;
    if (!_form.currentState!.validate()) return;
    if (!editando && !_identidadConsultada) {
      aviso(
        context,
        'Consulta primero el documento para obtener el nombre de la persona.',
      );
      return;
    }
    final falta = _faltaDocumento;
    if (falta != null) {
      aviso(context, falta);
      return;
    }
    final faltaDeclaracion = _faltaDeclaracionAlta;
    if (faltaDeclaracion != null) {
      aviso(context, faltaDeclaracion);
      return;
    }
    final nombreIngresado = nombre.text.trim();
    final dniIngresado = dni.text.trim();
    final telefonoIngresado = telefono.text.trim();
    final usuario = Supabase.instance.client.auth.currentUser;
    if (usuario == null) {
      aviso(context, 'Tu sesión ha caducado. Inicia sesión nuevamente.');
      return;
    }
    // La foto se lee en el teléfono. Si muestra otro número, se frena.
    // Si muestra el mismo, el cliente se verifica solo. Si no se lee, queda
    // pendiente para que el administrador lo revise.
    ResultadoRevisionFotos? revision;
    if (!editando && _fotos.isNotEmpty) {
      setState(() => _guardando = true);
      revision = await revisarFotosDocumento(
        fotos: List<Uint8List>.from(_fotos),
        documento: dniIngresado,
        nombre: nombreIngresado,
      );
      if (!mounted) return;
      setState(() => _guardando = false);
      final errorFoto = revision.bloqueo;
      if (errorFoto != null) {
        await showDialog<void>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Revisa la foto del documento'),
            content: Text(errorFoto),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(c),
                child: const Text('Entendido'),
              ),
            ],
          ),
        );
        return;
      }
    }
    setState(() => _guardando = true);
    try {
      final clienteId = editando ? widget.cliente!.id : '';
      var idGuardado = clienteId;
      if (editando) {
        await Supabase.instance.client
            .from('clientes')
            .update({
              'telefono_cliente': telefonoIngresado,
              'direccion_cliente': direccion.text.trim(),
            })
            .eq('id', widget.cliente!.id)
            .eq('usuario_id', usuario.id);
        store.editarCliente(
          widget.cliente!,
          telefono: telefonoIngresado,
          direccion: direccion.text.trim(),
        );
      } else {
        final datosCliente = <String, dynamic>{
          'usuario_id': usuario.id,
          'nombre_cliente': nombreIngresado,
          'dni_cliente': dniIngresado,
          'telefono_cliente': telefonoIngresado,
          'direccion_cliente': direccion.text.trim(),
        };
        Future<Map<String, dynamic>> insertarCliente(
          Map<String, dynamic> datos,
        ) => Supabase.instance.client
            .from('clientes')
            .insert(datos)
            .select(
              'id, nombre_cliente, dni_cliente, telefono_cliente, direccion_cliente',
            )
            .single();
        Map<String, dynamic> fila;
        try {
          fila = await insertarCliente({
            ...datosCliente,
            'consentimiento_datos_en': DateTime.now().toUtc().toIso8601String(),
          });
        } catch (e) {
          // Si el SQL nuevo todavía no está en Supabase, se guarda sin la fecha.
          if (!e.toString().contains('consentimiento_datos_en')) rethrow;
          fila = await insertarCliente(datosCliente);
        }
        idGuardado = fila['id'].toString();
        store.agregarCliente(
          Cliente(
            id: idGuardado,
            nombre: fila['nombre_cliente'].toString(),
            dni: fila['dni_cliente'].toString(),
            telefono: fila['telefono_cliente'].toString(),
            direccion: (fila['direccion_cliente'] ?? '').toString(),
            verificacion: 'pendiente',
          ),
        );
      }
      final archivos = List<Uint8List>.from(_fotos);
      if (archivos.isNotEmpty) {
        try {
          for (final bytes in archivos) {
            await guardarDocumentoCliente(
              clienteId: idGuardado,
              tipo: _tipoDocumento,
              bytes: bytes,
            );
          }
        } catch (_) {
          if (!editando) {
            await _revertirAltaCliente(idGuardado, usuario.id);
          }
          if (!mounted) return;
          aviso(
            context,
            editando
                ? 'Los datos quedaron guardados, pero el documento no se pudo subir.'
                : 'No se pudo guardar el documento. El cliente no quedó registrado.',
          );
          if (editando && mounted) Navigator.pop(context);
          return;
        }
      }
      if (!editando) {
        try {
          await guardarDeclaracionJuradaPdf(
            clienteId: idGuardado,
            pdf: _pdfDeclaracion!,
          );
        } catch (_) {
          await _revertirAltaCliente(idGuardado, usuario.id);
          if (!mounted) return;
          aviso(
            context,
            'No se pudo guardar el PDF de la declaración jurada. El cliente no quedó registrado.',
          );
          return;
        }
      }
      if (!editando && (revision?.coincide ?? false)) {
        await _verificarPorFoto(idGuardado);
      }
      if (!mounted) return;
      final pendiente = !editando && revision != null && !revision.coincide;
      aviso(
        context,
        archivos.isEmpty
            ? 'Cliente actualizado.'
            : pendiente
            ? 'Cliente guardado. No pude leer el número en la foto, así que queda pendiente hasta que el administrador lo revise.'
            : 'Cliente guardado con el documento.',
      );
      Navigator.pop(context);
    } catch (e) {
      if (!mounted) return;
      final texto = e.toString().toLowerCase();
      aviso(
        context,
        _mensajeSinConexion(e) ??
            (texto.contains('duplicate') || texto.contains('23505')
                ? 'Ese DNI ya está registrado.'
                : 'No se pudo guardar el cliente. Inténtalo de nuevo.'),
      );
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra(editando ? 'Editar cliente' : 'Nuevo cliente'),
      body: Form(
        key: _form,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            Text(
              editando ? 'Documento' : 'Tipo de documento',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'dni', label: Text('DNI')),
                ButtonSegment(value: 'carnet', label: Text('Carné')),
              ],
              selected: {_tipoDocumento},
              onSelectionChanged: editando
                  ? null
                  : (valor) {
                      _invalidarConsultaIdentidad();
                      setState(() => _tipoDocumento = valor.first);
                    },
            ),
            const SizedBox(height: 12),
            Campo(
              label: _tipoDocumento == 'carnet'
                  ? 'Carné de extranjería'
                  : 'Documento (DNI)',
              controller: dni,
              keyboard: _tipoDocumento == 'carnet'
                  ? TextInputType.text
                  : TextInputType.number,
              readOnly: editando,
              hint: _tipoDocumento == 'carnet' ? '001234567' : '12345678',
              ayuda: _tipoDocumento == 'carnet'
                  ? '9 caracteres, sin repetir otro cliente'
                  : '8 dígitos, sin repetir otro cliente',
              validator: _validarDni,
              onChanged: editando ? null : (_) => _invalidarConsultaIdentidad(),
              inputFormatters: [
                _tipoDocumento == 'carnet'
                    ? FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]'))
                    : FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(
                  _tipoDocumento == 'carnet' ? 9 : 8,
                ),
              ],
            ),
            if (!editando) ...[
              const SizedBox(height: 4),
              OutlinedButton.icon(
                onPressed: _consultandoIdentidad || _guardando
                    ? null
                    : _consultarIdentidad,
                icon: _consultandoIdentidad
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.badge_outlined),
                label: Text(
                  _consultandoIdentidad
                      ? 'Consultando…'
                      : 'Consultar documento',
                ),
              ),
              const SizedBox(height: 8),
              Text(
                _identidadConsultada
                    ? 'Nombre, teléfono y dirección obtenidos del servicio. El nombre no se puede editar.'
                    : 'Consulta el documento para traer nombre, teléfono y dirección. Sin eso no se puede guardar.',
                style: TextStyle(color: CrediColors.muted, fontSize: 12),
              ),
              const SizedBox(height: 12),
            ],
            Campo(
              label: 'Nombres y apellidos',
              controller: nombre,
              readOnly: true,
              hint: editando ? null : 'Se completa al consultar el documento',
              ayuda: editando
                  ? 'Como figura en el DNI'
                  : 'Sale del servicio de identidad; no se escribe a mano',
              validator: _validarNombre,
              inputFormatters: [
                FilteringTextInputFormatter.allow(
                  RegExp(r"[a-zA-ZáéíóúÁÉÍÓÚüÜñÑ'’\- ]"),
                ),
              ],
            ),
            Campo(
              label: 'Teléfono',
              controller: telefono,
              keyboard: TextInputType.phone,
              hint: '987654321',
              ayuda: '9 dígitos y empieza con 9',
              validator: _validarTelefono,
              inputFormatters: [
                FilteringTextInputFormatter.digitsOnly,
                LengthLimitingTextInputFormatter(9),
              ],
            ),
            Campo(
              label: 'Dirección',
              controller: direccion,
              hint: 'Av. Ejemplo 123, distrito',
              ayuda: 'Obligatoria. Calle, número y distrito.',
              validator: errorDireccion,
              onChanged: (_) => setState(() {}),
              inputFormatters: [LengthLimitingTextInputFormatter(120)],
            ),
            OutlinedButton.icon(
              onPressed: _guardando
                  ? null
                  : (_errorDeclaracionDescarga == null
                        ? _descargarDeclaracion
                        : () => aviso(context, _errorDeclaracionDescarga!)),
              icon: const Icon(Icons.description_outlined),
              label: const Text('Descargar declaración jurada'),
            ),
            if (!editando) ...[
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _guardando ? null : _elegirPdfDeclaracion,
                icon: const Icon(Icons.upload_file_outlined),
                label: Text(
                  _pdfDeclaracion == null
                      ? 'Subir PDF firmado'
                      : 'Cambiar PDF firmado',
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Text(
                  _faltaDeclaracionAlta ??
                      'PDF firmado listo. Sin ese archivo no se da de alta al cliente.',
                  style: TextStyle(
                    color: _faltaDeclaracionAlta != null
                        ? CrediColors.vino
                        : CrediColors.muted,
                    fontSize: 12,
                    height: 1.3,
                    fontWeight: _faltaDeclaracionAlta != null
                        ? FontWeight.w600
                        : FontWeight.w400,
                  ),
                ),
              ),
              if (_pdfDeclaracion != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FotoGuardada(
                    bytes: _pdfDeclaracion!,
                    titulo: 'PDF de la declaración jurada',
                    nombreArchivo: 'crediapp-declaracion',
                  ),
                ),
            ] else if (_errorDeclaracionDescarga != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Text(
                  'Para descargar: ${_errorDeclaracionDescarga!}',
                  style: TextStyle(
                    color: CrediColors.muted,
                    fontSize: 12,
                    height: 1.3,
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Text(
                  'Puedes volver a descargar el Word. El PDF firmado se gestiona en la ficha del cliente.',
                  style: TextStyle(
                    color: CrediColors.muted,
                    fontSize: 12,
                    height: 1.3,
                  ),
                ),
              ),
            const SizedBox(height: 8),
            const Text(
              'Documento del cliente',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 4),
            Text(
              editando
                  ? (!_conteoFotosListo
                        ? 'Revisando las fotos que ya tiene este cliente.'
                        : _fotosYaGuardadas >= fotosDocumentoMaximo
                        ? 'Este cliente ya tiene las dos fotos del documento.'
                        : 'Puedes completar la cara que falte. No reemplaza las que ya estaban.')
                  : 'Obligatorio. Cara 1 y cara 2 del documento.',
              style: TextStyle(color: CrediColors.muted, height: 1.35),
            ),
            const SizedBox(height: 8),
            ..._fotos.asMap().entries.map((entrada) {
              const caras = ['Cara 1', 'Cara 2'];
              final indice = _fotosYaGuardadas + entrada.key;
              final titulo = indice < caras.length
                  ? caras[indice]
                  : 'Foto ${indice + 1}';
              return Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            titulo,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        TextButton(
                          onPressed: _guardando
                              ? null
                              : () => setState(
                                  () => _fotos.removeAt(entrada.key),
                                ),
                          child: const Text('Quitar'),
                        ),
                      ],
                    ),
                    FotoGuardada(
                      bytes: entrada.value,
                      titulo: titulo,
                      nombreArchivo: 'crediapp-dni-${entrada.key + 1}',
                    ),
                  ],
                ),
              );
            }),
            if (_conteoFotosListo && _cupoFotos > 0)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _eligiendoFoto || _guardando
                          ? null
                          : () => _agregarFoto(ImageSource.camera),
                      icon: const Icon(Icons.photo_camera_outlined),
                      label: const Text('Tomar foto'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _eligiendoFoto || _guardando
                          ? null
                          : () => _agregarFoto(ImageSource.gallery),
                      icon: const Icon(Icons.photo_library_outlined),
                      label: const Text('Galería'),
                    ),
                  ),
                ],
              ),
            if (_faltaDocumento != null)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  _faltaDocumento!,
                  style: TextStyle(
                    color: CrediColors.vino,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            if (!editando)
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: _consentimiento,
                onChanged: _guardando
                    ? null
                    : (v) => setState(() => _consentimiento = v ?? false),
                title: const Text(
                  'El cliente autoriza que se guarde su documento y se use solo para evaluar y gestionar su préstamo.',
                  style: TextStyle(fontSize: 13, height: 1.35),
                ),
              ),
            const SizedBox(height: 12),
            if (editando)
              Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'El nombre y el documento quedan bloqueados.',
                  style: TextStyle(color: CrediColors.muted, fontSize: 12),
                ),
              ),
            BotonVino(
              texto: editando ? 'Guardar cambios' : 'Guardar cliente',
              onPressed:
                  _guardando ||
                      _consultandoIdentidad ||
                      _faltaDocumento != null ||
                      _faltaDeclaracionAlta != null ||
                      (!editando && !_consentimiento) ||
                      (!editando && !_identidadConsultada)
                  ? null
                  : _guardarCliente,
            ),
            if (editando) ...[
              const SizedBox(height: 12),
              if (_tienePrestamos)
                Text(
                  'Este cliente tiene préstamos, por eso no se puede eliminar. Si hay un error, pídele al administrador que lo revise.',
                  style: TextStyle(color: CrediColors.muted, fontSize: 12),
                )
              else
                OutlinedButton.icon(
                  onPressed: _guardando ? null : _eliminarCliente,
                  icon: Icon(Icons.delete_outline, color: CrediColors.rojo),
                  label: Text(
                    'Eliminar cliente',
                    style: TextStyle(color: CrediColors.rojo),
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }
}

String _etiquetaAltaCliente(String verificacion) {
  switch (verificacion) {
    case 'verificado':
      return 'DADO DE ALTA';
    case 'rechazado':
      return 'RECHAZADO';
    default:
      return 'PENDIENTE DE ALTA';
  }
}

String _detalleAltaCliente(String verificacion) {
  switch (verificacion) {
    case 'verificado':
      return 'Documento revisado. Puede recibir préstamos.';
    case 'rechazado':
      return 'El administrador rechazó el documento. No puede recibir préstamos.';
    default:
      return 'Falta la revisión del administrador. Aún no puede recibir préstamos.';
  }
}

int _cuotasConRetraso(Prestamo p) =>
    p.cuotas.where((c) => c.estado == EstadoCuota.vencida).length;

bool _prestamoConRetraso(Prestamo p) =>
    p.estado == EstadoPrestamo.atrasado || _cuotasConRetraso(p) > 0;

List<Prestamo> _prestamosOrdenados(String clienteId) {
  final lista = store.prestamosDe(clienteId);
  lista.sort((a, b) {
    final fa = parseFecha(a.fecha) ?? DateTime(2000);
    final fb = parseFecha(b.fecha) ?? DateTime(2000);
    final porFecha = fb.compareTo(fa);
    if (porFecha != 0) return porFecha;
    return b.codigo.compareTo(a.codigo);
  });
  return lista;
}

/// true = pagó después del vencimiento de la cuota; null = no se pudo comparar.
bool? _pagoFueConRetraso(Pago pago, Prestamo? prestamo) =>
    pagoFueConRetraso(pago, prestamo);

List<Pago> _pagosDelCliente(Cliente cliente) {
  final ids = store.prestamosDe(cliente.id).map((p) => p.id).toSet();
  final lista = store.pagos.where((p) {
    if (p.prestamoId != null && p.prestamoId!.isNotEmpty) {
      return ids.contains(p.prestamoId);
    }
    return p.clienteNombre == cliente.nombre;
  }).toList();
  lista.sort(
    (a, b) => (parseFecha(b.fecha) ?? DateTime(2000)).compareTo(
      parseFecha(a.fecha) ?? DateTime(2000),
    ),
  );
  return lista;
}

/// Descarga DOCX + subida del PDF firmado en la ficha del cliente.
class _BloqueDeclaracionCliente extends StatefulWidget {
  const _BloqueDeclaracionCliente({required this.cliente});

  final Cliente cliente;

  @override
  State<_BloqueDeclaracionCliente> createState() =>
      _BloqueDeclaracionClienteState();
}

class _BloqueDeclaracionClienteState extends State<_BloqueDeclaracionCliente> {
  DeclaracionJuradaGuardada? _guardada;
  bool _cargando = true;
  bool _ocupado = false;

  String get _tipoDocumento =>
      RegExp(r'^\d{8}$').hasMatch(widget.cliente.dni) ? 'dni' : 'carnet';

  String? get _errorDescarga => errorListoParaDeclaracion(
    nombre: widget.cliente.nombre,
    documento: widget.cliente.dni,
    tipoDocumento: _tipoDocumento,
    direccion: widget.cliente.direccion,
  );

  @override
  void initState() {
    super.initState();
    _cargar();
  }

  @override
  void didUpdateWidget(covariant _BloqueDeclaracionCliente oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.cliente.id != widget.cliente.id) {
      _cargar();
    }
  }

  Future<void> _cargar() async {
    setState(() => _cargando = true);
    try {
      final actual = await leerDeclaracionJurada(widget.cliente.id);
      if (!mounted) return;
      setState(() => _guardada = actual);
      if (actual != null) {
        clientesConDeclaracion.value = {
          ...clientesConDeclaracion.value,
          widget.cliente.id,
        };
      }
    } catch (_) {
      if (!mounted) return;
      setState(() => _guardada = null);
    } finally {
      if (mounted) setState(() => _cargando = false);
    }
  }

  Future<void> _descargar() async {
    final error = _errorDescarga;
    if (error != null) {
      aviso(context, error);
      return;
    }
    try {
      final bytes = await generarDocxDeclaracion(
        nombre: widget.cliente.nombre,
        documento: widget.cliente.dni,
        direccion: widget.cliente.direccion,
        tipoDocumento: _tipoDocumento,
      );
      final abierto = await abrirDocx(
        bytes,
        nombre: 'CrediAPP-declaracion-jurada.docx',
      );
      if (!mounted) return;
      if (!abierto) {
        aviso(context, 'No se pudo abrir Word en este teléfono.');
      }
    } catch (_) {
      if (mounted) {
        aviso(context, 'No se pudo armar la declaración jurada.');
      }
    }
  }

  Future<void> _subirPdf() async {
    if (_ocupado || widget.cliente.id.isEmpty) return;
    setState(() => _ocupado = true);
    try {
      final resultado = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: const ['pdf'],
        withData: true,
      );
      final bytes = resultado?.files.single.bytes;
      if (!mounted || bytes == null) return;
      if (!esPdf(bytes) || bytes.length < 100 || bytes.length > 1400000) {
        aviso(context, 'Elige un PDF de menos de 1.4 MB.');
        return;
      }
      await guardarDeclaracionJuradaPdf(
        clienteId: widget.cliente.id,
        pdf: bytes,
      );
      await _cargar();
      if (!mounted) return;
      aviso(context, 'El PDF firmado de la declaración quedó guardado.');
    } catch (_) {
      if (mounted) aviso(context, 'No se pudo subir el PDF.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final firmada =
        _guardada?.tienePdf == true ||
        clienteTieneDeclaracion(widget.cliente.id);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Declaración jurada',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 8),
        Tarjeta(
          franja: firmada ? CrediColors.verde : CrediColors.ambar,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      firmada ? 'PDF firmado cargado' : 'PDF firmado pendiente',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ),
                  ChipEstado(texto: firmada ? 'CARGADO' : 'PENDIENTE'),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                firmada
                    ? 'Ya puedes registrar préstamos a este cliente (si el documento está verificado).'
                    : 'Descarga el Word, hazlo firmar y sube solo el PDF. Sin ese PDF no se puede dar un préstamo.',
                style: TextStyle(
                  color: CrediColors.muted,
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
              if (_cargando) ...[
                const SizedBox(height: 10),
                const LinearProgressIndicator(minHeight: 2),
              ] else ...[
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: _ocupado ? null : _descargar,
                  icon: const Icon(Icons.download_outlined, size: 18),
                  label: const Text('Descargar declaración'),
                ),
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: _ocupado ? null : _subirPdf,
                  icon: const Icon(Icons.upload_file_outlined, size: 18),
                  label: Text(
                    firmada ? 'Reemplazar PDF firmado' : 'Subir PDF firmado',
                  ),
                ),
                if (_guardada?.tienePdf == true) ...[
                  const SizedBox(height: 12),
                  FotoGuardada(
                    bytes: _guardada!.bytesPdf,
                    titulo: 'PDF de la declaración jurada',
                    nombreArchivo: 'crediapp-declaracion',
                  ),
                ],
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class HistorialClientePage extends StatefulWidget {
  const HistorialClientePage({super.key, required this.cliente});

  final Cliente cliente;

  @override
  State<HistorialClientePage> createState() => _HistorialClientePageState();
}

class _HistorialClientePageState extends State<HistorialClientePage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs;

  Cliente get cliente {
    final vivos = store.clientes.where((c) => c.id == widget.cliente.id);
    return vivos.isEmpty ? widget.cliente : vivos.first;
  }

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  /// Si debe una cuota, el mensaje habla de la más antigua; si no, es un saludo.
  String _mensajeParaCliente(Cliente cliente) {
    MapEntry<Prestamo, Cuota>? elegida;
    DateTime? fechaElegida;
    for (final p in store.prestamosDe(cliente.id)) {
      if (p.estado == EstadoPrestamo.cancelado ||
          p.estado == EstadoPrestamo.finalizado) {
        continue;
      }
      final cuota = cuotaEnTurno(p);
      final vence = cuota == null ? null : parseFecha(cuota.fecha);
      if (cuota == null || vence == null) continue;
      if (fechaElegida == null || vence.isBefore(fechaElegida)) {
        elegida = MapEntry(p, cuota);
        fechaElegida = vence;
      }
    }
    if (elegida != null) {
      return mensajeDeCuota(cliente, elegida.key, elegida.value);
    }
    final nombre = primerNombre(cliente.nombre);
    final yo = primerNombre(nombreDelPrestamista());
    return '${nombre.isEmpty ? 'Hola' : 'Hola $nombre'}, te escribe ${yo.isEmpty ? 'tu prestamista' : yo}. ';
  }

  Future<void> _editarCliente() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ClienteFormPage(cliente: cliente)),
    );
    if (!mounted) return;
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([store, clientesConDeclaracion]),
      builder: (context, _) {
        final c = cliente;
        return Scaffold(
          appBar: AppBar(
            elevation: 0,
            centerTitle: true,
            title: Text(
              c.nombre,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 18),
            ),
            actions: [
              IconButton(
                tooltip: 'Editar cliente',
                onPressed: _editarCliente,
                icon: const Icon(Icons.edit_outlined),
              ),
            ],
            bottom: TabBar(
              controller: _tabs,
              labelColor: CrediColors.vino,
              unselectedLabelColor: CrediColors.muted,
              indicatorColor: CrediColors.vino,
              indicatorWeight: 3,
              labelStyle: const TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 12,
              ),
              tabs: const [
                Tab(icon: Icon(Icons.badge_outlined), text: 'Datos'),
                Tab(
                  icon: Icon(Icons.account_balance_wallet_outlined),
                  text: 'Préstamos',
                ),
                Tab(icon: Icon(Icons.receipt_long_outlined), text: 'Historial'),
              ],
            ),
          ),
          body: TabBarView(
            controller: _tabs,
            children: [
              _tabDatosCliente(c),
              _tabPrestamosCliente(c),
              _tabHistorialPagosCliente(c),
            ],
          ),
        );
      },
    );
  }

  Widget _celdaDatoCliente(String etiqueta, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            etiqueta,
            style: TextStyle(
              color: CrediColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            valor.isEmpty ? '—' : valor,
            style: const TextStyle(
              fontWeight: FontWeight.w800,
              fontSize: 13,
              height: 1.25,
            ),
          ),
        ],
      ),
    );
  }

  Widget _tabDatosCliente(Cliente c) {
    final alta = _etiquetaAltaCliente(c.verificacion);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
      children: [
        Tarjeta(
          franja: c.verificacion == 'verificado'
              ? CrediColors.verde
              : (c.verificacion == 'rechazado'
                    ? CrediColors.rojo
                    : CrediColors.ambar),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  AvatarIni(texto: c.iniciales, radio: 24),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          c.nombre,
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 16,
                          ),
                        ),
                        const SizedBox(height: 4),
                        ChipEstado(texto: alta),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Text(
                _detalleAltaCliente(c.verificacion),
                style: TextStyle(
                  color: CrediColors.muted,
                  fontSize: 12,
                  height: 1.3,
                ),
              ),
              Divider(height: 18, color: CrediColors.borde),
              Row(
                children: [
                  Expanded(
                    child: _celdaDatoCliente(
                      'Documento',
                      etiquetaDocumento(c.dni),
                    ),
                  ),
                  Expanded(child: _celdaDatoCliente('Teléfono', c.telefono)),
                ],
              ),
              const SizedBox(height: 4),
              _celdaDatoCliente('Dirección', c.direccion),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: CrediColors.whatsapp,
                        side: BorderSide(color: CrediColors.whatsapp),
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => abrirWhatsapp(
                        context,
                        c.telefono,
                        _mensajeParaCliente(c),
                      ),
                      icon: const Icon(Icons.chat_outlined, size: 18),
                      label: const Text('WhatsApp'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () => llamarCliente(context, c.telefono),
                      icon: const Icon(Icons.call_outlined, size: 18),
                      label: const Text('Llamar'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _BloqueDeclaracionCliente(cliente: c),
        const SizedBox(height: 14),
        const Text(
          'Documentos',
          style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
        ),
        const SizedBox(height: 8),
        _FotosCliente(clienteId: c.id),
      ],
    );
  }

  Widget _tabPrestamosCliente(Cliente c) {
    final lista = _prestamosOrdenados(c.id);
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        if (prestamosVigentesDe(store.prestamos, c.id).length >=
            maximoPrestamosPorCliente)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: CrediColors.ambarSuave,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: CrediColors.ambar),
            ),
            child: Row(
              children: [
                Icon(Icons.warning_amber_rounded, color: CrediColors.ambar),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Tiene 2 préstamos vigentes: el máximo permitido. No se le puede dar otro hasta que termine uno.',
                    style: TextStyle(fontWeight: FontWeight.w600, height: 1.3),
                  ),
                ),
              ],
            ),
          ),
        if (lista.isEmpty)
          const EstadoVacio(
            icono: Icons.account_balance_wallet_outlined,
            titulo: 'Sin préstamos todavía',
            detalle:
                'Cuando le registres un préstamo, aquí aparecerán del más reciente al más antiguo.',
          )
        else
          Text(
            '${lista.length} préstamo${lista.length == 1 ? '' : 's'} · del más reciente al más antiguo',
            style: TextStyle(
              color: CrediColors.muted,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        if (lista.isNotEmpty) const SizedBox(height: 10),
        ...lista.map((p) {
          final retraso = _prestamoConRetraso(p);
          final vencidas = _cuotasConRetraso(p);
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Tarjeta(
              color: retraso
                  ? CrediColors.rojoSuave
                  : (ordenDelPrestamo(store.prestamos, p) == 2
                        ? CrediColors.ambarSuave
                        : null),
              franja: retraso
                  ? rojoAlerta
                  : (ordenDelPrestamo(store.prestamos, p) == 2
                        ? CrediColors.ambar
                        : CrediColors.verde),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => DetallePrestamoPage(prestamo: p),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        retraso
                            ? Icons.warning_amber_rounded
                            : Icons.check_circle_outline,
                        size: 20,
                        color: retraso ? CrediColors.rojo : CrediColors.verde,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          ordenDelPrestamo(store.prestamos, p) == 2
                              ? 'Préstamo #${p.codigo} · 2.º'
                              : 'Préstamo #${p.codigo}',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                      ),
                      Text(
                        soles(p.monto),
                        style: const TextStyle(fontWeight: FontWeight.w800),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChipEstado(texto: etiquetaEstado(p.estado)),
                      ChipEstado(
                        texto: retraso
                            ? (vencidas > 0
                                  ? 'RETRASO · $vencidas letra${vencidas == 1 ? '' : 's'}'
                                  : 'CON RETRASO')
                            : 'AL DÍA',
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${p.frecuencia} · desde ${p.fecha} · saldo ${soles(p.saldo)}',
                    style: TextStyle(
                      color: CrediColors.muted,
                      fontSize: 12,
                      height: 1.35,
                    ),
                  ),
                  if (p.cuotas.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    BarraAvance(pagadas: p.pagadas, total: p.cuotas.length),
                  ],
                ],
              ),
            ),
          );
        }),
      ],
    );
  }

  Widget _tabHistorialPagosCliente(Cliente c) {
    final movimientos = _pagosDelCliente(c);
    final prestamos = {for (final p in store.prestamosDe(c.id)) p.id: p};
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 28),
      children: [
        if (movimientos.isEmpty)
          const EstadoVacio(
            icono: Icons.receipt_long_outlined,
            titulo: 'Sin pagos registrados',
            detalle:
                'Cuando anotes cobros de este cliente, verás aquí si pagó al día o con retraso.',
          )
        else
          Text(
            '${movimientos.length} pago${movimientos.length == 1 ? '' : 's'} · del más reciente al más antiguo',
            style: TextStyle(
              color: CrediColors.muted,
              fontWeight: FontWeight.w600,
              fontSize: 12,
            ),
          ),
        if (movimientos.isNotEmpty) const SizedBox(height: 10),
        ...movimientos.map((pago) {
          final prestamo = pago.prestamoId == null
              ? null
              : prestamos[pago.prestamoId];
          final retraso = _pagoFueConRetraso(pago, prestamo);
          final etiqueta = retraso == null
              ? 'NO COMPARABLE'
              : (retraso ? 'CON RETRASO' : 'AL DÍA');
          return Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: Tarjeta(
              color: retraso == true ? CrediColors.rojoSuave : null,
              franja: retraso == true
                  ? CrediColors.rojo
                  : (retraso == false ? CrediColors.verde : CrediColors.azul),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    retraso == true
                        ? Icons.schedule
                        : (retraso == false
                              ? Icons.task_alt
                              : Icons.help_outline),
                    color: retraso == true
                        ? CrediColors.rojo
                        : (retraso == false
                              ? CrediColors.verde
                              : CrediColors.azul),
                    size: 22,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          pago.detalle.isEmpty ? 'Pago de cuota' : pago.detalle,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          [
                            pago.fecha,
                            if (prestamo != null) '#${prestamo.codigo}',
                            if (pago.cuotaNumero != null)
                              'Cuota ${pago.cuotaNumero}',
                          ].join(' · '),
                          style: TextStyle(
                            color: CrediColors.muted,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 6),
                        ChipEstado(texto: etiqueta),
                      ],
                    ),
                  ),
                  Text(
                    soles(pago.monto),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          );
        }),
      ],
    );
  }
}

class EstadoPrestamosPage extends StatelessWidget {
  const EstadoPrestamosPage({super.key, required this.cliente});

  final Cliente cliente;

  @override
  Widget build(BuildContext context) {
    final lista = store.prestamosDe(cliente.id);
    final alDia = lista
        .where(
          (p) =>
              p.estado == EstadoPrestamo.activo ||
              p.estado == EstadoPrestamo.cancelado,
        )
        .length;
    final atrasos = lista
        .where((p) => p.estado == EstadoPrestamo.atrasado)
        .length;
    return Scaffold(
      appBar: barra('Estado de préstamos'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            cliente.nombre,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: _caja('$alDia', 'Al día / cerrados', CrediColors.verde),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _caja('$atrasos', 'Con atraso', CrediColors.rojo),
              ),
            ],
          ),
          const SizedBox(height: 12),
          ...lista.map(
            (p) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tarjeta(
                color: ordenDelPrestamo(store.prestamos, p) == 2
                    ? CrediColors.ambarSuave
                    : null,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        ordenDelPrestamo(store.prestamos, p) == 2
                            ? 'Préstamo #${p.codigo} · 2.º préstamo'
                            : 'Préstamo #${p.codigo}',
                      ),
                    ),
                    ChipEstado(texto: etiquetaEstado(p.estado)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _caja(String n, String t, Color c) {
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            n,
            style: TextStyle(
              fontSize: 28,
              fontWeight: FontWeight.w800,
              color: c,
            ),
          ),
          Text(t, style: TextStyle(color: CrediColors.muted)),
        ],
      ),
    );
  }
}

class PrestamosPage extends StatefulWidget {
  const PrestamosPage({super.key});

  @override
  State<PrestamosPage> createState() => _PrestamosPageState();
}

class _PrestamosPageState extends State<PrestamosPage> {
  String filtro = 'Todos';
  String q = '';
  bool _cargando = true;
  String? _errorCarga;

  @override
  void initState() {
    super.initState();
    _cargarPrestamosSupabase();
  }

  Future<void> _cargarPrestamosSupabase() async {
    if (!mounted) return;
    setState(() {
      _cargando = true;
      _errorCarga = null;
    });
    await _cargarDatosUsuarioIniciales();
    if (!mounted) return;
    setState(() {
      _cargando = false;
      _errorCarga = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final lista = store.prestamos.where((p) {
      final coincidencias = store.clientes.where((c) => c.id == p.clienteId);
      final cliente = coincidencias.isEmpty
          ? ''
          : coincidencias.first.nombre.toLowerCase();
      final dni = coincidencias.isEmpty ? '' : coincidencias.first.dni;
      final okTexto =
          cliente.contains(q.toLowerCase()) ||
          dni.contains(q) ||
          p.codigo.contains(q) ||
          etiquetaEstado(p.estado).toLowerCase().contains(q.toLowerCase());
      final okEstado =
          filtro == 'Todos' ||
          (filtro == 'Incompletos' &&
              p.estado == EstadoPrestamo.pendienteContrato) ||
          (filtro == 'Activos' && p.estado == EstadoPrestamo.activo) ||
          (filtro == 'Atrasados' && p.estado == EstadoPrestamo.atrasado) ||
          (filtro == 'Cancelados' && p.estado == EstadoPrestamo.cancelado) ||
          (filtro == 'Finalizados' && p.estado == EstadoPrestamo.finalizado);
      return okTexto && okEstado;
    }).toList();
    return Scaffold(
      floatingActionButton: FloatingActionButton(
        backgroundColor: CrediColors.vinoBoton,
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const NuevoPrestamoPage()),
        ),
        child: const Icon(Icons.add, color: Colors.white),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 80),
          children: [
            TextField(
              onChanged: (v) => setState(() => q = v),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Buscar por cliente, DNI o estado',
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              children:
                  [
                    'Todos',
                    'Incompletos',
                    'Activos',
                    'Atrasados',
                    'Cancelados',
                    'Finalizados',
                  ].map((f) {
                    final sel = filtro == f;
                    return ChoiceChip(
                      label: Text(f),
                      selected: sel,
                      selectedColor: CrediColors.vinoBoton,
                      labelStyle: TextStyle(
                        color: sel ? Colors.white : CrediColors.texto,
                        fontWeight: FontWeight.w600,
                      ),
                      onSelected: (_) => setState(() => filtro = f),
                    );
                  }).toList(),
            ),
            const SizedBox(height: 10),
            if (_cargando)
              const Padding(
                padding: EdgeInsets.all(28),
                child: Center(child: CircularProgressIndicator()),
              ),
            if (!_cargando && _errorCarga != null)
              Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  children: [
                    Text(
                      _errorCarga!,
                      style: TextStyle(color: CrediColors.rojo),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton(
                      onPressed: _cargarPrestamosSupabase,
                      child: const Text('Reintentar'),
                    ),
                  ],
                ),
              ),
            if (!_cargando && _errorCarga == null && lista.isEmpty)
              q.isEmpty && filtro == 'Todos'
                  ? EstadoVacio(
                      icono: Icons.credit_card_outlined,
                      titulo: 'Aún no tienes préstamos',
                      detalle: store.clientes.isEmpty
                          ? 'Primero registra a un cliente. Después podrás armar su préstamo con las cuotas.'
                          : 'Crea el primero y verás aquí su avance cuota por cuota.',
                      textoBoton: store.clientes.isEmpty
                          ? 'Registrar cliente'
                          : 'Nuevo préstamo',
                      onBoton: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => store.clientes.isEmpty
                              ? const ClienteFormPage()
                              : const NuevoPrestamoPage(),
                        ),
                      ),
                    )
                  : const EstadoVacio(
                      icono: Icons.search_off,
                      titulo: 'No encontré préstamos',
                      detalle:
                          'Prueba con otro nombre o cambia el filtro de arriba.',
                    ),
            if (!_cargando && _errorCarga == null)
              ...lista.map((p) {
                final coincidenciasCliente = store.clientes
                    .where((x) => x.id == p.clienteId)
                    .toList();
                final c = coincidenciasCliente.isNotEmpty
                    ? coincidenciasCliente.first
                    : Cliente(
                        id: p.clienteId,
                        nombre: 'Cliente no encontrado',
                        dni: '',
                        telefono: '',
                        direccion: '',
                      );
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tarjeta(
                    color: ordenDelPrestamo(store.prestamos, p) == 2
                        ? CrediColors.ambarSuave
                        : null,
                    franja: p.estado == EstadoPrestamo.atrasado
                        ? rojoAlerta
                        : p.estado == EstadoPrestamo.pendienteContrato
                        ? CrediColors.ambar
                        : ordenDelPrestamo(store.prestamos, p) == 2
                        ? CrediColors.ambar
                        : p.estado == EstadoPrestamo.activo
                        ? CrediColors.verde
                        : null,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => DetallePrestamoPage(prestamo: p),
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            AvatarIni(texto: c.iniciales),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    c.nombre,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    ordenDelPrestamo(store.prestamos, p) == 2
                                        ? 'Préstamo #${p.codigo} · 2.º préstamo'
                                        : 'Préstamo #${p.codigo}',
                                    style: TextStyle(
                                      color: CrediColors.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  soles(
                                    p.estado == EstadoPrestamo.cancelado
                                        ? 0
                                        : p.monto,
                                  ),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                ChipEstado(texto: etiquetaEstado(p.estado)),
                              ],
                            ),
                          ],
                        ),
                        if (p.cuotas.isNotEmpty) ...[
                          const SizedBox(height: 10),
                          BarraAvance(
                            pagadas: p.pagadas,
                            total: p.cuotas.length,
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _LimiteNumericoFormatter extends TextInputFormatter {
  _LimiteNumericoFormatter({required this.maximo, this.decimales = 0});
  final double maximo;
  final int decimales;

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    if (newValue.text.isEmpty) return newValue;
    final patron = decimales > 0
        ? RegExp('^[0-9]*[.,]?[0-9]{0,$decimales}\$')
        : RegExp(r'^\d*$');
    if (!patron.hasMatch(newValue.text)) return oldValue;
    final numero = double.tryParse(newValue.text.replaceAll(',', '.'));
    if (numero != null && numero > maximo) return oldValue;
    return newValue;
  }
}

class SelectorFoto extends StatefulWidget {
  const SelectorFoto({
    super.key,
    required this.titulo,
    required this.ayuda,
    required this.foto,
    required this.onCambio,
    this.bloqueado = false,
  });

  final String titulo;
  final String ayuda;
  final Uint8List? foto;
  final ValueChanged<Uint8List?> onCambio;
  final bool bloqueado;

  @override
  State<SelectorFoto> createState() => _SelectorFotoState();
}

class _SelectorFotoState extends State<SelectorFoto> {
  bool _eligiendo = false;

  Future<void> _elegir(ImageSource origen) async {
    if (_eligiendo || widget.bloqueado) return;
    setState(() => _eligiendo = true);
    try {
      final archivo = await ImagePicker().pickImage(
        source: origen,
        imageQuality: 50,
        maxWidth: 1280,
      );
      if (archivo == null) return;
      final bytes = await archivo.readAsBytes();
      if (!fotoSirve(bytes)) {
        if (mounted)
          aviso(context, 'Esa foto no sirve. Elige otra más liviana.');
        return;
      }
      widget.onCambio(bytes);
    } catch (_) {
      if (mounted) aviso(context, 'No se pudo abrir la cámara o la galería.');
    } finally {
      if (mounted) setState(() => _eligiendo = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ocupado = _eligiendo || widget.bloqueado;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.titulo,
          style: const TextStyle(fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        Text(
          widget.ayuda,
          style: TextStyle(color: CrediColors.muted, height: 1.35),
        ),
        const SizedBox(height: 8),
        if (widget.foto != null) ...[
          FotoGuardada(
            bytes: widget.foto!,
            titulo: widget.titulo,
            nombreArchivo: 'crediapp-foto',
            alto: 160,
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: ocupado ? null : () => widget.onCambio(null),
              child: const Text('Quitar foto'),
            ),
          ),
        ],
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: ocupado ? null : () => _elegir(ImageSource.gallery),
                icon: const Icon(Icons.photo_library_outlined),
                label: const Text('Galería'),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: ocupado ? null : () => _elegir(ImageSource.camera),
                icon: const Icon(Icons.photo_camera_outlined),
                label: const Text('Cámara'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Comprobante de pago (Yape o efectivo): solo se habilita con contrato subido.
class _YapeTrasContrato extends StatefulWidget {
  const _YapeTrasContrato({
    required this.prestamo,
    required this.marcaPagos,
  });

  final Prestamo prestamo;
  final int marcaPagos;

  @override
  State<_YapeTrasContrato> createState() => _YapeTrasContratoState();
}

class _YapeTrasContratoState extends State<_YapeTrasContrato> {
  Uint8List? _foto;
  bool _subiendo = false;
  int _marcaLocal = 0;

  int get _marca => widget.marcaPagos + _marcaLocal;

  Future<void> _alElegir(Uint8List? bytes) async {
    if (bytes == null || _subiendo) return;
    setState(() {
      _foto = bytes;
      _subiendo = true;
    });
    try {
      await guardarComprobante(prestamoId: widget.prestamo.id, bytes: bytes);
      if (!mounted) return;
      setState(() {
        _marcaLocal++;
        _foto = null;
        _subiendo = false;
      });
      aviso(context, 'El comprobante de pago quedó guardado.');
    } catch (_) {
      if (!mounted) return;
      setState(() => _subiendo = false);
      aviso(
        context,
        'No se pudo subir la foto. Revisa tu internet e inténtalo de nuevo.',
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<Set<String>>(
      valueListenable: prestamosConContrato,
      builder: (context, ids, _) {
        final conContrato =
            ids.contains(widget.prestamo.id) &&
            widget.prestamo.estado != EstadoPrestamo.pendienteContrato;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectorFoto(
              titulo: 'Comprobante de pago (opcional)',
              ayuda: conContrato
                  ? 'Yape, voucher o foto del efectivo al entregar. Si no la tienes, el préstamo igual sigue.'
                  : 'Primero sube el contrato firmado (PDF o Word). Luego se habilita el comprobante.',
              foto: _foto,
              bloqueado: !conContrato || _subiendo,
              onCambio: _alElegir,
            ),
            const SizedBox(height: 8),
            _ComprobantesPrestamo(
              prestamo: widget.prestamo,
              marca: _marca,
            ),
          ],
        );
      },
    );
  }
}

class _ComprobantesPrestamo extends StatefulWidget {
  const _ComprobantesPrestamo({required this.prestamo, required this.marca});

  final Prestamo prestamo;
  final int marca;

  @override
  State<_ComprobantesPrestamo> createState() => _ComprobantesPrestamoState();
}

class _ComprobantesPrestamoState extends State<_ComprobantesPrestamo> {
  late Future<List<ComprobantePago>> _fotos = leerComprobantes(
    widget.prestamo.id,
  );

  @override
  void didUpdateWidget(covariant _ComprobantesPrestamo oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.marca != widget.marca ||
        oldWidget.prestamo.id != widget.prestamo.id) {
      _fotos = leerComprobantes(widget.prestamo.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<List<ComprobantePago>>(
      future: _fotos,
      builder: (context, snapshot) {
        final fotos = snapshot.data ?? const <ComprobantePago>[];
        if (fotos.isEmpty) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Comprobantes de pago',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            ...fotos.map((foto) {
              Uint8List? bytes;
              try {
                bytes = foto.bytes;
              } catch (_) {
                bytes = null;
              }
              if (bytes == null) return const SizedBox.shrink();
              final cuota = widget.prestamo.cuotas.where(
                (c) => c.id != null && c.id == foto.cuotaId,
              );
              final titulo = foto.cuotaId == null || foto.cuotaId!.isEmpty
                  ? 'Cuando entregaste el préstamo'
                  : cuota.isEmpty
                  ? 'Cobro'
                  : 'Cobro de la cuota ${cuota.first.numero}';
              return Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Tarjeta(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        titulo,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 8),
                      FotoGuardada(
                        bytes: bytes,
                        titulo: titulo,
                        nombreArchivo:
                            foto.cuotaId == null || foto.cuotaId!.isEmpty
                            ? 'crediapp-entrega'
                            : 'crediapp-yape-${cuota.isEmpty ? 'cobro' : cuota.first.numero}',
                      ),
                    ],
                  ),
                ),
              );
            }),
          ],
        );
      },
    );
  }
}

class NuevoPrestamoPage extends StatefulWidget {
  const NuevoPrestamoPage({super.key});

  @override
  State<NuevoPrestamoPage> createState() => _NuevoPrestamoPageState();
}

class _NuevoPrestamoPageState extends State<NuevoPrestamoPage> {
  // Con un solo cliente se elige solo. Con varios, hay que elegir para no prestar al equivocado.
  String? clienteId = store.clientes.length == 1
      ? store.clientes.first.id
      : null;
  final monto = TextEditingController();
  final tasa = TextEditingController();
  final cuotas = TextEditingController();
  String frecuencia = 'Semanal';
  DateTime fechaEmision = DateTime.now();
  // Mientras no toquen la hora, se usa la del momento de guardar.
  bool _horaManual = false;
  Timer? _relojHora;
  bool _guardando = false;
  bool _intento = false;

  // El error aparece mientras se escribe, o de golpe al tocar «Registrar».
  String? get _errCliente =>
      _intento &&
          (clienteId == null || !store.clientes.any((c) => c.id == clienteId))
      ? 'Elige a qué cliente le prestas'
      : null;

  String? get _errorContratoDescarga {
    if (clienteId == null || !store.clientes.any((c) => c.id == clienteId)) {
      return 'Elige primero al cliente';
    }
    if (_letras.isEmpty) {
      return 'Completa monto, interés y cuotas para armar el contrato';
    }
    return null;
  }

  String? get _errMonto => (_intento || monto.text.isNotEmpty)
      ? errorMontoPrestamo(monto.text, _maximoNuevo)
      : null;

  String? get _errTasa => (_intento || tasa.text.isNotEmpty)
      ? errorTasa(tasa.text, adminStore.parametros.tasaMaxima)
      : null;

  String? get _errCuotas => (_intento || cuotas.text.isNotEmpty)
      ? errorCuotas(
          cuotas.text,
          frecuencia,
          adminStore.parametros.cuotasMaximas,
        )
      : null;

  /// Si el cliente ya tiene dos préstamos vigentes no se le puede dar otro.
  String? get _errLimite {
    final id = clienteId;
    if (id == null || !store.clientes.any((c) => c.id == id)) return null;
    final cliente = store.clientes.firstWhere((c) => c.id == id);
    return errorVerificacionCliente(cliente.verificacion) ??
        errorDeclaracionJurada(id) ??
        errorLimitePrestamos(store.prestamos, id);
  }

  /// Si ya tiene uno en curso o incompleto, el nuevo será el segundo.
  bool get _seraSegundo {
    final id = clienteId;
    if (id == null || !store.clientes.any((c) => c.id == id)) return false;
    return prestamosQueOcupanCupoDe(store.prestamos, id).length ==
        maximoPrestamosPorCliente - 1;
  }

  bool get _clienteMoroso {
    final id = clienteId;
    if (id == null || !store.clientes.any((c) => c.id == id)) return false;
    return clienteConCuotaVencida(store.prestamos, id, DateTime.now());
  }

  @override
  void initState() {
    super.initState();
    for (final campo in [monto, tasa, cuotas]) {
      campo.addListener(_refrescarResumen);
    }
    _relojHora = Timer.periodic(const Duration(seconds: 20), (_) {
      if (mounted && !_horaManual && !_guardando) _tomarHoraActual();
    });
  }

  /// Pone la hora de ahora, conservando el día elegido (o hoy si no eligió).
  void _tomarHoraActual() {
    final ahora = DateTime.now();
    setState(() {
      fechaEmision = DateTime(
        fechaEmision.year,
        fechaEmision.month,
        fechaEmision.day,
        ahora.hour,
        ahora.minute,
      );
    });
  }

  void _refrescarResumen() {
    if (mounted) setState(() {});
  }

  List<LetraPrevista> get _letras {
    final m = double.tryParse(monto.text.trim().replaceAll(',', '.'));
    final t = double.tryParse(tasa.text.trim().replaceAll(',', '.'));
    final n = int.tryParse(cuotas.text.trim());
    if (m == null || t == null || n == null) return const [];
    return letrasDelPrestamo(
      monto: m,
      tasa: t,
      cuotas: n,
      frecuencia: frecuencia,
      emision: fechaEmision,
    );
  }

  double get _maximoNuevo {
    final pedido = adminStore.parametros.montoMaximo;
    if (pedido <= 0 || pedido > AppStore.maximoPorPrestamo)
      return AppStore.maximoPorPrestamo;
    return pedido;
  }

  String get _fechaTexto => fechaHoraTexto(fechaEmision);

  String _fechaSql(DateTime d) => fechaHoraSql(d);

  Future<void> _elegirFecha() async {
    final hoy = DateTime.now();
    final elegida = await showDatePicker(
      context: context,
      initialDate: fechaEmision.isBefore(DateTime(hoy.year, hoy.month, hoy.day))
          ? DateTime(hoy.year, hoy.month, hoy.day)
          : fechaEmision,
      firstDate: DateTime(hoy.year, hoy.month, hoy.day),
      lastDate: DateTime(
        hoy.year,
        hoy.month,
        hoy.day,
      ).add(const Duration(days: 30)),
      helpText: 'Fecha de emisión (hoy hasta 30 días)',
    );
    if (elegida != null && mounted) {
      setState(() {
        fechaEmision = DateTime(
          elegida.year,
          elegida.month,
          elegida.day,
          fechaEmision.hour,
          fechaEmision.minute,
        );
      });
    }
  }

  Future<void> _descargarContrato() async {
    final error = _errorContratoDescarga;
    if (error != null) {
      aviso(context, error);
      return;
    }
    final cliente = store.clientes.firstWhere((c) => c.id == clienteId);
    final letras = _letras;
    try {
      final meta = Supabase.instance.client.auth.currentUser?.userMetadata;
      final bytes = await generarDocxContratoPrestamo(
        prestamistaNombre: store.nombre.trim().isEmpty
            ? 'Prestamista'
            : store.nombre.trim(),
        prestamistaDni: (meta?['dni'] ?? meta?['documento'] ?? '').toString(),
        prestamistaDomicilio:
            (meta?['direccion'] ?? meta?['domicilio'] ?? '').toString(),
        prestamistaTelefono: store.telefono,
        clienteNombre: cliente.nombre,
        clienteDni: cliente.dni,
        clienteDomicilio: cliente.direccion,
        clienteTelefono: cliente.telefono,
        monto: double.parse(monto.text.trim().replaceAll(',', '.')),
        tasa: double.parse(tasa.text.trim().replaceAll(',', '.')),
        frecuencia: frecuencia,
        numeroCuotas: letras.length,
        emision: fechaEmision,
        primeraCuota: letras.first.fecha,
        ultimaCuota: letras.last.fecha,
      );
      final abierto = await abrirDocx(
        bytes,
        nombre: 'CrediAPP-contrato-prestamo.docx',
      );
      if (!mounted) return;
      if (!abierto) {
        aviso(context, 'No se pudo abrir Word en este teléfono.');
      }
    } catch (_) {
      if (mounted) {
        aviso(context, 'No se pudo armar el contrato. Revisa los datos.');
      }
    }
  }

  Future<void> _elegirHora() async {
    final elegida = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.fromDateTime(fechaEmision),
      helpText: 'Hora de entrega',
    );
    if (elegida != null && mounted) {
      setState(() {
        _horaManual = true;
        fechaEmision = DateTime(
          fechaEmision.year,
          fechaEmision.month,
          fechaEmision.day,
          elegida.hour,
          elegida.minute,
        );
      });
    }
  }

  Future<void> _registrar() async {
    if (_guardando) return;
    setState(() => _intento = true);
    final primerError = _errCliente ?? _errMonto ?? _errTasa ?? _errCuotas;
    if (primerError != null) {
      aviso(context, primerError);
      return;
    }
    final m = numeroDeTexto(monto.text)!;
    final t = numeroDeTexto(tasa.text)!;
    final n = int.parse(cuotas.text.trim());
    // La hora que queda es la del momento de guardar, salvo que la hayan elegido a mano.
    if (!_horaManual) _tomarHoraActual();
    final hoy = DateTime.now();
    final hoyFecha = DateTime(hoy.year, hoy.month, hoy.day);
    final limiteFecha = hoyFecha.add(const Duration(days: 30));
    final fechaSeleccionada = DateTime(
      fechaEmision.year,
      fechaEmision.month,
      fechaEmision.day,
    );
    if (fechaSeleccionada.isBefore(hoyFecha) ||
        fechaSeleccionada.isAfter(limiteFecha)) {
      aviso(
        context,
        'La fecha de emisión debe estar entre hoy y los próximos 30 días',
      );
      return;
    }

    final usuario = Supabase.instance.client.auth.currentUser;
    if (usuario == null) {
      aviso(context, 'Inicia sesión para registrar el préstamo');
      return;
    }

    final cliente = store.clientes.firstWhere((c) => c.id == clienteId);
    final sinVerificar = errorVerificacionCliente(cliente.verificacion);
    if (sinVerificar != null) {
      aviso(context, sinVerificar);
      return;
    }
    final sinDeclaracion = errorDeclaracionJurada(cliente.id);
    if (sinDeclaracion != null) {
      aviso(context, sinDeclaracion);
      return;
    }
    final limite = errorLimitePrestamos(store.prestamos, cliente.id);
    if (limite != null) {
      aviso(context, limite);
      return;
    }
    if (clienteConCuotaVencida(store.prestamos, cliente.id, DateTime.now())) {
      aviso(
        context,
        'Ese cliente tiene una cuota vencida sin pagar. Cobra esa primero. Si está al día, puede tener hasta 2 préstamos a la vez.',
      );
      return;
    }
    final letras = _letras;
    if (letras.length != n) {
      aviso(context, 'Revisa el monto, la tasa y las cuotas antes de guardar.');
      return;
    }
    final confirmar = await confirmarOperacion(
      context,
      titulo: 'Guardar borrador',
      mensaje:
          '${_seraSegundo ? '⚠ Atención: este será el SEGUNDO cupo de ${cliente.nombre} (el máximo es 2).\n\n' : ''}'
          'Se guardará un borrador de ${soles(m)} para ${cliente.nombre}.\n'
          'Las $n cuotas ${frecuencia.toLowerCase()} se crean recién cuando subas el contrato firmado (PDF o Word).\n'
          'Emisión $_fechaTexto.',
      boton: 'Guardar borrador',
    );
    if (!confirmar || !mounted) return;

    setState(() => _guardando = true);
    String? prestamoId;
    try {
      final db = Supabase.instance.client;
      final fila = await db
          .from('prestamos')
          .insert({
            'usuario_id': usuario.id,
            'cliente_id': clienteId,
            'fecha_emision': _fechaSql(fechaEmision),
            'monto_prestado': m,
            'tasa_interes': t,
            'numero_cuotas': n,
            'frecuencia_pago': frecuencia.toLowerCase(),
            'estado_prestamo': 'pendiente_contrato',
          })
          .select('id')
          .single();
      prestamoId = fila['id'] as String;
      String? numeroAsignado;
      try {
        final n = await db
            .from('prestamos')
            .select('numero_prestamo')
            .eq('id', prestamoId)
            .single();
        numeroAsignado = n['numero_prestamo']?.toString();
      } catch (_) {}

      // Sin cuotas todavía: el préstamo queda incompleto hasta el contrato.
      final p = store.registrarPrestamo(
        clienteId: clienteId!,
        monto: m,
        tasa: t,
        nCuotas: n,
        frecuencia: frecuencia,
        fecha: _fechaTexto,
        id: prestamoId,
        codigo: numeroAsignado,
        cuotasGeneradas: const [],
        estado: EstadoPrestamo.pendienteContrato,
      );
      if (!mounted) return;
      final subirAhora = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (c) => AlertDialog(
          title: Text('Borrador #${p.codigo} guardado'),
          content: const Text(
            'El préstamo aún no está activo. Adjunta el contrato firmado '
            '(PDF o Word) para generar las cuotas.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(c, false),
              child: const Text('Después'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(c, true),
              child: const Text('Adjuntar contrato firmado'),
            ),
          ],
        ),
      );
      if (!mounted) return;
      final nav = Navigator.of(context);
      nav.pushReplacement(
        MaterialPageRoute(builder: (_) => DetallePrestamoPage(prestamo: p)),
      );
      if (subirAhora == true) {
        nav.push(
          MaterialPageRoute(
            builder: (_) => ContratoPrestamoPage(prestamo: p),
          ),
        );
      }
    } catch (e) {
      // Si falló el alta, se intenta revertir el borrador.
      if (prestamoId != null) {
        try {
          await Supabase.instance.client
              .from('prestamos')
              .delete()
              .eq('id', prestamoId)
              .eq('usuario_id', usuario.id);
        } catch (_) {}
      }
      if (mounted) {
        aviso(
          context,
          _mensajeSinConexion(e) ??
              mensajeReglaServidor(e) ??
              'No se pudo guardar el préstamo. Inténtalo de nuevo.',
        );
      }
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  void dispose() {
    _relojHora?.cancel();
    for (final campo in [monto, tasa, cuotas]) {
      campo.removeListener(_refrescarResumen);
    }
    monto.dispose();
    tasa.dispose();
    cuotas.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: clientesConDeclaracion,
      builder: (context, _) {
        return Scaffold(
          appBar: barra('Nuevo préstamo'),
          body: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              const Text(
                'Cliente',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              if (store.clientes.isEmpty)
                Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Primero registra un cliente en la pestaña Clientes. Sin cliente no se puede crear el préstamo.',
                    style: TextStyle(color: CrediColors.muted, height: 1.35),
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: clienteId,
                  hint: const Text('Elige un cliente'),
                  decoration: InputDecoration(errorText: _errCliente),
                  items: store.clientes
                      .map(
                        (c) => DropdownMenuItem(
                          value: c.id,
                          child: Text(
                            c.nombre,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      )
                      .toList(),
                  onChanged: _guardando
                      ? null
                      : (v) => setState(() => clienteId = v),
                ),
              if (_errLimite != null)
                Container(
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: CrediColors.rojoSuave,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: CrediColors.rojo),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.block, color: CrediColors.rojo),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          _errLimite!,
                          style: const TextStyle(height: 1.35),
                        ),
                      ),
                    ],
                  ),
                )
              else if (_seraSegundo)
                Container(
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: CrediColors.ambarSuave,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: CrediColors.ambar),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: CrediColors.ambar,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'Este cliente ya tiene un préstamo vigente. Este sería su SEGUNDO préstamo y el último que se le puede dar hasta que termine de pagar uno.',
                          style: TextStyle(height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
              if (_clienteMoroso)
                Container(
                  margin: const EdgeInsets.only(top: 10),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: CrediColors.rojoSuave,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.warning_amber_rounded,
                        color: CrediColors.vino,
                      ),
                      SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'Este cliente tiene una cuota vencida sin pagar. Cobra esa primero para poder prestarle de nuevo. Si estuviera al día, podría tener hasta 2 préstamos a la vez.',
                          style: TextStyle(height: 1.35),
                        ),
                      ),
                    ],
                  ),
                ),
              const SizedBox(height: 14),
              Campo(
                label: 'Monto a prestar',
                controller: monto,
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                suffix: 'S/',
                hint: 'Ej. 1000',
                error: _errMonto,
                ayuda:
                    'Hasta ${soles(_maximoNuevo)} por préstamo. Puedes crear otro después.',
                inputFormatters: [
                  _LimiteNumericoFormatter(maximo: _maximoNuevo, decimales: 2),
                ],
              ),
              Campo(
                label: 'Interés del plazo completo',
                controller: tasa,
                keyboard: const TextInputType.numberWithOptions(decimal: true),
                suffix: '%',
                hint: 'Ej. 20',
                error: _errTasa,
                ayuda:
                    'No es por semana. S/ 1,000 al 20 % devuelven S/ 1,200 en total. Máximo ${adminStore.parametros.tasaMaxima} %.',
                inputFormatters: [
                  _LimiteNumericoFormatter(
                    maximo: adminStore.parametros.tasaMaxima,
                    decimales: 2,
                  ),
                ],
              ),
              const Text(
                'Frecuencia de pago',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: frecuencia,
                items: const ['Diaria', 'Semanal', 'Quincenal', 'Mensual']
                    .map((f) => DropdownMenuItem(value: f, child: Text(f)))
                    .toList(),
                onChanged: _guardando
                    ? null
                    : (v) {
                        if (v != null) setState(() => frecuencia = v);
                      },
              ),
              const SizedBox(height: 14),
              Campo(
                label: 'Número de cuotas',
                controller: cuotas,
                keyboard: TextInputType.number,
                hint: 'Ej. 4',
                error: _errCuotas,
                ayuda: textoAyudaCuotas(
                  frecuencia,
                  adminStore.parametros.cuotasMaximas,
                ),
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(2),
                ],
              ),
              const Text(
                'Fecha y hora de entrega',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _guardando ? null : _elegirFecha,
                      icon: const Icon(Icons.calendar_today),
                      label: Text(fechaTexto(fechaEmision)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _guardando ? null : _elegirHora,
                      icon: const Icon(Icons.schedule),
                      label: Text(
                        '${fechaEmision.hour.toString().padLeft(2, '0')}:${fechaEmision.minute.toString().padLeft(2, '0')}',
                      ),
                    ),
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Si no cambias la hora, queda la del momento en que toques Registrar.',
                  style: TextStyle(color: CrediColors.muted, fontSize: 12),
                ),
              ),
              const SizedBox(height: 16),
              _ResumenFechas(
                letras: _letras,
                frecuencia: frecuencia,
                fechaTexto: _fechaTexto,
              ),
              const SizedBox(height: 16),
              const Text(
                'Contrato privado de préstamo',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Descarga el contrato con los datos del préstamo. '
                'Después de guardar el borrador, en el detalle podrás '
                'adjuntar el contrato firmado (PDF o Word) para activarlo.',
                style: TextStyle(
                  color: CrediColors.muted,
                  height: 1.35,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _guardando
                    ? null
                    : (_errorContratoDescarga == null
                          ? _descargarContrato
                          : () => aviso(context, _errorContratoDescarga!)),
                icon: const Icon(Icons.description_outlined),
                label: const Text('Descargar contrato privado'),
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                onPressed: _guardando
                    ? null
                    : () => aviso(
                        context,
                        'Primero guarda el borrador. Luego, en el detalle del '
                        'préstamo, usa «Adjuntar contrato firmado».',
                      ),
                icon: const Icon(Icons.upload_file_outlined),
                label: const Text('Adjuntar contrato firmado'),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 4),
                child: Text(
                  'La carga del contrato firmado se habilita al guardar el borrador.',
                  style: TextStyle(
                    color: CrediColors.muted,
                    fontSize: 12,
                    height: 1.3,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              BotonVino(
                texto: _guardando
                    ? 'Guardando...'
                    : _clienteMoroso
                    ? 'Primero cobra la cuota vencida'
                    : 'Guardar borrador',
                onPressed:
                    _guardando || store.clientes.isEmpty || _clienteMoroso
                    ? null
                    : _registrar,
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ResumenFechas extends StatelessWidget {
  const _ResumenFechas({
    required this.letras,
    required this.frecuencia,
    required this.fechaTexto,
  });

  final List<LetraPrevista> letras;
  final String frecuencia;
  final String fechaTexto;

  @override
  Widget build(BuildContext context) {
    if (letras.isEmpty) {
      return Text(
        'Escribe el monto, la tasa y las cuotas para ver las fechas de pago.',
        style: TextStyle(color: CrediColors.muted, height: 1.35),
      );
    }
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Fechas de pago',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 16),
          ),
          const SizedBox(height: 4),
          Text(
            'Desde $fechaTexto. ${avisoPrimeraCuota(frecuencia)}',
            style: TextStyle(color: CrediColors.muted, height: 1.35),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Total a devolver',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
              Text(
                soles(totalADevolver(letras)),
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
            ],
          ),
          const SizedBox(height: 6),
          ...letras.map(
            (letra) => Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'Letra ${letra.numero} · ${fechaLetra(letra.fecha)}',
                    ),
                  ),
                  Text(
                    soles(letra.monto),
                    style: const TextStyle(fontWeight: FontWeight.w800),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CronogramaPage extends StatelessWidget {
  const CronogramaPage({super.key, required this.prestamo});

  final Prestamo prestamo;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final coincidencias = store.prestamos.where((p) => p.id == prestamo.id);
        final actual = coincidencias.isEmpty ? prestamo : coincidencias.first;
        final cliente = store.clienteDe(actual.clienteId);
        return Scaffold(
          appBar: barra('Cronograma de pagos'),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text(
                '${cliente.nombre} · #${actual.codigo}',
                style: const TextStyle(fontWeight: FontWeight.w800),
              ),
              Text(
                '${actual.frecuencia} · ${soles(actual.monto)}',
                style: TextStyle(color: CrediColors.muted),
              ),
              const SizedBox(height: 12),
              TarjetaCompromiso(prestamo: actual),
              const SizedBox(height: 12),
              _ComprobantesPrestamo(
                prestamo: actual,
                marca: actual.cuotas.fold<int>(
                  0,
                  (suma, c) => suma + (c.montoPagado * 100).round(),
                ),
              ),
              ...actual.cuotas.map((c) {
                final pagada =
                    c.saldoPendiente <= 0.001 || c.estado == EstadoCuota.pagada;
                final vencida = !pagada && c.estado == EstadoCuota.vencida;
                final parcial = !pagada && !vencida && c.montoPagado > 0;
                final estado = pagada
                    ? 'PAGADA'
                    : vencida
                    ? 'VENCIDA'
                    : parcial
                    ? 'ABONO PARCIAL'
                    : 'PENDIENTE';
                final colorCuota = pagada
                    ? CrediColors.verdeSuave
                    : vencida
                    ? CrediColors.rojoSuave
                    : parcial
                    ? CrediColors.ambarSuave
                    : CrediColors.superficie;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tarjeta(
                    color: colorCuota,
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '#${c.numero.toString().padLeft(2, '0')} · ${c.fecha}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              soles(c.saldoPendiente),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            ChipEstado(texto: estado),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 8),
              if (actual.saldo > 0.001)
                BotonVino(
                  texto: 'Registrar pago',
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RegistrarPagoPage(prestamo: actual),
                      ),
                    );
                    await _cargarDatosUsuarioIniciales();
                  },
                )
              else
                const ChipEstado(texto: 'FINALIZADO'),
            ],
          ),
        );
      },
    );
  }
}

class DetallePrestamoPage extends StatelessWidget {
  const DetallePrestamoPage({super.key, required this.prestamo});

  final Prestamo prestamo;

  Widget _celdaMetrica(String etiqueta, String valor) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            etiqueta,
            style: TextStyle(
              color: CrediColors.muted,
              fontSize: 11,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            valor,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w800, fontSize: 15),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final coincidencias = store.prestamos.where((p) => p.id == prestamo.id);
        final actual = coincidencias.isEmpty ? prestamo : coincidencias.first;
        final cliente = store.clienteDe(actual.clienteId);
        final avance = actual.cuotas.isEmpty
            ? 0.0
            : actual.pagadas / actual.cuotas.length;
        final siguiente = cuotaEnTurno(actual);
        final pendientes = actual.cuotas.length - actual.pagadas;

        return Scaffold(
          appBar: barra('Detalle del préstamo'),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Tarjeta(
                franja: actual.estado == EstadoPrestamo.atrasado
                    ? rojoAlerta
                    : CrediColors.vino,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                cliente.nombre,
                                style: const TextStyle(
                                  fontSize: 17,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                'Préstamo #${actual.codigo} · ${actual.frecuencia}',
                                style: TextStyle(
                                  color: CrediColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        ChipEstado(texto: etiquetaEstado(actual.estado)),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _celdaMetrica('Monto', soles(actual.monto)),
                        ),
                        Expanded(
                          child: _celdaMetrica('Saldo', soles(actual.saldo)),
                        ),
                        Expanded(
                          child: _celdaMetrica(
                            'Tasa',
                            '${actual.tasa.toStringAsFixed(0)}%',
                          ),
                        ),
                      ],
                    ),
                    Divider(height: 16, color: CrediColors.borde),
                    Row(
                      children: [
                        Expanded(
                          child: _celdaMetrica(
                            'Pagadas',
                            '${actual.pagadas} de ${actual.cuotas.length}',
                          ),
                        ),
                        Expanded(
                          child: _celdaMetrica('Pendientes', '$pendientes'),
                        ),
                        Expanded(
                          child: _celdaMetrica(
                            'Avance',
                            '${(avance * 100).round()}%',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: avance,
                        minHeight: 6,
                        color: CrediColors.vino,
                        backgroundColor: CrediColors.rosaSuave,
                      ),
                    ),
                    if ((actual.estado == EstadoPrestamo.activo ||
                            actual.estado == EstadoPrestamo.atrasado) &&
                        siguiente != null &&
                        actual.estado != EstadoPrestamo.pendienteContrato) ...[
                      const SizedBox(height: 12),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: CrediColors.superficieAlt,
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Siguiente · #${siguiente.numero} · ${siguiente.fecha}',
                              style: const TextStyle(
                                fontWeight: FontWeight.w700,
                                fontSize: 13,
                              ),
                            ),
                            const SizedBox(height: 8),
                            AccionesContacto(
                              cliente: cliente,
                              prestamo: actual,
                              cuota: siguiente,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 14),
              TarjetaContratoPrestamo(prestamo: actual),
              const SizedBox(height: 8),
              _YapeTrasContrato(
                prestamo: actual,
                marcaPagos: actual.cuotas.fold<int>(
                  0,
                  (suma, c) => suma + (c.montoPagado * 100).round(),
                ),
              ),
              if (actual.estado != EstadoPrestamo.pendienteContrato) ...[
                const SizedBox(height: 8),
                TarjetaCompromiso(prestamo: actual),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Cronograma',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  Text(
                    actual.estado == EstadoPrestamo.pendienteContrato
                        ? '${actual.numeroCuotas} letras (al activar)'
                        : '${actual.cuotas.length} letras',
                    style: TextStyle(
                      color: CrediColors.muted,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              if (actual.estado == EstadoPrestamo.pendienteContrato)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    'Todavía no hay cuotas: el préstamo se activa cuando subas el contrato firmado (PDF o Word).',
                    style: TextStyle(color: CrediColors.muted, height: 1.35),
                  ),
                )
              else if (actual.cuotas.isEmpty)
                Text(
                  'Este préstamo aún no tiene cuotas cargadas.',
                  style: TextStyle(color: CrediColors.muted),
                ),
              ...actual.cuotas.map((c) {
                final pagada =
                    c.saldoPendiente <= 0.001 || c.estado == EstadoCuota.pagada;
                final vencida = !pagada && c.estado == EstadoCuota.vencida;
                final parcial = !pagada && !vencida && c.montoPagado > 0;
                final estado = pagada
                    ? 'PAGADA'
                    : vencida
                    ? 'VENCIDA'
                    : parcial
                    ? 'ABONO'
                    : 'PENDIENTE';
                final colorCuota = pagada
                    ? CrediColors.verdeSuave
                    : vencida
                    ? CrediColors.rojoSuave
                    : parcial
                    ? CrediColors.ambarSuave
                    : CrediColors.superficie;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Tarjeta(
                    color: colorCuota,
                    franja: vencida
                        ? CrediColors.rojo
                        : (pagada ? CrediColors.verde : null),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 36,
                          child: Text(
                            '#${c.numero.toString().padLeft(2, '0')}',
                            style: const TextStyle(fontWeight: FontWeight.w800),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            c.fecha,
                            style: TextStyle(
                              color: CrediColors.muted,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        Text(
                          soles(c.saldoPendiente),
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        const SizedBox(width: 8),
                        ChipEstado(texto: estado),
                      ],
                    ),
                  ),
                );
              }),
              const SizedBox(height: 10),
              if (actual.estado == EstadoPrestamo.pendienteContrato)
                const Align(
                  alignment: Alignment.centerLeft,
                  child: ChipEstado(texto: 'INCOMPLETO'),
                )
              else if (actual.saldo > 0.001)
                BotonVino(
                  texto: 'Registrar pago',
                  onPressed: () async {
                    await Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RegistrarPagoPage(prestamo: actual),
                      ),
                    );
                    await _cargarDatosUsuarioIniciales();
                  },
                )
              else
                const Align(
                  alignment: Alignment.centerLeft,
                  child: ChipEstado(texto: 'FINALIZADO'),
                ),
              const SizedBox(height: 8),
              OutlinedButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => ObservacionPage(prestamo: actual),
                  ),
                ),
                child: const Text('Registrar observación'),
              ),
              if (actual.estado == EstadoPrestamo.activo ||
                  actual.estado == EstadoPrestamo.atrasado ||
                  actual.estado == EstadoPrestamo.pendienteContrato) ...[
                const SizedBox(height: 8),
                _TacharPrestamo(prestamo: actual),
              ],
              if (actual.observaciones.isNotEmpty) ...[
                const SizedBox(height: 14),
                const Text(
                  'Observaciones',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
                ...actual.observaciones.map(
                  (o) => Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Tarjeta(child: Text(o)),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _TacharPrestamo extends StatefulWidget {
  const _TacharPrestamo({required this.prestamo});

  final Prestamo prestamo;

  @override
  State<_TacharPrestamo> createState() => _TacharPrestamoState();
}

class _TacharPrestamoState extends State<_TacharPrestamo> {
  bool _ocupado = false;

  Future<void> _tachar() async {
    final prestamo = widget.prestamo;
    final cliente = store.clienteDe(prestamo.clienteId);
    final ok = await confirmarOperacion(
      context,
      titulo: 'Tachar préstamo',
      mensaje:
          'Se tacha el préstamo de ${cliente.nombre} por ${soles(prestamo.monto)}. '
          'No tiene cobros anotados y pasará a Cancelados.',
      boton: 'Tachar',
    );
    if (!ok || !mounted) return;
    final usuario = Supabase.instance.client.auth.currentUser;
    if (usuario == null) {
      aviso(context, 'Inicia sesión para tachar el préstamo');
      return;
    }
    setState(() => _ocupado = true);
    try {
      await subirPendientes(usuario.id, _subirAnotacion);
      await Supabase.instance.client
          .from('prestamos')
          .update({'estado_prestamo': 'cancelado'})
          .eq('id', prestamo.id)
          .eq('usuario_id', usuario.id);
      try {
        await Supabase.instance.client
            .from('recordatorios')
            .delete()
            .eq('prestamo_id', prestamo.id)
            .eq('usuario_id', usuario.id);
      } catch (e) {
        if (esFalloDeRed(e)) rethrow;
      }
      tacharEnCuaderno(prestamo);
      await guardarCopia(usuario.id);
      if (!mounted) return;
      aviso(context, 'Préstamo tachado');
      Navigator.pop(context);
    } catch (e) {
      if (esFalloDeRed(e)) {
        await encolar(
          usuario.id,
          AnotacionPendiente(
            tipo: 'tachado',
            datos: {'prestamoId': prestamo.id},
          ),
        );
        tacharEnCuaderno(prestamo);
        await guardarCopia(usuario.id);
        store.anotacionesPorSubir = await contarPendientes(usuario.id);
        store.copiaLocal = true;
        store.notificarCambios();
        if (!mounted) return;
        aviso(
          context,
          'Quedó tachado en el cuaderno. Se sube cuando haya señal.',
        );
        Navigator.pop(context);
        return;
      }
      if (mounted) aviso(context, 'No se pudo tachar el préstamo.');
    } finally {
      if (mounted) setState(() => _ocupado = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!sePuedeTachar(widget.prestamo)) {
      return Text(
        'Este préstamo ya tiene cobros anotados, por eso no se tacha.',
        style: TextStyle(color: CrediColors.muted, height: 1.35),
      );
    }
    return OutlinedButton(
      onPressed: _ocupado ? null : _tachar,
      child: Text(_ocupado ? 'Tachando...' : 'Tachar préstamo'),
    );
  }
}

class ElegirPrestamoPagoPage extends StatefulWidget {
  const ElegirPrestamoPagoPage({super.key});

  @override
  State<ElegirPrestamoPagoPage> createState() => _ElegirPrestamoPagoPageState();
}

class _ElegirPrestamoPagoPageState extends State<ElegirPrestamoPagoPage> {
  final busqueda = TextEditingController();
  String filtro = 'Todos';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final q = busqueda.text.trim().toLowerCase();
        final lista = store.prestamos.where((p) {
          if (p.estado == EstadoPrestamo.cancelado) return false;
          if (filtro == 'Atrasados' && p.estado != EstadoPrestamo.atrasado)
            return false;
          if (filtro == 'Al día' && p.estado != EstadoPrestamo.activo)
            return false;
          if (q.isNotEmpty) {
            final c = store.clienteDe(p.clienteId);
            if (!'${c.nombre} ${c.dni} ${p.codigo}'.toLowerCase().contains(q))
              return false;
          }
          return true;
        }).toList();

        return Scaffold(
          appBar: barra('Registrar pago'),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: busqueda,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Buscar por nombre, DNI o #préstamo',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: q.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(busqueda.clear),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: ['Todos', 'Atrasados', 'Al día']
                      .map(
                        (f) => FiltroChip(
                          texto: f,
                          activo: filtro == f,
                          onTap: () => setState(() => filtro = f),
                        ),
                      )
                      .toList(),
                ),
              ),
              const SizedBox(height: 10),
              if (lista.isEmpty)
                const EstadoVacio(
                  icono: Icons.search_off,
                  titulo: 'No encontré préstamos',
                  detalle:
                      'Prueba con otro nombre o con el número del préstamo.',
                ),
              ...lista.map((p) {
                final c = store.clienteDe(p.clienteId);
                final atrasado = p.estado == EstadoPrestamo.atrasado;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tarjeta(
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => RegistrarPagoPage(prestamo: p),
                      ),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                c.nombre,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              Text(
                                '#${p.codigo} · ${p.frecuencia}',
                                style: TextStyle(
                                  color: CrediColors.muted,
                                  fontSize: 12,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              soles(p.saldo),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            ChipEstado(texto: atrasado ? 'ATRASADO' : 'ACTIVO'),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }
}

class RegistrarPagoPage extends StatefulWidget {
  const RegistrarPagoPage({super.key, required this.prestamo, this.cuota});

  final Prestamo prestamo;
  final Cuota? cuota;

  @override
  State<RegistrarPagoPage> createState() => _RegistrarPagoPageState();
}

class _RegistrarPagoPageState extends State<RegistrarPagoPage> {
  Cuota? seleccion;
  final monto = TextEditingController();
  final recargo = TextEditingController(text: '0.00');
  final fecha = TextEditingController(text: hoyTexto());
  bool _guardando = false;
  Uint8List? _foto;

  double get _recargoIngresado {
    final valor = double.tryParse(recargo.text.trim().replaceAll(',', '.'));
    if (valor == null || !valor.isFinite || valor < 0) return 0;
    if (valor > 1000) return 1000;
    return double.parse(valor.toStringAsFixed(2));
  }

  bool get _cuotaAtrasada {
    final cuota = seleccion;
    if (cuota == null) return false;
    final vence = parseFecha(cuota.fecha);
    if (vence == null) return cuota.estado == EstadoCuota.vencida;
    final dia = parseFecha(fecha.text) ?? DateTime.now();
    final momento = momentoDelCobro(
      vence: vence,
      diaPago: dia,
      ahora: DateTime.now(),
    );
    return recargoSugerido(vence, momento) > 0;
  }

  void _aplicarRecargoSugerido() {
    final cuota = seleccion;
    if (cuota == null) return;
    final vence = parseFecha(cuota.fecha);
    var sugerido = 0.0;
    if (vence != null) {
      final dia = parseFecha(fecha.text) ?? DateTime.now();
      final momento = momentoDelCobro(
        vence: vence,
        diaPago: dia,
        ahora: DateTime.now(),
      );
      sugerido = recargoSugerido(vence, momento);
    }
    recargo.text = sugerido.toStringAsFixed(2);
    monto.text = (cuota.saldoPendiente + sugerido).toStringAsFixed(2);
  }

  void _aplicarRecargoAlMonto() {
    final cuota = seleccion;
    if (cuota == null) return;
    monto.text = (cuota.saldoPendiente + _recargoIngresado).toStringAsFixed(2);
  }

  @override
  void dispose() {
    monto.dispose();
    recargo.dispose();
    fecha.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    seleccion = cuotaEnTurno(widget.prestamo);
    _aplicarRecargoSugerido();
    monto.addListener(() {
      if (mounted) setState(() {});
    });
  }

  /// Solo cuenta el recargo si la cuota de verdad está atrasada.
  double get _extra => _cuotaAtrasada ? _recargoIngresado : 0.0;

  String? get _errRecargo => _cuotaAtrasada ? errorRecargo(recargo.text) : null;

  String? get _errMonto {
    final cuota = seleccion;
    if (cuota == null) return null;
    return errorMontoPago(monto.text, cuota.saldoPendiente + _extra);
  }

  bool get _montoCabe =>
      seleccion != null && _errMonto == null && _errRecargo == null;

  @override
  Widget build(BuildContext context) {
    final p = widget.prestamo;
    final c = store.clienteDe(p.clienteId);
    final pendientes = p.cuotas.where((x) => x.saldoPendiente > 0).toList()
      ..sort((a, b) => a.numero.compareTo(b.numero));
    final turno = cuotaEnTurno(p);
    final numeroTurno = (turno?.numero ?? 0).toString().padLeft(2, '0');

    return Scaffold(
      appBar: barra('Registrar pago'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: CrediColors.vinoOscuro,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  c.nombre,
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                  ),
                ),
                Text(
                  'DNI ${c.dni}',
                  style: const TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Text(
                      'PRÉSTAMO #${p.codigo}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                    const Spacer(),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: CrediColors.verdeSuave,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        'Saldo ${soles(p.saldo)}',
                        style: TextStyle(
                          color: CrediColors.verde,
                          fontWeight: FontWeight.w800,
                          fontSize: 12,
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'Cuotas pendientes',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            turno == null
                ? 'No hay cuotas pendientes.'
                : 'Se anota en orden. Ahora toca la cuota $numeroTurno.',
            style: TextStyle(
              color: CrediColors.muted,
              fontSize: 13,
              height: 1.35,
            ),
          ),
          const SizedBox(height: 8),
          if (pendientes.isEmpty) const Text('No hay cuotas pendientes.'),
          ...pendientes.map((cuota) {
            final enTurno = turno != null && cuota.numero == turno.numero;
            final sel = enTurno && seleccion == cuota;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tarjeta(
                color: sel
                    ? CrediColors.rosaSuave
                    : !enTurno
                    ? CrediColors.superficieAlt
                    : cuota.estado == EstadoCuota.vencida
                    ? CrediColors.rojoSuave
                    : CrediColors.superficie,
                onTap: _guardando
                    ? null
                    : () {
                        if (!enTurno) {
                          aviso(
                            context,
                            'Primero anota la cuota $numeroTurno. Van en orden.',
                          );
                          return;
                        }
                        setState(() {
                          seleccion = cuota;
                          _aplicarRecargoSugerido();
                        });
                      },
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            '#${cuota.numero.toString().padLeft(2, '0')} · ${cuota.fecha}',
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                          Text(
                            !enTurno
                                ? 'DESPUÉS DE LA $numeroTurno'
                                : cuota.estado == EstadoCuota.pagada
                                ? 'PAGADA'
                                : cuota.montoPagado > 0
                                ? 'ABONO PARCIAL'
                                : cuota.estado == EstadoCuota.vencida
                                ? 'VENCIDA'
                                : 'PENDIENTE',
                            style: TextStyle(
                              fontSize: 12,
                              color: CrediColors.muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Text(
                      soles(cuota.saldoPendiente),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                  ],
                ),
              ),
            );
          }),
          Campo(
            label: 'Monto recibido',
            controller: monto,
            keyboard: const TextInputType.numberWithOptions(decimal: true),
            suffix: 'S/',
            locked: _guardando,
            error: _errMonto,
            inputFormatters: [
              _LimiteNumericoFormatter(maximo: 10000000, decimales: 2),
            ],
            ayuda: seleccion == null
                ? 'Elige una cuota'
                : 'Falta ${soles(seleccion!.saldoPendiente + _extra)}. Puede ser un abono menor.',
          ),
          Campo(
            label: 'Fecha del pago',
            controller: fecha,
            readOnly: true,
            locked: _guardando,
            ayuda:
                'Toca para cambiarla. No puede ser anterior al préstamo ni futura.',
            onTap: _guardando
                ? null
                : () async {
                    final ahora = DateTime.now();
                    final inicial =
                        DateTime.tryParse(
                          fecha.text.split('/').length == 3
                              ? fecha.text.split('/').reversed.join('-')
                              : fecha.text,
                        ) ??
                        ahora;
                    final desde = parseFecha(widget.prestamo.fecha);
                    final primero = desde == null
                        ? DateTime(2020)
                        : DateTime(desde.year, desde.month, desde.day);
                    final sugerida = inicial.isAfter(ahora) ? ahora : inicial;
                    final elegida = await showDatePicker(
                      context: context,
                      initialDate: sugerida.isBefore(primero)
                          ? primero
                          : sugerida,
                      firstDate: primero.isAfter(ahora) ? ahora : primero,
                      lastDate: ahora,
                      helpText: 'Selecciona la fecha del pago',
                      confirmText: 'Aceptar',
                    );
                    if (elegida != null) {
                      fecha.text =
                          '${elegida.day.toString().padLeft(2, '0')}/${elegida.month.toString().padLeft(2, '0')}/${elegida.year}';
                      _aplicarRecargoSugerido();
                      setState(() {});
                    }
                  },
          ),
          const SizedBox(height: 8),
          if (_cuotaAtrasada)
            Campo(
              label: 'Recargo por atraso (S/)',
              controller: recargo,
              keyboard: const TextInputType.numberWithOptions(decimal: true),
              suffix: 'S/',
              locked: _guardando,
              error: _errRecargo,
              inputFormatters: [
                _LimiteNumericoFormatter(maximo: 10000000, decimales: 2),
              ],
              ayuda:
                  'Pagó tarde. Sugerido S/ 10 por semana de atraso. Puedes cambiarlo o dejarlo en 0.',
              onChanged: (_) => setState(_aplicarRecargoAlMonto),
            ),
          const SizedBox(height: 8),
          SelectorFoto(
            titulo: 'Foto del pago (opcional)',
            ayuda:
                'Captura de Yape o del voucher de esta cuota. Si no la tienes, el cobro igual se anota.',
            foto: _foto,
            bloqueado: _guardando,
            onCambio: (bytes) => setState(() => _foto = bytes),
          ),
          const SizedBox(height: 8),
          BotonVino(
            texto: 'Registrar pago',
            cargando: _guardando,
            onPressed: !_montoCabe || _guardando
                ? null
                : () async {
                    final cuota = seleccion!;
                    final m = double.tryParse(
                      monto.text.trim().replaceAll(',', '.'),
                    );
                    if (m == null || !m.isFinite || m <= 0) {
                      aviso(context, 'Ingresa un monto válido mayor que cero');
                      return;
                    }
                    if (cuota.id == null || cuota.id!.isEmpty) {
                      aviso(
                        context,
                        'No se encontró el identificador de la cuota. Actualiza los datos e inténtalo de nuevo.',
                      );
                      return;
                    }
                    final turnoActual = cuotaEnTurno(p);
                    if (turnoActual == null ||
                        turnoActual.numero != cuota.numero) {
                      aviso(
                        context,
                        'Primero anota la cuota ${turnoActual?.numero ?? 1}. Van en orden.',
                      );
                      return;
                    }
                    final extra = _cuotaAtrasada ? _recargoIngresado : 0.0;
                    if (m > cuota.saldoPendiente + extra + 0.001) {
                      aviso(
                        context,
                        'El monto supera el saldo de la cuota más el recargo (${soles(cuota.saldoPendiente + extra)})',
                      );
                      return;
                    }
                    final fechaElegida = parseFecha(fecha.text);
                    final hoy = DateTime.now();
                    final hoyDia = DateTime(hoy.year, hoy.month, hoy.day);
                    if (fechaElegida == null ||
                        DateTime(
                          fechaElegida.year,
                          fechaElegida.month,
                          fechaElegida.day,
                        ).isAfter(hoyDia)) {
                      aviso(
                        context,
                        'Ingresa una fecha válida que no sea futura',
                      );
                      return;
                    }
                    final montoPago = double.parse(m.toStringAsFixed(2));
                    final fechaSql =
                        '${fechaElegida.year.toString().padLeft(4, '0')}-${fechaElegida.month.toString().padLeft(2, '0')}-${fechaElegida.day.toString().padLeft(2, '0')}';
                    final cliente = store.clienteDe(p.clienteId);
                    final confirmar = await confirmarOperacion(
                      context,
                      titulo: 'Confirmar pago',
                      mensaje: extra > 0
                          ? 'Registrar ${soles(montoPago)} de ${cliente.nombre}, cuota ${cuota.numero}, con fecha ${fecha.text}. Incluye recargo de ${soles(extra)}.'
                          : 'Registrar ${soles(montoPago)} de ${cliente.nombre}, cuota ${cuota.numero}, con fecha ${fecha.text}.',
                      boton: 'Guardar pago',
                    );
                    if (!confirmar || !mounted) return;
                    setState(() => _guardando = true);
                    var recargoAplicado = false;
                    try {
                      final usuario = Supabase.instance.client.auth.currentUser;
                      if (usuario != null) {
                        await subirPendientes(usuario.id, _subirAnotacion);
                      }
                      final saldoReal = await _saldoRegistrado(cuota.id!);
                      if (!context.mounted) return;
                      if (saldoReal == null) {
                        aviso(
                          context,
                          'No se encontró la cuota para tu usuario. Actualiza el cronograma e inténtalo de nuevo.',
                        );
                        await _cargarDatosUsuarioIniciales();
                        return;
                      }
                      if (saldoReal <= 0.001) {
                        store.aplicarAbono(cuota, cuota.saldoPendiente);
                        aviso(
                          context,
                          'Esta cuota ya está completamente pagada.',
                        );
                        await _cargarDatosUsuarioIniciales();
                        return;
                      }
                      final yaCargado =
                          extra > 0 &&
                          saldoReal + 0.001 >= cuota.saldoPendiente + extra;
                      final tope = yaCargado ? saldoReal : saldoReal + extra;
                      if (montoPago > tope + 0.001) {
                        monto.text = tope.toStringAsFixed(2);
                        aviso(
                          context,
                          'El monto supera el saldo pendiente (${soles(tope)})',
                        );
                        return;
                      }
                      if (extra > 0 && !yaCargado) {
                        await Supabase.instance.client.rpc(
                          'sumar_recargo_cuota',
                          params: {'p_cuota_id': cuota.id, 'p_recargo': extra},
                        );
                        recargoAplicado = true;
                        cuota.monto = double.parse(
                          (cuota.monto + extra).toStringAsFixed(2),
                        );
                      } else if (yaCargado) {
                        recargoAplicado = true;
                        cuota.monto = double.parse(
                          (cuota.montoPagado + saldoReal).toStringAsFixed(2),
                        );
                      }
                      await Supabase.instance.client.rpc(
                        'registrar_pago_cuota',
                        params: {
                          'p_cuota_id': cuota.id,
                          'p_monto': montoPago,
                          'p_fecha_pago': fechaSql,
                          'p_metodo_pago': 'efectivo',
                          'p_tipo_movimiento': 'abono',
                        },
                      );
                      final foto = _foto;
                      var fotoSubio = foto == null;
                      if (foto != null && p.id.isNotEmpty) {
                        try {
                          await guardarComprobante(
                            prestamoId: p.id,
                            cuotaId: cuota.id,
                            bytes: foto,
                          );
                          fotoSubio = true;
                        } catch (_) {
                          fotoSubio = false;
                        }
                      }
                      store.aplicarAbono(cuota, montoPago);
                      final saldoRestante = p.saldo;
                      final reciboCliente = cliente;
                      final textoRecibo = mensajeRecibo(
                        cliente: reciboCliente.nombre,
                        prestamista: nombreDelPrestamista(),
                        codigo: p.codigo,
                        cuotaNumero: cuota.numero,
                        monto: montoPago,
                        fecha: fecha.text.trim(),
                        saldoPrestamo: saldoRestante,
                      );
                      await _cargarDatosUsuarioIniciales();
                      if (!context.mounted) return;
                      final messenger = ScaffoldMessenger.of(context);
                      messenger.showSnackBar(
                        SnackBar(
                          duration: const Duration(seconds: 10),
                          content: Text(
                            fotoSubio
                                ? 'Pago guardado correctamente'
                                : 'El pago quedó guardado, pero la foto no se pudo subir.',
                          ),
                          action: SnackBarAction(
                            label: 'Enviar recibo',
                            onPressed: () => abrirWhatsappCon(
                              messenger,
                              reciboCliente.telefono,
                              textoRecibo,
                            ),
                          ),
                        ),
                      );
                      Navigator.pop(context, true);
                    } on AuthException {
                      if (!context.mounted) return;
                      aviso(
                        context,
                        'La sesión expiró. Vuelve a iniciar sesión e inténtalo de nuevo.',
                      );
                    } catch (e) {
                      if (!context.mounted) return;
                      final usuario = Supabase.instance.client.auth.currentUser;
                      if (esFalloDeRed(e) && usuario != null) {
                        if (!recargoAplicado && extra > 0) {
                          cuota.monto = double.parse(
                            (cuota.monto + extra).toStringAsFixed(2),
                          );
                          await encolar(
                            usuario.id,
                            AnotacionPendiente(
                              tipo: 'recargo',
                              datos: {'cuotaId': cuota.id, 'recargo': extra},
                            ),
                          );
                        }
                        await encolar(
                          usuario.id,
                          AnotacionPendiente(
                            tipo: 'cobro',
                            datos: {
                              'cuotaId': cuota.id,
                              'monto': montoPago,
                              'fecha': fechaSql,
                            },
                          ),
                        );
                        final foto = _foto;
                        if (foto != null && p.id.isNotEmpty) {
                          await encolar(
                            usuario.id,
                            AnotacionPendiente(
                              tipo: 'comprobante',
                              datos: {
                                'prestamoId': p.id,
                                'cuotaId': cuota.id,
                                'foto': base64Encode(foto),
                              },
                            ),
                          );
                        }
                        anotarCobroEnCuaderno(
                          prestamo: p,
                          cuota: cuota,
                          monto: montoPago,
                          fechaTexto: fecha.text,
                        );
                        await guardarCopia(usuario.id);
                        store.anotacionesPorSubir = await contarPendientes(
                          usuario.id,
                        );
                        store.notificarCambios();
                        if (!context.mounted) return;
                        aviso(
                          context,
                          _foto == null
                              ? 'Quedó anotado en el cuaderno. Se sube cuando haya señal.'
                              : 'Quedó anotado en el cuaderno. La foto se sube cuando haya señal.',
                        );
                        Navigator.pop(context, true);
                        return;
                      }
                      aviso(context, _mensajeErrorPago(e));
                    } finally {
                      if (mounted) setState(() => _guardando = false);
                    }
                  },
          ),
        ],
      ),
    );
  }
}

class HistorialPagosPage extends StatelessWidget {
  const HistorialPagosPage({super.key, required this.prestamo});

  final Prestamo prestamo;

  @override
  Widget build(BuildContext context) {
    final movimientos = store.pagos
        .where((p) => p.prestamoId == prestamo.id)
        .toList();
    final cliente = store.clienteDe(prestamo.clienteId).nombre;
    return Scaffold(
      appBar: barra('Historial de pagos'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Text(
            '$cliente · #${prestamo.codigo}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          _ComprobantesPrestamo(
            prestamo: prestamo,
            marca: prestamo.cuotas.fold<int>(
              0,
              (suma, c) => suma + (c.montoPagado * 100).round(),
            ),
          ),
          if (movimientos.isEmpty)
            const Text('Aún no hay pagos en este préstamo.'),
          ...movimientos.map(
            (pago) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tarjeta(
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${pago.detalle.isEmpty ? 'Pago de cuota' : pago.detalle}\n${pago.fecha}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                    Text(
                      soles(pago.monto),
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    IconButton(
                      tooltip: 'Enviar recibo por WhatsApp',
                      color: CrediColors.whatsapp,
                      icon: const Icon(Icons.chat_outlined),
                      onPressed: () {
                        final c = store.clienteDe(prestamo.clienteId);
                        abrirWhatsapp(
                          context,
                          c.telefono,
                          mensajeRecibo(
                            cliente: c.nombre,
                            prestamista: nombreDelPrestamista(),
                            codigo: prestamo.codigo,
                            cuotaNumero: pago.cuotaNumero,
                            monto: pago.monto,
                            fecha: pago.fecha,
                          ),
                        );
                      },
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class CuotasPage extends StatefulWidget {
  const CuotasPage({super.key});

  @override
  State<CuotasPage> createState() => _CuotasPageState();
}

class _CuotasPageState extends State<CuotasPage> {
  final busqueda = TextEditingController();
  String estado = 'Todas';
  String frecuencia = 'Todas';

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final q = busqueda.text.trim().toLowerCase();
        final items = store.cuotasPorCobrar.where((e) {
          final vencida = e.value.estado == EstadoCuota.vencida;
          if (estado == 'Vencidas' && !vencida) return false;
          if (estado == 'Pendientes' && vencida) return false;
          if (frecuencia != 'Todas' && e.key.frecuencia != frecuencia)
            return false;
          if (q.isNotEmpty) {
            final c = store.clienteDe(e.key.clienteId);
            if (!'${c.nombre} ${e.key.codigo}'.toLowerCase().contains(q))
              return false;
          }
          return true;
        }).toList();
        final total = items.fold<double>(0, (s, e) => s + e.value.monto);

        return Scaffold(
          appBar: barra('Cuotas por cobrar'),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              TextField(
                controller: busqueda,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Buscar por cliente o #préstamo',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: q.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(busqueda.clear),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: ['Todas', 'Vencidas', 'Pendientes']
                      .map(
                        (f) => FiltroChip(
                          texto: f,
                          activo: estado == f,
                          onTap: () => setState(() => estado = f),
                        ),
                      )
                      .toList(),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children:
                      ['Todas', 'Diaria', 'Semanal', 'Quincenal', 'Mensual']
                          .map(
                            (f) => FiltroChip(
                              texto: f,
                              activo: frecuencia == f,
                              onTap: () => setState(() => frecuencia = f),
                            ),
                          )
                          .toList(),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '${items.length} cuotas · ${soles(total)}',
                style: TextStyle(
                  color: CrediColors.muted,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 8),
              if (items.isEmpty)
                const EstadoVacio(
                  icono: Icons.event_available_outlined,
                  titulo: 'Sin cuotas para este filtro',
                  detalle:
                      'No hay cuotas por cobrar con lo que elegiste. Prueba con «Todas».',
                ),
              ...items.map((e) {
                final cliente = store.clienteDe(e.key.clienteId);
                final vencida = e.value.estado == EstadoCuota.vencida;
                return Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tarjeta(
                    franja: vencida ? rojoAlerta : null,
                    onTap: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) =>
                            RegistrarPagoPage(prestamo: e.key, cuota: e.value),
                      ),
                    ),
                    child: Column(
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    cliente.nombre,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    '#${e.key.codigo} · cuota ${e.value.numero} · ${e.value.fecha}',
                                    style: TextStyle(
                                      color: CrediColors.muted,
                                      fontSize: 12,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  soles(e.value.monto),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                ChipEstado(
                                  texto: vencida ? 'VENCIDA' : 'PENDIENTE',
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        AccionesContacto(
                          cliente: cliente,
                          prestamo: e.key,
                          cuota: e.value,
                        ),
                      ],
                    ),
                  ),
                );
              }),
            ],
          ),
        );
      },
    );
  }
}

class AvisosPage extends StatefulWidget {
  const AvisosPage({super.key});

  @override
  State<AvisosPage> createState() => _AvisosPageState();
}

class _AvisosPageState extends State<AvisosPage> {
  final busqueda = TextEditingController();
  TipoAviso? tipo;
  bool soloNoLeidas = false;

  IconData _icono(TipoAviso t) {
    switch (t) {
      case TipoAviso.vencida:
        return Icons.error_outline;
      case TipoAviso.porVencer:
        return Icons.schedule;
      case TipoAviso.pago:
        return Icons.check_circle_outline;
    }
  }

  Widget _chip(String texto, bool activo, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(texto),
        selected: activo,
        selectedColor: CrediColors.vinoBoton,
        labelStyle: TextStyle(
          color: activo ? Colors.white : CrediColors.texto,
          fontWeight: FontWeight.w700,
        ),
        showCheckmark: false,
        onSelected: (_) => onTap(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final q = busqueda.text.trim().toLowerCase();
    final lista = store.avisos.where((a) {
      if (tipo != null && a.tipo != tipo) return false;
      if (soloNoLeidas && a.leido) return false;
      if (q.isNotEmpty && !a.texto.toLowerCase().contains(q)) return false;
      return true;
    }).toList();

    return SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Center(
            child: Text(
              'Notificaciones',
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Avisos automáticos de cuotas y confirmaciones de pago.',
            style: TextStyle(color: CrediColors.muted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: busqueda,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              hintText: 'Buscar por cliente o préstamo',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: q.isEmpty
                  ? null
                  : IconButton(
                      icon: const Icon(Icons.close),
                      onPressed: () => setState(busqueda.clear),
                    ),
            ),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _chip('Todos', tipo == null, () => setState(() => tipo = null)),
                _chip(
                  'Vencidas',
                  tipo == TipoAviso.vencida,
                  () => setState(() => tipo = TipoAviso.vencida),
                ),
                _chip(
                  'Por vencer',
                  tipo == TipoAviso.porVencer,
                  () => setState(() => tipo = TipoAviso.porVencer),
                ),
                _chip(
                  'Pagos',
                  tipo == TipoAviso.pago,
                  () => setState(() => tipo = TipoAviso.pago),
                ),
                _chip(
                  'No leídas',
                  soloNoLeidas,
                  () => setState(() => soloNoLeidas = !soloNoLeidas),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          if (lista.isEmpty)
            const EstadoVacio(
              icono: Icons.notifications_none,
              titulo: 'No hay avisos por ahora',
              detalle:
                  'Aquí aparecerán los pagos anotados y las cuotas que se acercan.',
            ),
          ...lista.map(
            (a) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Tarjeta(
                onTap: () => setState(() => store.marcarLeido(a)),
                child: Row(
                  children: [
                    Icon(_icono(a.tipo), color: CrediColors.vino),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            a.texto,
                            style: TextStyle(
                              fontWeight: a.leido
                                  ? FontWeight.w400
                                  : FontWeight.w800,
                            ),
                          ),
                          Text(
                            a.fecha,
                            style: TextStyle(
                              color: CrediColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (!a.leido)
                      Icon(Icons.circle, size: 10, color: CrediColors.vino),
                  ],
                ),
              ),
            ),
          ),
          const SizedBox(height: 8),
          BotonVino(
            texto: 'Ver recordatorios',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const RecordatoriosPage()),
            ),
          ),
        ],
      ),
    );
  }
}

class RecordatoriosPage extends StatefulWidget {
  const RecordatoriosPage({super.key});

  @override
  State<RecordatoriosPage> createState() => _RecordatoriosPageState();
}

class _RecordatoriosPageState extends State<RecordatoriosPage> {
  final busqueda = TextEditingController();
  String estado = 'Pendientes';
  String? motivo;

  static const motivos = [
    'Cuota próxima a vencer',
    'Cuota vencida',
    'Confirmar pago',
  ];

  Widget _chip(String texto, bool activo, VoidCallback onTap) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(texto),
        selected: activo,
        selectedColor: CrediColors.vinoBoton,
        labelStyle: TextStyle(
          color: activo ? Colors.white : CrediColors.texto,
          fontWeight: FontWeight.w700,
        ),
        showCheckmark: false,
        onSelected: (_) => onTap(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final q = busqueda.text.trim().toLowerCase();
        final lista = store.recordatorios.where((r) {
          if (estado == 'Pendientes' && r.cumplido) return false;
          if (estado == 'Cumplidos' && !r.cumplido) return false;
          if (motivo != null && r.motivo != motivo) return false;
          if (q.isNotEmpty && !r.titulo.toLowerCase().contains(q)) return false;
          return true;
        }).toList();

        return Scaffold(
          appBar: barra('Recordatorios'),
          floatingActionButton: FloatingActionButton(
            backgroundColor: CrediColors.vinoBoton,
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => const NuevoRecordatorioPage()),
            ),
            child: const Icon(Icons.add, color: Colors.white),
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const _AjustesAvisos(),
              const SizedBox(height: 12),
              TextField(
                controller: busqueda,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Buscar por cliente o préstamo',
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: q.isEmpty
                      ? null
                      : IconButton(
                          icon: const Icon(Icons.close),
                          onPressed: () => setState(busqueda.clear),
                        ),
                ),
              ),
              const SizedBox(height: 10),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: ['Pendientes', 'Cumplidos', 'Todos']
                      .map(
                        (e) => _chip(
                          e,
                          estado == e,
                          () => setState(() => estado = e),
                        ),
                      )
                      .toList(),
                ),
              ),
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    _chip(
                      'Todos los motivos',
                      motivo == null,
                      () => setState(() => motivo = null),
                    ),
                    ...motivos.map(
                      (m) => _chip(
                        m,
                        motivo == m,
                        () => setState(() => motivo = m),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              if (lista.isEmpty)
                const EstadoVacio(
                  icono: Icons.alarm_add_outlined,
                  titulo: 'Sin recordatorios',
                  detalle:
                      'Programa uno y el teléfono te avisa a la hora que elijas, aunque la app esté cerrada.',
                ),
              ...lista.map(
                (r) => Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Tarjeta(
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () async {
                            final usuario =
                                Supabase.instance.client.auth.currentUser;
                            if (usuario == null || r.id == null) {
                              aviso(
                                context,
                                'No se pudo identificar el recordatorio',
                              );
                              return;
                            }
                            final nuevoEstado = r.cumplido
                                ? 'pendiente'
                                : 'cumplido';
                            try {
                              final estadoGuardar =
                                  nuevoEstado == 'cumplido' ||
                                      nuevoEstado == 'completado'
                                  ? 'completado'
                                  : nuevoEstado;

                              await Supabase.instance.client
                                  .from('recordatorios')
                                  .update({'estado': estadoGuardar})
                                  .eq('id', r.id!)
                                  .eq('usuario_id', usuario.id);

                              store.alternarCumplido(r);
                              await _refrescarAvisosTelefono();
                            } catch (e) {
                              aviso(
                                context,
                                'No se pudo actualizar el recordatorio: $e',
                              );
                            }
                          },
                          icon: Icon(
                            r.cumplido
                                ? Icons.check_circle
                                : Icons.radio_button_unchecked,
                            color: r.cumplido
                                ? CrediColors.verde
                                : CrediColors.muted,
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                r.titulo,
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  decoration: r.cumplido
                                      ? TextDecoration.lineThrough
                                      : null,
                                ),
                              ),
                              Text(
                                r.motivo,
                                style: TextStyle(color: CrediColors.muted),
                              ),
                              Text(
                                '${r.fecha} · ${r.hora}',
                                style: const TextStyle(fontSize: 12),
                              ),
                            ],
                          ),
                        ),
                        if (!r.cumplido)
                          IconButton(
                            tooltip: 'Cambiar fecha y hora',
                            onPressed: () => Navigator.push(
                              context,
                              MaterialPageRoute(
                                builder: (_) =>
                                    NuevoRecordatorioPage(editar: r),
                              ),
                            ),
                            icon: Icon(
                              Icons.edit_calendar_outlined,
                              color: CrediColors.vino,
                            ),
                          ),
                        IconButton(
                          onPressed: () async {
                            store.eliminarRecordatorio(r);
                            await _refrescarAvisosTelefono();
                          },
                          icon: Icon(
                            Icons.delete_outline,
                            color: CrediColors.vino,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Hora del aviso diario.
class _AjustesAvisos extends StatefulWidget {
  const _AjustesAvisos();

  @override
  State<_AjustesAvisos> createState() => _AjustesAvisosState();
}

class _AjustesAvisosState extends State<_AjustesAvisos> {
  HoraAviso _hora = HoraAviso.predeterminada;

  @override
  void initState() {
    super.initState();
    leerHoraAviso().then((h) {
      if (mounted) setState(() => _hora = h);
    });
  }

  Future<void> _cambiarHora() async {
    final t = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _hora.hora, minute: _hora.minuto),
      helpText: 'Hora del aviso diario',
      confirmText: 'Aceptar',
    );
    if (t == null) return;
    final nueva = HoraAviso(t.hour, t.minute);
    await guardarHoraAviso(nueva);
    setState(() => _hora = nueva);
    await _refrescarAvisosTelefono();
    if (!mounted) return;
    aviso(
      context,
      'Listo. El aviso diario sale a las ${horaEnTexto(t.hour, t.minute)}.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.notifications_active_outlined,
                color: CrediColors.vino,
              ),
              const SizedBox(width: 10),
              const Expanded(
                child: Text(
                  'Avisos en tu teléfono',
                  style: TextStyle(fontWeight: FontWeight.w800),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'Cada cuota te avisa el día que vence, a las 8:00 y a la hora en que guardaste el préstamo. Esa hora solo recuerda: el plazo cierra al terminar el día. Para otro aviso, toca el + y elige tú el momento, aunque falte una semana.',
            style: TextStyle(color: CrediColors.muted, height: 1.35),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: Text(
                  'Resumen diario: ${horaEnTexto(_hora.hora, _hora.minuto)}',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
              TextButton.icon(
                onPressed: _cambiarHora,
                icon: const Icon(Icons.access_time, size: 18),
                label: const Text('Cambiar hora'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

String _etiquetaHoraDesplegable(int hora24) {
  final pm = hora24 >= 12;
  var h = hora24 % 12;
  if (h == 0) h = 12;
  return '$h ${pm ? 'p. m.' : 'a. m.'}';
}

class NuevoRecordatorioPage extends StatefulWidget {
  const NuevoRecordatorioPage({super.key, this.editar});

  /// Si viene un recordatorio, la pantalla sirve para cambiarle la fecha y la hora.
  final Recordatorio? editar;

  @override
  State<NuevoRecordatorioPage> createState() => _NuevoRecordatorioPageState();
}

class _NuevoRecordatorioPageState extends State<NuevoRecordatorioPage> {
  String? prestamoId = store.prestamos.length == 1
      ? store.prestamos.first.id
      : null;

  /// Cuota a la que se refiere el aviso. 0 = ninguna en particular.
  int cuotaNumero = 0;
  String motivo = 'Cuota próxima a vencer';
  final fecha = TextEditingController();
  final hora = TextEditingController(text: horaEnTexto(8, 0));
  final plazo = TextEditingController(text: '5');
  String _unidadPlazo = 'segundos';
  TimeOfDay _hora = const TimeOfDay(hour: 8, minute: 0);
  bool _guardando = false;
  int _creados = 0;
  String? _ultimoGuardado;

  @override
  void initState() {
    super.initState();
    final previo = widget.editar;
    if (previo == null) {
      _elegirPrestamo(prestamoId);
      return;
    }
    prestamoId = previo.prestamoId;
    motivo = previo.motivo;
    fecha.text = previo.fecha;
    hora.text = previo.hora;
    final momento = momentoRecordatorio(previo.fecha, previo.hora);
    if (momento != null) {
      _hora = TimeOfDay(hour: momento.hour, minute: momento.minute);
    }
  }

  Prestamo? get _prestamo {
    final coincidencias = store.prestamos.where((p) => p.id == prestamoId);
    return coincidencias.isEmpty ? null : coincidencias.first;
  }

  List<Cuota> get _cuotasPendientes {
    final p = _prestamo;
    if (p == null) return const [];
    return p.cuotas.where((c) => c.saldoPendiente > 0.001).toList()
      ..sort((a, b) => a.numero.compareTo(b.numero));
  }

  Cuota? get _cuota {
    if (cuotaNumero == 0) return null;
    for (final c in _cuotasPendientes) {
      if (c.numero == cuotaNumero) return c;
    }
    return null;
  }

  DateTime? get _vence {
    final c = _cuota;
    return c == null ? null : parseFecha(c.fecha);
  }

  /// Propuesta inicial: las 8:00 del día de la cuota. Si ya pasó, dentro de una hora.
  DateTime _momentoInicial() {
    final ahora = DateTime.now();
    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
    final vence = _vence;
    final dia =
        vence == null ||
            DateTime(vence.year, vence.month, vence.day).isBefore(hoy)
        ? ahora
        : vence;
    final candidato = DateTime(dia.year, dia.month, dia.day, 8);
    if (candidato.isAfter(ahora)) return candidato;
    final luego = ahora.add(const Duration(hours: 1));
    return DateTime(
      luego.year,
      luego.month,
      luego.day,
      luego.hour,
      luego.minute,
    );
  }

  void _poner(DateTime momento) {
    fecha.text = fechaTexto(momento);
    _hora = TimeOfDay(hour: momento.hour, minute: momento.minute);
    hora.text = horaEnTexto(
      momento.hour,
      momento.minute,
      segundo: momento.second,
    );
  }

  void _usarPlazo() {
    final n = int.tryParse(plazo.text.trim());
    if (n == null || n < 1) {
      aviso(context, 'Escribe cuántos segundos o minutos faltan.');
      return;
    }
    final tope = _unidadPlazo == 'segundos' ? 86400 : 60 * 24 * 30;
    if (n > tope) {
      aviso(context, 'Ese plazo es muy largo. Elige el día en el calendario.');
      return;
    }
    final delta = _unidadPlazo == 'segundos'
        ? Duration(seconds: n)
        : Duration(minutes: n);
    setState(() => _poner(DateTime.now().add(delta)));
  }

  void _elegirPrestamo(String? id) {
    prestamoId = id;
    final p = _prestamo;
    final turno = p == null ? null : cuotaEnTurno(p);
    cuotaNumero = turno?.numero ?? 0;
    _poner(_momentoInicial());
  }

  DateTime? get _momento => momentoRecordatorio(fecha.text, hora.text);

  /// El aviso solo se puede programar si queda en el futuro.
  String? get _errMomento => errorMomentoAviso(_momento, DateTime.now());

  @override
  void dispose() {
    fecha.dispose();
    hora.dispose();
    plazo.dispose();
    super.dispose();
  }

  Future<void> _guardar({required bool otro}) async {
    if (!adminStore.parametros.recordatoriosAutomaticos) {
      aviso(context, 'El administrador desactivó los recordatorios.');
      return;
    }
    final usuario = Supabase.instance.client.auth.currentUser;
    if (usuario == null) {
      aviso(context, 'Inicia sesión para guardar el recordatorio');
      return;
    }
    final p = _prestamo;
    if (p == null) {
      aviso(context, 'Elige primero el préstamo del recordatorio.');
      return;
    }
    final fechaHora = _momento;
    final problema = errorMomentoAviso(fechaHora, DateTime.now());
    if (problema != null || fechaHora == null) {
      aviso(context, problema ?? 'Elige la fecha y la hora');
      return;
    }
    final clave = '${p.id}|$cuotaNumero|${fechaHora.toIso8601String()}';
    if (widget.editar == null && clave == _ultimoGuardado) {
      aviso(context, 'Ya programaste un aviso para esa hora. Elige otra.');
      return;
    }
    final cuota = _cuota;
    final nombre = store
        .clienteDe(p.clienteId)
        .nombre
        .split(' ')
        .take(2)
        .join(' ');
    final titulo =
        '$nombre · #${p.codigo}${cuota == null ? '' : ' · cuota ${cuota.numero}'}';
    setState(() => _guardando = true);
    try {
      final previo = widget.editar;
      final datos = {
        'cliente_id': p.clienteId,
        'prestamo_id': p.id,
        'titulo': titulo,
        'descripcion': motivo,
        'fecha_recordatorio': fechaHora.toIso8601String(),
        'estado': 'pendiente',
      };
      String idGuardado;
      if (previo != null && previo.id != null) {
        await Supabase.instance.client
            .from('recordatorios')
            .update(datos)
            .eq('id', previo.id!)
            .eq('usuario_id', usuario.id);
        idGuardado = previo.id!;
      } else {
        final guardado = await Supabase.instance.client
            .from('recordatorios')
            .insert({'usuario_id': usuario.id, ...datos})
            .select('id')
            .single();
        idGuardado = guardado['id'].toString();
      }
      final nuevo = Recordatorio(
        id: idGuardado,
        prestamoId: p.id,
        titulo: titulo,
        motivo: motivo,
        fecha: fecha.text.trim(),
        hora: hora.text.trim(),
      );
      if (previo != null) {
        store.reemplazarRecordatorio(previo, nuevo);
      } else {
        store.agregarRecordatorio(nuevo);
      }
      await _refrescarAvisosTelefono();
      if (!mounted) return;
      final cuando = '${fecha.text.trim()} a las ${hora.text.trim()}';
      if (otro && previo == null) {
        setState(() {
          _creados++;
          _ultimoGuardado = clave;
          _poner(_momentoInicial());
        });
        aviso(
          context,
          _creados == 1
              ? 'Listo, quedó para el $cuando. Elige otro momento para agregar más.'
              : 'Listo, ya van $_creados avisos. Elige otro momento para agregar más.',
        );
        return;
      }
      aviso(context, 'Listo. El aviso sale en el teléfono el $cuando.');
      Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      aviso(
        context,
        'No se pudo guardar el recordatorio. Revisa tu internet e inténtalo de nuevo.',
      );
    } finally {
      if (mounted) setState(() => _guardando = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (store.prestamos.isEmpty) {
      return Scaffold(
        appBar: barra(
          widget.editar == null ? 'Nuevo recordatorio' : 'Cambiar recordatorio',
        ),
        body: Padding(
          padding: EdgeInsets.all(28),
          child: Center(
            child: Text(
              'Todavía no tienes préstamos. Cuando registres uno, aquí podrás programar un aviso para cobrarlo.',
              textAlign: TextAlign.center,
              style: TextStyle(color: CrediColors.muted, height: 1.4),
            ),
          ),
        ),
      );
    }
    final errorMomento = _errMomento;
    final cuotas = _cuotasPendientes;
    final opciones = opcionesDeMomento(ahora: DateTime.now(), vence: _vence);
    final actual = _momento;
    return Scaffold(
      appBar: barra(
        widget.editar == null ? 'Nuevo recordatorio' : 'Cambiar recordatorio',
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Por defecto, cada cuota avisa a las 8:00 y a la hora en que guardaste el préstamo. El plazo cierra al terminar el día. Aquí puedes agregar otro aviso, en 5 segundos, en 2 minutos o cuando tú elijas, aunque la cuota venza en una semana.',
            style: TextStyle(color: CrediColors.muted, height: 1.35),
          ),
          const SizedBox(height: 16),
          const Text(
            'Cliente / préstamo',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: prestamoId,
            hint: const Text('Elige el préstamo'),
            items: store.prestamos.map((p) {
              final n = store
                  .clienteDe(p.clienteId)
                  .nombre
                  .split(' ')
                  .take(2)
                  .join(' ');
              return DropdownMenuItem(
                value: p.id,
                child: Text(
                  '$n · #${p.codigo}',
                  overflow: TextOverflow.ellipsis,
                ),
              );
            }).toList(),
            onChanged: _guardando
                ? null
                : (v) => setState(() => _elegirPrestamo(v)),
          ),
          if (cuotas.isNotEmpty) ...[
            const SizedBox(height: 14),
            const Text('Cuota', style: TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            DropdownButtonFormField<int>(
              isExpanded: true,
              value: cuotas.any((c) => c.numero == cuotaNumero)
                  ? cuotaNumero
                  : 0,
              items: [
                const DropdownMenuItem(
                  value: 0,
                  child: Text('Ninguna en particular'),
                ),
                ...cuotas.map(
                  (c) => DropdownMenuItem(
                    value: c.numero,
                    child: Text(
                      'Cuota #${c.numero} · ${c.fecha}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
              ],
              onChanged: _guardando
                  ? null
                  : (v) => setState(() {
                      cuotaNumero = v ?? 0;
                      _poner(_momentoInicial());
                    }),
            ),
          ],
          const SizedBox(height: 14),
          const Text('Motivo', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            isExpanded: true,
            value: motivo,
            items: const [
              'Cuota próxima a vencer',
              'Cuota vencida',
              'Confirmar pago',
            ].map((m) => DropdownMenuItem(value: m, child: Text(m))).toList(),
            onChanged: _guardando ? null : (v) => setState(() => motivo = v!),
          ),
          const SizedBox(height: 16),
          const Text(
            'Cuándo suena',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            children: [
              for (final o in opciones)
                ChoiceChip(
                  label: Text(o.etiqueta),
                  selected: actual != null && actual == o.cuando,
                  onSelected: _guardando
                      ? null
                      : (_) => setState(() => _poner(o.cuando)),
                ),
            ],
          ),
          const SizedBox(height: 14),
          const Text(
            'O elige tú cuánto falta',
            style: TextStyle(fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 88,
                child: TextField(
                  controller: plazo,
                  enabled: !_guardando,
                  keyboardType: TextInputType.number,
                  inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                  decoration: const InputDecoration(
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _unidadPlazo,
                  items: const [
                    DropdownMenuItem(
                      value: 'segundos',
                      child: Text('segundos'),
                    ),
                    DropdownMenuItem(value: 'minutos', child: Text('minutos')),
                  ],
                  onChanged: _guardando
                      ? null
                      : (v) => setState(() => _unidadPlazo = v ?? 'segundos'),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              onPressed: _guardando ? null : _usarPlazo,
              child: const Text('Usar este plazo'),
            ),
          ),
          const SizedBox(height: 14),
          Campo(
            label: 'Fecha de aviso',
            controller: fecha,
            readOnly: true,
            locked: _guardando,
            suffixIcon: const Icon(Icons.calendar_today_outlined),
            ayuda: 'Toca para elegir el día.',
            onTap: _guardando
                ? null
                : () async {
                    final ahora = DateTime.now();
                    final hoy = DateTime(ahora.year, ahora.month, ahora.day);
                    final actual = parseFecha(fecha.text);
                    final inicial = actual == null || actual.isBefore(hoy)
                        ? hoy
                        : actual;
                    final d = await showDatePicker(
                      context: context,
                      initialDate: inicial,
                      firstDate: hoy,
                      lastDate: DateTime(2100),
                      helpText: 'Día del aviso',
                      confirmText: 'Aceptar',
                    );
                    if (d != null) setState(() => fecha.text = fechaTexto(d));
                  },
          ),
          const Text('Hora', style: TextStyle(fontWeight: FontWeight.w600)),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                flex: 3,
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  value: _hora.hour,
                  decoration: const InputDecoration(
                    labelText: 'Hora',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (var h = 0; h < 24; h++)
                      DropdownMenuItem(
                        value: h,
                        child: Text(_etiquetaHoraDesplegable(h)),
                      ),
                  ],
                  onChanged: _guardando
                      ? null
                      : (v) {
                          if (v == null) return;
                          setState(() {
                            _hora = TimeOfDay(hour: v, minute: _hora.minute);
                            hora.text = horaEnTexto(v, _hora.minute);
                          });
                        },
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                flex: 2,
                child: DropdownButtonFormField<int>(
                  isExpanded: true,
                  value: _hora.minute,
                  decoration: const InputDecoration(
                    labelText: 'Minuto',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                  items: [
                    for (var m = 0; m < 60; m++)
                      DropdownMenuItem(
                        value: m,
                        child: Text(m.toString().padLeft(2, '0')),
                      ),
                  ],
                  onChanged: _guardando
                      ? null
                      : (v) {
                          if (v == null) return;
                          setState(() {
                            _hora = TimeOfDay(hour: _hora.hour, minute: v);
                            hora.text = horaEnTexto(_hora.hour, v);
                          });
                        },
                ),
              ),
            ],
          ),
          if (errorMomento != null)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                errorMomento,
                style: TextStyle(
                  color: CrediColors.vino,
                  fontWeight: FontWeight.w600,
                  fontSize: 12,
                ),
              ),
            )
          else
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(
                'Elige la hora y el minuto en las listas. El teléfono avisa aunque CrediAPP esté cerrada.',
                style: TextStyle(color: CrediColors.muted, height: 1.35),
              ),
            ),
          const SizedBox(height: 12),
          BotonVino(
            texto: widget.editar == null
                ? 'Programar recordatorio'
                : 'Guardar cambios',
            cargando: _guardando,
            onPressed: _guardando ? null : () => _guardar(otro: false),
          ),
          if (widget.editar == null) ...[
            const SizedBox(height: 8),
            OutlinedButton.icon(
              onPressed: _guardando ? null : () => _guardar(otro: true),
              icon: const Icon(Icons.add_alarm_outlined, size: 18),
              label: const Text('Programar y agregar otro'),
            ),
          ],
        ],
      ),
    );
  }
}

class CobrosPage extends StatefulWidget {
  const CobrosPage({super.key, this.enPestana = false});

  /// Cuando es una pestaña de abajo no lleva flecha de volver.
  final bool enPestana;

  @override
  State<CobrosPage> createState() => _CobrosPageState();
}

class _CobrosPageState extends State<CobrosPage> {
  static const _meses = [
    'Enero',
    'Febrero',
    'Marzo',
    'Abril',
    'Mayo',
    'Junio',
    'Julio',
    'Agosto',
    'Septiembre',
    'Octubre',
    'Noviembre',
    'Diciembre',
  ];
  static const _diasSemana = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

  late DateTime _mes;
  late DateTime _diaSeleccionado;

  @override
  void initState() {
    super.initState();
    final ahora = DateTime.now();
    _mes = DateTime(ahora.year, ahora.month);
    _diaSeleccionado = DateTime(ahora.year, ahora.month, ahora.day);
  }

  DateTime _soloDia(DateTime d) => DateTime(d.year, d.month, d.day);

  Map<DateTime, List<MapEntry<Prestamo, Cuota>>> _cuotasDelMes(DateTime mes) {
    final mapa = <DateTime, List<MapEntry<Prestamo, Cuota>>>{};
    for (final p in store.prestamos) {
      if (p.estado == EstadoPrestamo.cancelado) continue;
      for (final c in p.cuotas) {
        final f = parseFecha(c.fecha);
        if (f == null) continue;
        if (f.year != mes.year || f.month != mes.month) continue;
        final dia = _soloDia(f);
        mapa.putIfAbsent(dia, () => []).add(MapEntry(p, c));
      }
    }
    return mapa;
  }

  double _montoDia(
    List<MapEntry<Prestamo, Cuota>> items, {
    bool soloSaldo = true,
  }) {
    var total = 0.0;
    for (final e in items) {
      total += soloSaldo ? e.value.saldoPendiente : e.value.monto;
    }
    return total;
  }

  bool _tieneVencida(List<MapEntry<Prestamo, Cuota>> items) =>
      items.any((e) => e.value.estado == EstadoCuota.vencida);

  bool _todoPagado(List<MapEntry<Prestamo, Cuota>> items) =>
      items.isNotEmpty &&
      items.every(
        (e) =>
            e.value.estado == EstadoCuota.pagada ||
            e.value.saldoPendiente <= 0.001,
      );

  void _mesAnterior() {
    setState(() {
      _mes = DateTime(_mes.year, _mes.month - 1);
      if (_diaSeleccionado.year != _mes.year ||
          _diaSeleccionado.month != _mes.month) {
        _diaSeleccionado = DateTime(_mes.year, _mes.month, 1);
      }
    });
  }

  void _mesSiguiente() {
    setState(() {
      _mes = DateTime(_mes.year, _mes.month + 1);
      if (_diaSeleccionado.year != _mes.year ||
          _diaSeleccionado.month != _mes.month) {
        _diaSeleccionado = DateTime(_mes.year, _mes.month, 1);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final porDia = _cuotasDelMes(_mes);
        final diasMes = DateTime(_mes.year, _mes.month + 1, 0).day;
        final offset = DateTime(_mes.year, _mes.month, 1).weekday - 1;
        final celdas = offset + diasMes;
        final filas = ((celdas + 6) / 7).floor();
        final hoy = _soloDia(DateTime.now());
        final delDia = porDia[_diaSeleccionado] ?? const [];
        final porCobrarMes = porDia.values.fold<double>(
          0,
          (s, items) => s + _montoDia(items),
        );
        final letrasMes = porDia.values.fold<int>(
          0,
          (s, items) => s + items.length,
        );
        final delDiaPendientes = delDia
            .where((e) => e.value.saldoPendiente > 0.001)
            .toList();
        final totalDia = _montoDia(delDiaPendientes);

        return Scaffold(
          // En la pestaña del shell el Menú ya está arriba a la izquierda.
          appBar: widget.enPestana ? null : barra('Calendario', atras: true),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
            children: [
              Tarjeta(
                child: Column(
                  children: [
                    Row(
                      children: [
                        IconButton(
                          tooltip: 'Mes anterior',
                          onPressed: _mesAnterior,
                          icon: const Icon(Icons.chevron_left),
                        ),
                        Expanded(
                          child: Text(
                            '${_meses[_mes.month - 1]} ${_mes.year}',
                            textAlign: TextAlign.center,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Mes siguiente',
                          onPressed: _mesSiguiente,
                          icon: const Icon(Icons.chevron_right),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                soles(porCobrarMes),
                                style: TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: CrediColors.vino,
                                ),
                              ),
                              Text(
                                'Por cobrar en el mes',
                                style: TextStyle(
                                  color: CrediColors.muted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              Text(
                                '$letrasMes',
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              Text(
                                'Letras del mes',
                                style: TextStyle(
                                  color: CrediColors.muted,
                                  fontSize: 11,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        for (final d in _diasSemana)
                          Expanded(
                            child: Text(
                              d,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: CrediColors.muted,
                                fontWeight: FontWeight.w700,
                                fontSize: 12,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    for (var fila = 0; fila < filas; fila++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 4),
                        child: Row(
                          children: [
                            for (var col = 0; col < 7; col++)
                              Expanded(
                                child: Builder(
                                  builder: (_) {
                                    final indice = fila * 7 + col;
                                    final diaNum = indice - offset + 1;
                                    if (diaNum < 1 || diaNum > diasMes) {
                                      return const SizedBox(height: 54);
                                    }
                                    final fecha = DateTime(
                                      _mes.year,
                                      _mes.month,
                                      diaNum,
                                    );
                                    final items =
                                        porDia[fecha] ??
                                        const <MapEntry<Prestamo, Cuota>>[];
                                    final seleccionado =
                                        fecha == _diaSeleccionado;
                                    final esHoy = fecha == hoy;
                                    final vencidas = _tieneVencida(items);
                                    final pagadas = _todoPagado(items);
                                    Color? fondo;
                                    Color? borde;
                                    Color textoCantidad = CrediColors.muted;
                                    if (seleccionado) {
                                      fondo = CrediColors.rosaSuave;
                                      borde = CrediColors.vino;
                                    } else if (items.isNotEmpty) {
                                      if (vencidas) {
                                        fondo = CrediColors.rojoSuave;
                                        textoCantidad = CrediColors.rojo;
                                      } else if (pagadas) {
                                        fondo = CrediColors.verdeSuave;
                                        textoCantidad = CrediColors.verde;
                                      } else {
                                        fondo = CrediColors.ambarSuave;
                                        textoCantidad = CrediColors.ambar;
                                      }
                                    } else if (esHoy) {
                                      borde = CrediColors.vinoSuave;
                                    }
                                    return Padding(
                                      padding: const EdgeInsets.all(2),
                                      child: Material(
                                        color: fondo ?? Colors.transparent,
                                        shape: RoundedRectangleBorder(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          side: BorderSide(
                                            color: borde ?? Colors.transparent,
                                            width: seleccionado ? 1.5 : 1,
                                          ),
                                        ),
                                        child: InkWell(
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                          onTap: () => setState(
                                            () => _diaSeleccionado = fecha,
                                          ),
                                          child: SizedBox(
                                            height: 54,
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              children: [
                                                Text(
                                                  '$diaNum',
                                                  style: TextStyle(
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 13,
                                                    color: seleccionado
                                                        ? CrediColors.vino
                                                        : CrediColors.texto,
                                                  ),
                                                ),
                                                if (items.isNotEmpty)
                                                  Text(
                                                    '${items.length}',
                                                    style: TextStyle(
                                                      fontSize: 10,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                      color: textoCantidad,
                                                    ),
                                                  )
                                                else if (esHoy)
                                                  Container(
                                                    width: 5,
                                                    height: 5,
                                                    decoration: BoxDecoration(
                                                      color: CrediColors.vino,
                                                      shape: BoxShape.circle,
                                                    ),
                                                  ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 10,
                      runSpacing: 4,
                      children: [
                        _leyenda(CrediColors.ambarSuave, 'Por cobrar'),
                        _leyenda(CrediColors.rojoSuave, 'Vencido'),
                        _leyenda(CrediColors.verdeSuave, 'Pagado'),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      fechaTexto(_diaSeleccionado) == fechaTexto(hoy)
                          ? 'Hoy'
                          : fechaTexto(_diaSeleccionado),
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 16,
                      ),
                    ),
                  ),
                  if (delDia.isNotEmpty)
                    Text(
                      delDiaPendientes.isEmpty
                          ? 'Todo cobrado'
                          : '${delDiaPendientes.length} · ${soles(totalDia)}',
                      style: TextStyle(
                        color: delDiaPendientes.isEmpty
                            ? CrediColors.verde
                            : CrediColors.vino,
                        fontWeight: FontWeight.w700,
                        fontSize: 12,
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              if (delDia.isEmpty)
                const EstadoVacio(
                  icono: Icons.event_available_outlined,
                  titulo: 'Sin letras este día',
                  detalle:
                      'No hay cuotas programadas para la fecha seleccionada.',
                )
              else
                ...delDia.map((e) {
                  final p = e.key;
                  final c = e.value;
                  final cliente = store.clienteDe(p.clienteId);
                  final pagada =
                      c.saldoPendiente <= 0.001 ||
                      c.estado == EstadoCuota.pagada;
                  final vencida = !pagada && c.estado == EstadoCuota.vencida;
                  final estado = pagada
                      ? 'PAGADA'
                      : vencida
                      ? 'VENCIDA'
                      : 'PENDIENTE';
                  return Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Tarjeta(
                      color: pagada
                          ? CrediColors.verdeSuave
                          : (vencida ? CrediColors.rojoSuave : null),
                      franja: pagada
                          ? CrediColors.verde
                          : (vencida ? CrediColors.rojo : CrediColors.ambar),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => DetallePrestamoPage(prestamo: p),
                        ),
                      ),
                      child: Row(
                        children: [
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  cliente.nombre,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  '#${p.codigo} · Cuota ${c.numero}',
                                  style: TextStyle(
                                    color: CrediColors.muted,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(
                                soles(pagada ? c.monto : c.saldoPendiente),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                              const SizedBox(height: 4),
                              ChipEstado(texto: estado),
                            ],
                          ),
                        ],
                      ),
                    ),
                  );
                }),
            ],
          ),
        );
      },
    );
  }

  Widget _leyenda(Color color, String texto) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 4),
        Text(texto, style: TextStyle(color: CrediColors.muted, fontSize: 11)),
      ],
    );
  }
}

class ResumenPage extends StatelessWidget {
  const ResumenPage({super.key});

  static Color get _rojo => CrediColors.rojo;
  static Color get _azul => CrediColors.azul;

  Widget _kpi(
    IconData icono,
    Color color,
    Color fondo,
    String valor,
    String etiqueta,
  ) {
    return Expanded(
      child: Tarjeta(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: fondo,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Icon(icono, color: color, size: 20),
            ),
            const SizedBox(height: 10),
            Text(
              valor,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 2),
            Text(
              etiqueta,
              style: TextStyle(color: CrediColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  Widget _leyenda(Color c, String t, int n) {
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: Row(
        children: [
          Container(
            width: 10,
            height: 10,
            decoration: BoxDecoration(color: c, shape: BoxShape.circle),
          ),
          const SizedBox(width: 8),
          Expanded(child: Text(t)),
          Text('$n', style: const TextStyle(fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _cifraDecision(String valor, String etiqueta, Color color) {
    return Expanded(
      child: Tarjeta(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              valor,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              etiqueta,
              style: TextStyle(color: CrediColors.muted, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: store,
      builder: (context, _) {
        final prestamos = store.prestamos;
        final prestado = prestamos.fold<double>(0, (s, p) => s + p.monto);
        final cobrado = store.totalCobrado;
        final saldo = store.porCobrar;
        final totalCartera = cobrado + saldo;
        final recuperado = totalCartera == 0
            ? 0.0
            : (cobrado / totalCartera).clamp(0.0, 1.0);

        final i = store.indicadoresCartera;
        final activos = i.creditosAlDia;
        final atrasados = i.creditosEnAtraso;
        final cancelados = prestamos
            .where((p) => p.estado == EstadoPrestamo.cancelado)
            .length;
        final mora = i.montoEnMora;
        final letrasComparables =
            i.letrasPagadasATiempo + i.letrasPagadasConRetraso;

        final saldos = <String, double>{};
        for (final p in prestamos) {
          if (p.saldo > 0)
            saldos[p.clienteId] = (saldos[p.clienteId] ?? 0) + p.saldo;
        }
        final top =
            (saldos.entries.toList()
                  ..sort((a, b) => b.value.compareTo(a.value)))
                .take(3)
                .toList();

        final porMes = cobradoPorMes(store.pagos, DateTime.now());
        return Scaffold(
          appBar: barra(
            'Resumen general',
            actions: [
              IconButton(
                tooltip: 'Guardar para Excel',
                icon: const Icon(Icons.file_download_outlined),
                onPressed: () => guardarArchivoExcel(
                  context,
                  'resumen_crediapp',
                  csvResumen(
                    indicadores: [
                      ('Monto prestado', prestado),
                      ('Cobrado total', cobrado),
                      ('Saldo por cobrar', saldo),
                      ('Cobrado este mes', i.cobradoMes),
                      ('Por cobrar hoy', i.porCobrarHoy),
                      ('En mora', mora),
                      ('Creditos en curso', i.creditosEnCurso.toDouble()),
                      ('Creditos al dia', i.creditosAlDia.toDouble()),
                      ('Creditos con atraso', i.creditosEnAtraso.toDouble()),
                      (
                        'Cuotas vencidas',
                        i.cuotasVencidasPendientes.toDouble(),
                      ),
                      ('Clientes en mora', i.clientesEnMora.toDouble()),
                      ('Letras a tiempo', i.letrasPagadasATiempo.toDouble()),
                      (
                        'Letras con retraso',
                        i.letrasPagadasConRetraso.toDouble(),
                      ),
                      ('Puntualidad %', i.porcentajePuntualidad),
                    ],
                    meses: porMes,
                  ),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: CrediColors.vinoOscuro,
                  borderRadius: BorderRadius.circular(20),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Saldo por cobrar',
                      style: TextStyle(color: Colors.white70),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      soles(saldo),
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 32,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 14),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: LinearProgressIndicator(
                        value: recuperado,
                        minHeight: 8,
                        color: const Color(0xFF4ADE80),
                        backgroundColor: Colors.white24,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Recuperado ${(recuperado * 100).toStringAsFixed(0)}% · ${soles(cobrado)} de ${soles(totalCartera)}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _kpi(
                      Icons.account_balance_wallet_outlined,
                      CrediColors.vino,
                      CrediColors.rosaSuave,
                      soles(prestado),
                      'Monto prestado',
                    ),
                    const SizedBox(width: 10),
                    _kpi(
                      Icons.trending_up,
                      CrediColors.verde,
                      CrediColors.verdeSuave,
                      soles(cobrado),
                      'Cobrado total',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _kpi(
                      Icons.calendar_month_outlined,
                      CrediColors.verde,
                      CrediColors.verdeSuave,
                      soles(i.cobradoMes),
                      'Cobrado este mes',
                    ),
                    const SizedBox(width: 10),
                    _kpi(
                      Icons.warning_amber_rounded,
                      _rojo,
                      CrediColors.rojoSuave,
                      soles(mora),
                      'En mora · ${i.cuotasVencidasPendientes} cuotas',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              const Text(
                'Indicadores de decisión',
                style: TextStyle(fontWeight: FontWeight.w800),
              ),
              const SizedBox(height: 4),
              Text(
                'Cifras para decidir cobros y a quién prestar.',
                style: TextStyle(color: CrediColors.muted, height: 1.35),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  _cifraDecision(
                    '${i.creditosEnCurso}',
                    'En curso',
                    CrediColors.vino,
                  ),
                  const SizedBox(width: 8),
                  _cifraDecision(
                    '${i.creditosAlDia}',
                    'Al día',
                    CrediColors.verde,
                  ),
                  const SizedBox(width: 8),
                  _cifraDecision(
                    '${i.creditosEnAtraso}',
                    'Con atraso',
                    CrediColors.rojo,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _cifraDecision(
                    '${i.cuotasVencidasPendientes}',
                    'Cuotas vencidas',
                    i.cuotasVencidasPendientes > 0
                        ? CrediColors.rojo
                        : CrediColors.verde,
                  ),
                  const SizedBox(width: 8),
                  _cifraDecision(
                    '${i.clientesEnMora}',
                    'Clientes en mora',
                    i.clientesEnMora > 0 ? CrediColors.rojo : CrediColors.verde,
                  ),
                  const SizedBox(width: 8),
                  _cifraDecision(
                    letrasComparables == 0
                        ? '—'
                        : '${i.porcentajePuntualidad.toStringAsFixed(0)}%',
                    'Puntualidad',
                    CrediColors.vino,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _cifraDecision(
                    '${i.letrasPagadasATiempo}',
                    'Letras a tiempo',
                    CrediColors.verde,
                  ),
                  const SizedBox(width: 8),
                  _cifraDecision(
                    '${i.letrasPagadasConRetraso}',
                    'Letras con retraso',
                    CrediColors.rojo,
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  _cifraDecision(
                    soles(i.porCobrarHoy),
                    'Por cobrar hoy',
                    CrediColors.vino,
                  ),
                  const SizedBox(width: 8),
                  _cifraDecision(
                    soles(i.montoEnMora),
                    'Monto en mora',
                    i.montoEnMora > 0 ? CrediColors.rojo : CrediColors.verde,
                  ),
                ],
              ),
              const SizedBox(height: 12),
              _GraficoCobrosMes(datos: porMes),
              const SizedBox(height: 12),
              Tarjeta(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Estado de la cartera · ${i.creditosEnCurso} en curso · ${store.clientes.length} clientes',
                      style: const TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 12),
                    if (prestamos.isNotEmpty)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(8),
                        child: SizedBox(
                          height: 10,
                          child: Row(
                            children: [
                              if (activos > 0)
                                Expanded(
                                  flex: activos,
                                  child: Container(color: CrediColors.verde),
                                ),
                              if (atrasados > 0)
                                Expanded(
                                  flex: atrasados,
                                  child: Container(color: _rojo),
                                ),
                              if (cancelados > 0)
                                Expanded(
                                  flex: cancelados,
                                  child: Container(color: _azul),
                                ),
                            ],
                          ),
                        ),
                      ),
                    const SizedBox(height: 4),
                    _leyenda(CrediColors.verde, 'Al día', activos),
                    _leyenda(_rojo, 'Con atraso', atrasados),
                    _leyenda(_azul, 'Cancelados', cancelados),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Tarjeta(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Mayor saldo pendiente',
                      style: TextStyle(fontWeight: FontWeight.w800),
                    ),
                    const SizedBox(height: 8),
                    if (top.isEmpty)
                      Text(
                        'No hay saldos pendientes',
                        style: TextStyle(color: CrediColors.muted),
                      ),
                    ...top.map((e) {
                      final c = store.clienteDe(e.key);
                      return Padding(
                        padding: const EdgeInsets.only(top: 8),
                        child: Row(
                          children: [
                            AvatarIni(texto: c.iniciales, radio: 18),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                c.nombre,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                            Text(
                              soles(e.value),
                              style: const TextStyle(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ],
                        ),
                      );
                    }),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              OutlinedButton(
                onPressed: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const CobrosPage()),
                ),
                child: const Text('Ver detalle de cobros'),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Barras con lo cobrado en los últimos 6 meses.
class _GraficoCobrosMes extends StatelessWidget {
  const _GraficoCobrosMes({required this.datos});

  final List<({DateTime mes, double total})> datos;

  static const _meses = [
    'ene',
    'feb',
    'mar',
    'abr',
    'may',
    'jun',
    'jul',
    'ago',
    'sep',
    'oct',
    'nov',
    'dic',
  ];

  @override
  Widget build(BuildContext context) {
    final maximo = datos.fold<double>(0, (m, d) => d.total > m ? d.total : m);
    return Tarjeta(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Cobrado por mes',
            style: TextStyle(fontWeight: FontWeight.w800),
          ),
          Text(
            'Últimos 6 meses',
            style: TextStyle(color: CrediColors.muted, fontSize: 12),
          ),
          const SizedBox(height: 12),
          if (maximo <= 0)
            Padding(
              padding: EdgeInsets.symmetric(vertical: 24),
              child: Center(
                child: Text(
                  'Cuando anotes pagos, verás aquí cómo van mes a mes.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: CrediColors.muted),
                ),
              ),
            )
          else
            SizedBox(
              height: 150,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  for (var i = 0; i < datos.length; i++)
                    Expanded(
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          Text(
                            datos[i].total > 0 ? soles(datos[i].total) : '',
                            style: const TextStyle(
                              fontSize: 10,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Container(
                            height: datos[i].total <= 0
                                ? 3
                                : (96 * datos[i].total / maximo).clamp(
                                    6.0,
                                    96.0,
                                  ),
                            margin: const EdgeInsets.symmetric(horizontal: 6),
                            decoration: BoxDecoration(
                              color: i == datos.length - 1
                                  ? CrediColors.vino
                                  : CrediColors.vinoSuave,
                              borderRadius: BorderRadius.circular(6),
                            ),
                          ),
                          const SizedBox(height: 6),
                          Text(
                            _meses[datos[i].mes.month - 1],
                            style: TextStyle(
                              color: CrediColors.muted,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class ObservacionPage extends StatefulWidget {
  const ObservacionPage({super.key, required this.prestamo});

  final Prestamo prestamo;

  @override
  State<ObservacionPage> createState() => _ObservacionPageState();
}

class _ObservacionPageState extends State<ObservacionPage> {
  final nota = TextEditingController();
  bool _guardando = false;

  @override
  void dispose() {
    nota.dispose();
    super.dispose();
  }

  Future<void> _guardar() async {
    final texto = nota.text.trim();
    if (texto.isEmpty) {
      aviso(context, 'Escribe la observación');
      return;
    }
    setState(() => _guardando = true);
    try {
      // Se guarda en Supabase para que se vea en todos los dispositivos.
      await Supabase.instance.client.from('observaciones_prestamo').insert({
        'prestamo_id': widget.prestamo.id,
        'texto': texto,
      });
    } catch (e) {
      debugPrint('No se pudo guardar la observación: $e');
      if (!mounted) return;
      setState(() => _guardando = false);
      final sinTabla =
          e is PostgrestException &&
          (e.code == 'PGRST205' || e.code == '42P01');
      aviso(
        context,
        sinTabla
            ? 'Falta crear la tabla de observaciones en Supabase.'
            : 'No se pudo guardar la observación. Revisa tu conexión.',
      );
      return;
    }
    store.agregarObservacion(widget.prestamo, texto);
    if (!mounted) return;
    aviso(context, 'Observación guardada');
    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: barra('Registrar observación'),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Text(
            'Préstamo #${widget.prestamo.codigo}',
            style: const TextStyle(fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            'Deja una nota del acuerdo tomado con el cliente.',
            style: TextStyle(color: CrediColors.muted),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: nota,
            maxLines: 5,
            maxLength: 180,
            decoration: const InputDecoration(
              hintText: 'Ejemplo: acordó pagar la cuota el viernes',
            ),
          ),
          const SizedBox(height: 8),
          BotonVino(
            texto: 'Guardar observación',
            cargando: _guardando,
            onPressed: _guardando ? null : _guardar,
          ),
        ],
      ),
    );
  }
}
