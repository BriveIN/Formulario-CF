import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import obtenerEncuesta from '@salesforce/apex/EncuestaController.obtenerEncuesta';
import enviarRespuestas from '@salesforce/apex/EncuestaController.enviarRespuestas';

const ESTADO = {
    CARGANDO: 'CARGANDO',
    LISTA: 'LISTA',
    CONTESTADA: 'CONTESTADA',
    EXPIRADA: 'EXPIRADA',
    REEMPLAZADA: 'REEMPLAZADA',
    NO_ENCONTRADA: 'NO_ENCONTRADA',
    ERROR: 'ERROR'
};

const MENSAJES = {
    [ESTADO.CONTESTADA]: {
        ok: true,
        titulo: 'Esta encuesta ya fue contestada',
        detalle: 'Gracias por tu tiempo. Si necesitas cambiar algo, escríbele a tu ejecutivo.'
    },
    [ESTADO.EXPIRADA]: {
        titulo: 'Este enlace ya no está vigente',
        detalle: 'Pídele a tu ejecutivo que te envíe uno nuevo.'
    },
    [ESTADO.REEMPLAZADA]: {
        titulo: 'Este enlace fue reemplazado por uno más reciente',
        detalle: 'Te enviamos un correo nuevo con un enlace actualizado. Búscalo en tu bandeja y usa ese.'
    },
    [ESTADO.NO_ENCONTRADA]: {
        titulo: 'No encontramos esta encuesta',
        detalle: 'Revisa que hayas abierto el enlace completo del correo.'
    },
    [ESTADO.ERROR]: {
        titulo: 'Algo salió mal',
        detalle: 'No pudimos cargar la encuesta. Intenta de nuevo en unos minutos.'
    }
};

/**
 * Contenedor ÚNICO de todas las encuestas (Mes 3, 6, 9, Proyecto...). Lee el token de `?t=`, pide a Apex la definición
 * (preguntas, textos y datos del cliente) y se la entrega a `c-encuesta-pasos`, que solo presenta y recoge respuestas.
 * Qué encuesta es y qué preguntas tiene lo decide el servidor según el token; aquí no hay nada específico de una encuesta.
 */
export default class EncuestaFormulario extends LightningElement {
    /** Token fijo para pruebas en páginas de aplicación; en el sitio llega por la URL. */
    @api token;

    estado = ESTADO.CARGANDO;
    definicion;
    cliente;
    enviando = false;
    enviada = false;
    errorEnvio = '';
    erroresServidor = {};
    tokenCargado;

    @wire(CurrentPageReference)
    leerUrl(pageRef) {
        this.cargar(this.token || pageRef?.state?.t);
    }

    async cargar(token) {
        if (!token) {
            if (this.tokenCargado === undefined) {
                this.estado = ESTADO.NO_ENCONTRADA;
            }
            return;
        }
        if (token === this.tokenCargado) {
            return;
        }
        this.tokenCargado = token;
        this.estado = ESTADO.CARGANDO;
        try {
            const vista = await obtenerEncuesta({ token });
            this.estado = vista.estado;
            if (vista.estado === ESTADO.LISTA) {
                this.definicion = vista.definicion;
                this.cliente = vista.cliente;
            }
        } catch (error) {
            this.estado = ESTADO.ERROR;
        }
    }

    get cargando() {
        return this.estado === ESTADO.CARGANDO;
    }
    /**
     * Aviso que se muestra en lugar de la encuesta. Cualquier estado desconocido cae en el aviso genérico:
     * un cliente nunca ve la página en blanco. Es null mientras carga o cuando la encuesta está lista.
     */
    get aviso() {
        if (this.cargando || this.estado === ESTADO.LISTA) {
            return null;
        }
        return MENSAJES[this.estado] || MENSAJES[ESTADO.ERROR];
    }

    async manejarEnvio(event) {
        if (this.enviando) {
            return;
        }
        const { nombre, respuestas } = event.detail;
        this.enviando = true;
        this.errorEnvio = '';
        this.erroresServidor = {};
        try {
            const resultado = await enviarRespuestas({
                token: this.tokenCargado,
                respuestasJson: JSON.stringify(respuestas),
                nombre
            });
            if (resultado.exito) {
                this.enviada = true;
            } else {
                // Con errores por pregunta, el formulario lleva al cliente a la pantalla afectada y lo explica ahí.
                this.erroresServidor = resultado.errores || {};
                this.errorEnvio = Object.keys(this.erroresServidor).length ? '' : resultado.mensaje || 'No pudimos guardar tus respuestas.';
            }
        } catch (error) {
            this.errorEnvio = 'No pudimos guardar tus respuestas. Intenta de nuevo.';
        } finally {
            this.enviando = false;
        }
    }
}
