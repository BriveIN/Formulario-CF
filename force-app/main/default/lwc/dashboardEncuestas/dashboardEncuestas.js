import { LightningElement } from 'lwc';
import LOGO from '@salesforce/resourceUrl/logo_brive';
import PUEDE_ENVIAR from '@salesforce/customPermission/Enviar_Encuestas_Dashboard';
import getRegistros from '@salesforce/apex/EncuestaDashboardController.getRegistros';
import {
    AREA_CLIENTES,
    AREA_ESPECIALIDAD,
    FILTROS_INICIALES,
    filtrarRegistros,
    mesesDelRango,
    ordenarTipos,
    partirPorPeriodo,
    rangoPeriodo
} from 'c/dashboardAnalytics';

const SECCIONES = [
    { id: 'resumen', etiqueta: 'Resumen', icono: 'utility:home', migaja: 'Resumen' },
    { id: 'acompanamiento', etiqueta: 'Acompañamiento', icono: 'utility:trending', migaja: 'Acompañamiento' },
    { id: 'asesores', etiqueta: 'Asesores', icono: 'utility:user', migaja: 'Asesores' },
    { id: 'temas', etiqueta: 'Temas y soluciones', icono: 'utility:topic', migaja: 'Temas y soluciones' },
    { id: 'explorador', etiqueta: 'Explorador', icono: 'utility:search', migaja: 'Explorador de encuestas' }
];

// Secciones que pertenecen a un área: el filtro de área queda fijo en ellas.
const AREA_DE_SECCION = {
    acompanamiento: AREA_CLIENTES,
    asesores: AREA_ESPECIALIDAD,
    temas: AREA_ESPECIALIDAD
};

// Apartado oculto: solo aparece para quien tiene el permiso personalizado Enviar_Encuestas_Dashboard.
const SECCION_ENVIO = { id: 'envio', etiqueta: 'Enviar encuestas', icono: 'utility:send', migaja: 'Enviar encuestas' };

const OPCIONES_AREA = [
    { value: 'all', label: 'Todas las áreas' },
    { value: AREA_CLIENTES, label: AREA_CLIENTES },
    { value: AREA_ESPECIALIDAD, label: AREA_ESPECIALIDAD }
];

const OPCIONES_PERIODO = [
    { value: '3m', label: 'Últimos 3 meses' },
    { value: '6m', label: 'Últimos 6 meses' },
    { value: 'year', label: 'Este año' }
];

function mensajeDeError(error) {
    return error?.body?.message || error?.message || 'Error desconocido';
}

const CLAVE_MENU = 'dashboardEncuestas.menuContraido';

export default class DashboardEncuestas extends LightningElement {
    logo = LOGO;
    menuContraido = false; // preferencia de cada persona, se recuerda en su navegador
    seccionActiva = 'resumen';
    filtros = { ...FILTROS_INICIALES };
    cargando = true;
    error;
    registros = []; // periodo actual + anterior, sin filtrar
    encuestaSeleccionada;
    #solicitud = 0;

    /** Área que realmente se aplica: la de la sección, o la que el usuario eligió. */
    get areaEfectiva() {
        return AREA_DE_SECCION[this.seccionActiva] || this.filtros.area;
    }

    get areaBloqueada() {
        return Boolean(AREA_DE_SECCION[this.seccionActiva]);
    }

    get notaArea() {
        return this.areaBloqueada ? `Esta sección muestra solo ${this.areaEfectiva}.` : 'Se conservan al cambiar de sección';
    }

    get opcionesArea() {
        return this.marcar(OPCIONES_AREA, this.areaEfectiva);
    }

    get opcionesPeriodo() {
        return this.marcar(OPCIONES_PERIODO, this.filtros.periodo);
    }

    marcar(opciones, actual) {
        return opciones.map((o) => ({ ...o, seleccionado: o.value === actual }));
    }

    connectedCallback() {
        try {
            this.menuContraido = window.localStorage.getItem(CLAVE_MENU) === '1';
        } catch {
            // sin almacenamiento (ventana privada o bloqueado): el menú arranca abierto y funciona igual
        }
        this.cargar();
    }

    /* ---------- menú lateral contraíble ---------- */

    get claseShell() {
        return this.menuContraido ? 'shell contraido' : 'shell';
    }

    get etiquetaAlternar() {
        return this.menuContraido ? 'Expandir el menú' : 'Contraer el menú';
    }

    manejarAlternarMenu() {
        this.menuContraido = !this.menuContraido;
        try {
            window.localStorage.setItem(CLAVE_MENU, this.menuContraido ? '1' : '0');
        } catch {
            // no se pudo recordar: solo vale para esta sesión
        }
    }

    async cargar() {
        const numero = ++this.#solicitud;
        this.cargando = true;
        this.error = undefined;
        const rango = rangoPeriodo(this.filtros.periodo);
        try {
            const datos = await getRegistros({ desde: rango.desdeAnterior, hasta: rango.hasta });
            if (numero !== this.#solicitud) return; // llegó una respuesta más nueva
            this.registros = datos;
        } catch (e) {
            if (numero !== this.#solicitud) return;
            this.error = mensajeDeError(e);
            this.registros = [];
        } finally {
            if (numero === this.#solicitud) this.cargando = false;
        }
    }

    /* ---------- datos derivados ---------- */

    get rango() {
        return rangoPeriodo(this.filtros.periodo);
    }

    get filtrados() {
        return filtrarRegistros(this.registros, { ...this.filtros, area: this.areaEfectiva });
    }

    get partidos() {
        return partirPorPeriodo(this.filtrados, this.rango.desde);
    }

    get actuales() {
        return this.partidos.actual;
    }

    get anteriores() {
        return this.partidos.anterior;
    }

    get meses() {
        return mesesDelRango(this.rango.desde);
    }

    get totalVisibles() {
        return this.actuales.length;
    }

    get textoVisibles() {
        return `${this.totalVisibles} ${this.totalVisibles === 1 ? 'registro visible' : 'registros visibles'}`;
    }

    get textoPeriodo() {
        return OPCIONES_PERIODO.find((o) => o.value === this.filtros.periodo)?.label;
    }

    /** Registros del área vigente: de ahí salen las opciones de solución y especialista. */
    get registrosDelArea() {
        return this.areaEfectiva === 'all' ? this.registros : this.registros.filter((r) => r.area === this.areaEfectiva);
    }

    get opcionesTipo() {
        const tipos = ordenarTipos(new Set(this.registrosDelArea.map((r) => r.definicion).filter(Boolean)));
        return this.marcar(
            [{ value: 'all', label: 'Todos los tipos' }, ...tipos.map((t) => ({ value: t, label: t }))],
            this.filtros.tipo
        );
    }

    get opcionesSolucion() {
        return this.marcar(this.opciones(this.registrosDelArea.map((r) => r.solucion), 'Todas las soluciones'), this.filtros.solucion);
    }

    get opcionesEspecialista() {
        return this.marcar(this.opciones(this.registrosDelArea.map((r) => r.especialista), 'Todos'), this.filtros.especialista);
    }

    opciones(valores, etiquetaTodos) {
        const unicos = [...new Set(valores.filter(Boolean))].sort((a, b) => a.localeCompare(b, 'es'));
        return [{ value: 'all', label: etiquetaTodos }, ...unicos.map((v) => ({ value: v, label: v }))];
    }

    /* ---------- navegación ---------- */

    get todasLasSecciones() {
        return PUEDE_ENVIAR ? [...SECCIONES, SECCION_ENVIO] : SECCIONES;
    }

    get puedeEnviar() {
        return Boolean(PUEDE_ENVIAR);
    }

    get secciones() {
        return this.todasLasSecciones.map((s) => {
            const activa = s.id === this.seccionActiva;
            return {
                ...s,
                activa,
                clase: activa ? 'nav-boton nav-activo' : 'nav-boton',
                titulo: this.menuContraido ? s.etiqueta : undefined,
                actual: activa ? 'page' : undefined
            };
        });
    }

    get migaja() {
        return this.todasLasSecciones.find((s) => s.id === this.seccionActiva)?.migaja;
    }

    get esResumen() {
        return this.seccionActiva === 'resumen';
    }

    get esAcompanamiento() {
        return this.seccionActiva === 'acompanamiento';
    }

    get esAsesores() {
        return this.seccionActiva === 'asesores';
    }

    get esTemas() {
        return this.seccionActiva === 'temas';
    }

    get esEnvio() {
        return this.seccionActiva === 'envio' && PUEDE_ENVIAR;
    }

    get noEsEnvio() {
        return !this.esEnvio;
    }

    get esExplorador() {
        return this.seccionActiva === 'explorador';
    }

    get hayError() {
        return Boolean(this.error);
    }

    get sinDatos() {
        return !this.cargando && !this.error && this.totalVisibles === 0;
    }

    get mostrarContenido() {
        return !this.cargando && !this.error;
    }

    manejarNavegacion(evento) {
        this.seccionActiva = evento.currentTarget.dataset.id;
        if (this.seccionActiva !== 'envio') this.descartarFiltrosInvalidos();
    }

    /** Si la solución o el especialista elegidos no existen en el área nueva, vuelven a "todos". */
    descartarFiltrosInvalidos() {
        const validos = (opciones, valor) => opciones.some((o) => o.value === valor);
        const filtros = { ...this.filtros };
        if (!validos(this.opcionesTipo, filtros.tipo)) filtros.tipo = 'all';
        if (!validos(this.opcionesSolucion, filtros.solucion)) filtros.solucion = 'all';
        if (!validos(this.opcionesEspecialista, filtros.especialista)) filtros.especialista = 'all';
        this.filtros = filtros;
    }

    manejarFiltro(evento) {
        const campo = evento.currentTarget.dataset.campo;
        const valor = evento.target.value;
        const periodoCambio = campo === 'periodo' && valor !== this.filtros.periodo;
        this.filtros = { ...this.filtros, [campo]: valor };
        if (periodoCambio) this.cargar();
    }

    manejarReintentar() {
        this.cargar();
    }

    manejarAbrirEncuesta(evento) {
        this.encuestaSeleccionada = evento.detail.id;
        this.seccionActiva = 'explorador';
        this.descartarFiltrosInvalidos();
    }
}