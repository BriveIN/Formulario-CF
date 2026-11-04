import { LightningElement, api } from 'lwc';
import PUEDE_ENVIAR from '@salesforce/customPermission/Enviar_Encuestas_Registro';
import obtenerContexto from '@salesforce/apex/EncuestaRegistroController.obtenerContexto';
import estadoDeEnvio from '@salesforce/apex/EncuestaRegistroController.estadoDeEnvio';
import enviarEncuestas from '@salesforce/apex/EncuestaRegistroController.enviarEncuestas';

const FORMATO_CORREO = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;
const ESPERA_MS = 350;
const COLOR_ALTO = '#2f8f4e';
const COLOR_MEDIO = '#d9902b';
const COLOR_BAJO = '#c8452f';
const COLOR_NEUTRO = '#8a939b';
const COLOR_ESTATUS = { Contestada: COLOR_ALTO, Vencida: COLOR_MEDIO, Enviada: COLOR_NEUTRO, Pendiente: COLOR_NEUTRO };

function mensajeDeError(error) {
    return error?.body?.message || error?.message || 'Error desconocido';
}

function fecha(valor) {
    if (!valor) return '';
    const d = new Date(valor);
    return `${String(d.getDate()).padStart(2, '0')}/${String(d.getMonth() + 1).padStart(2, '0')}/${d.getFullYear()}`;
}

/** Misma escala y colores que el dashboard: menos de 6 baja, 6 a 7.9 media, 8 o más alta. */
function colorDeCalificacion(valor) {
    if (valor === null || valor === undefined) return COLOR_NEUTRO;
    if (valor < 6) return COLOR_BAJO;
    return valor < 8 ? COLOR_MEDIO : COLOR_ALTO;
}

/**
 * Recuadro "Enviar encuesta" de Capacitación e Implementación. Solo se muestra con el permiso Enviar_Encuestas_Registro;
 * las reglas (sandbox, dominios, toques) las impone el servidor, aquí solo se ayuda a no equivocarse.
 */
export default class EncuestaEnviarRegistro extends LightningElement {
    @api recordId;

    contexto;
    errorContexto;
    correoPrincipal = '';
    incluirPrincipal = true; // casilla "enviar también al contacto del registro"
    textoAdicional = '';
    adicionales = [];
    estados = []; // [{ correo, principal, puede, toque, desde, termino, motivo }]
    avisoCorreos = '';
    confirmando = false;
    enviando = false;
    resultados = [];
    errorEnvio = '';
    #temporizador;
    #solicitud = 0;

    get visible() {
        return Boolean(PUEDE_ENVIAR);
    }

    connectedCallback() {
        if (PUEDE_ENVIAR) this.cargar();
    }

    disconnectedCallback() {
        clearTimeout(this.#temporizador);
    }

    async cargar() {
        this.errorContexto = undefined;
        try {
            this.contexto = await obtenerContexto({ registroId: this.recordId });
            if (this.correoPrincipal === '') this.correoPrincipal = this.contexto.correo || '';
            if (this.contexto.tipoEncuesta) await this.actualizarEstados();
        } catch (e) {
            this.errorContexto = mensajeDeError(e);
        }
    }

    /* ---------- estados del candado ---------- */

    programarEstados() {
        clearTimeout(this.#temporizador);
        // eslint-disable-next-line @lwc/lwc/no-async-operation
        this.#temporizador = setTimeout(() => this.actualizarEstados(), ESPERA_MS);
    }

    async actualizarEstados() {
        const numero = ++this.#solicitud;
        try {
            const estados = await estadoDeEnvio({
                registroId: this.recordId,
                correoPrincipal: this.correoPrincipal,
                adicionales: this.adicionales
            });
            if (numero === this.#solicitud) this.estados = estados;
        } catch (e) {
            if (numero === this.#solicitud) this.errorEnvio = mensajeDeError(e);
        }
    }

    textoEstado(e) {
        if (e.puede) return `Toque ${e.toque} de 3 · se puede enviar`;
        if (e.termino) return e.motivo;
        return e.motivo;
    }

    claseEstado(e) {
        if (e.puede) return 'estado listo';
        return e.termino ? 'estado fin' : 'estado espera';
    }

    /* ---------- datos para la plantilla ---------- */

    get hayContexto() {
        return Boolean(this.contexto);
    }

    get hayErrorContexto() {
        return Boolean(this.errorContexto);
    }

    get cargandoContexto() {
        return !this.contexto && !this.errorContexto;
    }

    get aplica() {
        return Boolean(this.contexto?.tipoEncuesta);
    }

    get noAplica() {
        return Boolean(this.contexto) && !this.contexto.tipoEncuesta;
    }

    get dominiosTexto() {
        return (this.contexto?.dominios || []).map((d) => `@${d}`).join(', ');
    }

    get remitenteTexto() {
        return 'clientesfelices@brivesoluciones.com';
    }

    get datosRegistro() {
        const c = this.contexto || {};
        return [
            { clave: 'Contacto', valor: c.contacto || 'Sin contacto' },
            { clave: 'Solución', valor: c.solucion || '—' },
            { clave: 'Especialista', valor: c.especialista || '—' }
        ];
    }

    get estadoPrincipal() {
        const e = this.estados.find((x) => x.principal);
        return e ? { texto: this.textoEstado(e), clase: this.claseEstado(e) } : null;
    }

    get principalPuede() {
        return Boolean(this.estados.find((x) => x.principal && x.puede));
    }

    /** Se le manda al contacto solo si la casilla está marcada y todavía se le puede mandar. */
    get principalIncluido() {
        return this.incluirPrincipal && this.principalPuede;
    }

    get casillaDeshabilitada() {
        return !this.principalPuede;
    }

    get filasAdicionales() {
        return this.adicionales.map((correo) => {
            const e = this.estados.find((x) => !x.principal && x.correo === correo);
            return {
                correo,
                etiquetaQuitar: `Quitar ${correo}`,
                texto: e ? this.textoEstado(e) : 'Revisando…',
                clase: e ? this.claseEstado(e) : 'estado espera'
            };
        });
    }

    get hayAdicionales() {
        return this.adicionales.length > 0;
    }

    get puedenEnviar() {
        return this.estados.filter((e) => e.puede && (!e.principal || this.incluirPrincipal));
    }

    get cantidadPuede() {
        return this.puedenEnviar.length;
    }

    get textoBotonRevisar() {
        return this.cantidadPuede === 1 ? 'Enviar a 1 persona' : `Enviar a ${this.cantidadPuede} personas`;
    }

    get botonRevisarDeshabilitado() {
        return this.enviando || this.cantidadPuede === 0;
    }

    get listaConfirmacion() {
        return this.puedenEnviar.map((e) => ({ correo: e.correo, texto: `Toque ${e.toque}${e.principal ? ' · contacto del registro' : ' · asistente adicional'}` }));
    }

    get historial() {
        return (this.contexto?.enviadas || []).map((v) => {
            const cal = v.calificacion;
            let siguiente = '';
            if (v.sinMasToques) siguiente = 'Sin más toques';
            else if (v.proximoToque) siguiente = v.proximoToqueListo ? `Toque ${v.proximoToque}: ya se puede` : `Toque ${v.proximoToque}: desde ${fecha(v.proximoToqueDesde)}`;
            return {
                id: v.id,
                folio: v.folio,
                nombre: v.nombre || v.correo || 'Sin nombre',
                correo: v.correo || '',
                adicional: v.adicional,
                toque: v.toque ? `Toque ${v.toque}` : '—',
                estatus: v.estatus,
                estiloEstatus: `background:${COLOR_ESTATUS[v.estatus] || COLOR_NEUTRO}`,
                enviada: fecha(v.fechaEnvio) || '—',
                vence: fecha(v.fechaExpiracion) || '—',
                siguiente,
                contestada: v.estatus === 'Contestada',
                calificacion: cal === null || cal === undefined ? '' : `${cal}/10`,
                estiloCalificacion: `background:${colorDeCalificacion(cal)}`,
                aspectos: v.aspectos || '',
                temas: v.temas || '',
                comentario: v.comentario || ''
            };
        });
    }

    get hayHistorial() {
        return this.historial.length > 0;
    }

    get hayResultados() {
        return this.resultados.length > 0;
    }

    get filasResultado() {
        return this.resultados.map((r, i) => ({
            key: `${r.correo}|${i}`,
            correo: r.correo,
            estado: r.enviada ? `Enviada · toque ${r.toque}` : 'No se envió',
            clase: r.enviada ? 'res ok' : 'res falla',
            mensaje: r.enviada ? '' : r.motivo,
            enlace: r.enlace || '',
            mostrarEnlace: r.enviada && Boolean(r.enlace)
        }));
    }

    /* ---------- eventos ---------- */

    manejarPrincipal(evento) {
        this.correoPrincipal = evento.target.value.trim().toLowerCase();
        this.confirmando = false;
        this.programarEstados();
    }

    manejarIncluirPrincipal(evento) {
        this.incluirPrincipal = evento.target.checked;
        this.confirmando = false;
    }

    manejarTextoAdicional(evento) {
        this.textoAdicional = evento.target.value;
    }

    manejarTecla(evento) {
        if (evento.key === 'Enter' || evento.key === ',' || evento.key === ';') {
            evento.preventDefault();
            this.agregarAdicionales();
        }
    }

    manejarAgregar() {
        this.agregarAdicionales();
    }

    agregarAdicionales() {
        const partes = this.textoAdicional
            .split(/[\s,;]+/)
            .map((c) => c.trim().toLowerCase())
            .filter(Boolean);
        const validos = partes.filter((c) => FORMATO_CORREO.test(c));
        const invalidos = partes.filter((c) => !FORMATO_CORREO.test(c));
        const max = this.contexto?.maxAdicionales || 10;
        const nuevos = validos.filter((c) => c !== this.correoPrincipal && !this.adicionales.includes(c));
        const lugar = Math.max(0, max - this.adicionales.length);
        this.adicionales = [...this.adicionales, ...nuevos.slice(0, lugar)];
        const avisos = [];
        if (invalidos.length) avisos.push(`No se agregaron (no son correos): ${invalidos.join(', ')}.`);
        if (nuevos.length > lugar) avisos.push(`Solo se permiten ${max} asistentes adicionales.`);
        this.avisoCorreos = avisos.join(' ');
        this.textoAdicional = '';
        this.confirmando = false;
        this.programarEstados();
    }

    manejarQuitar(evento) {
        const quitar = evento.currentTarget.dataset.correo;
        this.adicionales = this.adicionales.filter((c) => c !== quitar);
        this.confirmando = false;
        this.programarEstados();
    }

    manejarRevisar() {
        this.resultados = [];
        this.errorEnvio = '';
        this.confirmando = true;
    }

    manejarCancelar() {
        this.confirmando = false;
    }

    async manejarConfirmar() {
        this.confirmando = false;
        this.enviando = true;
        this.errorEnvio = '';
        this.resultados = [];
        try {
            this.resultados = await enviarEncuestas({
                registroId: this.recordId,
                correoPrincipal: this.correoPrincipal,
                adicionales: this.adicionales,
                incluirPrincipal: this.principalIncluido
            });
            await this.cargar(); // el historial y el candado ya cambiaron
        } catch (e) {
            this.errorEnvio = mensajeDeError(e);
        } finally {
            this.enviando = false;
        }
    }

    get hayErrorEnvio() {
        return Boolean(this.errorEnvio);
    }
}
