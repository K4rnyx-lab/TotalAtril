# TotalAtril – notas para continuar el proyecto

Proyecto personal y gratuito, independiente de TotalTeca. Toda la comunicación con el usuario es en **castellano**.
El repositorio es público: no subir partituras, datos personales ni enlaces privados.

- Los originales no se tocan nunca. Toda acción que elimine algo pide confirmación.
- Avisos y menús deben verse enteros, sin barra de desplazamiento, siempre que se pueda.
- Android con Flutter 3.32.8 (Android 5.1.1 y 32 bits son requisito) y Windows con 3.50.4 (presión del lápiz). Mismo
  código, sin novedades posteriores a Dart 3.8; comprobar `flutter analyze` y las pruebas con las dos versiones.
- Los trazos se guardan en puntos de la página; `Encaje` y `Zoom` (lib/vista.dart) los llevan a la pantalla.
- `MainActivity.kt` traduce las acciones propias de Samsung (211 a 214) del botón del S Pen en Android antiguos.
