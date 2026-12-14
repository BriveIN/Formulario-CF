import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import LOGO_BRIVE from '@salesforce/resourceUrl/brive_logo';
import listar from '@salesforce/apex/EncuestaCEPanelController.listar';
import detalle from '@salesforce/apex/EncuestaCEPanelController.detalle';
import {
    ESTATUS,
    etiquetaEstatus,
    claseEstatus,
    caducidadDe,
    textoToque,
    siguienteToqueDe,
    textoSatisfaccion,
    nivelSatisfaccion as nivel,
    resumenDe
} from 'c/encuestaCeUtil';

/** Objeto de cada tipo de registro de origen (el panel lo recibe como "Capacitación" o "Implementación"). */
const OBJETO_DE_REGISTRO = {
    Capacitación: 'Capacitaci_n__c',
    Implementación: 'Delivery_y_Desarrollo__c',
    'Programa de acompañamiento': 'Programa_de_Acompa_amiento__c'
};
const SIN_REGISTRO = 'sin-registro';

/** Pestañas: de dónde vienen las encuestas, y los tipos de encuesta que tiene cada una. */
const PESTANAS = [
    { valor: 'Capacitación', etiqueta: 'Capacitaciones', tipos: ['Express Capacitación'] },
    { valor: 'Implementación', etiqueta: 'Implementaciones y proyectos', tipos: ['Express Implementación', 'Express Proyecto'] },
    { valor: 'Clientes Felices', etiqueta: 'Clientes felices', tipos: ['Mes 3', 'Mes 6'] }
];

/** Nombre del tipo de encuesta para quien lo lee: las express se llaman solo Capacitación, Implementación o Proyecto. */
function etiquetaTipo(tipo) {
    return String(tipo || '').replace(/^Express /, '');
}
/** Las encuestas express usan su propio semáforo (1–10): 9–10 verde, 7–8 amarillo, 1–6 rojo. */
function nivelFila(f) {
    return nivel(f.satisfaccion, f.tipo);
}
function nivelFilaAnterior(f) {
    if (f.satisfaccion === null || f.satisfaccion === undefined) return 'sin-dato';
    if (String(f.tipo || '').startsWith('Express')) {
        return f.satisfaccion >= 9 ? 'bueno' : f.satisfaccion >= 7 ? 'regular' : 'bajo';
    }
    return nivel(f.satisfaccion);
}
const ESPERA_BUSQUEDA_MS = 350;
const LIMITE = 200;

const FORMATO_FECHA = new Intl.DateTimeFormat('es-MX', { day: '2-digit', month: 'short', year: 'numeric' });

/** Fecha corta ("21 oct 2026") o raya si no hay. */
function fechaCorta(valor) {
    return valor ? FORMATO_FECHA.format(new Date(valor)) : '—';
}

function mensajeDe(error) {
    return error?.body?.message || error?.message || 'No pudimos cargar los datos.';
}

/**
 * Panel interno de las encuestas de satisfacción del Centro de Especialidad.
 *
 *  - Listado con filtros (tipo, estatus, texto) de las encuestas más recientes, agrupadas por la capacitación o
 *    implementación de la que salieron (el contacto principal primero, luego los asistentes adicionales). Cada grupo
 *    muestra cuántas están contestadas y su promedio; se puede volver a la lista plana.
 *  - Al elegir una fila se abre el detalle con cada pregunta y su respuesta.
 *
 * Los datos vienen de `EncuestaCEPanelController` (sin token, con los permisos del usuario).
 */
export default class EncuestaCePanel extends NavigationMixin(LightningElement) {
    urlLogo = LOGO_BRIVE;
    filas = [];
    origen = PESTANAS[0].valor;
    filtroTipo = '';
    filtroEstatus = '';
    filtroTexto = '';
    agrupar = true;
    /** Claves de los grupos abiertos; por defecto todos van cerrados. */
    abiertos = new Set();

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
            limite: LIMITE,
            origen: this.origen
        });
    }

    // ---- Datos para la plantilla -------------------------------------------------

    get pestanas() {
        return PESTANAS.map((p) => ({
            ...p,
            activa: p.valor === this.origen,
            clase: p.valor === this.origen ? 'pestana pestana-activa' : 'pestana',
            seleccionada: p.valor === this.origen ? 'true' : 'false'
        }));
    }
    /** Los tipos de encuesta que existen en la pestaña elegida. */
    get opcionesTipo() {
        const tipos = PESTANAS.find((p) => p.valor === this.origen).tipos;
        return tipos.map((valor) => ({ valor, etiqueta: etiquetaTipo(valor), elegida: valor === this.filtroTipo }));
    }
    /** El análisis express va en las pestañas de capacitaciones e implementaciones. */
    get mostrarAnalisis() {
        return this.origen === 'Capacitación' || this.origen === 'Implementación';
    }
    get etiquetaPestana() {
        return PESTANAS.find((p) => p.valor === this.origen).etiqueta.toLowerCase();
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
            textoCaducidad: caducidadDe(f.estatus, f.fechaExpiracion).texto,
            claseCaducidad: caducidadDe(f.estatus, f.fechaExpiracion).pronto ? 'caducidad caducidad-pronto' : 'caducidad',
            textoToque: textoToque(f),
            textoSiguiente: siguienteToqueDe(f).texto,
            claseSiguiente: siguienteToqueDe(f).listo ? 'siguiente siguiente-listo' : 'siguiente',
            rol: f.registroTipo === 'Capacitación' || f.registroTipo === 'Implementación' ? (f.adicional ? 'Adicional' : 'Principal') : '',
            claseRol: f.adicional ? 'rol rol-adicional' : 'rol rol-principal',
            claseEstatus: claseEstatus(f.estatus),
            estatusEtiqueta: etiquetaEstatus(f.estatus),
            tipoEtiqueta: etiquetaTipo(f.tipo),
            aspectosTexto: f.aspectos ? f.aspectos.split(';').join(', ') : '—',
            envio: fechaCorta(f.fechaEnvio),
            respuesta: fechaCorta(f.fechaRespuesta),
            satisfaccionTexto: textoSatisfaccion(f.satisfaccion),
            claseSatisfaccion: `satisfaccion nivel-${nivelFila(f)}`,
            claseFila: this.seleccionada && this.seleccionada.id === f.id ? 'fila fila-activa' : 'fila',
            etiquetaAbrir: `Ver respuestas de ${f.folio}`
        }));
    }

    /**
     * Las filas listas para la tabla, en grupos. Con la agrupación apagada es un solo grupo sin encabezado.
     * Los grupos salen en el orden en que aparece su primera fila (la más reciente) y dentro de cada uno va primero el
     * contacto principal. El promedio es el de las encuestas contestadas que se ven con los filtros actuales.
     */
    get grupos() {
        const filas = this.filasTabla;
        if (!this.agrupar) {
            return [{ clave: 'todas', mostrarEncabezado: false, abierto: true, filas }];
        }
        const porClave = new Map();
        filas.forEach((f) => {
            const clave = f.registroId || SIN_REGISTRO;
            if (!porClave.has(clave)) {
                porClave.set(clave, []);
            }
            porClave.get(clave).push(f);
        });
        return [...porClave.entries()].map(([clave, items]) => {
            const ordenadas = [...items].sort((a, b) => Number(a.adicional) - Number(b.adicional));
            const cifras = resumenDe(items, items.length && items.every((i) => String(i.tipo || '').startsWith('Express')) ? 'Express' : '');
            const abierto = this.abiertos.has(clave);
            const tipos = [...new Set(items.map((f) => etiquetaTipo(f.tipo)))].join(', ');
            const sinRegistro = clave === SIN_REGISTRO;
            const objeto = OBJETO_DE_REGISTRO[items[0].registroTipo];
            const titulo = sinRegistro ? 'Sin registro asociado' : items[0].registroNombre;
            return {
                clave,
                mostrarEncabezado: true,
                abierto,
                titulo,
                registroId: sinRegistro ? null : items[0].registroId,
                objeto,
                // Se usa también como href real para poder abrirlo en otra pestaña (clic derecho o Ctrl/Cmd + clic).
                urlRegistro: !sinRegistro && objeto ? `/lightning/r/${objeto}/${items[0].registroId}/view` : null,
                etiquetaAbrir: `Abrir el registro ${titulo}`,
                subtitulo: sinRegistro ? tipos : `${items[0].registroTipo} · ${tipos}`,
                resumen: `${cifras.contestadas} de ${cifras.total} contestadas`,
                promedioTexto: `Promedio ${cifras.promedioTexto}`,
                clasePromedio: `satisfaccion nivel-${cifras.nivel}`,
                icono: abierto ? '▾' : '▸',
                etiquetaAlternar: `${abierto ? 'Contraer' : 'Expandir'} ${titulo}`,
                filas: ordenadas
            };
        });
    }
    get hayGrupos() {
        return this.agrupar && this.hayFilas;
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
        return [etiquetaTipo(s.tipo), s.empresa].filter(Boolean).join(' · ');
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
                claseBarra: esEscala ? `barra-relleno nivel-${nivel((numero / r.escalaMax) * 10, this.seleccionada ? this.seleccionada.tipo : undefined)}` : ''
            };
        });
    }

    // ---- Eventos -----------------------------------------------------------------

    manejarPestana(event) {
        const origen = event.currentTarget.dataset.origen;
        if (origen === this.origen) {
            return;
        }
        this.origen = origen;
        // El tipo elegido puede no existir en la otra pestaña (p. ej. Proyecto en Capacitaciones).
        if (this.filtroTipo && !PESTANAS.find((p) => p.valor === origen).tipos.includes(this.filtroTipo)) {
            this.filtroTipo = '';
        }
        this.cerrarDetalle();
        this.actualizar();
    }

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

    manejarAgrupar(event) {
        this.agrupar = event.target.checked;
    }

    /** Abre el registro de origen dentro de Salesforce; con Ctrl/Cmd/Shift se deja el comportamiento normal del enlace. */
    abrirRegistro(event) {
        if (event.ctrlKey || event.metaKey || event.shiftKey || event.button === 1) {
            return;
        }
        event.preventDefault();
        event.stopPropagation();
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: {
                recordId: event.currentTarget.dataset.id,
                objectApiName: event.currentTarget.dataset.objeto,
                actionName: 'view'
            }
        });
    }

    alternarGrupo(event) {
        const clave = event.currentTarget.dataset.clave;
        const abiertos = new Set(this.abiertos);
        if (!abiertos.delete(clave)) {
            abiertos.add(clave);
        }
        this.abiertos = abiertos;
    }

    expandirTodo() {
        this.abiertos = new Set(this.grupos.map((g) => g.clave));
    }

    contraerTodo() {
        this.abiertos = new Set();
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