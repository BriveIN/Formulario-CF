import { LightningElement } from 'lwc';
import getConfiguracion from '@salesforce/apex/EncuestaEnvioController.getConfiguracion';
import enviar from '@salesforce/apex/EncuestaEnvioController.enviar';
import { clasificarPorDominio, parsearCorreos, plural, totalEnvios } from 'c/dashboardEnvioUtil';

function mensajeDeError(error) {
    return error?.body?.message || error?.message || 'Error desconocido';
}

/**
 * Apartado oculto "Enviar encuestas" (solo sandbox, solo con el permiso Enviar_Encuestas_Dashboard).
 * Elige una o varias encuestas y uno o varios correos; manda una llamada al servidor por correo.
 * Las reglas (dominio, tope por hora, permiso) las impone el servidor; aquí solo se ayuda a no equivocarse.
 */
export default class DashboardEnvio extends LightningElement {
    config; // { opciones, dominios, maxPorHora, remitente }
    errorConfig;
    seleccionadas = new Set();
    correos = []; // correos agregados (válidos)
    texto = ''; // lo que se está escribiendo
    avisoCorreos = ''; // correos descartados al agregar
    confirmando = false;
    enviando = false;
    progreso = '';
    resultados = []; // [{ correo, filas: [{ tipo, exito, mensaje, enlace }], error }]

    connectedCallback() {
        this.cargarConfiguracion();
    }

    async cargarConfiguracion() {
        this.errorConfig = undefined;
        try {
            this.config = await getConfiguracion();
        } catch (e) {
            this.errorConfig = mensajeDeError(e);
        }
    }

    /* ---------- encuestas ---------- */

    get grupos() {
        if (!this.config) return [];
        const porArea = new Map();
        this.config.opciones.forEach((o) => {
            if (!porArea.has(o.area)) porArea.set(o.area, []);
            porArea.get(o.area).push({
                valor: o.valor,
                marcada: this.seleccionadas.has(o.valor),
                clase: this.seleccionadas.has(o.valor) ? 'opcion marcada' : 'opcion'
            });
        });
        return Array.from(porArea, ([area, opciones]) => ({ area, opciones }));
    }

    get todasMarcadas() {
        return this.config ? this.seleccionadas.size === this.config.opciones.length : false;
    }

    manejarEncuesta(evento) {
        const valor = evento.target.dataset.valor;
        const siguiente = new Set(this.seleccionadas);
        if (evento.target.checked) siguiente.add(valor);
        else siguiente.delete(valor);
        this.seleccionadas = siguiente;
        this.confirmando = false;
    }

    manejarTodas(evento) {
        this.seleccionadas = evento.target.checked ? new Set(this.config.opciones.map((o) => o.valor)) : new Set();
        this.confirmando = false;
    }

    /* ---------- correos ---------- */

    get dominiosTexto() {
        return this.config ? this.config.dominios.map((d) => `@${d}`).join(', ') : '';
    }

    get listaCorreos() {
        return this.correos.map((c) => ({ correo: c, etiquetaQuitar: `Quitar ${c}` }));
    }

    get hayCorreos() {
        return this.correos.length > 0;
    }

    manejarTexto(evento) {
        this.texto = evento.target.value;
    }

    manejarTecla(evento) {
        if (evento.key === 'Enter' || evento.key === ',' || evento.key === ';') {
            evento.preventDefault();
            this.agregarCorreos();
        }
    }

    manejarAgregar() {
        this.agregarCorreos();
    }

    agregarCorreos() {
        const { validos, invalidos } = parsearCorreos(this.texto);
        const { permitidos, rechazados } = clasificarPorDominio(validos, this.config.dominios);
        const nuevos = permitidos.filter((c) => !this.correos.includes(c));
        this.correos = [...this.correos, ...nuevos];
        const descartados = [...invalidos, ...rechazados];
        this.avisoCorreos = descartados.length
            ? `No se agregaron: ${descartados.join(', ')}. Solo se aceptan correos de ${this.dominiosTexto}.`
            : '';
        this.texto = '';
        this.confirmando = false;
    }

    manejarQuitar(evento) {
        const quitar = evento.currentTarget.dataset.correo;
        this.correos = this.correos.filter((c) => c !== quitar);
        this.confirmando = false;
    }

    /* ---------- resumen y envío ---------- */

    get tiposElegidos() {
        return this.config ? this.config.opciones.map((o) => o.valor).filter((v) => this.seleccionadas.has(v)) : [];
    }

    get totalCorreosAEnviar() {
        return totalEnvios(this.tiposElegidos.length, this.correos.length);
    }

    get textoResumen() {
        return `${plural(this.tiposElegidos.length, 'encuesta', 'encuestas')} × ${plural(this.correos.length, 'persona', 'personas')} = ${plural(this.totalCorreosAEnviar, 'correo', 'correos')}`;
    }

    get excedeTope() {
        return this.config ? this.totalCorreosAEnviar > this.config.maxPorHora : false;
    }

    get textoTope() {
        return this.config ? `El tope es de ${this.config.maxPorHora} encuestas por hora entre todo el equipo.` : '';
    }

    get puedeRevisar() {
        return !this.enviando && this.tiposElegidos.length > 0 && this.correos.length > 0 && !this.excedeTope;
    }

    get botonRevisarDeshabilitado() {
        return !this.puedeRevisar;
    }

    get hayResultados() {
        return this.resultados.length > 0;
    }

    get textoRemitente() {
        return this.config ? `Se envían desde ${this.config.remitente}` : '';
    }

    manejarRevisar() {
        this.resultados = [];
        this.confirmando = true;
    }

    manejarCancelar() {
        this.confirmando = false;
    }

    async manejarConfirmar() {
        const tipos = this.tiposElegidos;
        const destinos = [...this.correos];
        this.confirmando = false;
        this.enviando = true;
        this.resultados = [];
        for (let i = 0; i < destinos.length; i++) {
            this.progreso = `Enviando a ${destinos[i]} (${i + 1} de ${destinos.length})…`;
            const resultado = { correo: destinos[i], filas: [], error: '' };
            try {
                // Una llamada por correo: cada una es su propia transacción en Salesforce.
                // eslint-disable-next-line no-await-in-loop
                const filas = await enviar({ tipos, correo: destinos[i] });
                resultado.filas = filas.map((f, n) => ({
                    key: `${destinos[i]}|${f.tipo}|${n}`,
                    tipo: f.tipo,
                    exito: f.exito,
                    estado: f.exito ? 'Enviada' : 'No se envió',
                    clase: f.exito ? 'fila ok' : 'fila falla',
                    mensaje: f.mensaje || '',
                    enlace: f.enlace || ''
                }));
            } catch (e) {
                resultado.error = mensajeDeError(e);
            }
            this.resultados = [...this.resultados, resultado];
        }
        this.enviando = false;
        this.progreso = '';
    }

    get resultadosVista() {
        return this.resultados.map((r) => ({
            ...r,
            key: r.correo,
            hayError: Boolean(r.error),
            enviadas: r.filas.filter((f) => f.exito).length,
            total: r.filas.length
        }));
    }

    get hayConfig() {
        return Boolean(this.config);
    }

    get hayErrorConfig() {
        return Boolean(this.errorConfig);
    }

    get cargandoConfig() {
        return !this.config && !this.errorConfig;
    }

    manejarReintentarConfig() {
        this.cargarConfiguracion();
    }
}