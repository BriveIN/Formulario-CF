import { api } from 'lwc';
import LightningModal from 'lightning/modal';
import obtenerRespuestas from '@salesforce/apex/EncuestaRegistroController.obtenerRespuestas';
import { armarRespuestas, colorCalificacion } from 'c/encuestaRespuestasUtil';

function mensajeDeError(error) {
    return error?.body?.message || error?.message || 'Error desconocido';
}

/**
 * Ventana emergente "Ver respuestas": las respuestas de una persona a la encuesta de este registro.
 * Se abre con EncuestaRespuestasModal.open({ registroId, encuestaId, persona, lineaContexto, chips, calificacion }).
 */
export default class EncuestaRespuestasModal extends LightningModal {
    @api registroId;
    @api encuestaId;
    @api persona;
    @api lineaContexto;
    @api chips = [];
    @api calificacion; // número o null

    cargando = true;
    error;
    respuestas = { items: [], temas: [], secciones: [], mejoras: [] };

    connectedCallback() {
        this.cargar();
    }

    async cargar() {
        this.cargando = true;
        this.error = undefined;
        try {
            const filas = await obtenerRespuestas({ registroId: this.registroId, encuestaId: this.encuestaId });
            this.respuestas = armarRespuestas(filas);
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

    /** Secciones con sus preguntas (encuestas por dimensiones). */
    get secciones() {
        return this.respuestas.secciones.map((s) => ({
            ...s,
            hayPromedio: Boolean(s.promedio),
            estiloPromedio: `background:${colorCalificacion(s.calificacion)}`,
            hayComentario: Boolean(s.comentario)
        }));
    }

    get haySecciones() {
        return this.respuestas.secciones.length > 0;
    }

    /** Aspectos que el cliente eligió mejorar, por sección. */
    get mejoras() {
        return this.respuestas.mejoras;
    }

    get hayMejoras() {
        return this.respuestas.mejoras.length > 0;
    }

    get hayError() {
        return Boolean(this.error);
    }

    get sinRespuestas() {
        return !this.cargando && !this.error && !this.hayItems && !this.hayTemas && !this.haySecciones && !this.hayMejoras;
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