import { LightningElement, api } from 'lwc';
import {
    MUESTRA_MINIMA,
    ZONAS_CALIFICACION,
    calificacionPorSolucion,
    formatearCambio,
    matrizTemas,
    temasDeAspecto,
    zonaDe
} from 'c/dashboardAnalytics';

const NIVELES = 4;

export default class DashboardTemas extends LightningElement {
    /** Registros del periodo actual, ya filtrados. */
    @api registros = [];
    /** Registros del periodo anterior, ya filtrados (para comparar). */
    @api anteriores = [];

    zonasCalificacion = ZONAS_CALIFICACION;
    elegido; // aspecto seleccionado

    get matriz() {
        return matrizTemas(this.registros);
    }

    get hayRespuestas() {
        return this.matriz.totalEncuestas > 0;
    }

    get hayAspectos() {
        return this.matriz.aspectos.length > 0;
    }

    get textoMenciones() {
        const m = this.matriz;
        return `${m.totalMenciones} menciones en ${m.totalEncuestas} encuestas de satisfacción contestadas`;
    }

    /** El aspecto elegido; si ya no existe con los filtros, el más mencionado. */
    get aspectoActivo() {
        const aspectos = this.matriz.aspectos;
        return aspectos.find((a) => a.aspecto === this.elegido)?.aspecto || aspectos[0]?.aspecto;
    }

    get columnas() {
        return this.matriz.soluciones.map((s) => ({ key: s, nombre: s }));
    }

    get filas() {
        const m = this.matriz;
        const maximo = Math.max(1, ...m.aspectos.flatMap((a) => Object.values(a.conteos)));
        return m.aspectos.map((a) => {
            const activa = a.aspecto === this.aspectoActivo;
            const zona = zonaDe(a.promedio, ZONAS_CALIFICACION);
            return {
                aspecto: a.aspecto,
                total: a.total,
                clase: activa ? 'fila activa' : 'fila',
                presionado: activa ? 'true' : 'false',
                promedio: a.promedio === null ? '—' : a.promedio.toFixed(1),
                estiloEstado: `background:${zona ? zona.color : '#c5cacf'}`,
                tituloEstado: zona ? zona.etiqueta : 'Sin calificación',
                celdas: m.soluciones.map((sol) => {
                    const cantidad = a.conteos[sol] || 0;
                    const nivel = cantidad ? Math.max(1, Math.ceil((cantidad / maximo) * NIVELES)) : 0;
                    return {
                        key: `${a.aspecto}|${sol}`,
                        cantidad,
                        clase: `celda nivel-${nivel}`,
                        etiqueta: `${a.aspecto}, ${sol}: ${cantidad} ${cantidad === 1 ? 'mención' : 'menciones'}`
                    };
                })
            };
        });
    }

    get leyenda() {
        return [1, 2, 3, 4].map((n) => ({ key: `n${n}`, clase: `muestra nivel-${n}` }));
    }

    get temas() {
        const lista = temasDeAspecto(this.registros, this.aspectoActivo).slice(0, 8);
        return lista.map((t) => ({ key: t.etiqueta, label: t.etiqueta, valor: t.cantidad, detalle: '' }));
    }

    get maximoTemas() {
        return Math.max(1, ...this.temas.map((t) => t.valor));
    }

    get porSolucion() {
        return calificacionPorSolucion(this.registros, this.anteriores).map((s) => ({
            key: s.solucion,
            label: s.solucion,
            valor: s.promedio,
            detalle: [`n=${s.n}`, s.tendencia === null ? '' : formatearCambio(s.tendencia, ''), s.n < MUESTRA_MINIMA ? 'muestra pequeña' : '']
                .filter(Boolean)
                .join(' · ')
        }));
    }

    manejarSeleccion(evento) {
        this.elegido = evento.currentTarget.dataset.aspecto;
    }
}