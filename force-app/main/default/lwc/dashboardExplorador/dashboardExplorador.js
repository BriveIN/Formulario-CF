import { LightningElement, api } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';
import getDetalle from '@salesforce/apex/EncuestaDashboardController.getDetalle';
import {
    AREA_CLIENTES,
    AREA_ESPECIALIDAD,
    COLOR_ALTO,
    COLOR_BAJO,
    COLOR_MEDIO,
    ESTATUS_SEGUIMIENTO,
    ZONAS_CALIFICACION,
    aCsv,
    agruparPorRegistro,
    armarRespuestas,
    formatearFecha,
    filtrarExplorador,
    estatusVisible,
    ordenarTipos,
    textoCaducidad,
    textoProximoToque,
    textoToque,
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
    Expirada: COLOR_BAJO,
    [ESTATUS_SEGUIMIENTO]: COLOR_MEDIO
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
    pestana = 'all'; // tipo de encuesta del Centro de Especialidad ('all' = todas)
    soloSeguimiento = false;
    limite = PAGINA;
    elegido;
    grupoElegido; // llave del registro con varias personas seleccionado (sin abrir el detalle de una encuesta)
    expandidos = new Set(); // llaves de los grupos desplegados
    detalle; // { registro, respuestas } de la encuesta activa
    cargandoDetalle = false;
    errorDetalle;
    #cache = new Map();
    #solicitud = 0;
    #detalleDe; // id del que ya se pidió el detalle

    #desplazado = false;

    connectedCallback() {
        // Si se abre con una encuesta concreta (desde el Resumen o desde Asesores): se despliega su grupo, se pagina hasta ella
        // para que su fila esté en la tabla, y queda elegida para que se abra su detalle con las preguntas y respuestas.
        if (!this.encuestaInicial) return;
        const indice = this.elementos.findIndex((el) =>
            el.tipo === 'grupo' ? el.encuestas.some((r) => r.id === this.encuestaInicial) : el.registro.id === this.encuestaInicial
        );
        if (indice < 0) return;
        const el = this.elementos[indice];
        if (el.tipo === 'grupo') this.expandidos = new Set([el.key]);
        if (indice >= this.limite) this.limite = indice + 1;
        this.elegido = this.encuestaInicial;
    }

    /* ---------- lista ---------- */

    get visibles() {
        const base = filtrarExplorador(this.registros, this.texto, this.soloSeguimiento);
        return this.pestana === 'all' ? base : base.filter((r) => r.definicion === this.pestana);
    }

    /** Pestañas por tipo de encuesta de satisfacción (solo si hay encuestas del Centro de Especialidad). */
    get pestanas() {
        const tipos = ordenarTipos(
            new Set(this.registros.filter((r) => r.area === AREA_ESPECIALIDAD).map((r) => r.definicion).filter(Boolean))
        );
        if (!tipos.length) return [];
        return ['all', ...tipos].map((t) => ({
            value: t,
            etiqueta: t === 'all' ? 'Todas' : t.replace('Satisfacción ', ''),
            cuenta: t === 'all' ? this.registros.length : this.registros.filter((r) => r.definicion === t).length,
            clase: t === this.pestana ? 'pestana pestana-activa' : 'pestana',
            presionado: t === this.pestana ? 'true' : 'false'
        }));
    }

    get hayPestanas() {
        return this.pestanas.length > 0;
    }

    manejarPestana(evento) {
        this.pestana = evento.currentTarget.dataset.valor;
        this.limite = PAGINA;
        this.elegido = undefined;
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

    /** El panel de detalle solo se muestra cuando se eligió una encuesta (o se llegó con una desde el registro); con un registro agrupado seleccionado, o sin elegir nada, queda oculto. */
    get sinDetalle() {
        return Boolean(this.grupoElegido) || (!this.elegido && !this.encuestaInicial);
    }

    get mostrarDetalle() {
        return !this.sinDetalle;
    }

    /** Sin encuesta elegida la tabla ocupa todo el ancho; con una elegida, el detalle va a la derecha. */
    get claseDistribucion() {
        return this.sinDetalle ? 'distribucion sola' : 'distribucion';
    }

    get activo() {
        const lista = this.visibles;
        return (
            lista.find((r) => r.id === this.elegido) || lista.find((r) => r.id === this.encuestaInicial) || lista[0]
        );
    }

    /** Filas de la tabla: encuestas sueltas, encabezados de grupo y, si está desplegado, las de cada persona. */
    get filas() {
        const activa = this.sinDetalle ? undefined : this.activo?.id; // con un registro seleccionado ninguna encuesta queda marcada
        const filas = [];
        this.mostrados.forEach((el) => {
            if (el.tipo === 'encuesta') {
                filas.push(this.filaDeEncuesta(el.registro, false, activa));
                return;
            }
            const abierto = this.expandidos.has(el.key);
            const color = el.contestadas === 0 ? COLOR_NEUTRO : el.contestadas === el.total ? COLOR_ALTO : COLOR_MEDIO;
            const contieneActiva = el.key === this.grupoElegido || el.encuestas.some((r) => r.id === activa);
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
                estatus: `${el.contestadas} de ${el.total} ${el.total === 1 ? 'contestada' : 'contestadas'}`,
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
        const esEspecialidad = r.area === AREA_ESPECIALIDAD;
        const detalleHija = (esEspecialidad
            ? [
                  r.correo && r.correo !== persona ? r.correo : '',
                  r.adicional ? 'Asistente adicional' : 'Contacto principal',
                  textoToque(r),
                  textoProximoToque(r),
                  textoCaducidad(r)
              ]
            : [r.correo && r.correo !== persona ? r.correo : '', r.toque ? `Toque ${r.toque}` : '', r.adicional ? 'Adicional' : '']
        )
            .filter(Boolean)
            .join(' · ');
        const estatusMostrado = estatusVisible(r);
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
            estatus: estatusMostrado,
            estiloEstatus: `background:${COLOR_ESTATUS[estatusMostrado] || COLOR_NEUTRO}`,
            puntaje: this.textoPuntaje(r),
            tipoPuntaje: esClientes ? 'Recomendación' : 'Índice',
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
        if (this.encuestaInicial && !this.#desplazado) {
            const fila = this.template.querySelector('.fila.seleccionada');
            if (fila) {
                this.#desplazado = true;
                fila.scrollIntoView({ block: 'center' });
            }
        }
        const id = this.sinDetalle ? undefined : this.activo?.id;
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
        const esSatisfaccion = String(r.definicion || '').startsWith('Satisfacción');
        const estatusMostrado = estatusVisible(r);
        return {
            id: r.id,
            nombre: r.nombre,
            cuenta: r.cuenta || 'Sin cuenta',
            titulo: r.definicion,
            estatus: estatusMostrado,
            estiloEstatus: `background:${COLOR_ESTATUS[estatusMostrado] || COLOR_NEUTRO}`,
            contacto: r.contacto || '—',
            solucion: r.solucion || '—',
            especialista: r.especialista || '—',
            fecha: formatearFecha(r.fecha),
            hayEnvio: r.area === AREA_ESPECIALIDAD,
            rol: r.adicional ? 'Asistente adicional' : 'Contacto principal',
            toqueTexto: textoToque(r) || '—',
            proximoToque: textoProximoToque(r) || '—',
            caducidad: textoCaducidad(r) || '—',
            etiquetaPuntaje: esClientes ? 'Puntaje de recomendación' : esSatisfaccion ? 'Índice de satisfacción' : 'Calificación del especialista',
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
        return this.detalle ? armarRespuestas(this.detalle.respuestas) : { items: [], temas: [], secciones: [], mejoras: [] };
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
        return (this.respuestas.secciones || []).map((s) => ({
            ...s,
            hayPromedio: Boolean(s.promedio),
            estiloPromedio: `background:${zonaDe(s.calificacion, ZONAS_CALIFICACION)?.color || COLOR_NEUTRO}`,
            hayComentario: Boolean(s.comentario)
        }));
    }

    get haySecciones() {
        return (this.respuestas.secciones || []).length > 0;
    }

    /** Aspectos que el cliente eligió mejorar, por sección. */
    get mejoras() {
        return this.respuestas.mejoras || [];
    }

    get hayMejoras() {
        return this.mejoras.length > 0;
    }

    get sinRespuestas() {
        return !this.cargandoDetalle && !this.errorDetalle && this.detalle && !this.hayItems && !this.hayTemas && !this.haySecciones && !this.hayMejoras;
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

    /** Clic en la fila de un registro con varias personas: solo lo selecciona (muestra su resumen); no lo despliega. */
    manejarSeleccionGrupo(evento) {
        const grupo = this.elementos.find((el) => el.tipo === 'grupo' && el.key === evento.currentTarget.dataset.llave);
        if (grupo) this.grupoElegido = grupo.key;
    }

    /** Solo el triangulito despliega o contrae las encuestas de las personas. */
    manejarAlternar(evento) {
        evento.stopPropagation();
        const llave = evento.currentTarget.dataset.llave;
        const siguiente = new Set(this.expandidos);
        if (siguiente.has(llave)) siguiente.delete(llave);
        else siguiente.add(llave);
        this.expandidos = siguiente;
    }

    manejarSeleccion(evento) {
        this.grupoElegido = undefined;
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