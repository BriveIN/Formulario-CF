import { LightningElement, api, wire } from 'lwc';
import CuentaRespuestasModal from 'c/cuentaRespuestasModal';
import { lineaContexto, lineaFechas, textoToque } from 'c/encuestaRespuestasUtil';
import getResumen from '@salesforce/apex/EncuestaCuentaController.getResumen';

/** Mismos cortes que `Nivel_Satisfaccion__c`: Baja menos de 6, Media 6 a 7.9, Alta 8 o más. */
function nivelDe(puntaje) {
    if (puntaje >= 8) return { texto: 'Alta', clase: 'nivel nivel-alta' };
    if (puntaje >= 6) return { texto: 'Media', clase: 'nivel nivel-media' };
    return { texto: 'Baja', clase: 'nivel nivel-baja' };
}

/** Cuántas encuestas se ven antes de pulsar "Ver todas". */
const VISIBLES = 5;

const formato = (n) => Number(n).toFixed(1);
const plural = (n, uno, varios) => `${n} ${n === 1 ? uno : varios}`;

/**
 * Tarjeta para la página de la Cuenta: promedio (1 a 10) de las encuestas contestadas de esa cuenta,
 * más el promedio de cada área (Clientes Felices / Centro de Especialidad), que miden cosas distintas.
 */
export default class CuentaPromedioEncuestas extends LightningElement {
    @api recordId;

    resumen;
    error;
    cargado = false;
    expandido = false;

    @wire(getResumen, { cuentaId: '$recordId' })
    traer({ data, error }) {
        if (data) {
            this.resumen = data;
            this.error = undefined;
            this.cargado = true;
        } else if (error) {
            this.resumen = undefined;
            this.error = error?.body?.message || 'No se pudo cargar el promedio.';
            this.cargado = true;
        }
    }

    get cargando() {
        return !this.cargado;
    }
    get hayError() {
        return Boolean(this.error);
    }
    get hayDatos() {
        return Boolean(this.resumen && this.resumen.total > 0);
    }
    get sinDatos() {
        return this.cargado && !this.hayError && !this.hayDatos;
    }
    get promedio() {
        return formato(this.resumen.promedio);
    }
    get estrellas() {
        return formato(this.resumen.promedio / 2).replace('.', ',');
    }
    get nivel() {
        return nivelDe(this.resumen.promedio);
    }
    get claseNivel() {
        return this.nivel.clase;
    }
    get textoNivel() {
        return this.nivel.texto;
    }
    get textoTotal() {
        return `Según ${plural(this.resumen.total, 'encuesta contestada', 'encuestas contestadas')}`;
    }
    get areas() {
        return [...this.resumen.porArea]
            .sort((a, b) => b.total - a.total)
            .map((g) => ({
                clave: g.area || 'Sin área',
                nombre: g.area || 'Sin área',
                promedio: formato(g.promedio),
                detalle: plural(g.total, 'encuesta', 'encuestas'),
                clase: nivelDe(g.promedio).clase
            }));
    }
    get variasAreas() {
        return this.resumen.porArea.length > 1;
    }

    get recientes() {
        const lista = this.expandido ? this.resumen.recientes : this.resumen.recientes.slice(0, VISIBLES);
        return lista.map((e) => ({
            id: e.id,
            texto: `${e.definicion || e.folio}${e.nombre ? ` · ${e.nombre}` : ''}`,
            puntaje: formato(e.puntaje),
            fecha: e.fecha ? new Date(`${e.fecha}T12:00:00`).toLocaleDateString('es-MX', { day: 'numeric', month: 'short' }) : ''
        }));
    }
    get hayMas() {
        return this.resumen.recientes.length > VISIBLES;
    }
    get textoVerTodas() {
        return this.expandido ? 'Ver menos' : `Ver todas (${this.resumen.total})`;
    }
    /** Solo si hay más contestadas de las que trae la lista (tope del servidor). */
    get hayRecorte() {
        return this.expandido && this.resumen.total > this.resumen.recientes.length;
    }
    get textoRecorte() {
        return `Se muestran las ${this.resumen.recientes.length} más recientes.`;
    }

    /** Abre la ventana con las respuestas de esa encuesta. */
    async abrirEncuesta(event) {
        event.preventDefault();
        const e = this.resumen.recientes.find((x) => x.id === event.currentTarget.dataset.id);
        if (!e) return;
        const persona = e.nombre || e.correo;
        await CuentaRespuestasModal.open({
            size: 'medium',
            description: `Respuestas de ${persona}`,
            encuestaId: e.id,
            persona,
            lineaContexto: [lineaContexto(e), lineaFechas(e)].filter(Boolean).join(' · '),
            chips: [e.definicion, e.adicional ? 'Asistente adicional' : '', textoToque(e)].filter(Boolean),
            calificacion: e.puntaje
        });
    }

    alternarLista(event) {
        event.preventDefault();
        this.expandido = !this.expandido;
    }
}