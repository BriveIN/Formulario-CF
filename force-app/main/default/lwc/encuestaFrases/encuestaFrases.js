import { LightningElement, api } from 'lwc';
import { alternar, frasesVisibles } from 'c/encuestaPasosUtil';

/**
 * Frases para elegir tocando (selección múltiple, casillas). Sirve para dos cosas:
 *  - Frases que describen la experiencia según la calificación (aparecen poco a poco: ver `frasesVisibles`).
 *  - Listas cortas de opciones (p. ej. "¿Qué te gustaría lograr el próximo año?"), con `inicial` sin definir.
 *
 * Eventos: `cambio` con `detail.elegidas` (arreglo de textos, en el orden en que se eligieron).
 */
export default class EncuestaFrases extends LightningElement {
    /** Texto que encabeza el grupo (si la pregunta ya está en pantalla como título, se deja vacío). */
    @api titulo = '';
    /** Nombre del grupo para lectores de pantalla cuando no hay `titulo` visible. */
    @api etiquetaAria = '';
    /** Todas las frases posibles, en el orden en que deben aparecer. */
    @api frases = [];
    /** Frases elegidas. */
    @api elegidas = [];
    /** Cuántas frases se ven al inicio (sin definir = todas). */
    @api inicial;
    /** Cuántas frases nuevas aparecen por cada una que se elige. */
    @api paso = 0;
    /** Opción que se elige sola: al marcarla se desmarcan las demás (y viceversa). */
    @api excluyente;
    /** Texto de ayuda bajo el título. */
    @api ayuda = '';
    /** 1 = una columna; 2 = dos columnas en pantallas anchas (para listas de opciones cortas). */
    @api columnas = 1;
    /** Tope de frases que se pueden elegir (sin definir = sin tope). Al llegar, las demás se bloquean hasta quitar una. */
    @api maximo;

    /** Aviso para lectores de pantalla cuando aparecen frases nuevas. */
    avisoNuevas = '';

    get visibles() {
        return frasesVisibles(this.frases, this.elegidas, this.inicial ?? this.frases.length, this.paso);
    }
    get chips() {
        return this.visibles.map((texto) => {
            const marcada = this.elegidas.includes(texto);
            const bloqueada = !marcada && this.llegoAlMaximo;
            return {
                texto,
                marcada,
                bloqueada,
                clase: marcada ? 'chip chip-marcada' : bloqueada ? 'chip chip-bloqueada' : 'chip'
            };
        });
    }
    get llegoAlMaximo() {
        return Boolean(this.maximo) && this.elegidas.length >= Number(this.maximo);
    }
    get claseLista() {
        return Number(this.columnas) === 2 ? 'lista lista-dos' : 'lista';
    }
    get hayFrases() {
        return this.frases.length > 0;
    }
    get hayTitulo() {
        return Boolean(this.titulo);
    }
    get hayAyuda() {
        return Boolean(this.ayuda);
    }

    manejarCambio(event) {
        const texto = event.target.value;
        if (!this.elegidas.includes(texto) && this.llegoAlMaximo) {
            event.target.checked = false;
            return;
        }
        const antes = this.visibles.length;
        const elegidas = alternar(this.elegidas, texto, this.excluyente);

        // El cálculo de "después" usa las elegidas nuevas, aún no recibidas del padre.
        const despues = frasesVisibles(this.frases, elegidas, this.inicial ?? this.frases.length, this.paso).length;
        this.avisoNuevas = despues > antes ? `Se agregaron ${despues - antes} frases más para elegir.` : '';

        this.dispatchEvent(new CustomEvent('cambio', { detail: { elegidas } }));
    }
}
