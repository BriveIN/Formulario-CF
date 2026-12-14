import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import LOGO_BRIVE from '@salesforce/resourceUrl/brive_logo';
import obtenerEncuesta from '@salesforce/apex/EncuestaCEController.obtenerEncuesta';
import { ESTADO } from 'c/encuestaCeUtil';

/** Pantallas que no son el formulario: lo que ve el cliente cuando el enlace no se puede contestar. */
const MENSAJES = {
    [ESTADO.CONTESTADA]: {
        eyebrow: 'Encuesta ya contestada',
        titulo: '¡Gracias por tu opinión!',
        detalle: 'Esta encuesta ya fue contestada y lo que nos compartiste ya llegó a nuestro equipo. Si necesitas cambiar algo, escríbele a tu especialista.',
        confirmacion: true
    },
    [ESTADO.EXPIRADA]: {
        eyebrow: 'Enlace vencido',
        titulo: 'Este enlace ya no está vigente',
        detalle: 'Pídele a tu especialista del Centro de Especialidad que te envíe uno nuevo.',
        confirmacion: false
    },
    [ESTADO.REEMPLAZADA]: {
        eyebrow: 'Enlace reemplazado',
        titulo: 'Este enlace fue reemplazado por uno más reciente',
        detalle: 'Te enviamos un correo nuevo con un enlace actualizado. Búscalo en tu bandeja y usa ese.',
        confirmacion: false
    },
    [ESTADO.NO_ENCONTRADA]: {
        eyebrow: 'No encontramos tu encuesta',
        titulo: 'Revisa tu enlace',
        detalle: 'Revisa que hayas abierto el enlace completo del correo.',
        confirmacion: false
    },
    [ESTADO.ERROR]: {
        eyebrow: 'Algo salió mal',
        titulo: 'No pudimos cargar la encuesta',
        detalle: 'Intenta de nuevo en unos minutos.',
        confirmacion: false
    }
};

/**
 * Contenedor de la encuesta de satisfacción express del Centro de Especialidad:
 *  1. Lee el token del parámetro `t` de la URL (o de la propiedad `token`, para pruebas).
 *  2. Pide la vista a Apex (`obtenerEncuesta`) y decide qué pantalla mostrar según el estado.
 *  3. Si el enlace está LISTA, dibuja la encuesta con `c-encuesta-ce-express`, que se encarga de todo el formulario y del envío.
 */
export default class EncuestaCeFormulario extends LightningElement {
    /** Token fijo para pruebas en páginas de aplicación; en el sitio llega por la URL. */
    @api token;

    estado = ESTADO.CARGANDO;
    vista;
    tokenCargado;

    urlLogo = LOGO_BRIVE;

    @wire(CurrentPageReference)
    leerUrl(pageRef) {
        const tokenUrl = pageRef?.state?.t;
        this.cargar(this.token || tokenUrl);
    }

    async cargar(token) {
        // El wire se re-ejecuta al navegar; no volver a pedir la misma encuesta.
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
            this.vista = vista;
            this.estado = vista.estado;
        } catch (error) {
            this.estado = ESTADO.ERROR;
        }
    }

    get cargando() {
        return this.estado === ESTADO.CARGANDO;
    }
    get mostrarExpress() {
        return this.estado === ESTADO.LISTA && Boolean(this.vista && this.vista.express);
    }
    /**
     * Toda pantalla que no sea cargando o la encuesta es un aviso. Así, un estado que este componente no conozca muestra el
     * aviso genérico en vez de una página en blanco: un cliente nunca debe ver la pantalla vacía.
     */
    get mostrarAviso() {
        return !this.cargando && !this.mostrarExpress;
    }
    get aviso() {
        return MENSAJES[this.estado] || MENSAJES[ESTADO.ERROR];
    }
}
