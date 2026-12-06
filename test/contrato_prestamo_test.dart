import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crediapp/contrato_prestamo.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('montoEnLetras', () {
    test('arma textos habituales del contrato', () {
      expect(montoEnLetras(0), contains('cero'));
      expect(montoEnLetras(1000), contains('mil'));
      expect(montoEnLetras(300), startsWith('trescientos'));
      expect(montoEnLetras(1200.5), contains('con 50/100'));
    });
  });

  group('errorPdfContratoFirmado', () {
    test('exige un PDF válido', () {
      expect(errorPdfContratoFirmado(null), contains('PDF firmado'));
      expect(
        errorPdfContratoFirmado(Uint8List.fromList([1, 2, 3])),
        contains('1.4 MB'),
      );
      final pdf = Uint8List.fromList([
        0x25,
        0x50,
        0x44,
        0x46,
        ...List<int>.filled(120, 0),
      ]);
      expect(errorPdfContratoFirmado(pdf), isNull);
    });
  });

  group('errorArchivoContratoFirmado', () {
    test('acepta PDF o Word válido', () {
      expect(errorArchivoContratoFirmado(null), contains('PDF o Word'));
      expect(
        errorArchivoContratoFirmado(Uint8List.fromList([1, 2, 3])),
        contains('PDF o un Word'),
      );
      final pdf = Uint8List.fromList([
        0x25,
        0x50,
        0x44,
        0x46,
        ...List<int>.filled(120, 0),
      ]);
      expect(errorArchivoContratoFirmado(pdf), isNull);

      final archivo = Archive();
      archivo.addFile(
        ArchiveFile.bytes('word/document.xml', '<w:document/>'.codeUnits),
      );
      final docx = ZipEncoder().encodeBytes(archivo);
      expect(errorArchivoContratoFirmado(docx), isNull);
      expect(esDocx(docx), isTrue);
    });
  });

  group('errorContratoPrestamo', () {
    tearDown(() {
      prestamosConContrato.value = <String>{};
    });

    test('queda pendiente hasta que haya archivo en memoria', () {
      expect(errorContratoPrestamo('p1'), contains('pendiente'));
      prestamosConContrato.value = {'p1'};
      expect(errorContratoPrestamo('p1'), isNull);
      expect(prestamoTieneContrato('p1'), isTrue);
    });
  });

  group('generarDocxContratoPrestamo', () {
    setUpAll(() async {
      final archivo = Archive();
      archivo.addFile(
        ArchiveFile.bytes(
          'word/document.xml',
          '''<?xml version="1.0"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body><w:p><w:r><w:t>{{CLIENTE_NOMBRE}} {{CLIENTE_DNI}} {{MONTO}} {{MONTO_LETRAS}} {{PRESTAMISTA_NOMBRE}}</w:t></w:r></w:p></w:body></w:document>'''
              .codeUnits,
        ),
      );
      archivo.addFile(
        ArchiveFile.bytes(
          '[Content_Types].xml',
          '''<?xml version="1.0"?><Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types"></Types>'''
              .codeUnits,
        ),
      );
      final fake = ZipEncoder().encodeBytes(archivo);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMessageHandler('flutter/assets', (message) async {
            final key = const StringCodec().decodeMessage(message);
            if (key ==
                'assets/plantillas/contrato_privado_prestamo_marcadores.docx') {
              return ByteData.view(fake.buffer);
            }
            return null;
          });
    });

    test('rellena nombre, DNI y monto del cliente', () async {
      final bytes = await generarDocxContratoPrestamo(
        prestamistaNombre: 'Rosa Prestamista',
        prestamistaDni: '11111111',
        prestamistaDomicilio: 'Av. Lima 1',
        prestamistaTelefono: '999999999',
        clienteNombre: 'Ana Torres',
        clienteDni: '12345678',
        clienteDomicilio: 'Jr. Cusco 10',
        clienteTelefono: '987654321',
        monto: 1000,
        tasa: 20,
        frecuencia: 'Semanal',
        numeroCuotas: 4,
        emision: DateTime(2026, 12, 5),
        primeraCuota: DateTime(2026, 12, 12),
        ultimaCuota: DateTime(2027, 1, 2),
      );
      final zip = ZipDecoder().decodeBytes(bytes);
      final xml = zip.findFile('word/document.xml')!;
      final texto = String.fromCharCodes(xml.content as List<int>);
      expect(texto, contains('Ana Torres'));
      expect(texto, contains('12345678'));
      expect(texto, contains('1000.00'));
      expect(texto, contains('Rosa Prestamista'));
      expect(texto, isNot(contains('{{CLIENTE_NOMBRE}}')));
    });
  });
}
