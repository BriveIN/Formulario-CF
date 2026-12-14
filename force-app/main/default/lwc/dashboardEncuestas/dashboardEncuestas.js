import { LightningElement, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import LOGO from '@salesforce/resourceUrl/logo_brive';
const PUEDE_ENVIAR = false; // 'Enviar encuestas' es solo de sandbox: no va a producción
import getRegistros from '@salesforce/apex/EncuestaDashboardController.getRegistros';
import {
    AREA_CLIENTES,
    AREA_ESPECIALIDAD,
    FAMILIAS_SOLUCION,
    FILTROS_INICIALES,
    cambiarFiltro,
    coincideSolucion,
    depurarFiltros,
    especialistasDe,
    filtrarRegistros,
    hayFiltrosPuestos,
    mesesDelRango,
    ordenarTipos,
    partirPorPeriodo,
    quitarFiltros,
    rangoPeriodo,
    registrosParaOpciones,
    ROL_EJECUTIVO,
    ROL_ESPECIALISTA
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
    rolAsesores = ROL_ESPECIALISTA; // especialistas (Centro de Especialidad) o ejecutivos de cuenta (Clientes Felices)
    volverA; // sección desde la que se abrió una encuesta en el Explorador
    contextoAsesores; // persona y rol que estaban elegidos en Asesores
    #solicitud = 0;

    /** Área fija de la sección: Acompañamiento y Temas tienen la suya; Asesores sigue al tipo elegido (especialistas o ejecutivos). */
    get areaDeSeccion() {
        if (this.seccionActiva === 'asesores') return this.rolAsesores === ROL_EJECUTIVO ? AREA_CLIENTES : AREA_ESPECIALIDAD;
        return AREA_DE_SECCION[this.seccionActiva];
    }

    /** Área que realmente se aplica: la de la sección, o la que el usuario eligió. */
    get areaEfectiva() {
        return this.areaDeSeccion || this.filtros.area;
    }

    get areaBloqueada() {
        return Boolean(this.areaDeSeccion);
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

    /** Enlace directo desde el registro ("Ver en el dashboard"): abre el Explorador en esa encuesta (c__encuesta=<Id>). */
    @wire(CurrentPageReference)
    alCambiarPagina(referencia) {
        const id = referencia?.state?.c__encuesta;
        if (id) {
            this.encuestaSeleccionada = id;
            this.seccionActiva = 'explorador';
        }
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

    /** Cada filtro ofrece solo lo que dejan los de arriba (área → tipo → solución → especialista). */
    get opcionesTipo() {
        const base = registrosParaOpciones(this.registros, this.filtros, this.areaEfectiva, 'tipo');
        const tipos = ordenarTipos(new Set(base.map((r) => r.definicion).filter(Boolean)));
        return this.marcar(
            [{ value: 'all', label: 'Todas las encuestas' }, ...tipos.map((t) => ({ value: t, label: t }))],
            this.filtros.tipo
        );
    }

    get opcionesSolucion() {
        const base = registrosParaOpciones(this.registros, this.filtros, this.areaEfectiva, 'solucion');
        const opciones = this.opciones(base.map((r) => r.solucion), 'Todas las soluciones');
        // Las familias van arriba, solo si hay al menos una solución que entre en ellas
        const familias = FAMILIAS_SOLUCION.filter((f) => base.some((r) => coincideSolucion(r, f.valor))).map((f) => ({ value: f.valor, label: f.etiqueta }));
        return this.marcar([opciones[0], ...familias, ...opciones.slice(1)], this.filtros.solucion);
    }

    get opcionesEspecialista() {
        const base = registrosParaOpciones(this.registros, this.filtros, this.areaEfectiva, 'especialista');
        return this.marcar(this.opciones(base.flatMap((r) => especialistasDe(r)), 'Todos'), this.filtros.especialista);
    }

    get sinFiltrosPuestos() {
        return !hayFiltrosPuestos(this.filtros);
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
        this.volverA = undefined;
        this.contextoAsesores = undefined;
        this.encuestaSeleccionada = undefined;
        this.rolAsesores = ROL_ESPECIALISTA; // al entrar a Asesores arranca en especialistas, o sea en Centro de Especialidad
        if (this.seccionActiva !== 'envio') this.descartarFiltrosInvalidos();
    }

    /** Lo elegido que ya no existe en el área nueva (o dentro del tipo elegido) vuelve a "todos". */
    descartarFiltrosInvalidos() {
        this.filtros = depurarFiltros(this.filtros, this.registros, this.areaEfectiva);
    }

    manejarFiltro(evento) {
        const campo = evento.currentTarget.dataset.campo;
        const valor = evento.target.value;
        const periodoCambio = campo === 'periodo' && valor !== this.filtros.periodo;
        this.filtros = cambiarFiltro(this.filtros, campo, valor);
        this.descartarFiltrosInvalidos();
        if (periodoCambio) this.cargar();
    }

    /** "Todas las encuestas": suelta tipo, solución, especialista y cuenta; se queda el área (Clientes Felices o Centro de Especialidad). */
    manejarQuitarFiltros() {
        this.filtros = quitarFiltros(this.filtros);
    }

    get incluyePrueba() {
        return Boolean(this.filtros.incluirPrueba);
    }

    /** Interruptor de las cuentas de prueba (Patito): apagado no cuentan en las encuestas ni en los promedios. */
    manejarPrueba(evento) {
        this.filtros = { ...this.filtros, incluirPrueba: evento.target.checked };
    }

    get hayVolver() {
        return Boolean(this.volverA) && this.esExplorador;
    }

    get textoVolver() {
        return `Volver a ${this.todasLasSecciones.find((s) => s.id === this.volverA)?.migaja || ''}`;
    }

    get nombreAsesorInicial() {
        return this.contextoAsesores?.nombre;
    }

    get rolAsesorInicial() {
        return this.rolAsesores;
    }

    /** Cambiar entre especialistas y ejecutivos cambia el área sola: Centro de Especialidad o Clientes Felices. */
    manejarCambioRol(evento) {
        this.rolAsesores = evento.detail.rol;
        this.descartarFiltrosInvalidos();
    }

    /** Regresa a la sección desde la que se abrió la encuesta (en Asesores, a la misma persona). */
    manejarVolver() {
        this.seccionActiva = this.volverA;
        this.volverA = undefined;
        this.encuestaSeleccionada = undefined;
        this.descartarFiltrosInvalidos();
    }

    manejarReintentar() {
        this.cargar();
    }

    manejarAbrirEncuesta(evento) {
        const desde = this.seccionActiva;
        this.encuestaSeleccionada = evento.detail.id;
        if (desde !== 'explorador') {
            this.volverA = desde;
            this.contextoAsesores = desde === 'asesores' ? { nombre: evento.detail.nombre, rol: evento.detail.rol } : undefined;
        }
        this.seccionActiva = 'explorador';
        this.descartarFiltrosInvalidos();
    }
}