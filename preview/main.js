import { createElement } from 'lwc';
import EncuestaFormulario from 'c/encuestaFormulario';
import EncuestaPasos from 'c/encuestaPasos';
import { CLIENTE, DEFINICION } from './mocks/rediseno.js';

const params = new URLSearchParams(location.search);
const app = document.querySelector('#app');

if (params.get('diseno') === 'actual') {
    // Formulario vigente (Mes 3 / Mes 6): ?diseno=actual&t=listo
    app.appendChild(createElement('c-encuesta-formulario', { is: EncuestaFormulario }));
} else {
    // Rediseño por pantallas con estrellas y frases (por defecto). No llama a Apex: el envío solo se muestra en consola.
    const el = createElement('c-encuesta-pasos', { is: EncuestaPasos });
    el.definicion = DEFINICION;
    el.cliente = CLIENTE;
    el.addEventListener('enviar', (event) => {
        console.log('[prototipo] envío:', JSON.stringify(event.detail, null, 2));
        window.__envio = event.detail;
        el.enviando = true;
        setTimeout(() => {
            el.enviando = false;
            el.enviada = true;
        }, 600);
    });
    app.appendChild(el);
}
