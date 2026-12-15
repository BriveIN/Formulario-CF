import { LightningElement, api } from 'lwc';
import { zonaDe } from 'c/dashboardAnalytics';

/**
 * Barras horizontales. Si hay `zonas`, el color de cada barra es el de la zona de su valor
 * (representa el estado); si no, usa `color` (para conteos, que no tienen "bueno" o "malo").
 * items: [{ key, label, valor (número o null), detalle (texto opcional, p. ej. "n=5") }]
 */
export default class DashboardBarras extends LightningElement {
    @api items = [];
    @api maximo = 10;
    @api zonas = [];
    @api color = '#5b6670';
    @api sinDatos = 'Sin datos en este periodo.';

    get filas() {
        const tope = Number(this.maximo) || 1;
        return this.items.map((i) => {
            const tiene = i.valor !== null && i.valor !== undefined;
            const zona = tiene ? zonaDe(i.valor, this.zonas) : null;
            const ancho = tiene ? Math.max(2, Math.min(100, (i.valor / tope) * 100)) : 0;
            return {
                key: i.key,
                label: i.label,
                texto: tiene ? String(i.valor) : '—',
                detalle: i.detalle || (zona ? zona.etiqueta.split(' · ')[0] : ''),
                estilo: `width:${ancho}%;background:${zona ? zona.color : this.color}`
            };
        });
    }

    get hayDatos() {
        return this.items.some((i) => i.valor !== null && i.valor !== undefined);
    }
}