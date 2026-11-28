# Sonido — iconos para iOS y tvOS

Exportación basada en la propuesta elegida **12 · Artwork Room Asimétrica**. El icono de iOS está recortado al cuadrado redondeado central; conserva sus colores y elimina el ambiente exterior. Todas las imágenes PNG están en sRGB.

## iOS

- `iOS/AppIcon-1024.png`: PNG cuadrado de 1024 × 1024 px, recortado al arte.
- `iOS/Assets.xcassets/AppIcon.appiconset`: set de icono de Xcode, compilado con `actool`.

Copia `AppIcon.appiconset` dentro de `apple/Sonido/Assets.xcassets` y selecciona `AppIcon` como fuente del icono del target iOS. El recorte anterior y el original están guardados en `source/`.

## tvOS

- `tvOS/AppIcon-800x480.png`: adaptación apaisada de 800 × 480 px.
- `tvOS/Assets.xcassets/App Icon & Top Shelf Image.brandassets`: catálogo de Xcode con stacks en tamaños 400 × 240, 800 × 480 y 1280 × 768; cada stack separa la obra y el ambiente en dos capas para parallax.
- `tvOS/SonidoTVIcon.lsr`: stack de 800 × 480 para importar directamente en un catálogo desde Xcode.
- `tvOS/AppIcon-Layers-Preview-800x480.png`: vista compuesta de las dos capas.
- `tvOS/layers/`: capas fuente y PNGs ya escalados.

Copia `App Icon & Top Shelf Image.brandassets` dentro de `apple/SonidoTV/Assets.xcassets` y selecciona el icono del catálogo para el target tvOS. El PNG apaisado es una vista plana; el catálogo conserva el efecto parallax.

## Archivos maestros

`source/` contiene el PNG elegido, la adaptación apaisada, las capas fuente y ambas versiones del icono iOS.
