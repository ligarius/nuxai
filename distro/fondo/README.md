# Fondo animado de Nuxai

Fondo ASCII **09 · Ojo** (issue #81): una foto de fondo de ojo en caracteres, con una banda de escaneo, anillos que salen del centro y glitch, en degradado amarillo, magenta, violeta y cian.

| Archivo | Para qué |
| --- | --- |
| `usr/share/nuxai/fondo/main.qml` | Ventana layer-shell bajo las ventanas, sin teclado ni clics. Muestra 48 filas con elementos `Text`. |
| `usr/share/nuxai/fondo/ojo.js` | Calcula cada cuadro y el color de cada tramo. |
| `usr/share/nuxai/fondo/rejilla.js` | Brillo de la foto en 48 × 164 celdas. Lo genera `scripts/build/generar-fondo-ojo.py`. |
| `usr/share/nuxai/fondo/nuxai-fondo` | `iniciar`, `alternar` (Súper+W), `estado` y `decidir`. En pausa cierra la animación y deja `swaybg` con el fondo fijo. |
| `etc/xdg/nuxai/fondo.conf` | `animado=auto\|si\|no` y `fps`. |

Con `animado=auto` (por defecto) se anima solo si `MemTotal` es de 5,5 GB o más (unos 6 GB nominales) y el equipo no está a batería. En el caso base de 4 GB queda el fondo fijo.

## Consumo medido

`tests/integration/sesion-wayland-headless.sh` imprime una línea `MEDIDA` con la CPU y el RSS del proceso. En la sesión de prueba (labwc headless, renderizador pixman, sin GPU, salida 1280×720, 8 fps), el resultado fue 11,1 % de un núcleo y 66 MiB. La primera versión dibujaba con `Canvas` y llegaba al 89 %. No incluye el trabajo de labwc para componer la pantalla, ni está medido en hardware real.

## Foto

`retina.jpg` de los datos de ejemplo de scikit-image (`python3-skimage`): *Fundus photograph of normal left eye*, Mikael Häggström, 2014, CC0 1.0.
