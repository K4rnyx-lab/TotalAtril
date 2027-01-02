# Por dónde seguir (2/1/2027)

Para empezar un chat nuevo: leer esto, `CLAUDE.md` y `herramientas/listas/prueba-17-respuestas.md`. Se habla en castellano.

## Estado

- Entregada la prueba 17 (0.15.0, código 17), compilada desde el commit `e7a3014`, con `herramientas/listas/prueba-17.json`:
  lista única con lo nuevo y todo lo que quedaba de la 16. Respondidos los bloques 1 a 7; faltan del 8 al 15 y las preguntas finales, que el
  usuario prueba con `prueba-17-resto.json` (Word enviado el 2/1/2027).
- Corregido todo lo de esos bloques, salvo dos cosas: 7.7, el PDF que Adobe no abre (no se reproduce; pedido otra vez en el bloque 5 de la lista
  nueva), y 7.9, explicarlo en la ayuda.
- **Entregada la prueba 18** (0.16.0, código 18) el 2/1/2027, con la identificación de Google dentro y `herramientas/listas/prueba-18.json`: lista
  única con lo nuevo, los arreglos de la 17 y lo que faltaba de ella. Nada de lo nuevo se había probado antes en aparatos. Faltan las respuestas.
- Enviado también el Word de las afinaciones (`herramientas/listas/afinaciones.js`): el usuario lo devuelve corregido. Lo que ha pedido para esa
  revisión está en `CLAUDE.md`, en «Instrumentos».
- Comprobado con el Android 5.1.1 de Google emulado (32 bits): cargan el motor de sonido, PDFium, Flutter y libVLC; un MIDI se abre con los dos
  bancos, más despacio con el de MuseScore.

## Para compilar

- Llave de firma (abajo) y `--dart-define-from-file` con GOOGLE_ID y GOOGLE_CLAVE, del `client_secret_….json` que mandó el usuario.
- `compileSdk` es 36 porque lo pide libVLC. Si Maven Central responde 429 (demasiadas peticiones), vale la copia de Google,
  `https://maven-central.storage-download.googleapis.com/maven2/`, con un script en `~/.gradle/init.d`. Si falla con «Already watching path»,
  `org.gradle.vfs.watch=false` en `~/.gradle/gradle.properties`.

## Falta para la 18

1. MIDI: **hecho** (02/01/2027), también los bancos MuseScore General y FluidR3 para descargar, y abrirlos desde Carpeta. Sin probar en aparatos:
   mirar la memoria y lo que tarda en abrir con el banco de MuseScore en la P605.
2. Funciones de VLC en «Más»: **hecho** (02/01/2027), sin probar en aparatos. Sonido, orden al azar, marcadores, apagar solo y datos son nuestros
   y están probados aquí; vídeo, subtítulos, pistas, retrasos, capítulos, ventanita, foto, red y tele van con libVLC, y solo se sabe que compilan.
   Mirar primero en la P605 (Android 5): que se vea la imagen, los subtítulos y que no vaya a tirones. Suma unos 24 MB a cada APK.
   Falta: cambiar el tono viendo el vídeo (ahora, solo su sonido) y ponerlo en Windows.
3. Seguir sonando al salir, barrita mientras se lee y unir un audio a una partitura: **hecho** (02/01/2027); falta compilar y probar el Kotlin.
4. Notas en todos los aparatos: **hecho** (02/01/2027), probado solo con un Google de mentira. El usuario registra la aplicación con
   `herramientas/guia-google.md` y manda el `client_secret_….json`, que se pone al compilar y nunca va al repositorio. Probarlo primero en la P605.
5. Aplicación de notas aparte, cuando lo anterior esté probado.
6. Grabar con acompañamiento: **hecho** (02/01/2027), probado solo con micrófono y altavoz simulados. En aparatos hay que mirar sobre todo el
   retraso (cable, Bluetooth, P605), «Oírte a ti» y que la tableta dé abasto. De la 18 solo queda la aplicación de notas aparte (punto 5), que espera a
   probar la sincronización.

## Después, ya aprobado

- Abrir partituras de MuseScore, Encore, Finale y MusicXML (Sibelius, solo por MusicXML): ver, imprimir, PDF, imagen, tocar, MIDI y MP3.
  Faltan archivos de muestra, que nunca van al repositorio.
- «Nube y compartir»; tonalidad y acordes; lista para la P605; al final, tutorial, ayuda, idiomas (español, inglés y francés) y «Acerca de»;
  Windows, lo último.

## Normas

- No entregar versiones a media lista. No compilar hasta que se diga. Enseñar capturas y opciones antes de decidir un diseño.
- Cada lista, también en Word (`herramientas/listas/lista.js`), paso a paso y con la casilla de respuesta vacía.
- Todo lo que borra o quita algo pide confirmación. Los originales no se tocan.
- Firma: «Creado por KnX & Claude (Anthropic)», © 2026 KnX, GPL-3.0-or-later.
- **Llave de firma**: antes de compilar, pedir al usuario `llave-de-firma.zip` y poner su `debug.keystore` en `~/.android/`. El certificado ha de
  empezar por `8346b099ae23`; con otra llave no se puede actualizar lo instalado. Nunca al repositorio.
