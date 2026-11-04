import { LightningElement, api } from 'lwc';
import {
    NUM_ESTRELLAS,
    PUNTAJE_MIN,
    PUNTAJE_MAX,
    llenadoDeEstrella,
    puntajeDesdeFraccion,
    textoEstrellas
} from 'c/encuestaPasosUtil';

/** Estrella de 5 puntas en una caja de 24x24 (se dibuja dos veces: contorno y relleno). */
const FORMA_ESTRELLA = 'M12 2.6l2.9 6 6.6.9-4.8 4.6 1.2 6.5L12 17.5l-5.9 3.1 1.2-6.5L2.5 9.5l6.6-.9z';

/** Pasos mínimos que el dedo debe moverse antes de que un toque se considere arrastre y no un tap o un scroll. */
const UMBRAL_ARRASTRE_PX = 6;

/**
 * Calificación de 1 a 5 estrellas con medias estrellas, que se guarda como puntaje de 1 a 10.
 *
 * Cómo se contesta:
 *  - Mouse: pasar el cursor muestra una vista previa; clic fija el valor; se puede arrastrar.
 *  - Tacto: un toque fija el valor; arrastrar horizontalmente lo ajusta. Un gesto vertical sigue siendo scroll
 *    (por eso en tacto el valor se fija al levantar el dedo y no al tocar).
 *  - Teclado / lector de pantalla: es un `slider`; flechas ±1 punto (media estrella), Inicio y Fin los extremos.
 *
 * Eventos: `cambio` con `detail.puntaje` (1 a 10).
 */
export default class EncuestaEstrellas extends LightningElement {
    /** Puntaje actual (0 = sin calificar). */
    @api puntaje = 0;
    /** Pregunta, para lectores de pantalla. */
    @api etiqueta = '';
    /** Textos bajo el primer y el último extremo de la fila (opcionales). */
    @api extremoMin = '';
    @api extremoMax = '';
    @api error = '';

    forma = FORMA_ESTRELLA;
    /** Vista previa al pasar el mouse (0 = ninguna). */
    vista = 0;
    arrastrando = false;
    inicioX = 0;

    @api
    enfocar() {
        this.template.querySelector('.fila').focus();
    }

    // ---- Datos para la plantilla -------------------------------------------------

    get estrellas() {
        const puntaje = this.vista || this.puntaje;
        return Array.from({ length: NUM_ESTRELLAS }, (_, i) => ({
            posicion: i + 1,
            estilo: `width: ${llenadoDeEstrella(puntaje, i + 1) * 100}%`
        }));
    }
    get lectura() {
        return textoEstrellas(this.vista || this.puntaje);
    }
    get hayLectura() {
        return Boolean(this.vista || this.puntaje);
    }
    get valorAria() {
        return this.puntaje || null;
    }
    get textoAria() {
        return this.puntaje ? `${textoEstrellas(this.puntaje)} estrellas` : 'Sin calificar';
    }
    get tieneError() {
        return Boolean(this.error);
    }
    get claseCampo() {
        return this.tieneError ? 'campo campo-error' : 'campo';
    }
    get hayExtremos() {
        return Boolean(this.extremoMin || this.extremoMax);
    }

    // ---- Puntero (mouse, tacto, lápiz) -------------------------------------------

    puntajeEn(event) {
        const caja = this.template.querySelector('.fila').getBoundingClientRect();
        return puntajeDesdeFraccion((event.clientX - caja.left) / caja.width);
    }

    manejarPuntero(event) {
        if (event.type === 'pointerdown') {
            this.inicioX = event.clientX;
            this.arrastrando = false;
            if (event.pointerType !== 'touch') {
                this.arrastrando = true;
                this.template.querySelector('.fila').setPointerCapture(event.pointerId);
                this.fijar(this.puntajeEn(event));
            }
        } else if (event.type === 'pointermove') {
            if (event.pointerType === 'touch') {
                if (Math.abs(event.clientX - this.inicioX) > UMBRAL_ARRASTRE_PX) {
                    this.arrastrando = true;
                }
                if (this.arrastrando) {
                    this.fijar(this.puntajeEn(event));
                }
            } else if (this.arrastrando) {
                this.fijar(this.puntajeEn(event));
            } else {
                this.vista = this.puntajeEn(event);
            }
        } else if (event.type === 'pointerup') {
            // Tap en pantalla táctil: aquí recién se fija el valor.
            if (event.pointerType === 'touch' && !this.arrastrando) {
                this.fijar(this.puntajeEn(event));
            }
            this.arrastrando = false;
        } else {
            // pointercancel / pointerleave
            this.arrastrando = false;
            this.vista = 0;
        }
    }

    // ---- Teclado -----------------------------------------------------------------

    manejarTecla(event) {
        const pasos = { ArrowRight: 1, ArrowUp: 1, ArrowLeft: -1, ArrowDown: -1 };
        let nuevo = null;
        if (event.key in pasos) {
            nuevo = (this.puntaje || 0) + pasos[event.key];
        } else if (event.key === 'Home') {
            nuevo = PUNTAJE_MIN;
        } else if (event.key === 'End') {
            nuevo = PUNTAJE_MAX;
        }
        if (nuevo !== null) {
            event.preventDefault();
            this.fijar(Math.min(PUNTAJE_MAX, Math.max(PUNTAJE_MIN, nuevo)));
        }
    }

    fijar(puntaje) {
        if (puntaje === this.puntaje) {
            return;
        }
        this.dispatchEvent(new CustomEvent('cambio', { detail: { puntaje } }));
    }
}
