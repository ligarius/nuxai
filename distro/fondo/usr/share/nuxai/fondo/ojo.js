// Dibujo del fondo animado "09 · Ojo" de Nuxai (issue #81).
// Cada cuadro convierte la rejilla de brillo (rejilla.js) en caracteres y le
// suma tres efectos: una banda de escaneo que baja, anillos que salen del
// centro y un glitch que desplaza unas filas de vez en cuando.
// main.qml muestra las filas con elementos Text: con Canvas el mismo cuadro
// costaba unas seis veces más CPU (medición en el PR del issue #81).
.pragma library
.import "rejilla.js" as Rejilla

var RAMPA = " .:-=+*#%@";
var GLITCH = "01<>/\\{}[]$#";
var FILAS = Rejilla.filas.length;
var COLUMNAS = Rejilla.filas[0].length;
var TRAMOS = 4;                       // tramos de color por fila
var ANCHO_TRAMO = Math.ceil(COLUMNAS / TRAMOS);

// Tablas que no cambian entre cuadros: nivel 0..15 y distancia al centro.
var nivel = [], distancia = [];
for (var y0 = 0; y0 < FILAS; y0++) {
    var n = [], d = [], w0 = y0 - FILAS / 2;
    for (var x0 = 0; x0 < COLUMNAS; x0++) {
        n.push(parseInt(Rejilla.filas[y0].charAt(x0), 16));
        var u0 = (x0 - COLUMNAS / 2) / 2.1;
        d.push(Math.sqrt(u0 * u0 + w0 * w0) / (FILAS / 2));
    }
    nivel.push(n);
    distancia.push(d);
}

function hsh(a, b, c) {
    var h = (a * 374761393 + b * 668265263 + c * 2147483647) | 0;
    h = (h ^ (h >>> 13)) * 1274126177 | 0;
    return ((h ^ (h >>> 16)) >>> 0) / 4294967295;
}

// Filas de texto del cuadro en el instante t (segundos).
function filas(t) {
    var salida = [], f8 = Math.floor(t * 8), yb = (t * 9) % (FILAS + 12) - 6;
    var tg = Math.floor(t * 2);
    var gl = hsh(tg, 5, 5) > 0.78, g0 = Math.floor(hsh(tg, 6, 6) * FILAS);
    var g1 = g0 + 2 + Math.floor(hsh(tg, 7, 7) * 5);
    var gs = Math.floor((hsh(tg, 8, 8) - 0.5) * 16);
    var anillo = (t * 0.35) % 1.2;
    for (var y = 0; y < FILAS; y++) {
        var linea = "", corr = (gl && y >= g0 && y < g1) ? gs : 0;
        var db = Math.abs(y - yb), banda = db < 2.5 ? Math.round((2.5 - db) * 2) : 0;
        var ny = nivel[y], dy = distancia[y];
        for (var x = 0; x < COLUMNAS; x++) {
            var sx = corr ? ((x + corr) % COLUMNAS + COLUMNAS) % COLUMNAS : x;
            var lv = ny[sx] + banda;
            if (lv > 0 && Math.abs(dy[x] - anillo) < 0.05) lv += 5;
            if (lv > 15) lv = 15;
            if (lv > 3 && hsh(x, y, f8) < 0.035)
                linea += GLITCH.charAt(Math.floor(hsh(y, x, f8) * GLITCH.length));
            else
                linea += RAMPA.charAt(Math.floor(lv / 16 * RAMPA.length));
        }
        salida.push(linea);
    }
    return salida;
}

// Color de un tramo: degradado radial amarillo, magenta, violeta y cian.
var PARADAS = [[0.0, [0xFD, 0xE0, 0x47]], [0.3, [0xF4, 0x72, 0xB6]],
               [0.6, [0xA8, 0x55, 0xF7]], [1.0, [0x22, 0xD3, 0xEE]]];
function color(fila, tramo) {
    var cx = (tramo + 0.5) * ANCHO_TRAMO - COLUMNAS / 2, cy = fila - FILAS / 2;
    var d = Math.min(1, Math.sqrt(Math.pow(cx / 2.1, 2) + cy * cy) / Math.sqrt(Math.pow(COLUMNAS / 4.2, 2) + Math.pow(FILAS / 2, 2)));
    for (var i = 1; i < PARADAS.length; i++) {
        if (d <= PARADAS[i][0]) {
            var a = PARADAS[i - 1], b = PARADAS[i], k = (d - a[0]) / (b[0] - a[0]);
            var c = [0, 1, 2].map(function (j) { return Math.round(a[1][j] + (b[1][j] - a[1][j]) * k); });
            return "#" + c.map(function (v) { return ("0" + v.toString(16)).slice(-2); }).join("");
        }
    }
    return "#22D3EE";
}
