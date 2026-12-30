# Bibliotecas de sonido de otros autores

Copias sin cambios de las versiones oficiales, solo con los archivos que hacen falta. Las cuatro primeras son los codificadores de la
grabadora; Rubber Band cambia el tono y la velocidad en el reproductor.

| Carpeta | Versión | Licencia | Quitado |
|---|---|---|---|
| `lame` | LAME 3.100 | LGPL 2 (`COPYING`) | el decodificador, los programas y el ensamblador; `config.h` está hecho a mano |
| `flac` | libFLAC 1.5.0 | BSD (`COPYING.Xiph`) | los programas, C++, Ogg y las versiones para cada procesador |
| `opus` | Opus 1.5.2 | BSD (`COPYING`) | `dnn`, la coma fija, los programas y las versiones para cada procesador |
| `ogg` | libogg 1.3.5 | BSD (`COPYING`) | `config_types.h` está hecho a mano |
| `rubberband` | Rubber Band 4.0.0 | GPL 2 o posterior (`COPYING`) | los programas, los complementos y las pruebas |

Se compilan desde `../CMakeLists.txt`.
