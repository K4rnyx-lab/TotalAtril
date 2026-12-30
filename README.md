# TotalAtril

Lector de partituras con anotaciones para Android y Windows. Los archivos originales no se modifican nunca.

**Estado: en pruebas (0.8).** Las anotaciones se guardan en una copia PDF con la fecha, en una carpeta aparte.

- Abre PDF e imágenes (JPG, PNG, WebP, BMP, GIF).
- Quita los márgenes solo: a los lados mandan los pentagramas que más sobresalen o, si es letra, los renglones.
- Automático, hoja entera, media hoja cortada entre sistemas, o ancho completo. Recuerda el ajuste de cada partitura.
- Pasa página tocando los lados, deslizando, con el teclado o con un pedal Bluetooth; con o sin animación.
- Página de día, sepia o de noche.
- Lápiz, fosforito (también recto), figuras, cajas de texto y goma. Todo se puede mover y cambiar después.
- Signos musicales para poner con un toque: digitaciones, arco, respiraciones, matices, adornos, alteraciones…
- Saltos: un botón en la partitura que lleva a la repetición o a la coda. Miniaturas de todas las páginas.
- Bloqueo de concierto: solo la partitura, sin nada que se pueda tocar por error.
- Carpetas con columnas para ordenar y casillas para elegir; compartir con otras aplicaciones o por Bluetooth y ver la ubicación.
- Colecciones: partituras numeradas y en orden para tocarlas seguidas, o para sacarlas en un solo PDF con índice.
- Buscador en todas las carpetas a la vez: por palabras, frases, extensiones, fecha, tamaño, compositor, lo escrito encima o el texto de los PDF. También encuentra duplicados; no borra nada.
- Metrónomo (de péndulo o de luces, con los BPM a mano), afinador cromático (aguja o luces), notas de referencia y medidor de decibelios (aguja, luces, digital o gráfica), todos con pantalla completa.
- Instrumentos tradicionales y modernos para afinar mirando o de oído, y los que cada uno quiera añadir, con sus bordones.

## Compilar

| Sistema | Flutter | Motivo |
| --- | --- | --- |
| Android 5.0 o posterior | 3.32.8 | Es la última versión que admite Android 5 |
| Windows 10/11 de 64 bits | 3.50.4 | Las antiguas no dan la presión del lápiz en Windows |

El código es el mismo: no puede usar novedades de Dart posteriores a la 3.8.

    cd app
    flutter build apk --release      # con 3.32.8
    flutter build windows --release  # con 3.50.4

Pruebas: `PDFIUM_LIB=/ruta/libpdfium.so flutter test` (sin esa variable se saltan las que abren un PDF).

## Licencia

Creado por **KnX & Claude (Anthropic)**. Copyright © 2026 KnX.

TotalAtril es software libre: se puede usar, estudiar, compartir y modificar con las condiciones de la
[Licencia Pública General de GNU](LICENSE), versión 3 o posterior. Se ofrece sin ninguna garantía.

Quien lo copie o lo cambie, entero o en parte, debe conservar la autoría, decir que está **basado en TotalAtril, creado por KnX & Claude (Anthropic)**, con el
enlace a este repositorio, y señalar los cambios. Una versión modificada llevará otro nombre y otro icono. Está en [AVISO.txt](AVISO.txt).

Las bibliotecas y los sonidos de otros autores conservan su propia licencia.
