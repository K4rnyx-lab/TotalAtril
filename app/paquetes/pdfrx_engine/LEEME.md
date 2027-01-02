# pdfrx_engine 0.1.13, con un arreglo

Copia de <https://pub.dev/packages/pdfrx_engine/versions/0.1.13> (licencia MIT, en `LICENSE`).

- **Por qué**: es la última que admite Flutter 3.32.8 (Android), y tal cual no se compila con la 3.50.4 (Windows). Las nuevas obligan a
  llamar a PDFium desde su propio hilo, y cerrarían la aplicación al guardar o imprimir.
- **Qué cambia**: dos `!` en `lib/src/native/pdf_file_cache.dart` (`cache!.blockSize` y `cache!.read`). Del `pubspec.yaml` se ha
  quitado lo que solo sirve para desarrollarla.
- **Y en Android 5 y 6**: `openData` deja siempre los datos en memoria (`pdfrx_pdfium.dart`, `_openData`). A partir de 1 MB usaba
  `libpdfrx.so`, que ahí no carga: le falta `__emutls_get_address`, porque el sistema le da su propio `libpdfium.so`. Por lo mismo, no
  usar `openCustom` con archivos grandes.
