import { LightningElement, api } from 'lwc';

/**
 * Barras apiladas al 100 %.
 * items: [{ key, label, n, segmentos: [{ key, nombre, pct, color }] }]
 */
export default class DashboardApilada extends LightningElement {
    @api items = [];

    get filas() {
        return this.items.map((i) => ({
            key: i.key,
            label: i.label,
            detalle: `n=${i.n}`,
            segmentos: i.segmentos
                .filter((s) => s.pct > 0)
                .map((s) => ({
                    key: s.key,
                    texto: s.pct >= 12 ? `${s.pct}%` : '',
                    titulo: `${s.nombre}: ${s.pct}%`,
                    estilo: `width:${s.pct}%;background:${s.color}`
                }))
        }));
    }

    get leyenda() {
        const primera = this.items[0];
        return primera ? primera.segmentos.map((s) => ({ key: s.key, nombre: s.nombre, estilo: `background:${s.color}` })) : [];
    }
}