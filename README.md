# TotalAtril

Lector de partituras con anotaciones para Android y Windows. Los archivos originales no se modifican nunca.

**Estado: prueba mínima (0.1).** Sirve para comprobar en aparatos reales la fluidez y los lápices. Las anotaciones se
guardan en una copia PDF con la fecha, en una carpeta aparte.

- Abre PDF e imágenes (JPG, PNG, WebP, BMP, GIF).
- Quita los márgenes automáticamente.
- En vertical muestra la hoja entera; en horizontal, media hoja, cortada entre sistemas, con deformación regulable.
- Zoom con los dedos, el ratón o el teclado.
- Pasa página tocando los lados, deslizando, con el teclado o con un pedal Bluetooth.
- Lápiz, marcador y goma, con presión si el lápiz la da. Panel con lo que detecta de cada lápiz.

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

La partitura de ejemplo es inventada.
