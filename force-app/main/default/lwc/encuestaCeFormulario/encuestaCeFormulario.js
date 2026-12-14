import { LightningElement, api, wire } from 'lwc';
import { CurrentPageReference } from 'lightning/navigation';
import LOGO_BRIVE from '@salesforce/resourceUrl/brive_logo';
import obtenerEncuesta from '@salesforce/apex/EncuestaCEController.obtenerEncuesta';
import enviarRespuestas from '@salesforce/apex/EncuestaCEController.enviarRespuestas';
import {
    ESTADO,
    tituloDe,
    introduccionDe,
    respuestasIniciales,
    codigosVisibles,
    validar,
    armarEnvio
} from 'c/encuestaCeUtil';

/** Mensajes de las pantallas que no son el formulario. */
const MENSAJES = {
    [ESTADO.CONTESTADA]: {
        titulo: 'Esta encuesta ya fue contestada',
        detalle: 'Gracias por tu tiempo. Si necesitas cambiar algo, escríbele a tu consultor.'
    },
    [ESTADO.EXPIRADA]: {
        titulo: 'Este enlace ya no está vigente',
        detalle: 'Pídele a tu consultor del Centro de Especialidad que te envíe uno nuevo.'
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
 * Contenedor de la encuesta de satisfacción del Centro de Especialidad. Flujo:
 *  1. Lee el token del parámetro `t` de la URL (o de la propiedad `token`, para pruebas).
 *  2. Pide la vista a Apex (`obtenerEncuesta`) y decide qué pantalla mostrar según el estado.
 *  3. Si el enlace está LISTA, dibuja las preguntas visibles con `c-encuesta-ce-pregunta`.
 *  4. Al enviar valida (espejo de las reglas del servidor), manda a Apex y muestra el resultado.
 *
 * La lógica de visibilidad y validación vive en `c/encuestaCeUtil`; aquí solo se coordina estado y llamadas.
 */
export default class EncuestaCeFormulario extends LightningElement {
    /** Token fijo para pruebas en páginas de aplicación; en el sitio llega por la URL. */
    @api token;

    estado = ESTADO.CARGANDO;
    tipo;
    preguntas = [];
    respuestas = {};
    errores = {};
    mensajeGeneral = '';
    enviando = false;

    tokenCargado;
    /** Tras un envío con errores, en el próximo render se lleva la vista al primero. */
    irAlPrimerError = false;

    urlLogo = LOGO_BRIVE;

    @wire(CurrentPageReference)
    leerUrl(pageRef) {
        const tokenUrl = pageRef?.state?.t;
        this.cargar(this.token || tokenUrl);
    }

    // ---- Carga -------------------------------------------------------------------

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
            this.estado = vista.estado;
            if (vista.estado === ESTADO.LISTA) {
                this.tipo = vista.tipo;
                this.preguntas = vista.preguntas;
                this.respuestas = respuestasIniciales(vista.preguntas);
            }
        } catch (error) {
            this.estado = ESTADO.ERROR;
        }
    }

    // ---- Datos para la plantilla -------------------------------------------------

    get cargando() {
        return this.estado === ESTADO.CARGANDO;
    }
    get mostrarFormulario() {
        return this.estado === ESTADO.LISTA;
    }
    get enviada() {
        return this.estado === ESTADO.ENVIADA;
    }
    /**
     * Toda pantalla que no sea cargando, formulario o gracias es un aviso. Así, un estado que este componente no
     * conozca (p. ej. si el servidor agrega uno nuevo y el sitio aún no se republica) muestra el aviso genérico en
     * vez de una página en blanco: un cliente nunca debe ver la pantalla vacía.
     */
    get mostrarAviso() {
        return !this.cargando && !this.mostrarFormulario && !this.enviada;
    }
    get aviso() {
        return MENSAJES[this.estado] || MENSAJES[ESTADO.ERROR];
    }
    get titulo() {
        return tituloDe(this.tipo);
    }
    get introduccion() {
        return introduccionDe(this.tipo);
    }
    /** Preguntas visibles con su valor y error ya resueltos (la plantilla no evalúa expresiones). */
    get preguntasVisibles() {
        const visibles = codigosVisibles(this.preguntas, this.respuestas);
        return this.preguntas
            .filter((p) => visibles.has(p.codigo))
            .map((p) => ({
                pregunta: p,
                codigo: p.codigo,
                valor: this.respuestas[p.codigo],
                error: this.errores[p.codigo] || '',
                // El atributo solo existe cuando hay error: sirve para localizar el primero.
                marcaError: this.errores[p.codigo] ? 'true' : null
            }));
    }
    get textoBoton() {
        return this.enviando ? 'Enviando…' : 'Enviar respuestas';
    }
    get tieneMensajeGeneral() {
        return Boolean(this.mensajeGeneral);
    }

    renderedCallback() {
        if (!this.irAlPrimerError) {
            return;
        }
        this.irAlPrimerError = false;
        const primera = this.template.querySelector('c-encuesta-ce-pregunta[data-con-error]');
        if (primera) {
            primera.scrollIntoView({ block: 'center' });
            primera.enfocar();
        }
    }

    // ---- Eventos -----------------------------------------------------------------

    manejarCambio(event) {
        const { codigo, valor } = event.detail;
        this.respuestas = { ...this.respuestas, [codigo]: valor };
        if (this.errores[codigo]) {
            const { [codigo]: _quitado, ...restantes } = this.errores;
            this.errores = restantes;
        }
    }

    async manejarEnvio(event) {
        event.preventDefault();
        if (this.enviando) {
            return;
        }
        this.mensajeGeneral = '';
        this.errores = validar(this.preguntas, this.respuestas);
        if (Object.keys(this.errores).length) {
            this.mensajeGeneral = 'Revisa las preguntas marcadas.';
            this.irAlPrimerError = true;
            return;
        }

        this.enviando = true;
        try {
            const resultado = await enviarRespuestas({
                token: this.tokenCargado,
                respuestas: armarEnvio(this.preguntas, this.respuestas)
            });
            if (resultado.exito) {
                this.estado = ESTADO.ENVIADA;
            } else {
                this.errores = resultado.errores || {};
                this.mensajeGeneral = resultado.mensaje || 'No pudimos guardar tus respuestas.';
                this.irAlPrimerError = true;
            }
        } catch (error) {
            this.mensajeGeneral = 'No pudimos guardar tus respuestas. Intenta de nuevo.';
        } finally {
            this.enviando = false;
        }
    }
}
