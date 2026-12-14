import { LightningElement, api } from 'lwc';
import { TIPO, comoTexto } from 'c/encuestaCeUtil';

/**
 * Una pregunta de la encuesta. Es 'tonta' a propósito: recibe la pregunta, su valor y su error,
 * y avisa al padre cuando el usuario cambia algo. No guarda estado propio ni habla con Apex.
 *
 * Eventos:
 *  - `cambio`: detail = { codigo, valor }. `valor` es texto, o arreglo de textos en opción múltiple.
 */
export default class EncuestaPregunta extends LightningElement {
    /** @type {Object} Pregunta con la forma de EncuestaCEDto.Pregunta. */
    @api pregunta;
    /** @type {string|string[]} Respuesta actual. */
    @api valor;
    /** @type {string} Mensaje de error de esta pregunta ('' si no hay). */
    @api error;

    // ---- Qué control se dibuja ------------------------------------------------

    get esSoloLectura() {
        return this.pregunta.soloLectura;
    }
    get esTexto() {
        return !this.esSoloLectura && (this.pregunta.tipoRespuesta === TIPO.TEXTO || this.pregunta.tipoRespuesta === TIPO.CORREO);
    }
    get esTextoLargo() {
        return !this.esSoloLectura && this.pregunta.tipoRespuesta === TIPO.TEXTO_LARGO;
    }
    get esOpcionUnica() {
        return !this.esSoloLectura && this.pregunta.tipoRespuesta === TIPO.OPCION_UNICA;
    }
    get esOpcionMultiple() {
        return !this.esSoloLectura && this.pregunta.tipoRespuesta === TIPO.OPCION_MULTIPLE;
    }
    get esEscala() {
        return !this.esSoloLectura && this.pregunta.tipoRespuesta === TIPO.ESCALA;
    }

    // ---- Datos para la plantilla ----------------------------------------------

    get tipoInput() {
        return this.pregunta.tipoRespuesta === TIPO.CORREO ? 'email' : 'text';
    }
    get textoValor() {
        return comoTexto(this.valor);
    }
    get tieneError() {
        return Boolean(this.error);
    }
    get claseCampo() {
        if (this.esSoloLectura) {
            return 'campo campo-fijo';
        }
        return this.tieneError ? 'campo campo-error' : 'campo';
    }
    /** Opciones como objetos con su estado, porque la plantilla no puede evaluar expresiones. */
    get opciones() {
        const seleccion = new Set(comoTexto(this.valor).split(';'));
        return this.pregunta.opciones.map((texto) => ({
            texto,
            marcada: seleccion.has(texto)
        }));
    }
    /** Las escalas son de satisfacción: 1 a 10 (capacitación) o 0 a 10 (proyecto, 11 botones). */
    get claseEscala() {
        return this.pregunta.escalaMin === 0 ? 'escala escala-once' : 'escala';
    }
    /** Números de la escala (1..10 o 0..10) con su estado. */
    get numerosEscala() {
        const actual = comoTexto(this.valor);
        const lista = [];
        for (let n = this.pregunta.escalaMin; n <= this.pregunta.escalaMax; n++) {
            lista.push({
                numero: n,
                marcado: actual === String(n),
                clase: actual === String(n) ? 'escala-opcion escala-opcion-activa' : 'escala-opcion'
            });
        }
        return lista;
    }

    /**
     * LWC no permite el atributo `value` en <textarea>, así que el valor se sincroniza aquí.
     * Solo se escribe si difiere, para no mover el cursor mientras la persona teclea.
     */
    renderedCallback() {
        const area = this.template.querySelector('textarea');
        if (area && area.value !== this.textoValor) {
            area.value = this.textoValor;
        }
    }

    // ---- API pública ------------------------------------------------------------

    /** Lleva el foco al primer control editable (lo usa el padre al mostrar un error). */
    @api
    enfocar() {
        const control = this.template.querySelector('input, textarea');
        if (control) {
            control.focus();
        }
    }

    // ---- Eventos ----------------------------------------------------------------

    manejarTexto(event) {
        this.avisar(event.target.value);
    }

    manejarOpcionUnica(event) {
        this.avisar(event.target.value);
    }

    manejarOpcionMultiple(event) {
        const elegidas = new Set(Array.isArray(this.valor) ? this.valor : comoTexto(this.valor).split(';').filter(Boolean));
        if (event.target.checked) {
            elegidas.add(event.target.value);
        } else {
            elegidas.delete(event.target.value);
        }
        this.avisar(Array.from(elegidas));
    }

    avisar(valor) {
        this.dispatchEvent(new CustomEvent('cambio', { detail: { codigo: this.pregunta.codigo, valor } }));
    }
}
