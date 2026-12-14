import { LightningElement, api } from 'lwc';
import { zonaDe } from 'c/dashboardAnalytics';

const ANCHO = 600;
const ALTO = 240;
const M = { izq: 44, der: 16, arr: 14, aba: 32 };

/**
 * Gráfico de líneas en SVG.
 * puntos: [{ label, valor (número o null), n }]
 */
export default class DashboardLineChart extends LightningElement {
    @api puntos = [];
    @api minimo = 0;
    @api maximo = 10;
    @api marcas = [0, 2, 4, 6, 8, 10];
    @api color = '#5b6670';
    /** [{ desde, hasta, color, etiqueta }] zonas de estado, de menor a mayor. */
    @api zonas = [];
    @api unidad = '';
    @api descripcion = 'Gráfico de tendencia';

    get viewBox() {
        return `0 0 ${ANCHO} ${ALTO}`;
    }

    escalaY(valor) {
        const rango = this.maximo - this.minimo || 1;
        return M.arr + (1 - (valor - this.minimo) / rango) * (ALTO - M.arr - M.aba);
    }

    escalaX(indice, total) {
        const util = ANCHO - M.izq - M.der;
        return total <= 1 ? M.izq + util / 2 : M.izq + (util * indice) / (total - 1);
    }

    get bandas() {
        return this.zonas.map((z, i) => {
            const arriba = this.escalaY(z.hasta);
            const abajo = this.escalaY(z.desde);
            return { key: `z${i}`, y: arriba, alto: abajo - arriba, color: z.color };
        });
    }

    get leyenda() {
        return this.zonas
            .map((z, i) => ({ key: `l${i}`, etiqueta: z.etiqueta, estilo: `background:${z.color}` }))
            .reverse();
    }

    get lineas() {
        return this.marcas.map((m) => {
            const y = this.escalaY(m);
            return { key: `g${m}`, y, texto: String(m), yTexto: y + 4, esCero: m === 0 && this.minimo < 0 };
        });
    }

    get etiquetasX() {
        const total = this.puntos.length;
        return this.puntos.map((p, i) => ({ key: `x${i}`, x: this.escalaX(i, total), y: ALTO - 10, texto: p.label }));
    }

    get calculados() {
        const total = this.puntos.length;
        return this.puntos.map((p, i) => {
            const tiene = p.valor !== null && p.valor !== undefined;
            const zona = zonaDe(p.valor, this.zonas);
            return {
                relleno: zona ? zona.color : this.color,
                estado: zona ? zona.etiqueta : '',
                key: `p${i}`,
                tiene,
                x: this.escalaX(i, total),
                y: tiene ? this.escalaY(p.valor) : 0,
                titulo: tiene ? `${p.label}: ${p.valor}${this.unidad} · n=${p.n}${zona ? ` · ${zona.etiqueta}` : ''}` : `${p.label}: sin respuestas`
            };
        });
    }

    get segmentos() {
        const segmentos = [];
        let actual = [];
        this.calculados.forEach((p) => {
            if (p.tiene) {
                actual.push(p);
            } else if (actual.length) {
                segmentos.push(actual);
                actual = [];
            }
        });
        if (actual.length) segmentos.push(actual);
        return segmentos
            .filter((s) => s.length > 1)
            .map((s, i) => ({ key: `s${i}`, d: s.map((p, j) => `${j ? 'L' : 'M'}${p.x} ${p.y}`).join(' ') }));
    }

    get circulos() {
        return this.calculados.filter((p) => p.tiene);
    }

    get hayDatos() {
        return this.circulos.length > 0;
    }
}