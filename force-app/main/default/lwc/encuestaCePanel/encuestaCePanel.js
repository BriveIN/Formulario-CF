import { LightningElement } from 'lwc';
import LOGO_BRIVE from '@salesforce/resourceUrl/brive_logo';
import listar from '@salesforce/apex/EncuestaCEPanelController.listar';
import detalle from '@salesforce/apex/EncuestaCEPanelController.detalle';
import { ESTATUS, etiquetaEstatus, claseEstatus } from 'c/encuestaCeUtil';

const TIPOS = ['Capacitación Entorno+', 'Evaluatest IA', 'Proyecto'];
const ESPERA_BUSQUEDA_MS = 350;
const LIMITE = 200;

const FORMATO_FECHA = new Intl.DateTimeFormat('es-MX', { day: '2-digit', month: 'short', year: 'numeric' });

/** Fecha corta ("21 oct 2026") o raya si no hay. */
function fechaCorta(valor) {
    return valor ? FORMATO_FECHA.format(new Date(valor)) : '—';
}

/** Satisfacción con un decimal ("9.0") o raya si no hay (el 0 sí es un valor). */
function textoSatisfaccion(valor) {
    return valor === null || valor === undefined ? '—' : Number(valor).toFixed(1);
}

/**
 * Nivel para colorear: bueno desde 8, regular desde 6, bajo debajo de 6; sin dato no lleva color.
 * Siempre va acompañado del número, nunca solo color.
 */
function nivel(valor) {
    if (valor === null || valor === undefined) {
        return 'sin-dato';
    }
    if (valor >= 8) {
        return 'bueno';
    }
    return valor >= 6 ? 'regular' : 'bajo';
}

function mensajeDe(error) {
    return error?.body?.message || error?.message || 'No pudimos cargar los datos.';
}

/**
 * Panel interno de las encuestas de satisfacción del Centro de Especialidad.
 *
 *  - Listado con filtros (tipo, estatus, texto) de las encuestas más recientes.
 *  - Al elegir una fila se abre el detalle con cada pregunta y su respuesta.
 *
 * Los datos vienen de `EncuestaCEPanelController` (sin token, con los permisos del usuario).
 */
export default class EncuestaCePanel extends LightningElement {
    urlLogo = LOGO_BRIVE;
    filas = [];
    filtroTipo = '';
    filtroEstatus = '';
    filtroTexto = '';

    cargando = true;
    error = '';

    seleccionada = null;
    respuestas = [];
    cargandoDetalle = false;
    errorDetalle = '';

    temporizador;
    /** Evita que una respuesta lenta de un filtro viejo pise la de uno más nuevo. */
    consulta = 0;

    connectedCallback() {
        this.actualizar();
    }

    disconnectedCallback() {
        clearTimeout(this.temporizador);
    }

    // ---- Carga -------------------------------------------------------------------

    async actualizar() {
        this.cargando = true;
        this.error = '';
        const consulta = ++this.consulta;
        try {
            const filas = await this.pedirFilas();
            if (consulta === this.consulta) {
                this.filas = filas;
            }
        } catch (error) {
            if (consulta === this.consulta) {
                this.error = mensajeDe(error);
            }
        } finally {
            if (consulta === this.consulta) {
                this.cargando = false;
            }
        }
    }

    pedirFilas() {
        return listar({
            tipo: this.filtroTipo,
            estatus: this.filtroEstatus,
            texto: this.filtroTexto,
            limite: LIMITE
        });
    }

    // ---- Datos para la plantilla -------------------------------------------------

    get opcionesTipo() {
        return TIPOS.map((valor) => ({ valor, elegida: valor === this.filtroTipo }));
    }
    get opcionesEstatus() {
        return ESTATUS.map((e) => ({ valor: e.valor, etiqueta: e.etiqueta, elegida: e.valor === this.filtroEstatus }));
    }
    get filtroTipoVacio() {
        return !this.filtroTipo;
    }
    get filtroEstatusVacio() {
        return !this.filtroEstatus;
    }

    get filasTabla() {
        return this.filas.map((f) => ({
            ...f,
            claseEstatus: claseEstatus(f.estatus),
            estatusEtiqueta: etiquetaEstatus(f.estatus),
            envio: fechaCorta(f.fechaEnvio),
            respuesta: fechaCorta(f.fechaRespuesta),
            satisfaccionTexto: textoSatisfaccion(f.satisfaccion),
            claseSatisfaccion: `satisfaccion nivel-${nivel(f.satisfaccion)}`,
            claseFila: this.seleccionada && this.seleccionada.id === f.id ? 'fila fila-activa' : 'fila',
            etiquetaAbrir: `Ver respuestas de ${f.folio}`
        }));
    }

    get sinFilas() {
        return !this.cargando && !this.error && this.filas.length === 0;
    }
    get hayFilas() {
        return this.filas.length > 0;
    }
    get hayError() {
        return Boolean(this.error);
    }
    get hayFiltros() {
        return Boolean(this.filtroTipo || this.filtroEstatus || this.filtroTexto);
    }
    get textoConteo() {
        const n = this.filas.length;
        const base = n === 1 ? '1 encuesta' : `${n} encuestas`;
        return n >= LIMITE ? `${base} (las ${LIMITE} más recientes)` : base;
    }
    get hayDetalle() {
        return this.seleccionada !== null;
    }
    get hayErrorDetalle() {
        return Boolean(this.errorDetalle);
    }
    get tituloDetalle() {
        return this.seleccionada ? this.seleccionada.folio : '';
    }
    get subtituloDetalle() {
        if (!this.seleccionada) {
            return '';
        }
        const s = this.seleccionada;
        return [s.tipo, s.empresa].filter(Boolean).join(' · ');
    }
    get claseEstatusDetalle() {
        return this.seleccionada ? claseEstatus(this.seleccionada.estatus) : 'estatus';
    }
    get estatusDetalle() {
        return this.seleccionada ? etiquetaEstatus(this.seleccionada.estatus) : '';
    }
    /** Cada respuesta lista para pintar: las escalas llevan barra, lo vacío se marca como sin respuesta. */
    get respuestasDetalle() {
        return this.respuestas.map((r, i) => {
            const vacia = r.valor === null || r.valor === undefined || r.valor === '';
            const esEscala = r.tipoRespuesta === 'Escala' && !vacia;
            const numero = esEscala ? Number(r.valor) : null;
            return {
                clave: `${i}`,
                texto: r.texto,
                vacia,
                esEscala,
                valor: r.valor,
                textoEscala: esEscala ? `${r.valor} / ${r.escalaMax}` : '',
                anchoBarra: esEscala ? `width: ${Math.min(100, Math.max(0, (numero / r.escalaMax) * 100))}%` : '',
                claseBarra: esEscala ? `barra-relleno nivel-${nivel((numero / r.escalaMax) * 10)}` : ''
            };
        });
    }

    // ---- Eventos -----------------------------------------------------------------

    manejarTipo(event) {
        this.filtroTipo = event.target.value;
        this.actualizar();
    }

    manejarEstatus(event) {
        this.filtroEstatus = event.target.value;
        this.actualizar();
    }

    manejarTexto(event) {
        this.filtroTexto = event.target.value;
        clearTimeout(this.temporizador);
        this.temporizador = setTimeout(() => this.actualizar(), ESPERA_BUSQUEDA_MS);
    }

    limpiarFiltros() {
        this.filtroTipo = '';
        this.filtroEstatus = '';
        this.filtroTexto = '';
        this.actualizar();
    }

    manejarActualizar() {
        this.actualizar();
        if (this.seleccionada) {
            this.abrirDetalle(this.seleccionada);
        }
    }

    manejarAbrir(event) {
        const id = event.currentTarget.dataset.id;
        const fila = this.filas.find((f) => f.id === id);
        if (fila) {
            this.abrirDetalle(fila);
        }
    }

    cerrarDetalle() {
        this.seleccionada = null;
        this.respuestas = [];
        this.errorDetalle = '';
    }

    manejarTeclaDetalle(event) {
        if (event.key === 'Escape') {
            this.cerrarDetalle();
        }
    }

    async abrirDetalle(fila) {
        this.seleccionada = fila;
        this.respuestas = [];
        this.errorDetalle = '';
        this.cargandoDetalle = true;
        try {
            const respuestas = await detalle({ encuestaId: fila.id });
            if (this.seleccionada && this.seleccionada.id === fila.id) {
                this.respuestas = respuestas;
            }
        } catch (error) {
            if (this.seleccionada && this.seleccionada.id === fila.id) {
                this.errorDetalle = mensajeDe(error);
            }
        } finally {
            this.cargandoDetalle = false;
        }
    }
}
