import { LightningElement } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import enviarPrueba from '@salesforce/apex/EncuestaPruebaController.enviarPrueba';

/**
 * Herramienta SOLO PARA SANDBOX: pide un correo y manda la encuesta de prueba de Mes 3 a ese buzón.
 * Toda la lógica y las protecciones (dominio, tope por hora, solo sandbox) viven en
 * `EncuestaPruebaController`; aquí solo se captura el correo y se muestra el resultado.
 */
export default class EncuestaPrueba extends LightningElement {
    correo = '';
    enviando = false;
    /** Último envío exitoso: { correo, enlace }. */
    resultado;
    /** Mensaje de error del servidor, ya redactado para la persona. */
    error = '';

    get textoBoton() {
        return this.enviando ? 'Enviando…' : 'Enviar prueba';
    }

    get botonDeshabilitado() {
        return this.enviando || !this.correo;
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
        if (!campo.reportValidity()) {
            return;
        }
        this.enviando = true;
        try {
            this.resultado = await enviarPrueba({ correo: this.correo });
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
