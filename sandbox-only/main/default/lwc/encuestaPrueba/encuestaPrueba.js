import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import enviarPrueba from '@salesforce/apex/EncuestaPruebaController.enviarPrueba';
import enviarPruebaCE from '@salesforce/apex/EncuestaCEEnviarController.enviarPrueba';

/**
 * Encuestas que se pueden mandar de prueba. `mes3` es la de Clientes Felices (EncuestaPruebaController, de este
 * proyecto); las demás son las del Centro de Especialidad (EncuestaCEEnviarController, del proyecto Encuestas-CE:
 * ese proyecto tiene que estar desplegado en el sandbox para que esta pantalla compile).
 */
const ENCUESTAS = [
    {
        value: 'mes3',
        label: 'Clientes Felices · Mes 3',
        detalle: 'Cumplimiento de objetivos. El correo sale de clientesfelices@brivesoluciones.com con la plantilla PA_Mes_3_Prueba.'
    },
    {
        value: 'Capacitación Entorno+',
        label: 'Centro de Especialidad · Capacitación Entorno+',
        detalle: 'Sesiones y capacitaciones de Entorno+. Especialista, tipo de sesión y tema salen de una capacitación de ejemplo.'
    },
    {
        value: 'Evaluatest IA',
        label: 'Centro de Especialidad · Evaluatest IA',
        detalle: 'Sesiones de Evaluatest IA. El cliente elige al especialista y la sesión.'
    },
    {
        value: 'Proyecto',
        label: 'Centro de Especialidad · Proyecto',
        detalle: 'Proyectos de cualquier solución. El cliente elige la solución y al especialista.'
    }
];

/**
 * Herramienta SOLO PARA SANDBOX: elige una encuesta, pide un correo y manda la encuesta de prueba a ese buzón.
 * Toda la lógica y las protecciones (dominio, tope por hora, solo sandbox) viven en los controladores de Apex;
 * aquí solo se captura la elección y el correo, y se muestra el resultado.
 */
export default class EncuestaPrueba extends LightningElement {
    opciones = ENCUESTAS.map(({ value, label }) => ({ value, label }));
    encuesta = 'mes3';
    correo = '';
    enviando = false;
    /** Último envío exitoso: { correo, enlace }. */
    resultado;
    /** Mensaje de error del servidor, ya redactado para la persona. */
    error = '';

    get detalleEncuesta() {
        return ENCUESTAS.find((e) => e.value === this.encuesta).detalle;
    }

    get etiquetaEncuesta() {
        return ENCUESTAS.find((e) => e.value === this.encuesta).label;
    }

    get textoBoton() {
        return this.enviando ? 'Enviando…' : 'Enviar prueba';
    }

    get botonDeshabilitado() {
        return this.enviando || !this.correo;
    }

    manejarEncuesta(event) {
        this.encuesta = event.detail.value;
        this.error = '';
        this.resultado = undefined;
    }

    manejarCambio(event) {
        this.correo = event.target.value;
    }

    /** Enter dentro del campo también envía. */
    manejarTecla(event) {
        if (event.key === 'Enter' && !this.botonDeshabilitado) {
            this.enviar();
        }
    }

    async enviar() {
        this.error = '';
        this.resultado = undefined;
        // El campo valida el formato de correo del navegador antes de molestar al servidor.
        const campo = this.template.querySelector('lightning-input');
        if (campo && !campo.reportValidity()) {
            return;
        }
        this.enviando = true;
        try {
            this.resultado =
                this.encuesta === 'mes3'
                    ? await enviarPrueba({ correo: this.correo })
                    : await enviarPruebaCE({ tipo: this.encuesta, correo: this.correo });
            this.dispatchEvent(
                new ShowToastEvent({ title: 'Prueba enviada', message: `Revisa la bandeja de ${this.resultado.correo}.`, variant: 'success' })
            );
        } catch (e) {
            // Los errores esperados llegan como AuraHandledException con mensaje legible.
            this.error = e?.body?.message || 'No se pudo enviar la prueba.';
        } finally {
            this.enviando = false;
        }
    }
}
