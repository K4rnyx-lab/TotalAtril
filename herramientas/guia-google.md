# Registrar TotalAtril en Google (una sola vez)

Hace falta para llevar las notas de un aparato a otro. Mejor desde el ordenador. Los nombres pueden salir algo distintos.

1. Entra en <https://console.cloud.google.com> con tu cuenta y acepta las condiciones. Si ofrece una prueba gratuita o pide tarjeta, no hace falta.
2. Arriba, en el selector de proyectos, **Proyecto nuevo**. Nombre: `TotalAtril`. **Crear**, y comprueba que queda elegido.
3. En el buscador de arriba escribe `Google Drive API`, ábrela y pulsa **Habilitar**.
4. En el buscador, `Google Auth Platform` (Plataforma de autenticación de Google). Pulsa **Comenzar**:
   nombre `TotalAtril`, tu correo, público **Externo**, tu correo otra vez, aceptar y **Crear**.
5. Apartado **Información de la marca**, sin logotipo (obligaría a pasar una verificación):
   - Página principal: `https://github.com/K4rnyx-lab/TotalAtril`
   - Política de privacidad: `https://github.com/K4rnyx-lab/TotalAtril/blob/claude/prueba-minima/PRIVACIDAD.md` (cambiarla si cambia la rama)
   - Dominios autorizados: `github.com`. **Guardar**.
6. Apartado **Público**: pulsa **Publicar la aplicación** y confirma. En «Prueba» habría que volver a entrar cada 7 días.
7. Apartado **Clientes**: **Crear cliente**. Tipo: **TVs y dispositivos de entrada limitada**. Nombre: `TotalAtril`. **Crear**.
8. **Descargar JSON** en ese momento: un archivo que empieza por `client_secret_`. Guárdalo bien, como la llave de firma, y no lo publiques.

Después, en cada aparato: Notas → la nube de arriba → **Entrar con Google**, y en el móvil o el ordenador, `google.com/device` con el código que salga.
Siempre con la misma cuenta. Si aparece una casilla de Google Drive, hay que marcarla.
