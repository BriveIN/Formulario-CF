import { LightningElement, api } from 'lwc';
import listarPorCuenta from '@salesforce/apex/EncuestaCEPanelController.listarPorCuenta';
import listarPorOportunidad from '@salesforce/apex/EncuestaCEPanelController.listarPorOportunidad';
import detalle from '@salesforce/apex/EncuestaCEPanelController.detalle';
import { etiquetaEstatus, claseEstatus, textoSatisfaccion, nivelSatisfaccion as nivel, resumenDe, resumenPorTipo } from 'c/encuestaCeUtil';

const FORMATO_FECHA = new Intl.DateTimeFormat('es-MX', { day: '2-digit', month: 'short', year: 'numeric' });

/** Fecha corta ("21 oct 2026") o raya si no hay. */
function fechaCorta(valor) {
    return valor ? FORMATO_FECHA.format(new Date(valor)) : '—';
}

/** Nombre del tipo de encuesta para quien lo lee: las express se llaman solo Capacitación, Implementación o Proyecto. */
function etiquetaTipo(tipo) {
    return String(tipo || '').replace(/^Express /, '');
}

/** Cuántas encuestas enseña la lista antes de pedir que se despliegue el resto. */
const RECIENTES = 3;

function mensajeDe(error) {
    return error?.body?.message || error?.message || 'No pudimos cargar los datos.';
}

/**
 * Bloque de la barra lateral de la cuenta comercial con sus encuestas de satisfacción.
 *
 *  - El resumen (cuatro cifras) siempre se ve; la lista de encuestas de la cuenta nace contraída
 *    (las reemplazadas no cuentan).
 *  - Al elegir una se abre el mismo detalle de preguntas y respuestas del panel interno.
 *
 * Los datos vienen de `EncuestaCEPanelController` (sin token, con los permisos del usuario).
 */
export default class EncuestaCeCuenta extends LightningElement {
    @api recordId;
    /** En la página de una oportunidad el bloque muestra las encuestas de sus capacitaciones e implementaciones. */
    @api objectApiName;

    abierto = false;
    mostrarTodas = false;
    filtroTipo = '';
    cargado = false;
    cargando = false;
    error = '';
    filas = [];

    seleccionada = null;
    respuestas = [];
    cargandoDetalle = false;
    errorDetalle = '';
    enfocarCerrar = false;

    connectedCallback() {
        this.actualizar();
    }

    renderedCallback() {
        if (this.enfocarCerrar) {
            this.enfocarCerrar = false;
            this.template.querySelector('.detalle .boton')?.focus();
        }
    }

    // ---- Carga -------------------------------------------------------------------

    async actualizar() {
        this.cargando = true;
        this.error = '';
        try {
            this.filas =
                this.objectApiName === 'Opportunity'
                    ? await listarPorOportunidad({ oportunidadId: this.recordId })
                    : await listarPorCuenta({ cuentaId: this.recordId });
            this.cargado = true;
        } catch (error) {
            this.error = mensajeDe(error);
        } finally {
            this.cargando = false;
        }
    }

    // ---- Datos para la plantilla -------------------------------------------------

    get textoAlternar() {
        const de = this.filtroTipo ? ` de ${this.filtroTipo}` : '';
        return this.abierto ? `Ocultar encuestas${de}` : `Ver encuestas${de} (${this.filasVisibles.length})`;
    }
    get hayFiltroTipo() {
        return Boolean(this.filtroTipo);
    }
    get claseIcono() {
        return this.abierto ? 'flecha flecha-abierta' : 'flecha';
    }
    get hayError() {
        return Boolean(this.error);
    }
    get hayFilas() {
        return this.filas.length > 0;
    }
    get sinFilas() {
        return this.cargado && !this.error && this.filas.length === 0;
    }

    /** Las cifras salen de `resumenDe` (encuestaCeUtil): la misma regla que usan los grupos del panel de detalles. */
    get cifras() {
        return resumenDe(this.filas);
    }
    get totalEncuestas() {
        return this.cifras.total;
    }
    get totalContestadas() {
        return this.cifras.contestadas;
    }
    get totalSinContestar() {
        return this.cifras.sinContestar;
    }
    get satisfaccionPromedio() {
        return this.cifras.promedioTexto;
    }
    /** Cuántas encuestas tiene la cuenta de cada tipo y su satisfacción (misma regla que las cifras de arriba). */
    get porTipo() {
        return resumenPorTipo(this.filas).map((t) => ({
            ...t,
            detalle: `${t.contestadas} de ${t.total} contestadas`,
            claseSatisfaccion: `satisfaccion nivel-${t.nivel}`,
            elegido: t.tipo === this.filtroTipo,
            claseTipo: t.tipo === this.filtroTipo ? 'tipo tipo-activo' : 'tipo',
            etiqueta: etiquetaTipo(t.tipo),
            etiquetaVer: `Ver las encuestas de ${etiquetaTipo(t.tipo)}`
        }));
    }

    /** Las encuestas que muestra la lista: todas, o solo las del tipo elegido en el resumen. */
    get filasVisibles() {
        return this.filtroTipo ? this.filas.filter((f) => (f.tipo || 'Sin tipo') === this.filtroTipo) : this.filas;
    }

    /** La lista enseña las más recientes (el controlador ya las trae de la más nueva a la más vieja); el resto se despliega. */
    get filasMostradas() {
        return this.mostrarTodas ? this.filasVisibles : this.filasVisibles.slice(0, RECIENTES);
    }
    get hayMasQueMostrar() {
        return this.filasVisibles.length > RECIENTES;
    }
    get mostrarBotonMas() {
        return this.abierto && this.hayMasQueMostrar;
    }
    get textoVerMas() {
        return this.mostrarTodas ? 'Ver solo las más recientes' : `Ver las ${this.filasVisibles.length - RECIENTES} restantes`;
    }

    get filasLista() {
        return this.filasMostradas.map((f) => ({
            ...f,
            claseEstatus: claseEstatus(f.estatus),
            estatusEtiqueta: etiquetaEstatus(f.estatus),
            fecha: f.fechaRespuesta ? `Contestada ${fechaCorta(f.fechaRespuesta)}` : `Enviada ${fechaCorta(f.fechaEnvio)}`,
            satisfaccionTexto: textoSatisfaccion(f.satisfaccion),
            etiquetaTipo: etiquetaTipo(f.tipo),
            claseSatisfaccion: `satisfaccion nivel-${nivel(f.satisfaccion, f.tipo)}`,
            claseFila: this.seleccionada && this.seleccionada.id === f.id ? 'item item-activo' : 'item',
            etiquetaAbrir: `Ver respuestas de ${f.folio}`
        }));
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
        return [etiquetaTipo(s.tipo), s.nombre].filter(Boolean).join(' · ');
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

    manejarAlternar() {
        this.abierto = !this.abierto;
    }

    /** Elegir un tipo abre la lista solo con las encuestas de ese tipo; volver a tocarlo quita el filtro. */
    manejarTipo(event) {
        const tipo = event.currentTarget.dataset.tipo;
        this.filtroTipo = this.filtroTipo === tipo ? '' : tipo;
        this.abierto = Boolean(this.filtroTipo);
        this.mostrarTodas = false;
    }

    manejarVerMas() {
        this.mostrarTodas = !this.mostrarTodas;
    }

    manejarActualizar() {
        this.actualizar();
    }

    manejarAbrir(event) {
        const fila = this.filas.find((f) => f.id === event.currentTarget.dataset.id);
        if (fila) {
            this.abrirDetalle(fila);
        }
    }

    cerrarDetalle() {
        const id = this.seleccionada?.id;
        this.seleccionada = null;
        this.respuestas = [];
        this.errorDetalle = '';
        if (id) {
            // devuelve el foco a la encuesta que se había abierto
            Promise.resolve().then(() => {
                this.template.querySelector(`.item[data-id="${id}"]`)?.focus();
            });
        }
    }

    manejarTeclaDetalle(event) {
        if (event.key === 'Escape' && this.seleccionada) {
            this.cerrarDetalle();
        }
    }

    /** Las encuestas express se muestran como las contestó el cliente (componente propio, que lee en vivo). */
    get esExpressDetalle() {
        return this.seleccionada !== null && String(this.seleccionada.tipo || '').startsWith('Express');
    }
    get noEsExpressDetalle() {
        return !this.esExpressDetalle;
    }

    async abrirDetalle(fila) {
        this.seleccionada = fila;
        this.respuestas = [];
        this.errorDetalle = '';
        if (this.esExpressDetalle) {
            this.cargandoDetalle = false;
            this.enfocarCerrar = true;
            return;
        }
        this.cargandoDetalle = true;
        this.enfocarCerrar = true;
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