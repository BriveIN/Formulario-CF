import { LightningElement, api } from 'lwc';
import detalleExpress from '@salesforce/apex/EncuestaCEPanelController.detalleExpress';

const etiquetaDe = (v) => (v <= 2 ? 'Muy malo' : v <= 4 ? 'Malo' : v <= 6 ? 'Regular' : v <= 8 ? 'Bueno' : 'Excelente');

/**
 * Respuesta de una encuesta express tal como la contestó el cliente (como en la demo): la calificación, el embudo, todas las
 * opciones que vio con las que eligió marcadas, y el comentario. Se lee en vivo de la encuesta con `detalleExpress`.
 * Lo usan el panel interno y el bloque de la cuenta o la oportunidad.
 */
export default class EncuestaCeRespuestaExpress extends LightningElement {
    _encuestaId;
    @api
    get encuestaId() {
        return this._encuestaId;
    }
    set encuestaId(v) {
        if (v !== this._encuestaId) {
            this._encuestaId = v;
            this.cargar();
        }
    }

    d = null;
    cargando = true;
    error = '';
    consulta = 0;

    async cargar() {
        const n = ++this.consulta;
        this.cargando = true;
        this.error = '';
        this.d = null;
        try {
            const r = await detalleExpress({ encuestaId: this._encuestaId });
            if (n === this.consulta) this.d = r;
        } catch (e) {
            if (n === this.consulta) this.error = e?.body?.message || 'No pudimos cargar la respuesta.';
        } finally {
            if (n === this.consulta) this.cargando = false;
        }
    }

    get hayDatos() {
        return this.d !== null;
    }
    get contestada() {
        return this.d && this.d.calificacion !== null && this.d.calificacion !== undefined;
    }
    get sinRespuesta() {
        return this.hayDatos && !this.contestada;
    }
    get articulo() {
        return this.d.servicio === 'Capacitación' ? 'esta capacitación' : this.d.ejecucion === 'Proyecto' ? 'este proyecto' : 'esta implementación';
    }
    get lugar() {
        return this.d.servicio === 'Capacitación' ? 'Sesión' : this.d.ejecucion === 'Proyecto' ? 'Proyecto' : 'Implementación';
    }
    get cabecera() {
        return [this.d.servicio, this.d.solucion, this.d.empresa].filter(Boolean).join(' · ');
    }
    get prellenado() {
        const d = this.d;
        return [
            d.nombre ? `Contacto: ${d.nombre}` : null,
            d.referencia ? `${this.lugar}: ${d.referencia}` : null,
            d.responsable ? `Responsable: ${d.responsable}` : null,
            d.ejecucion ? `Tipo de ejecución: ${d.ejecucion}` : null,
            d.tipoServicio ? `Tipo de servicio: ${d.tipoServicio}` : null
        ]
            .filter(Boolean)
            .join(' · ');
    }
    get calificacion() {
        return this.d.calificacion;
    }
    get etiqueta() {
        return etiquetaDe(this.d.calificacion);
    }
    get clasePill() {
        const c = this.d.calificacion;
        return 'pill ' + (c >= 9 ? 'pill-verde' : c >= 7 ? 'pill-amarillo' : 'pill-rojo');
    }
    get preguntaCalificacion() {
        return `¿Qué tan satisfecho estás con ${this.d.responsable || 'tu especialista'} en ${this.articulo}?`;
    }
    get preguntaAspectos() {
        const c = this.d.calificacion;
        return c <= 6 ? '¿Qué podríamos mejorar?' : c <= 8 ? '¿Qué faltó para el 10?' : '¿Qué fue lo mejor?';
    }
    get numeros() {
        return Array.from({ length: 10 }, (_, i) => {
            const n = i + 1;
            return { n, clase: 'num' + (n === this.d.calificacion ? ' num-marcado' : '') };
        });
    }
    get aspectosEligidos() {
        return this.d.aspectos.filter((a) => a.elegido);
    }
    get opcionesAspectos() {
        return this.d.aspectos.map((a) => ({ clave: a.nombre, texto: a.nombre, clase: 'opt' + (a.elegido ? ' opt-marcada' : '') }));
    }
    get ningunAspecto() {
        return this.aspectosEligidos.length === 0;
    }
    get bloquesTemas() {
        return this.aspectosEligidos.map((a, i) => {
            const marcados = a.temas.filter((t) => t.elegido).length;
            return {
                clave: a.nombre,
                numero: `3.${i + 1}`,
                titulo: `Temas de «${a.nombre}» (hasta 2)${a.temas.length ? ` · ${marcados}/2` : ''}`,
                sinCatalogo: a.temas.length === 0,
                sinElegir: a.temas.length > 0 && marcados === 0,
                temas: a.temas.map((t) => ({ clave: a.nombre + '|' + t.texto, texto: t.texto, clase: 'opt' + (t.elegido ? ' opt-marcada' : '') }))
            };
        });
    }
    get comentario() {
        return this.d.comentario && this.d.comentario.trim() ? this.d.comentario.trim() : '';
    }
}
