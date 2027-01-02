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

## Herramientas de escritura

- Todo es un `Trazo`: a mano, figura (`forma`, dos puntos) o caja de texto (`texto`, un punto y `ancho`). Son inmutables al retocar: `copia()` da otro.
- `figuras.dart` da el contorno en rectas y curvas; lo usan igual la pantalla y el PDF. Los nombres de `Forma` van en los archivos: no se cambian.
- `letra.dart`: las fuentes de `assets/fuentes` van recortadas e incrustadas en cada PDF. Las genera `herramientas/fuentes.py`, junto con `cobertura.dart`. Solo se deja escribir lo que tienen.
- En el PDF, figuras y trazos son anotaciones Ink; los textos, Stamp (las dos únicas a las que PDFium deja añadir objetos).
- `utiles.dart`: color, grosor y demás de cada herramienta; se guardan en `Ajustes`.
- `pasar_hoja.dart`: animación con fotos (`ui.Picture`) de las dos páginas. Debajo ya está puesta la nueva.
- Nunca usar el texto (`toString`, `'$x'`) de `Rect`, `Offset`, `Size` o `Color` como clave ni para comparar: en release todos ponen «Instance of…» y las pruebas no lo ven.
- Las hojas pueden pasar de abajo arriba (`Utiles.haciaArribaVertical` y `haciaArribaHorizontal`, de fábrica no). Con la página a lo ancho, primero baja y al final pasa.
- `numero.dart`: el número que pone la aplicación (sitio, tamaño, color…). En medias hojas cada mitad cuenta como una.
- `area.dart`: elegir con el dedo lo que se ve de la hoja (`Margenes.area`, `VistaPartitura.areas`).
- Los menús y los avisos son fijos (`dialogo`, `desplegar`); solo se arrastra la barrita de lo seleccionado. El menú Vista va en pestañas.
- Para elegir un valor, siempre `Barra` (`barra.dart`), nunca `Slider`: lleva − y + en los extremos, de uno en uno (lo pidió el usuario).
- `Trazo.marcoOval`: el marco en óvalo (tercer valor de `"q"`). `Trazo.lineaMarco` lo da ya dibujado, para la pantalla y el PDF.
- `Trazo.marco`: recuadro de color y grosor alrededor de figuras, signos y textos (`"q"` en el JSON). En el PDF va dentro de la misma anotación.
- Los menús del visor se cierran tocando fuera (capa «fuera»), tocando su icono, con Escape o con Atrás.
- `Trazo.giro`: figuras, signos y textos giran alrededor de su centro (`limites` va sin girar; `esquinas` y `ocupa`, girado). Lo escrito a
  mano se gira punto a punto. Con una herramienta de poner cosas, tocar algo suyo ya puesto lo coge en vez de poner otro encima.
- La goma: trazo entero, por donde pasa o una zona (esta pregunta antes).

## Ajuste a la pantalla

- `analisis.dart` busca los pentagramas (cinco líneas a la misma distancia, por tiras verticales: vale para escaneos torcidos) y pone los márgenes en los que más sobresalen, con lo que lleven pegado (llaves, nombres). Sin pentagramas, manda la letra. Arriba y abajo manda cualquier cosa escrita. Lo suelto en los márgenes laterales no cuenta. Va en otro hilo.
- `VistaPartitura` (qué se ve, márgenes, deformar) se recuerda por partitura en `Ajustes`; lo nuevo empieza en automático.
- Páginas a medias (`Cortas`): lo escrito va arriba y del tamaño de una página llena, sin centrar ni ampliar, salvo que se elija.
- «Ancho completo»: pasar baja hasta un hueco entre sistemas (`Analisis.huecos`) y, al acabar, cambia de página.
- `Papel` (día, sepia, noche) es un filtro al pintar; no toca el archivo ni lo que se guarda.

## Colecciones

- `Coleccion` es solo una lista de `Pieza` (dirección del archivo, nombre y nota), dentro de `ajustes.json`. No mueve ni copia archivos. Una partitura puede repetirse.
- `Pieza.version`: otra versión de la anterior (o su letra); comparte número: 02A, 02B. `Pieza.letra` la fija el usuario (null, automática; '', sin letra).
  `Ajustes.nombreOriginal` recuerda cómo se llamaba cada archivo antes de numerarlo, para volver. `nombres.dart` numera: de fábrica desde 01, con espacios («01 - Vals De Ana», lo pidió el usuario) y sin tildes, ñ ni signos; todo se elige y se recuerda.
- Elegir en las listas (`casillas.dart`): dejando pulsado uno y tocando los demás; Atrás deja de elegir. Las casillas fijas son opcionales.
- Tocando una colección no se pregunta por la copia anotada: se abre, salvo que en Ajustes se pida el original.

## Pruebas

- Definir antes `PDFIUM_LIB`, `SONIDO_LIB` y `FUENTES` (la carpeta `bin/cache/artifacts/material_fonts` de Flutter): sin `FUENTES`, las pruebas de sitio fallan por la letra.
- Un solo `flutter test` por carpeta a la vez (`-j 3` para ir en paralelo). Varios a la vez estropean `build/test_cache` y el compilador se queda sin memoria.

## Compartir

- Se comparte con el menú de Android (`enviar` en `Archivos.kt`) una copia de la caché, por `FileProvider`: nunca la dirección del original. En Windows aún no está.

## Lo que llega de otras aplicaciones

- `Recibir.kt` atiende «Abrir con» y «Compartir» y se lo pasa a `MainActivity`, para que no haya dos TotalAtril a la vez. El permiso es de un rato: se copia en
  `files/recibidas` (si ya hay una igual, vale esa) y su dirección es `content://es.k4rnyx.totalatril.recibidas/…`, que solo entiende `Archivos.kt` (`propio`).
- El selector de Android solo enseña «Mi unidad» de Drive: «Ordenadores» no, tampoco a TotalTeca. Se llega con «Abrir con» desde Drive, o con la API
  de Google y una cuenta, sin hacer (sería parte de «Nube y compartir»).

## Sonido (metrónomo, afinador, notas, decibelios)

- El motor es `app/nativo/sonido.cpp` con miniaudio (dominio público, copia en `app/nativo/miniaudio.h`): el mismo para Android y Windows. Se compila solo con Gradle y CMake. En Windows aún no se ha probado.
- En Dart: `sonido.dart` (enlace y clase para sustituirla en pruebas), `afinacion.dart` (notas, detección de altura y sonómetro), `metronomo.dart`, `panel_metronomo.dart` y `musica.dart` (pantalla).
- El hilo de audio solo lee valores atómicos: nunca reservar memoria ni esperar en él.
- Hay dos índices acústicos: internacional (La 4 = 440) y franco-belga (La 3 = 440, sin octava 0). El cifrado va siempre en el internacional.

## Signos musicales

- `sellos_datos.dart` sale de `herramientas/sellos.py` con la fuente Bravura (OFL). Son dibujos, no letras: usan el mismo camino que las figuras, en pantalla y en el PDF. En el archivo van como `"f":"sello.<id>"`; los id no se cambian.

## Saltos, bloqueo de concierto y exportar

- Un salto es una figura (`Forma.saltoAtras/saltoAdelante`) con `destino` (página y punto). Solo salta cuando no se está anotando.
- El bloqueo (`Abridor.concierto`) sigue puesto de una pieza a otra; se quita con el dedo quieto en el centro (1, 2 o 3 segundos). Lo demás que se elige está en `OpcionesConcierto`.
- `exportar.dart`: PDF base hecho a mano con índice, enlaces y marcas (destinos por número de página), al que PDFium añade las hojas. Las anotaciones se vuelven a escribir, para que se puedan cambiar y los saltos apunten a la página nueva.

## Afinador

- `Oido`: McLeod para encontrar la nota y, después, fase de los cuatro primeros armónicos para afinar la medida (como un estroboscopio). Con sonidos de prueba, 0,1 cents o menos en viento; en cuerda grave la inarmonía añade unas décimas.
- `esfera.dart`: pantalla oscura con tres vistas. Verde hasta el margen elegido (1, 3 o 5 cents), ámbar hasta 15 y rojo desde ahí.

## Buscador

- `busqueda.dart` es la lógica sin pantalla (`Consulta` lee lo escrito, `Filtros` las opciones, `repetidos` los duplicados); `indice.dart` recorre las ubicaciones y guarda `indice.json` y `textos.json`; `buscar.dart` es la pantalla.
- El modelo es el de TotalTeca. Un archivo se reconoce por `claveArchivo`, se llegue por la carpeta que se llegue.
- Quitar duplicados desde la app aún no está: antes ha de comparar el contenido, enseñar la lista, pedir confirmación y dejar siempre uno.

## Instrumentos

- `instrumentos.dart`: los de fábrica. `porComprobar` marca los que no tienen una afinación publicada fiable; los corrige el usuario tocándolos (`instrumentos_ui.dart`) y los suyos mandan sobre los de fábrica con el mismo nombre.
- Mientras suena una nota de referencia no se escucha: el micrófono la oiría.
- **Pendiente, pedido el 02/01/2027, para la revisión del afinador** (el usuario devuelve un Word con las afinaciones corregidas):
  - Cuerdas y agujeros, sin filas a medias: si son pocos, en una sola fila; si son más, el mismo número en cada una. No cambian de tamaño ni de sitio al tocarlos.
  - Orden: las cuerdas, de aguda a grave; el viento, de grave a agudo.
  - Las afinaciones de fábrica se pueden modificar y, antes de guardar, se ofrece crear una copia de ese instrumento en vez de cambiarlo.
- `aparatos.dart` dibuja las herramientas como aparatos: metrónomo de péndulo o de luces, carcasas, LCD, reloj y columna de decibelios. Las luces y el péndulo siguen los golpes del motor de sonido, no un reloj propio.
- **Las herramientas no se desplazan ni se mueven** (pedido por el usuario): `Mesa` (mesa.dart) reparte la pantalla entre el aparato y los mandos, y encoge lo que no quepa. Lo que se elige una vez va en «Opciones»; para listas, `Elegir`, que enseña todo junto. `musica_test.dart` lo comprueba desde 320×568 y con la letra grande.
- Todas tienen pantalla completa (`_entera` en `PantallaMusica`). Sin estroboscopio: el usuario no lo quiere.

## Vista, Inicio y metrónomo de estudio (0.8)

- `atril_golpe` = n·100000 + tramo·10000 + tiempo·100 + parte; tramo: 0 normal, 1 entrada, 2 callado. La entrada, los compases callados y la vibración (`Estudio`) se eligen en «Opciones del metrónomo» y salen de fábrica apagados. La entrada no cuenta para «Subir solo».
- `llenarMitad` null = lo normal: la mitad llena la pantalla salvo que haya que deformar más de `estirarHasta`. «Lo normal» vuelve a null.
- Leyendo, el zoom no pasa del ancho de la página salvo con «Libre»; anotando es libre. Dos toques: a lo ancho y vuelta (o pantalla completa, o nada).
- `encima.dart`: lo que va sobre la música (número, botón de menús, reloj) busca hueco (`huecoCerca`, `Analisis.hayTinta`) o se pone en la franja de la
  cámara (`Franja`); `BarraPaginas`, la barra con miniatura y número para ir a otra página.
- Pantalla completa: siempre con botón arriba a la derecha para volver; también Atrás, Esc y tocar en el centro.
- **Inicio y Ajustes no se desplazan**: solo las listas, por dentro. En estrecho van en pestañas.
- Carpeta de anotadas: si la elegida no lleva «anotad» en el nombre, se pregunta si crear dentro «Partituras anotadas» o guardar ahí mismo.
- Todo a la vista: ajustes y menús sin desplazamiento, en tiras de una fila; los diálogos no se mueven (lo pidió el usuario en la 17). `test/cabe.dart` comprueba textos cortados y cosas escondidas, también con la negrita del sistema.
- `ConApartados`: botones grandes para ir a cada apartado; la partitura abierta no se cierra al buscar o afinar.
- Metrónomo: por defecto solo destaca el color del primer tiempo; los demás, iguales. Se elige en sus opciones.
- `Reciente.clave` junta el mismo archivo llegado por dos caminos (elegido o desde su carpeta).
- **No se publican versiones intermedias**: una sola salida cuando todo esté claro. Windows, lo último, a partir de Android.
- **Para el final**: la ayuda, el tutorial inicial (visita guiada sobre la ventana real, como en TotalTeca) y los idiomas
  (español, inglés y francés; el texto en español hace de clave, como en TotalTeca).
- De TotalTeca, para traer aquí: tamaño de la letra, abrir la última al arrancar, quitar de la lista las que ya no se encuentran, y copia de seguridad de colecciones, fichas y ajustes.
- `fondos.dart`: los fondos son dibujos propios (`CustomPainter`), por defecto Pentagramas. En Inicio lucen; en las listas se tapan con un velo.
- `barras.dart`: las barras de Android, escondidas por defecto en toda la aplicación, como en TotalTeca; a pantalla completa, siempre.
- Los botones de marcar no cambian de tamaño ni de sitio al marcarlos: sin la ✓ de Flutter (`chipTheme`) o con `Marca`, que guarda el hueco. Los cuadros de Inicio, de tamaño fijo.
- `mandos.dart`: pedal (es un teclado: se le enseña la tecla pisándolo, así vale cualquier modelo y modo) y las nueve partes de la
  pantalla en el bloqueo de concierto. El del usuario es un LEKATO WT-1, con cinco modos de teclas sin documentar.
- Número de página impreso: `analizar` lo busca por el texto del PDF o por la forma; `sinNumero` es el análisis sin él. Ante la
  duda no lo es: es peor recortar música. El que pone la aplicación va encima, solo en pantalla.
- La impresora de pruebas es una Brother DCP-L3550CDW (doble cara automática solo en A4, según Brother).

## Pendiente, pedido por el usuario

- **Letras** (docx, doc, txt, ChordPro): `letras.dart` las lee y hace un PDF de trabajo para la vista «En su hoja», donde se anota;
  `modo_letra.dart` las enseña «A lo ancho», con acordes, tono y bajada sola. El archivo no se cambia nunca: «Cambiarla en Word»
  lo abre en su programa y al volver se lee otra vez. odt y rtf, sin hacer: se avisa.
- **Columnas** (`columnas.dart`): las de Carpeta y Buscar, adaptadas de TotalTeca. Nombre va siempre la primera. Una lista nueva
  se añade en `columnasDe`.
- Antes de hacer algo nuevo, mirar si ya está en TotalTeca y funciona bien, y adaptarlo.
- Las pruebas a mano van en listas numeradas: primero el móvil (A55) y, cerrada esa, la tableta (P605).
- En las pruebas, las carpetas temporales llevan `$pid`: dos tandas a la vez se estorban (sale el aviso de recuperar).
- **Imprimir** (`imprimir.dart`): `hojas.dart` reparte las páginas en las caras, `hojas_pdf.dart` compone el PDF con PDFium (sin
  pasarlo a imagen) y `Impresora.kt` lo da a Android, que elige impresora y copias. Siempre con los márgenes originales: los ajustados
  son solo para la pantalla.
  `Impresion.margenes`, en milímetros y por cada lado; con dos páginas por cara, en cada mitad. La raya naranja de la vista previa.
  «Rellenar la hoja» no recorta nunca: estira hasta un 20 %. `Cara.numeros`: el número de cada página impresa, en el orden en que se lee (también en el
  cuadernillo). La vista previa se amplía (`Ampliable`).
  Derecho a la impresora, sin la ventana de Android y para cualquier marca: `ipp.dart` la busca (mDNS, por su UUID aunque cambie de IP), le
  pregunta qué sabe hacer, manda y sigue el trabajo; `raster.dart` dibuja las hojas (PWG o URF) si no entiende el PDF; `elegir_impresora.dart`
  es el recuadro y la ayuda para conectar (misma red, Wi-Fi Direct, IP, complementos de Android). `Redes.kt` habla por la wifi aunque no
  tenga internet. `red.dart` es lo común con los escáneres. Probado con `ippeveprinter` de CUPS y una de mentira (`impresora_test.dart`);
  con impresoras de verdad, sin confirmar. Bluetooth y USB, solo con el complemento de la marca. NFC, sin hacer: la Brother no lo tiene.
- `app/paquetes/pdfrx_engine`: la 0.1.13 con dos letras cambiadas para que se compile también con la 3.50.4 (ver su LEEME.md). No subir de
  versión: las nuevas cierran la aplicación al llamar a PDFium desde otro hilo.
- **Android 5 y 6 tienen su propio `libpdfium.so`** y dan ese aunque se pida el nuestro con la ruta entera: se copia con otro nombre
  (`pdfium` en `Archivos.kt`) y se le dice a pdfrx en `main`, antes de nada. Comprobado con el 5.1.1 de Google emulado. `libpdfrx.so` no carga
  ahí: nada debe usarla (ver el LEEME.md de `pdfrx_engine`).
- PDFium llamado directamente va siempre por `_enCola` (`notas_pdf.dart`): si pdfrx no ha abierto aún ningún documento, se cierra la aplicación.
- **Cambiar nombres** (`renombrar.dart`): uno suelto o los de una colección, numerados. Cambia solo el nombre; `Ajustes.renombrado` e
  `Indice.renombrado` lo ponen al día en todo lo apuntado. Una lista nueva que guarde direcciones de archivos debe añadirse ahí.
- **Escanear** (`escanear.dart`): `escaner.dart` habla eSCL (AirPrint, Mopria) y WSD (Windows), sin nada de la marca, y
  `buscar_escaner.dart` encuentra los aparatos por mDNS y WS-Discovery. Se prueba con una impresora simulada en
  `escaner_test.dart`; con aparatos de verdad, sin confirmar. INTERNET en el manifiesto es solo para esto. Con la cámara (la del
  sistema): `limpiar.dart` busca la hoja, la endereza y blanquea; `jpeg.dart` escribe JPEG y PNG; `taller.dart` guarda la sesión, por si
  Android cierra la aplicación durante la foto; `esquinas.dart`, el ajuste a mano. Las fotos de `test/fotos` están hechas con el ordenador.
- **Ficha** (`ficha.dart`, los datos; `ficha_ui.dart`, la ventana): autor, instrumento, estilo, tonalidad, dificultad, duración… de una o
  de varias. Va por archivo en `Ajustes` y la copia anotada usa la de su original. Sus columnas llevan `deFicha`. Si en una lista no
  caben las columnas elegidas, salen debajo del nombre. Hecho después de la prueba 16: irá en la 17 y en su lista de pruebas.
- **Inicio** (elegido por el usuario el 29/12/2026): cuadros de tamaño fijo, centrados y con pestañas. De pie, tres: archivos y
  carpetas recientes; «Tus carpetas» (`Ajustes.tuyas`, fijadas con la chincheta o el +) y unidades; colecciones y favoritas
  (`Ajustes.favoritas`, las de la estrella: `ponerFicha` con `nombre`). Apaisado, dos: archivos recientes, carpetas recientes y tus
  carpetas; colecciones, favoritas y unidades. 5 filas en la tableta apaisada. Se llama siempre «Carpetas recientes», no «Ubicaciones».
- **Pestañas de Inicio** (elegidas el 30/12/2026, mandan sobre lo anterior): Archivos recientes · Carpetas recientes · **Tus sitios** | Colecciones · Audio ·
  **Notas** . De pie, tres cuadros. **No hay pestaña de favoritos** (la suprimió el usuario):
  se ven con el botón de la estrella de Archivos recientes y de Audio.
  «Tus sitios» lleva apartados que se pliegan (tus carpetas, unidades, en la nube) y se recuerda (`Ajustes.plegados`). La estrella va a la derecha: el
  dibujo de la izquierda dice siempre el tipo de archivo. En Audio, de momento, las grabaciones; con el reproductor, también carpetas de audios.
- **Pendiente: Ajustes, «Nube y compartir»**: cuentas o carpetas de Drive y otras nubes, por dónde compartir y si va el original o la copia anotada.
- **Notas, dónde van** (lo pidió el usuario): botón **en la barra**, detrás de Atril, en todos los aparatos (también en la de abajo del móvil), y su pestaña
  en Inicio. **No** arriba con los cinco botones. Icono: `notas.svg`, nota amarilla con lápiz azul. Se ponen cuando funcionen.
- **Inicio, botones**: Seguir tocando (apagado sin recientes), Abrir partitura, Abrir carpeta, Escanear y Grabar, en todos los aparatos.
  Cuadros y botones con sombra suave solo por fuera (`_Sombra`, el papel es translúcido) y borde claro.
- **Barra de apartados**: a la izquierda si la pantalla es apaisada (también en la Chuwi); de pie, arriba en tabletas y abajo en el
  móvil, donde Ajustes y Ayuda van dentro de «Más».
- **Nombres e iconos** (elegidos por el usuario): «Atril» (antes Lector), «Kit musical» (las herramientas, en el móvil) y «De oído»
  (antes Notas: el piano que da una nota). Dibujos propios: `atril`, `diapason`, `de_oido`, `grabar`, `mas`.
- **Audio** (`Util.audio`): un botón en el Kit musical con dos pestañas, Grabadora y Reproductor. «Grabar» en Inicio abre la primera.
  - **Grabadora**, hecha: motor en `nativo/grabar.cpp` (codificadores en `nativo/codec`, ver su LEEME.md), control en `lib/grabacion.dart`
    (`Grabadora`, una para toda la app, en `Abridor`) y pantallas en `lib/grabadora_ui.dart`. Graba siempre en un WAV de la memoria de la
    app y convierte al guardar; si se corta, `recuperar()` lo encuentra. MP3 variable V2 de fábrica. Fuera de su pantalla sale una
    pastilla con pausa y parar. En Android, `Audio.kt`: micrófonos y servicio en segundo plano.
    Para probar la conversión de verdad: `SONIDO_LIB=…/libatril_sonido.so`.
  - **Reproductor, para la 18, con libVLC** (LGPL 2.1, se dice en «Acerca de»): de momento la pestaña enseña y toca las grabaciones. Pedido por
    el usuario: **audio y vídeo**, con los formatos, la **reproducción por red** y las opciones del VLC original. Además, unirlos a la
    partitura, barra pequeña mientras se lee, más lento sin cambiar el tono, repetir un trozo y listas.
    Volumen por encima del 100 %, como VLC, y **cambiar de tono por semitonos** hacia agudo y hacia grave, sin cambiar la velocidad
    (mirar si basta el filtro `scaletempo_pitch` de VLC y si se puede mover mientras suena; si no, se hace aparte).
    **Velocidad** más lenta y más rápida sin cambiar el tono, aparte de los semitonos.
    **MIDI**: escucharlos y convertirlos con las mismas calidades y opciones que la grabadora (`MotorGrabar.convertir`, desde un WAV).
    Hace falta un sintetizador y un banco de sonidos libre: **uno pequeño dentro de la app y otro grande que se descarga si se quiere**
    (preguntando antes, con su tamaño, y se puede quitar), o uno propio desde un archivo. Comparar licencia y cómo suena, y mandar
    al usuario el mismo MIDI con cada uno para que elija. Aceptado: callar un instrumento o subir solo uno, para tocar esa parte.
    Mirado el 30/12/2026: `libvlc-all` 3.7.8 (Maven Central, minSdk 17) trae fluidsynth y `pitch-shift`; unos 24 MB comprimidos por ABI. Bancos de los
    paquetes de Ubuntu: TimGM6mb 6 MB (GPL 2), FluidR3Mono sf3 23 MB, MuseScore General Lite sf3 38 MB, FluidR3 141 MB (los tres MIT, según MuseScore;
    confirmarlo antes de incluir uno). Oídas las muestras (30/12/2026), duda entre MuseScore Lite y FluidR3 completo:
    aceptado: dentro el de 23 MB; los otros dos, para descargar y quitar cuando quiera. Los tres son MIT (copyright de los paquetes): nombrar a sus
    autores en «Acerca de».
    **Lo principal del reproductor** (30/12/2026): cambiar tono y velocidad por separado en **audio real** (MP3 y demás), no solo en MIDI. Hacerlo
    primero y con buena calidad; comparar el filtro de VLC con un motor propio de licencia compatible y enviarle muestras.
    Muestras a ciegas enviadas el 30/12/2026 (Brahms, dominio público), en cada archivo por este orden: 1.ª VLC (`scaletempo`, `scaletempo_pitch`),
    2.ª SoundTouch (LGPL), 3.ª Signalsmith Stretch (MIT).
    Al 50 % se notaban peores; se mandó además Rubber Band R3 (GPL 2 o posterior) y **eligió ese** (30/12/2026): suena mejor en todo el trozo. Obliga a
    que TotalAtril sea GPL: **aceptado el 30/12/2026**, GPL 3 o posterior (`LICENSE`). Lo que se añada debe ser compatible con ella. No se va a vender ni cobrar nada. Quiere que toda copia
    diga de dónde ha salido. La firma es siempre **«Creado por KnX & Claude (Anthropic)»**, como en TotalTeca; nunca K4rNyX, que es solo la cuenta: `AVISO.txt` (condiciones de la sección 7, igual que `assets/licencias/totalatril.txt`), cabecera SPDX en cada archivo
    propio (`herramientas/cabeceras.py`; pasarlo al crear archivos) y procedencia en la app y en el manifiesto. Ponerlo también en «Acerca de». Va a unas 16 veces el tiempo real en el ordenador; medirlo en la P605.
    Las pautas de 6 líneas de las Notas, confirmadas.
    Sin saltarse la protección de DVD o Blu-ray.
    El diseño es nuestro, pero deben estar **todas las funciones de VLC** (30/12/2026): lo principal a la vista y el resto en «Más», por grupos (sonido,
    reproducción, vídeo, archivo y red). **Aspecto: los tres, a elegir en Ajustes** (A aparato con
    ruedas, de fábrica; B ondas; C casete).
  - **Hecho para la 18 (30/12/2026), la parte de audio**: motor en `nativo/tocar.cpp` (un hilo lee, Rubber Band 4.0.0 R3 cambia tono y velocidad, y deja el
    sonido en un anillo; si el aparato no puede, pasa solo a R2, «sonido ligero»). WAV, MP3 y FLAC los lee miniaudio; lo demás, en Android, MediaCodec (sin
    probar en aparatos). Control en `lib/tocar.dart` (`MotorTocar`, `Oidor`, `ComoTocar`, que se recuerda por archivo en `Ajustes.comoTocar`) y pantallas en
    `lib/reproductor_ui.dart`. Para probarlo de verdad: `SONIDO_LIB=…  TOCAR=un.mp3`. Vídeo, red, MIDI y seguir sonando al salir, más abajo.
  - **MIDI, hecho para la 18 (02/01/2027)**: `nativo/midi.cpp` lee el archivo (una parte por pista y canal, con su nombre y su volumen) y lo toca con
    TinySoundFont (`codec/tinysoundfont`, con un cambio nuestro: solo carga las muestras de los instrumentos que se usan). Tono y velocidad se cambian en
    las notas, sin Rubber Band. En Dart, `midi.dart` (`ParteMidi`, `Bancos`) y `midi_ui.dart` (mezclador «Partes» y «Sonidos de los MIDI»). El banco
    FluidR3 Mono va en `assets/sonidos` y la primera vez se copia a la carpeta de datos; MuseScore General (38 MB, de ftp.osuosl.org) y FluidR3 GM (142 MB) se descargan si se piden: si
    cambian de tamaño en su servidor, la descarga se da por incompleta. El de MuseScore, ya abierto, ocupa mucha más memoria (unos 250 MB): mirarlo en la
    P605. La mezcla se guarda en `ComoTocar.partes`. Sin probar en aparatos.
    En Carpeta salen los MIDI (`_suena`): se escuchan, se unen a una partitura y se comparten, pero no se eligen ni van a las colecciones. En el
    reproductor, el anterior y el siguiente son los de esa carpeta (`_listaDe`).
  - **Sigue sonando fuera del reproductor (18)**: `PastillaOir` (grabadora_ui.dart) sale si `Oidor.elemento` no es null y `seMira` es false. `Abridor.oir` y
    `_alAcabarDeOir` tocan y pasan al siguiente de `Oidor.lista`, aunque no se vea la pantalla. En pausa, al salir se cierra. Con la aplicación en segundo
    plano, el servicio `Sonando` (Audio.kt): aviso con pausa, llamadas, otra música y auriculares quitados. Se une a una partitura con `unirA`
    (apuntes_ui.dart), la misma ventana que las notas; en el atril, menú ⋮ → «Sus audios». El Kotlin, sin compilar todavía.
  - **«Más», por grupos (18, 02/01/2027)**: `mas_reproductor.dart`, en pestañas del mismo alto (Sonido, Reproducción, Archivo). Los efectos son nuestros
    (`nativo/efectos.cpp`; en Dart, `Efectos` en `efectos.dart`, con el mismo orden de números): ecualizador de 10 bandas como VLC (da justo lo pedido,
    aunque las bandas se empujen), canales, balance, anchura, eco de sala, compresor e igualar el volumen. Valen para todos los audios y van también en
    «Guardar una copia así»; no en lo recién grabado ni en la mezcla con acompañamiento. Por archivo: marcadores y por dónde iba. Al azar, sin repetir hasta
    acabar la lista (`Oidor.oidos`). `datos_audio.dart` lee título, autor… de ID3, FLAC y Ogg.
  - **Vídeo y red, con libVLC (18, 02/01/2027)**, sin probar en aparatos: `Video.kt` (libvlc-all 3.7.8), `video.dart` (`MotorVideo`, `Mirador`) y `video_ui.dart`
    (pantalla, su «Más», la tele y `PantallaRed`). Los vídeos salen en la lista del reproductor; el botón de la red, arriba. Comprobado con VLC 3.0.20 en el
    ordenador: usada desde una aplicación, libVLC 3 **no aplica el tono ni los filtros** (`audio-filter`), solo ecualizador, velocidad y `stereo-mode`, y este
    al arrancar (por eso se abre de nuevo en el mismo punto). Para lo demás, «Solo el sonido» lo abre en nuestro reproductor.
    Los archivos se abren sin copiarlos. Nada de discos: `direccionVale` no deja `dvd://` ni parecidos; pero la biblioteca trae dentro
    libdvdcss y libaacs, y no se pueden quitar sin compilarla. La contraseña de un ordenador de casa no se guarda.
  - **La prueba 17 sale del commit `e7a3014`** (etiqueta local `prueba-17`): los arreglos de la 16 van sobre él, y luego se unen aquí.
  - **Grabar con acompañamiento, hecho para la 18 (02/01/2027)**, sin probar en aparatos. `nativo/acompanar.cpp`: el micrófono va a la toma y, aparte, lo
    que da el reproductor a `<toma>.fondo`; cada uno apunta su reloj y de ahí sale el cuadre (`p0 + p1 · marco`). Queda el retraso de ir y volver: se
    mide con ocho clics o se ajusta con «Cuadrar», y se recuerda por salida (`Ajustes.retraso`; con « +» si uno se oye). La entrada suena en el mismo
    hilo que la música. Al acabar, `mezcla:…` es un origen más de `tocar.cpp`, con los dos volúmenes y el retraso vivos. En Dart, `acompanar.dart`
    (`MotorPar`, `TomaCon`, `Salida`) y `acompanar_ui.dart`; el tono y la velocidad son los del reproductor para ese audio. Con acompañamiento no hay pausa:
    descuadraría. «Oírte a ti», solo con cable o USB. Prueba de verdad en `acompanar_test.dart`, con `SONIDO_LIB`.
  - Lo que se aprobó (30/12/2026): grabar con acompañamiento (audio o MIDI de fondo con su tono y velocidad, compases de entrada, auriculares para que el micrófono
    recoja solo el instrumento, luego volumen de cada pista, cuadrar en milisegundos y guardar solo la toma, la mezcla o las dos).
    Pide (30/12/2026) dos volúmenes separados: el de grabación y el de lo que oye. Tiene auriculares de cable y Bluetooth. Aprobado: oírse a uno mismo, solo con cable, y «Probar nivel».
- **Pedido el 30/12/2026: abrir partituras de otros programas**, sin editarlas: verlas, imprimirlas, sacarlas en PDF o imagen, oírlas, guardarlas en MIDI
  y convertirlas a MP3 y demás. Mirado, sin probar: pasarlo todo a MusicXML y dibujarlo con Verovio (LGPL; MusicXML y MEI a SVG y MIDI). MuseScore: XML abierto,
  hace falta un traductor propio. Encore (Passport y GVOX, `.enc`): Enc2MusicXML (GPL 3), sin letra de canciones. Finale (`.musx`, `.mus`): Denigma y musxdom
  (MIT). Sibelius (`.sib`): cifrado y sin lector libre; solo exportado a MusicXML. Antes de prometer nada, probar con archivos suyos (nunca al repositorio).
- **Hecho para la 18 (30/12/2026): elegir micrófono, pinza o pastilla** en el afinador y en los decibelios (botón del micrófono, arriba): `ElegirEntrada` y `_Escucha`
  en `musica.dart`, `abrir_entrada` en `grabar.cpp`. Se guarda por nombre, con su subida y su corrección, y se vuelve a abrir sola al enchufar o desenchufar. En
  Android anterior al 8.1 no se puede elegir. Quiere probar con una pinza y con un micrófono inalámbrico USB-C con dos petacas. Sin probar en aparatos.
- **Pedido el 30/12/2026: un teclado en pantalla como el de un PC** (Esc, F1-F12, Ctrl, Alt, flechas, Inicio, Fin, Supr…) con lo de Gboard, que es el que usa:
  predicción, corrección, diccionario, emoticonos. Propuesto: aplicación aparte, para todo el aparato, partiendo de HeliBoard (GPL 3, minSdk 21), después de acabar Android. No escribe deslizando el dedo: no hace falta.
  Probado por el usuario el 30/12/2026: teclas muy pequeñas, y al abrir la barra de herramientas se pierden las sugerencias (comparten la misma fila en
  `SuggestionStripView`). El nuestro: teclas grandes de fábrica y filas separadas que se puedan ver a la vez (herramientas, sugerencias, números, teclas de PC).
  **Decidido (30/12/2026): aplicación aparte, para cualquier aparato aunque no tenga TotalAtril**, con el aspecto y las opciones de su Gboard (mandó capturas):
  oscuro, letra del sistema, números arriba, símbolos en las esquinas, cuadraditos a la izquierda que abren las herramientas en el sitio de las teclas, y las
  sugerencias siempre a la vista. También símbolos, más símbolos, números, y temas claro, oscuro, negro, de color y según el sistema. Las teclas de PC, escondidas
  hasta tocar «PC» (tumbado, la fila de números deja su sitio a Esc-F12). La predicción de HeliBoard le acierta bien. Repositorio propio (GPL 3).
  **Hecho el 30/12/2026: TotalKey 0.1.0** (nombre y dibujos aprobados; pidió hacerlo antes que el MIDI). Repositorio propio K4rnyx-lab/TotalKey; prueba 1 entregada.
  Hasta que se escribe, arriba hay iconos (Ajustes, Portapapeles, Dictar), como en Gboard. Su letra de Android es la «Cool jazz» de Samsung: usar la del sistema, no copiarla.
  Faltan: visto bueno a los últimos dibujos y si va antes o después de acabar Android.
- **Pendiente**: lo que abre el botón de Ayuda (de momento solo avisa), al estilo de TotalTeca; y abajo de Inicio autores, tutorial e idioma.
- Nombre: «TotalAtril 2027», «Atril Y Kit Digital Del Músico»; bajo el icono de Android, solo «TotalAtril». Para recorrer las carpetas, `Ajustes.carpetas`.
- Lo que responde a cada lista de pruebas se apunta en `herramientas/listas/prueba-N-respuestas.md`.
- **Aceptado el 29/12/2026, en este orden**: repeticiones y saltos (D.C., Segno,
  Coda, casillas) con toque o pedal; compás y bpm de cada partitura; copia de todos los ajustes en un archivo que se pueda guardar y
  compartir entre aparatos, como las partituras; audio unido a la partitura (más lento sin cambiar el tono, repetir un trozo);
  grabarse tocando; duración del concierto con pausas y reloj.
- **Tonalidad y propuesta de acordes** (básicos, con séptima, otros del tono; cifrado americano o español), siempre revisable. Sin
  transportar partituras. Falta decidir de dónde salen las notas.
- **Duración del concierto** (`tiempos.dart`): en la colección, segundos entre piezas, descansos tras una pieza y hora de empezar. Las versiones de una
  pieza cuentan como una. Reloj mientras se toca, apagado de fábrica, en Toques en concierto → Más opciones.
- **Repeticiones** (`orden.dart`): el orden de las páginas de cada partitura; el toque, el dedo y el pedal lo siguen (`Visor._paso`, `puesto`).
- **Copia de seguridad** (`respaldo.dart`, en Ajustes): un `.totalatril` (ZIP corriente) con ajustes.json, notas.json y sus fotos; sin partituras ni
  grabaciones. Antes de recuperar guarda lo que hay (`antes_de_recuperar.totalatril`) y luego la aplicación vuelve a empezar (`arrancar` en main).
- **Notas al estilo Keep** (`apuntes.dart`, `apuntes_ui.dart`, para la 17): tarjetas de color, texto o lista con casillas, fijadas arriba, buscar, etiquetas,
  unidas a una partitura (se ven desde el atril), archivo y papelera (nunca se vacía sola). Se guardan en `notas.json`, aparte de los ajustes.
  Pedido por el usuario el 30/12/2026: **a mano con lápiz** (`tinta.dart`: hojas DIN A4 seguidas, de pie o tumbadas, y líneas en tres tamaños: en pantalla hace falta más sitio que en papel; el dedo mueve en cuanto se ve un
  lápiz), **fotos** (`fotos_nota.dart`, copiadas en `fotos_notas/`), papel liso, rayas, cuadros y **pautas de 4, 5 y 6 líneas**, texto con rayas, e
  Las fotos se pueden colocar en la hoja, delante o detrás de lo escrito (`colocar_fotos.dart`, `Apunte.puestas`, en partes de la hoja); al PDF pasan con
  `componerHojas`. De la galería, con `Archivos.elegirFotos`.
  **imprimir, guardar en PDF y compartir en DIN A4** (`nota_pdf.dart`, con la pantalla de imprimir de siempre). Falta sincronizarlas (con «Nube y compartir»).
- **Notas en todos los aparatos** (hecho el 02/01/2027, sin probar con Google de verdad): `nube.dart` (entrar con un código que se escribe en otro aparato, para
  que valga en la P605 y la P600, y la carpeta «Notas de TotalAtril» de su Drive, con `drive.file`; `drive.appdata` no lo admite Google con código), `sincro.dart` (qué sube y qué baja) y `sincro_ui.dart` (botón de la
  nube en Notas y aviso en la nota abierta). Cada cambio es un archivo nuevo que dice a cuál sustituye: dos cambios sin verse dejan las dos versiones. No
  se fía de los relojes. Solo se elimina lo que está en `Apuntes.borradas`. Todo cambio de una nota pasa por `Apuntes.cambiar` (sube `Apunte.vuelta`).
  De la partitura solo va el nombre (`partituraLejos`). `raices_google.dart`: certificados que Android 5 no trae.
  Identificación de Google: se pone al compilar (`--dart-define=GOOGLE_ID=… --dart-define=GOOGLE_CLAVE=…`) con el `client_secret_….json` que mandará el
  usuario, o se elige en la app. **Nunca al repositorio.** Pasos para él: `herramientas/guia-google.md`.
  Al dejar de sincronizar no se retira el permiso en Google: lo quitaría de todos los aparatos.
- **Notas, decidido el 02/01/2027**: traer lo de Keep, no hace falta (era por saberlo); Drive para partituras se queda en «Abrir con». Después irá la
  aplicación de notas aparte, con el mismo código y los mismos datos (mismo cliente de Google).
- Girar páginas, capas, sellos propios.

## Por dónde seguir

Está en `CONTINUAR.md`: leerlo al empezar un chat nuevo.
