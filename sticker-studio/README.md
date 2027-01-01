# Sticker Studio

App de iPhone para crear stickers animados de WhatsApp a partir de videos, GIF, fotos o solo texto. Todo se procesa en el teléfono.

## Abrirla en Xcode

Necesitas Xcode 16 o posterior y un iPhone con iOS 17 o posterior.

1. Abre `StickerStudio.xcodeproj`. Xcode descarga `libwebp` la primera vez.
2. En el target **StickerStudio → Signing & Capabilities**, elige tu equipo. Si Xcode dice que el identificador ya está en uso, cámbialo.
3. Conecta el iPhone, elígelo como destino y pulsa **Run**.

El simulador sirve para ver la interfaz, pero no tiene WhatsApp y el recorte automático (`Sujeto` y `Persona`) puede fallar ahí.

**Run** usa la configuración Release porque comprimir WebP sin optimizar es muy lento. Para depurar paso a paso, cámbiala a Debug en *Product → Scheme → Edit Scheme*.

## Qué hace

- **Clip:** recorte del tramo, velocidad, al revés, boomerang y fluidez.
- **Fondo:** recorte automático de sujeto o de persona, borrado por color y retoque con pincel.
- **Texto:** varias capas de texto y emoji con fuente, color, borde, fondo, sombra, animación y tramo visible.
- **Estilo:** contorno, forma, encuadre y animación de la imagen.
- **Paquetes:** los stickers guardados se pueden volver a editar. Con 3 o más, el paquete se agrega a WhatsApp.

## Cómo está organizada

| Carpeta | Contenido |
| --- | --- |
| `StickerCore/` | Paquete Swift sin interfaz: documento, animaciones, máscaras, WebP, reglas de WhatsApp. Se prueba también en Linux. |
| `StickerStudio/Media` | Importar, extraer fotogramas y quitar el fondo (AVFoundation y Vision). |
| `StickerStudio/Rendering` | Dibujo del sticker. La vista previa y el archivo final usan el mismo código. |
| `StickerStudio/Editor`, `Library` | Pantallas en SwiftUI. |

Pruebas: `swift test --package-path StickerCore`, o ⌘U en Xcode para las de la app.

## Límites de WhatsApp

512×512 píxeles, hasta 500 KB, hasta 10 segundos y entre 3 y 30 stickers por paquete. La app ajusta calidad y fotogramas para cumplirlos. Referencia: [WhatsApp/stickers](https://github.com/WhatsApp/stickers/tree/main/iOS).
