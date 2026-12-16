// Interfaz de chat equivalente a qml/main.qml para el gate de escritorio
// (#138): 20 mensajes y una respuesta de 300 fragmentos en streaming
// simulado, uno cada 10 ms. Sin red ni recursos remotos.
"use strict";
// Primer cuadro pintado: tras dos requestAnimationFrame el navegador ya
// presentó un cuadro. La app Tauri escucha este cambio de título.
requestAnimationFrame(() => requestAnimationFrame(() => {
  document.title = "pintado";
}));
const lista = document.getElementById("mensajes");
function agregar(texto, deUsuario) {
  const div = document.createElement("div");
  div.className = deUsuario ? "mensaje usuario" : "mensaje";
  div.textContent = texto;
  lista.appendChild(div);
  lista.scrollTop = lista.scrollHeight;
  return div;
}
for (let i = 0; i < 20; i++) {
  agregar(`Mensaje ${i}: texto de ejemplo para llenar la conversación.`, i % 2 === 0);
}
const respuesta = agregar("", false);
let n = 0;
const reloj = setInterval(() => {
  respuesta.textContent += `palabra${n} `;
  lista.scrollTop = lista.scrollHeight;
  if (++n >= 300) {
    clearInterval(reloj);
    document.title = "listo";
  }
}, 10);
document.getElementById("entrada").addEventListener("submit", (e) => {
  e.preventDefault();
  const t = document.getElementById("texto");
  if (t.value) agregar(t.value, true);
  t.value = "";
});
