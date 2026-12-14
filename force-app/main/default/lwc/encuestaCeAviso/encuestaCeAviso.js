import { LightningElement, api } from 'lwc';

/**
 * Pantalla para el cliente cuando el enlace no se puede contestar (ya contestada, vencida, reemplazada, no encontrada o con error),
 * con el mismo diseño de tarjeta de la encuesta. Lo usa `encuestaCeFormulario`.
 */
export default class EncuestaCeAviso extends LightningElement {
    @api logo;
    /** Texto pequeño sobre el título (p. ej. "Encuesta ya contestada"). */
    @api eyebrow;
    @api titulo;
    @api detalle;
    /** true = con la palomita de las pantallas buenas; false = con un aviso. */
    @api confirmacion = false;

    get mostrarPalomita() {
        return this.confirmacion === true || this.confirmacion === 'true';
    }
}
