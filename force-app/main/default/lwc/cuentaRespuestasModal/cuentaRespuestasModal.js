import { api } from 'lwc';
import LightningModal from 'lightning/modal';
import getDetalle from '@salesforce/apex/EncuestaDashboardController.getDetalle';
import { armarRespuestas, colorCalificacion } from 'c/encuestaRespuestasUtil';

function mensajeDeError(error) {
    return error?.body?.message || error?.message || 'Error desconocido';
}

/**
 * Ventana emergente "Ver respuestas" de una encuesta, abierta desde la tarjeta de la Cuenta.
 * Mismo diseño que `c-encuesta-respuestas-modal` (proyecto encuestas_cf), pero carga por encuesta, no por registro de origen.
 * Se abre con CuentaRespuestasModal.open({ encuestaId, persona, lineaContexto, chips, calificacion }).
 */
export default class CuentaRespuestasModal extends LightningModal {
    @api encuestaId;
    @api persona;
    @api lineaContexto;
    @api chips = [];
    @api calificacion; // número o null

    cargando = true;
    error;
    respuestas = { items: [], temas: [] };

    connectedCallback() {
        this.cargar();
    }

    async cargar() {
        this.cargando = true;
        this.error = undefined;
        try {
            const detalle = await getDetalle({ encuestaId: this.encuestaId });
            this.respuestas = armarRespuestas(detalle.respuestas);
        } catch (e) {
            this.error = mensajeDeError(e);
        } finally {
            this.cargando = false;
        }
    }

    get titulo() {
        return `Respuestas de ${this.persona || 'la persona'}`;
    }
    get listaChips() {
        return (this.chips || []).map((texto) => ({ key: texto, texto }));
    }
    get hayCalificacion() {
        return this.calificacion !== null && this.calificacion !== undefined;
    }
    get textoCalificacion() {
        return `${this.calificacion}/10`;
    }
    get estiloCalificacion() {
        return `background:${colorCalificacion(this.calificacion)}`;
    }
    get items() {
        return this.respuestas.items;
    }
    get temas() {
        return this.respuestas.temas;
    }
    get hayItems() {
        return this.items.length > 0;
    }
    get hayTemas() {
        return this.temas.length > 0;
    }
    get hayError() {
        return Boolean(this.error);
    }
    get sinRespuestas() {
        return !this.cargando && !this.error && !this.hayItems && !this.hayTemas;
    }
    get mostrarRespuestas() {
        return !this.cargando && !this.error;
    }

    manejarReintentar() {
        this.cargar();
    }
    manejarCerrar() {
        this.close('cerrada');
    }
}