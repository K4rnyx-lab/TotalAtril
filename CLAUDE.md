# TotalAtril – notas para continuar el proyecto

Proyecto personal y gratuito, independiente de TotalTeca. Toda la comunicación con el usuario es en **castellano**.
El repositorio es público: no subir partituras, datos personales ni enlaces privados.

- Los originales no se tocan nunca. Toda acción que elimine algo pide confirmación.
- Avisos y menús deben verse enteros, sin barra de desplazamiento, siempre que se pueda.
- Android con Flutter 3.32.8 (Android 5.1.1 y 32 bits son requisito) y Windows con 3.50.4 (presión del lápiz). Mismo
  código, sin novedades posteriores a Dart 3.8; comprobar `flutter analyze` y las pruebas con las dos versiones.
- Los trazos se guardan en puntos de la página; `Encaje` y `Zoom` (lib/vista.dart) los llevan a la pantalla.
- `MainActivity.kt` traduce las acciones propias de Samsung (211 a 214) del botón del S Pen en Android antiguos.
- Aspecto como el de TotalTeca, con azul de fábrica y color elegible (`lib/ajustes.dart`). Icono: `app/assets/totalatril.svg`.
- `lib/archivos.dart` + `Archivos.kt`: selector del sistema con permisos que duran; el PDF se lee de una copia en la caché.
  Android limita esos permisos: al salir algo de los recientes se devuelve el suyo (`Abridor.soltar`).
- `[skip ci]` en los commits intermedios: no se mandan compilaciones nuevas hasta tener las pruebas del usuario.

## Guardado

- `sesion.dart` decide dónde: una copia por día («Vals 2026-12-28.pdf») en la carpeta de anotadas (`Ajustes.anotadas`). La copia de hoy solo se reescribe si se está trabajando sobre ella; si no, número nuevo. El original no se escribe nunca.
- La copia se crea al primer guardado, no al primer trazo. Mientras, `recuperacion.dart` apunta cada cambio en un archivo interno.
- `notas_pdf.dart`: PDFium por FFI. Cada trazo es una anotación Ink estándar con la clave `/TotalAtril` (JSON con puntos y presión) para poder volver a cambiarlo; al abrir se quitan del PDF de trabajo y se dibujan aparte.
- PDFium no admite dos tareas a la vez: todo pasa por `colaPdf`. Guardado incremental no: pierde las anotaciones en páginas ya existentes.
- `imagen_pdf.dart`: las fotos pasan a PDF con el JPEG tal cual y su orientación EXIF.
- Android 11+ no deja elegir en el selector la raíz de la memoria ni Descargas.
