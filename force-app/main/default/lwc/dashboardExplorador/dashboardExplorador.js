import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getDetalle from '@salesforce/apex/EncuestaDashboardController.getDetalle';
import {
    AREA_CLIENTES,
    COLOR_ALTO,
    COLOR_BAJO,
    COLOR_MEDIO,
    ZONAS_CALIFICACION,
    aCsv,
    agruparPorRegistro,
    armarRespuestas,
    formatearFecha,
    filtrarExplorador,
    zonaDe
} from 'c/dashboardAnalytics';

const PAGINA = 50;
const ETIQUETA_ORIGEN = {
    Capacitaci_n__c: 'Abrir la capacitación',
    Delivery_y_Desarrollo__c: 'Abrir la implementación',
    Programa_de_Acompa_amiento__c: 'Abrir el programa de acompañamiento'
};
const COLOR_NEUTRO = '#8a939b';
const COLOR_ESTATUS = {
    Contestada: COLOR_ALTO,
    Vencida: COLOR_MEDIO,
    Enviada: COLOR_NEUTRO,
    Pendiente: COLOR_NEUTRO,
    Reemplazada: COLOR_NEUTRO,
    Expirada: COLOR_BAJO
};

function mensajeDeError(error) {
    return error?.body?.message || error?.message || 'Error desconocido';
}

export default class DashboardExplorador extends NavigationMixin(LightningElement) {
    /** Encuestas del periodo actual, ya filtradas. */
    @api registros = [];
    /** Encuesta con la que se abre (por ejemplo, desde "Revisar" en el Resumen). */
    @api encuestaInicial;

    texto = '';
    soloSeguimiento = false;
    soloContestadas = false;
    limite = PAGINA;
    elegido;
    expandidos = new Set(); // llaves de los grupos desplegados
    detalle; // { registro, respuestas } de la encuesta activa
    cargandoDetalle = false;
    errorDetalle;
    #cache = new Map();
    #solicitud = 0;
    #detalleDe; // id del que ya se pidió el detalle

    connectedCallback() {
        // Si se abre con una encuesta concreta (botón "Revisar" del Resumen) y vive en un grupo, se despliega ese grupo.
        const grupo = this.elementos.find((el) => el.tipo === 'grupo' && el.encuestas.some((r) => r.id === this.encuestaInicial));
        if (grupo) this.expandidos = new Set([grupo.key]);
    }

    /* ---------- lista ---------- */

    get visibles() {
        const lista = filtrarExplorador(this.registros, this.texto, this.soloSeguimiento);
        return this.soloContestadas ? lista.filter((r) => r.estatus === 'Contestada') : lista;
    }

    get claseSoloContestadas() {
        return this.soloContestadas ? 'boton activo' : 'boton';
    }

    get presionadoContestadas() {
        return this.soloContestadas ? 'true' : 'false';
    }

    /** Encuestas agrupadas por registro (las que comparten registro y tipo), o sueltas. */
    get elementos() {
        return agruparPorRegistro(this.visibles);
    }

    get mostrados() {
        return this.elementos.slice(0, this.limite);
    }

    get hayMas() {
        return this.elementos.length > this.limite;
    }

    get textoConteo() {
        const grupos = this.elementos.filter((e) => e.tipo === 'grupo').length;
        const aviso = grupos ? ` · ${grupos} ${grupos === 1 ? 'registro con varias personas' : 'registros con varias personas'} (desplegable)` : '';
        return `${this.visibles.length} de ${this.registros.length} encuestas con los filtros actuales${aviso}`;
    }

    get hayVisibles() {
        return this.visibles.length > 0;
    }

    get sinVisibles() {
        return this.visibles.length === 0;
    }

    get activo() {
        const lista = this.visibles;
        return (
            lista.find((r) => r.id === this.elegido) || lista.find((r) => r.id === this.encuestaInicial) || lista[0]
        );
    }

    /** Filas de la tabla: encuestas sueltas, encabezados de grupo y, si está desplegado, las de cada persona. */
    get filas() {
        const activa = this.activo?.id;
        const filas = [];
        this.mostrados.forEach((el) => {
            if (el.tipo === 'encuesta') {
                filas.push(this.filaDeEncuesta(el.registro, false, activa));
                return;
            }
            const abierto = this.expandidos.has(el.key);
            const color = el.contestadas === 0 ? COLOR_NEUTRO : el.contestadas === el.total ? COLOR_ALTO : COLOR_MEDIO;
            const contieneActiva = el.encuestas.some((r) => r.id === activa);
            filas.push({
                key: `g|${el.key}`,
                esGrupo: true,
                esEncuesta: false,
                llave: el.key,
                cuenta: el.cuenta || 'Sin cuenta',
                registro: el.titulo,
                origenId: el.origenId,
                origenObjeto: el.origenObjeto || '',
                etiquetaRegistro: `Abrir el registro ${el.titulo}`,
                personasTexto: `${el.personas} ${el.personas === 1 ? 'persona' : 'personas'}`,
                titulo: el.definicion,
                area: el.area,
                estatus: `${el.contestadas} de ${el.total} contestadas`,
                estiloEstatus: `background:${color}`,
                puntaje: el.promedio === null ? '—' : `${el.promedio.toFixed(1)}/10`,
                tipoPuntaje: el.n ? `Promedio · n=${el.n}` : 'Sin respuestas',
                fecha: formatearFecha(el.fecha),
                seguimiento: el.requiereSeguimiento,
                abierto,
                expandido: abierto ? 'true' : 'false',
                simbolo: abierto ? '▾' : '▸',
                etiquetaAlternar: `${abierto ? 'Ocultar' : 'Mostrar'} las ${el.encuestas.length} encuestas de ${el.titulo}`,
                clase: contieneActiva && !abierto ? 'fila grupo contiene' : 'fila grupo'
            });
            if (abierto) {
                el.encuestas.forEach((r) => filas.push(this.filaDeEncuesta(r, true, activa)));
            }
        });
        return filas;
    }

    filaDeEncuesta(r, hija, activa) {
        const seleccionada = r.id === activa;
        const esClientes = r.area === AREA_CLIENTES;
        const persona = r.contacto || r.correo || 'Sin contacto';
        const detalleHija = [r.correo && r.correo !== persona ? r.correo : '', r.toque ? `Toque ${r.toque}` : '', r.adicional ? 'Adicional' : '']
            .filter(Boolean)
            .join(' · ');
        return {
            key: `e|${r.id}`,
            esGrupo: false,
            esEncuesta: true,
            id: r.id,
            hija,
            cuenta: hija ? persona : r.cuenta || 'Sin cuenta',
            contacto: hija ? detalleHija : r.contacto || 'Sin contacto',
            titulo: r.definicion,
            area: r.area,
            estatus: r.estatus,
            estiloEstatus: `background:${COLOR_ESTATUS[r.estatus] || COLOR_NEUTRO}`,
            puntaje: this.textoPuntaje(r),
            tipoPuntaje: esClientes ? 'Recomendación' : 'Especialista',
            fecha: formatearFecha(r.fecha),
            seguimiento: r.requiereSeguimiento,
            clase: `fila${hija ? ' hija' : ''}${seleccionada ? ' seleccionada' : ''}${r.estatus === 'Reemplazada' ? ' apagada' : ''}`,
            presionado: seleccionada ? 'true' : 'false'
        };
    }

    textoPuntaje(r) {
        return r.estatus === 'Contestada' && r.puntaje !== null && r.puntaje !== undefined ? `${r.puntaje}/10` : '—';
    }

    /* ---------- panel de detalle ---------- */

    renderedCallback() {
        const id = this.activo?.id;
        if (id && id !== this.#detalleDe) {
            this.#detalleDe = id;
            const panel = this.template.querySelector('.detalle');
            if (panel) panel.scrollTop = 0;
            this.cargarDetalle(id);
        }
    }

    async cargarDetalle(id) {
        const numero = ++this.#solicitud;
        this.errorDetalle = undefined;
        if (this.#cache.has(id)) {
            this.detalle = this.#cache.get(id);
            this.cargandoDetalle = false;
            return;
        }
        this.cargandoDetalle = true;
        this.detalle = undefined;
        try {
            const datos = await getDetalle({ encuestaId: id });
            this.#cache.set(id, datos);
            if (numero === this.#solicitud) this.detalle = datos;
        } catch (e) {
            if (numero === this.#solicitud) this.errorDetalle = mensajeDeError(e);
        } finally {
            if (numero === this.#solicitud) this.cargandoDetalle = false;
        }
    }

    get ficha() {
        const r = this.activo;
        if (!r) return null;
        const esClientes = r.area === AREA_CLIENTES;
        const zonaCalificacion = zonaDe(r.puntaje, ZONAS_CALIFICACION);
        const contestada = r.estatus === 'Contestada';
        return {
            id: r.id,
            nombre: r.nombre,
            cuenta: r.cuenta || 'Sin cuenta',
            titulo: r.definicion,
            estatus: r.estatus,
            estiloEstatus: `background:${COLOR_ESTATUS[r.estatus] || COLOR_NEUTRO}`,
            contacto: r.contacto || '—',
            solucion: r.solucion || '—',
            especialista: r.especialista || '—',
            fecha: formatearFecha(r.fecha),
            etiquetaPuntaje: esClientes ? 'Puntaje de recomendación' : 'Calificación del especialista',
            puntaje: this.textoPuntaje(r),
            tieneZona: contestada && Boolean(zonaCalificacion),
            estiloZona: zonaCalificacion ? `background:${zonaCalificacion.color}` : '',
            etiquetaZona: zonaCalificacion ? zonaCalificacion.etiqueta : '',
            seguimiento: r.requiereSeguimiento,
            hayOrigen: Boolean(r.origenId),
            etiquetaOrigen: ETIQUETA_ORIGEN[r.origenObjeto] || 'Abrir el registro de origen'
        };
    }

    get respuestas() {
        return this.detalle ? armarRespuestas(this.detalle.respuestas) : { items: [], temas: [] };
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

    get sinRespuestas() {
        return !this.cargandoDetalle && !this.errorDetalle && this.detalle && !this.hayItems && !this.hayTemas;
    }

    get hayErrorDetalle() {
        return Boolean(this.errorDetalle);
    }

    /* ---------- eventos ---------- */

    manejarBusqueda(evento) {
        this.texto = evento.target.value;
        this.limite = PAGINA;
    }

    manejarSeguimiento(evento) {
        this.soloSeguimiento = evento.target.checked;
        this.limite = PAGINA;
    }

    manejarContestadas() {
        this.soloContestadas = !this.soloContestadas;
        this.limite = PAGINA;
    }

    /** Abre el registro de origen (capacitación, implementación o programa) en Salesforce, sin desplegar la fila. */
    manejarAbrirRegistro(evento) {
        evento.stopPropagation();
        this.abrirRegistro(evento.currentTarget.dataset.id, evento.currentTarget.dataset.objeto);
    }

    abrirRegistro(recordId, objectApiName) {
        if (!recordId) return;
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId, ...(objectApiName ? { objectApiName } : {}), actionName: 'view' }
        });
    }

    manejarAbrirOrigen() {
        const r = this.activo;
        if (r) this.abrirRegistro(r.origenId, r.origenObjeto);
    }

    manejarAlternar(evento) {
        const llave = evento.currentTarget.dataset.llave;
        const siguiente = new Set(this.expandidos);
        if (siguiente.has(llave)) siguiente.delete(llave);
        else siguiente.add(llave);
        this.expandidos = siguiente;
    }

    manejarSeleccion(evento) {
        this.elegido = evento.currentTarget.dataset.id;
    }

    manejarMas() {
        this.limite += PAGINA;
    }

    manejarReintentar() {
        this.#cache.delete(this.#detalleDe);
        this.cargarDetalle(this.#detalleDe);
    }

    manejarAbrirEnSalesforce() {
        this[NavigationMixin.Navigate]({
            type: 'standard__recordPage',
            attributes: { recordId: this.activo.id, objectApiName: 'Encuesta__c', actionName: 'view' }
        });
    }

    manejarExportar() {
        const enlace = document.createElement('a');
        enlace.href = `data:text/csv;charset=utf-8,${encodeURIComponent(aCsv(this.visibles))}`;
        enlace.download = 'encuestas-filtradas.csv';
        enlace.click();
    }
}