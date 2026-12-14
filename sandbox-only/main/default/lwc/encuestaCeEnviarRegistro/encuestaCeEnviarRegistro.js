import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import obtenerContexto from '@salesforce/apex/EncuestaCEEnviarRegistroController.obtenerContexto';
import enviar from '@salesforce/apex/EncuestaCEEnviarRegistroController.enviar';
import { etiquetaEstatus } from 'c/encuestaCeUtil';

/** Color de la insignia según el estatus (valor interno). */
const CLASE_ESTATUS = { Contestada: 'slds-theme_success', 'Sin respuesta': 'slds-theme_warning', Expirada: 'slds-theme_error' };

const FORMATO_FECHA = new Intl.DateTimeFormat('es-MX', { day: '2-digit', month: 'short', year: 'numeric' });

function fechaCorta(valor) {
    return valor ? FORMATO_FECHA.format(new Date(valor)) : '—';
}

function mensajeDe(error, porDefecto) {
    return error?.body?.message || porDefecto;
}

/**
 * Recuadro de las páginas de registro de Capacitación e Implementación: manda la encuesta de satisfacción que
 * corresponde a ese registro (Entorno+ o Evaluatest IA en una capacitación; Proyecto en una implementación). SOLO SANDBOX mientras no se decida cómo se enviará a clientes reales.
 *
 *  - Qué encuesta y con qué datos (contacto, especialista, tipo de sesión) lo decide `EncuestaCEEnviarRegistroController`;
 *    aquí solo se muestra y se captura el correo. El tema de Entorno+ lo contesta el cliente en la encuesta.
 *  - El correo viene del contacto de la capacitación y se puede cambiar antes de enviar.
 *  - Debajo se listan las encuestas ya enviadas de esta capacitación.
 */
export default class EncuestaCeEnviarRegistro extends LightningElement {
    @api recordId;

    contexto;
    cargando = true;
    errorCarga = '';
    correo = '';
    enviando = false;
    error = '';
    resultado;

    connectedCallback() {
        this.cargar();
    }

    async cargar() {
        try {
            this.contexto = await obtenerContexto({ registroId: this.recordId });
            this.correo = this.correo || this.contexto.correo || '';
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
        return this.enviando ? 'Enviando…' : 'Enviar encuesta';
    }
    get hayEnviadas() {
        return Boolean(this.contexto && this.contexto.enviadas.length);
    }
    get enviadas() {
        return this.contexto
            ? this.contexto.enviadas.map((e, i) => ({
                  clave: `${i}`,
                  titulo: e.referencia || e.tipo,
                  detalle: `${e.tipo} · enviada ${fechaCorta(e.fechaEnvio)}${e.fechaRespuesta ? ` · contestada ${fechaCorta(e.fechaRespuesta)}` : ''}`,
                  estatus: etiquetaEstatus(e.estatus),
                  claseEstatus: CLASE_ESTATUS[e.estatus] || ''
              }))
            : [];
    }

    // ---- Eventos -----------------------------------------------------------------

    manejarCorreo(event) {
        this.correo = event.target.value;
    }

    async enviar() {
        this.error = '';
        this.resultado = undefined;
        const campo = this.template.querySelector('lightning-input');
        if (campo && !campo.reportValidity()) {
            return;
        }
        this.enviando = true;
        try {
            this.resultado = await enviar({
                registroId: this.recordId,
                correo: this.correo
            });
            this.dispatchEvent(
                new ShowToastEvent({
                    title: 'Encuesta enviada',
                    message: `Revisa la bandeja de ${this.resultado.correo}.`,
                    variant: 'success'
                })
            );
            await this.cargar(); // refresca la lista de encuestas enviadas
        } catch (e) {
            this.error = mensajeDe(e, 'No se pudo enviar la encuesta.');
        } finally {
            this.enviando = false;
        }
    }
}
