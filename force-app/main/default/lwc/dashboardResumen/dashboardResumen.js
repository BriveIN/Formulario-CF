import { LightningElement, api } from 'lwc';
import {
    AREA_CLIENTES,
    AREA_ESPECIALIDAD,
    MUESTRA_MINIMA,
    ZONAS_CALIFICACION,
    casosParaAtender,
    diferencia,
    formatearCambio,
    formatearFecha,
    direccion,
    pendientesDeSeguimiento,
    resumenPorTipo,
    resumenEspecialista,
    resumenRecomendacion,
    resumenRespuesta,
    tendenciaMensual,
    textoPuntaje,
    tiempoRespuesta
} from 'c/dashboardAnalytics';

const ICONOS = { up: 'utility:arrowup', down: 'utility:arrowdown', neutral: 'utility:dash' };

export default class DashboardResumen extends LightningElement {
    /** Registros del periodo actual, ya filtrados. */
    @api registros = [];
    /** Registros del periodo anterior, ya filtrados (para comparar). */
    @api anteriores = [];
    /** [{ key: 'AAAA-MM', label: 'Nov' }] */
    @api meses = [];
    @api area = 'all';

    zonasRecomendacion = ZONAS_CALIFICACION;
    zonasCalificacion = ZONAS_CALIFICACION;
    marcasRecomendacion = [0, 2, 4, 6, 8, 10];
    marcasCalificacion = [0, 2, 4, 6, 8, 10];

    get recomendacion() {
        return resumenRecomendacion(this.registros);
    }
    get especialista() {
        return resumenEspecialista(this.registros);
    }
    get respuesta() {
        return resumenRespuesta(this.registros);
    }

    get tarjetas() {
        const rec = this.recomendacion;
        const esp = this.especialista;
        const res = this.respuesta;
        const seguimientos = pendientesDeSeguimiento(this.registros).length;

        const cambioRec = diferencia(rec.valor, resumenRecomendacion(this.anteriores).valor, 1);
        const cambioEsp = diferencia(esp.valor, resumenEspecialista(this.anteriores).valor, 1);
        const cambioRes = diferencia(res.valor, resumenRespuesta(this.anteriores).valor);

        return [
            this.tarjeta('rec', 'Recomendación (acompañamiento)', rec.valor === null ? '—' : `${rec.valor.toFixed(1)}/10`,
                `n=${rec.n} respuestas · Mes 3, 6 y 9`, rec.n, formatearCambio(cambioRec, 'vs. periodo anterior'), direccion(cambioRec), 'utility:graph'),
            this.tarjeta('esp', 'Calificación del especialista', esp.valor === null ? '—' : `${esp.valor.toFixed(1)}/10`,
                `n=${esp.n} encuestas de satisfacción`, esp.n, formatearCambio(cambioEsp, 'vs. periodo anterior'), direccion(cambioEsp), 'utility:favorite'),
            this.tarjeta('res', 'Tasa de respuesta', res.valor === null ? '—' : `${res.valor}%`,
                `${res.contestadas} de ${res.enviadas} enviadas · sin reemplazadas`, res.enviadas, formatearCambio(cambioRes, 'pp vs. periodo anterior'), direccion(cambioRes), 'utility:comments'),
            {
                key: 'seg',
                etiqueta: 'Por dar seguimiento',
                valor: String(seguimientos).padStart(2, '0'),
                detalle: 'Detractores y calificaciones bajas',
                pequena: false,
                tendencia: seguimientos ? 'Revisar casos recientes' : 'Sin alertas abiertas',
                icono: ICONOS[seguimientos ? 'down' : 'neutral'],
                iconoTarjeta: 'utility:target',
                clase: 'tarjeta tarjeta-aviso',
                claseTendencia: `tendencia ${seguimientos ? 'down' : 'neutral'}`
            }
        ];
    }

    tarjeta(key, etiqueta, valor, detalle, n, tendencia, dir, iconoTarjeta) {
        return {
            key,
            etiqueta,
            valor,
            detalle,
            pequena: n > 0 && n < MUESTRA_MINIMA,
            tendencia,
            icono: ICONOS[dir],
            iconoTarjeta,
            clase: 'tarjeta',
            claseTendencia: `tendencia ${dir}`
        };
    }

    get tiempo() {
        const t = tiempoRespuesta(this.registros);
        return t === null ? '—' : `${t.toFixed(1)} días`;
    }

    get tendencia() {
        return tendenciaMensual(this.registros, this.meses);
    }
    get puntosRecomendacion() {
        return this.tendencia.map((t) => ({ label: t.label, valor: t.recomendacion, n: t.recomendacionN }));
    }
    get puntosCalificacion() {
        return this.tendencia.map((t) => ({ label: t.label, valor: t.calificacion, n: t.calificacionN }));
    }

    get mostrarRecomendacion() {
        return this.area !== AREA_ESPECIALIDAD && this.recomendacion.n > 0;
    }
    get mostrarCalificacion() {
        return this.area !== AREA_CLIENTES && this.especialista.n > 0;
    }

    get tipos() {
        return resumenPorTipo(this.registros).map((t) => ({
            key: t.tipo,
            tipo: t.tipo,
            area: t.area,
            enviadas: t.enviadas,
            contestadas: t.contestadas,
            tasa: t.tasa === null ? '—' : `${t.tasa}%`,
            medida: t.medida,
            valor: t.valor === null ? '—' : t.valor.toFixed(1),
            n: `n=${t.n}`,
            pequena: t.n > 0 && t.n < MUESTRA_MINIMA,
            estilo: `background:${t.color}`,
            estado: t.estado
        }));
    }

    get hayTipos() {
        return this.tipos.length > 0;
    }

    get casos() {
        return casosParaAtender(this.registros).map((r) => ({
            id: r.id,
            cuenta: r.cuenta || 'Sin cuenta',
            estatus: r.estatus,
            detalle: [r.definicion, r.especialista, formatearFecha(r.fecha)].filter(Boolean).join(' · '),
            puntaje: textoPuntaje(r),
            etiquetaBoton: `Revisar encuesta de ${r.cuenta || 'cuenta sin nombre'}`
        }));
    }
    get hayCasos() {
        return this.casos.length > 0;
    }
    get totalCasos() {
        return String(this.casos.length).padStart(2, '0');
    }

    manejarRevisar(evento) {
        this.dispatchEvent(new CustomEvent('abrirencuesta', { detail: { id: evento.currentTarget.dataset.id } }));
    }
}