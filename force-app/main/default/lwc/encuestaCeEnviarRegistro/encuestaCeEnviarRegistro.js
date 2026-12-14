import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import obtenerContexto from '@salesforce/apex/EncuestaCEEnviarRegistroController.obtenerContexto';
import estadoDeEnvio from '@salesforce/apex/EncuestaCEEnviarRegistroController.estadoDeEnvio';
import enviarEncuestas from '@salesforce/apex/EncuestaCEEnviarRegistroController.enviarEncuestas';
import { ESTATUS, etiquetaEstatus, caducidadDe, textoToque, siguienteToqueDe } from 'c/encuestaCeUtil';

/** Color de la insignia según el estatus (valor interno). */
const CLASE_ESTATUS = { Contestada: 'slds-theme_success', 'Sin respuesta': 'slds-theme_warning', Expirada: 'slds-theme_error' };

const FORMATO_FECHA = new Intl.DateTimeFormat('es-MX', { day: '2-digit', month: 'short', year: 'numeric' });

/** Máximo de asistentes adicionales por envío (el servidor lo vuelve a validar). */
const MAX_ADICIONALES = 10;
const ESPERA_ESTADO_MS = 400;
const MAX_TOQUES = 3;
const FORMATO_CORREO = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;

function fechaCorta(valor) {
    return valor ? FORMATO_FECHA.format(new Date(valor)) : '—';
}

function mensajeDe(error, porDefecto) {
    return error?.body?.message || porDefecto;
}

/**
 * Recuadro de las páginas de registro de Capacitación e Implementación: manda la encuesta de satisfacción que
 * corresponde a ese registro (la encuesta express de capacitación, implementación o proyecto). SOLO SANDBOX mientras no se decida cómo se enviará a clientes reales.
 *
 *  - Qué encuesta y con qué datos (contacto, especialista, tipo de sesión) lo decide `EncuestaCEEnviarRegistroController`;
 *    aquí solo se muestra y se capturan los correos.
 *  - El correo del contacto principal viene del contacto del registro y se puede cambiar antes de enviar.
 *  - Se pueden agregar otros asistentes: cada uno recibe su propia encuesta, marcada como "asistente adicional".
 *  - Debajo se listan las encuestas ya enviadas de este registro, agrupadas por estatus y con el rol de cada una.
 */
export default class EncuestaCeEnviarRegistro extends LightningElement {
    /** Encuesta contestada cuyas respuestas se ven en la ventana (modal); vacío si está cerrada. */
    respuestaModalId = null;
    respuestaModalTitulo = '';

    abrirRespuestas(event) {
        this.respuestaModalId = event.currentTarget.dataset.id;
        this.respuestaModalTitulo = event.currentTarget.dataset.titulo || 'Respuestas de la encuesta';
    }

    cerrarRespuestas() {
        this.respuestaModalId = null;
    }

    manejarTecla(event) {
        if (event.key === 'Escape') {
            this.cerrarRespuestas();
        }
    }

    get hayRespuestaModal() {
        return Boolean(this.respuestaModalId);
    }

    @api recordId;

    contexto;
    cargando = true;
    errorCarga = '';
    correo = '';
    /** Asistentes adicionales: { clave, valor }. La clave es estable para que el campo no pierda el foco al escribir. */
    adicionales = [];
    siguienteClave = 1;
    enviando = false;
    error = '';
    resultados = [];
    /** Vista previa del candado: el principal y, por correo en minúsculas, cada adicional escrito. */
    estadoPrincipal;
    estadosAdicionales = {};
    temporizadorEstado;
    /** Correos que se escribieron como adicionales pero no se mandaron (repetidos o iguales al principal). */
    omitidos = [];
    /** Estatus de los grupos de encuestas enviadas que están expandidos (todos arrancan contraídos). */
    abiertos = new Set();

    connectedCallback() {
        this.cargar();
    }

    disconnectedCallback() {
        clearTimeout(this.temporizadorEstado);
    }

    /** Pide al servidor qué toque sería (o por qué no se puede) para el principal y los adicionales escritos. */
    async refrescarEstados() {
        const escritos = this.adicionales.map((a) => (a.valor || '').trim()).filter((v) => FORMATO_CORREO.test(v));
        try {
            const estados = await estadoDeEnvio({ registroId: this.recordId, adicionales: escritos });
            this.estadoPrincipal = estados.find((e) => e.principal);
            this.estadosAdicionales = Object.fromEntries(estados.filter((e) => !e.principal).map((e) => [e.correo.toLowerCase(), e]));
        } catch (e) {
            this.estadoPrincipal = undefined; // la vista previa es una ayuda: si falla, el envío igual valida en el servidor
            this.estadosAdicionales = {};
        }
    }

    async cargar() {
        try {
            this.contexto = await obtenerContexto({ registroId: this.recordId });
            this.correo = this.correo || this.contexto.correo || '';
            this.refrescarEstados();
        } catch (e) {
            this.errorCarga = mensajeDe(e, 'No se pudo cargar la información del registro.');
        } finally {
            this.cargando = false;
        }
    }

    // ---- Datos para la plantilla -------------------------------------------------

    get hayEncuesta() {
        return Boolean(this.contexto && this.contexto.tipoEncuesta);
    }
    get sinEncuesta() {
        return Boolean(this.contexto && !this.contexto.tipoEncuesta);
    }
    get mensajeContexto() {
        return this.contexto ? this.contexto.mensaje : '';
    }
    get detalleRegistro() {
        return this.hayEncuesta && this.contexto.detalle ? this.contexto.detalle : '';
    }
    get nombreContacto() {
        return this.contexto && this.contexto.contacto ? this.contexto.contacto : 'sin contacto';
    }
    get botonDeshabilitado() {
        return this.enviando || !this.correo || !this.hayEncuesta;
    }
    get textoBoton() {
        const extras = this.adicionales.filter((a) => a.valor && a.valor.trim()).length;
        if (this.enviando) {
            return 'Enviando…';
        }
        return extras ? `Enviar encuesta (${extras + 1} destinatarios)` : 'Enviar encuesta';
    }
    get hayEstadoPrincipal() {
        return Boolean(this.estadoPrincipal);
    }
    get textoEstadoPrincipal() {
        return this.textoEstado(this.estadoPrincipal);
    }
    get claseEstadoPrincipal() {
        return this.claseEstado(this.estadoPrincipal);
    }
    /** Los adicionales con la vista previa de cada uno junto a su campo. */
    get adicionalesVista() {
        return this.adicionales.map((a) => {
            const estado = this.estadosAdicionales[(a.valor || '').trim().toLowerCase()];
            return { ...a, hayEstado: Boolean(estado), textoEstado: this.textoEstado(estado), claseEstado: this.claseEstado(estado) };
        });
    }
    textoEstado(estado) {
        if (!estado) {
            return '';
        }
        return estado.puede ? `Se enviaría como toque ${estado.toque} de ${MAX_TOQUES}.` : estado.motivo;
    }
    claseEstado(estado) {
        return `slds-text-body_small slds-m-top_xx-small ${estado && !estado.puede ? 'slds-text-color_error' : 'slds-text-color_weak'}`;
    }
    get puedeAgregar() {
        return this.adicionales.length < MAX_ADICIONALES;
    }
    get hayOmitidos() {
        return this.omitidos.length > 0;
    }
    get textoOmitidos() {
        return `No se envió a ${this.omitidos.join(', ')}: es el mismo correo que el del contacto principal o está repetido.`;
    }
    get hayResultados() {
        return this.resultados.length > 0;
    }
    /** Cada destinatario con su resultado: enviada (con su toque) o el motivo por el que no se pudo. */
    get resultadosVista() {
        return this.resultados.map((r) => ({
            ...r,
            clave: r.correo,
            textoToque: r.toque ? ` (toque ${r.toque} de 3)` : ''
        }));
    }
    get hayEnviadas() {
        return Boolean(this.contexto && this.contexto.enviadas.length);
    }

    /** Encuestas enviadas agrupadas por estatus, en el orden del ciclo de vida; primero la del contacto principal. */
    get grupos() {
        if (!this.contexto) {
            return [];
        }
        return ESTATUS.map(({ valor }) => {
            const items = this.contexto.enviadas
                .filter((e) => e.estatus === valor)
                .sort((a, b) => Number(a.adicional) - Number(b.adicional))
                .map((e) => ({
                    clave: e.id,
                    titulo: e.nombre || e.correo || e.referencia || e.tipo,
                    detalle: `${e.correo || ''}${e.correo ? ' · ' : ''}${e.referencia || e.tipo} · enviada ${fechaCorta(e.fechaEnvio)}${
                        e.fechaRespuesta ? ` · contestada ${fechaCorta(e.fechaRespuesta)}` : ''
                    }`,
                    hayRespuestas: e.estatus === 'Contestada' && e.calificacion !== null && e.calificacion !== undefined,
                    idEncuesta: e.id,
                    caducidad: caducidadDe(e.estatus, e.fechaExpiracion).texto,
                    claseCaducidad: caducidadDe(e.estatus, e.fechaExpiracion).pronto ? 'slds-text-body_small slds-text-color_error' : 'slds-text-body_small slds-text-color_weak',
                    toqueTexto: textoToque(e),
                    siguiente: siguienteToqueDe(e).texto,
                    claseSiguiente: siguienteToqueDe(e).listo ? 'slds-text-body_small slds-text-color_success' : 'slds-text-body_small slds-text-color_weak',
                    rol: e.adicional ? 'Asistente adicional' : 'Contacto principal',
                    claseRol: e.adicional ? 'slds-badge slds-m-left_x-small' : 'slds-badge slds-theme_info slds-m-left_x-small'
                }));
            const abierto = this.abiertos.has(valor);
            return {
                valor,
                abierto,
                icono: abierto ? 'utility:chevrondown' : 'utility:chevronright',
                etiquetaAlternar: `${abierto ? 'Contraer' : 'Expandir'} ${etiquetaEstatus(valor)}`,
                etiqueta: `${etiquetaEstatus(valor)} (${items.length})`,
                claseEstatus: CLASE_ESTATUS[valor] || '',
                items
            };
        }).filter((g) => g.items.length);
    }

    // ---- Eventos -----------------------------------------------------------------

    /** Contrae o expande un grupo de encuestas enviadas. */
    alternarGrupo(event) {
        const valor = event.currentTarget.dataset.valor;
        const abiertos = new Set(this.abiertos);
        if (!abiertos.delete(valor)) {
            abiertos.add(valor);
        }
        this.abiertos = abiertos;
    }

    manejarCorreo(event) {
        this.correo = event.target.value;
    }

    agregarAsistente() {
        if (!this.puedeAgregar) {
            return;
        }
        this.adicionales = [...this.adicionales, { clave: `a${this.siguienteClave++}`, valor: '' }];
    }

    manejarAdicional(event) {
        const clave = event.target.dataset.clave;
        const valor = event.target.value;
        this.adicionales = this.adicionales.map((a) => (a.clave === clave ? { ...a, valor } : a));
        clearTimeout(this.temporizadorEstado);
        this.temporizadorEstado = setTimeout(() => this.refrescarEstados(), ESPERA_ESTADO_MS);
    }

    quitarAsistente(event) {
        const clave = event.target.dataset.clave;
        this.adicionales = this.adicionales.filter((a) => a.clave !== clave);
        this.refrescarEstados();
    }

    async enviar() {
        this.error = '';
        this.resultados = [];
        this.omitidos = [];
        const campos = [...this.template.querySelectorAll('lightning-input')];
        if (!campos.every((campo) => campo.reportValidity())) {
            return;
        }
        // Se lee lo que hay en los campos al momento de enviar, no el último evento recibido.
        const principal = (campos.find((campo) => !campo.dataset.clave)?.value || this.correo || '').trim();
        const escritos = campos
            .filter((campo) => campo.dataset.clave)
            .map((campo) => (campo.value || '').trim())
            .filter((valor) => valor);
        this.enviando = true;
        try {
            this.resultados = await enviarEncuestas({
                registroId: this.recordId,
                correo: principal,
                adicionales: escritos
            });
            const enviados = new Set(this.resultados.map((r) => r.correo)); // incluye los bloqueados: ya traen su motivo
            this.omitidos = [...new Set(escritos.map((c) => c.toLowerCase()))].filter((c) => !enviados.has(c));
            const enviadas = this.resultados.filter((r) => r.enviada);
            const total = enviadas.length;
            this.dispatchEvent(
                new ShowToastEvent({
                    title: total > 1 ? 'Encuestas enviadas' : 'Encuesta enviada',
                    message: total > 1 ? `Se enviaron ${total} encuestas.` : `Revisa la bandeja de ${enviadas[0].correo}.`,
                    variant: 'success'
                })
            );
            this.adicionales = [];
            await this.cargar(); // refresca la lista de encuestas enviadas y la vista previa del siguiente toque
        } catch (e) {
            this.error = mensajeDe(e, 'No se pudo enviar la encuesta.');
        } finally {
            this.enviando = false;
        }
    }
}