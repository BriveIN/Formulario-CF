import { LightningElement, api } from 'lwc';
import {
    AREA_CLIENTES,
    COLOR_ALTO,
    COLOR_BAJO,
    COLOR_MEDIO,
    MUESTRA_MINIMA,
    ZONAS_CALIFICACION,
    cuentasPorHito,
    distribucionObjetivos,
    esContestada,
    rankingNecesidades,
    rankingProximosPasos,
    tendenciaHitos,
    tendenciaPreguntas,
    zonaDe
} from 'c/dashboardAnalytics';

const MAX_RANKING = 6;

export default class DashboardAcompanamiento extends LightningElement {
    /** Registros del periodo actual, ya filtrados (cualquier área; aquí solo se usa Clientes Felices). */
    @api registros = [];

    zonasCalificacion = ZONAS_CALIFICACION;
    marcasHitos = [0, 2, 4, 6, 8, 10];

    get clientes() {
        return this.registros.filter((r) => r.area === AREA_CLIENTES);
    }

    get hayRespuestas() {
        return this.clientes.some(esContestada);
    }

    get hitos() {
        return tendenciaHitos(this.clientes);
    }

    get puntosHitos() {
        return this.hitos.map((h) => ({ label: h.etapa, valor: h.valor, n: h.n }));
    }

    get barrasPregunta() {
        const datos = tendenciaPreguntas(this.clientes);
        const armar = (campo, campoN) =>
            datos.map((d) => ({
                key: `${campo}${d.etapa}`,
                label: d.etapa,
                valor: d[campo],
                detalle: d[campoN] ? `n=${d[campoN]}` : ''
            }));
        return { sesion: armar('sesion', 'sesionN'), ejecutivo: armar('ejecutivo', 'ejecutivoN') };
    }

    get barrasSesion() {
        return this.barrasPregunta.sesion;
    }

    get barrasEjecutivo() {
        return this.barrasPregunta.ejecutivo;
    }

    get objetivos() {
        return distribucionObjetivos(this.clientes)
            .filter((d) => d.n > 0)
            .map((d) => ({
                key: d.etapa,
                label: d.etapa,
                n: d.n,
                segmentos: [
                    { key: 'si', nombre: 'Sí', pct: d.si, color: COLOR_ALTO },
                    { key: 'parcial', nombre: 'Parcialmente', pct: d.parcial, color: COLOR_MEDIO },
                    { key: 'no', nombre: 'No', pct: d.no, color: COLOR_BAJO }
                ]
            }));
    }

    get hayObjetivos() {
        return this.objetivos.length > 0;
    }

    itemsRanking(lista) {
        return lista.slice(0, MAX_RANKING).map((x) => ({ key: x.etiqueta, label: x.etiqueta, valor: x.cantidad, detalle: '' }));
    }

    get necesidades() {
        return this.itemsRanking(rankingNecesidades(this.clientes));
    }

    get proximosPasos() {
        return this.itemsRanking(rankingProximosPasos(this.clientes));
    }

    get maximoNecesidades() {
        return Math.max(1, ...this.necesidades.map((x) => x.valor));
    }

    get maximoProximosPasos() {
        return Math.max(1, ...this.proximosPasos.map((x) => x.valor));
    }

    get cuentas() {
        return cuentasPorHito(this.clientes).map((c) => ({
            cuenta: c.cuenta,
            estado: c.actual.texto,
            estiloEstado: `background:${c.actual.color}`,
            hitos: c.hitos.map((h) => {
                const zona = zonaDe(h.valor, ZONAS_CALIFICACION);
                const pequena = h.n > 0 && h.n < MUESTRA_MINIMA;
                return {
                    key: h.etapa,
                    texto: h.valor === null ? '—' : h.valor.toFixed(1),
                    n: h.n ? `n=${h.n}` : '',
                    estilo: zona && !pequena ? `background:${zona.color}` : 'background:#c5cacf',
                    titulo: zona ? `${zona.etiqueta}${pequena ? ' · muestra pequeña' : ''}` : 'Sin respuesta',
                    tieneValor: h.valor !== null
                };
            })
        }));
    }
}