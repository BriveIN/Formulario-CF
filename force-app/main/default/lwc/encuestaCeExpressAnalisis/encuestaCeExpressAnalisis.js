import { LightningElement, api } from 'lwc';
import listarExpress from '@salesforce/apex/EncuestaCEPanelController.listarExpress';

const PERIODOS = [
    { valor: '30', etiqueta: 'Últimos 30 días' },
    { valor: '90', etiqueta: 'Últimos 90 días' },
    { valor: '365', etiqueta: 'Último año' }
];
const EJECUCIONES = ['Implementación', 'Proyecto'];
/** Palabras que no dicen nada del servicio (artículos, conectores y elogios genéricos). */
const VACIAS = new Set(
    'de la el los las un una y en que se a con por para fue muy más mas del al lo su sus es me nos les todo todos todas hay como pero sin ya sobre fueron ser era eran mejorar reforzar bien gracias buen buena bueno'.split(' ')
);

/** Cuenta cuántas veces aparece cada clave y regresa [{clave, n}] de mayor a menor. */
function contar(claves) {
    const m = new Map();
    claves.forEach((c) => m.set(c, (m.get(c) || 0) + 1));
    return [...m.entries()].map(([clave, n]) => ({ clave, n })).sort((a, b) => b.n - a.n || a.clave.localeCompare(b.clave, 'es'));
}

/**
 * Análisis de las encuestas express contestadas (propuesta 2): promedio y semáforo, qué aspectos y temas se eligen cuando
 * la calificación es baja (1–8) y cuando es alta (9–10), y los comentarios recientes. Se alimenta de `listarExpress`.
 */
export default class EncuestaCeExpressAnalisis extends LightningElement {
    _origen = 'Capacitación';
    @api
    get origen() {
        return this._origen;
    }
    set origen(v) {
        if (v !== this._origen) {
            this._origen = v;
            this.ejecucion = '';
            this.solucion = '';
            this.responsable = '';
            this.cargar();
        }
    }

    dias = '90';
    ejecucion = '';
    solucion = '';
    responsable = '';
    filas = [];
    todas = [];
    cargando = true;
    error = '';
    consulta = 0;

    connectedCallback() {
        this.cargar();
    }

    async cargar() {
        const n = ++this.consulta;
        this.cargando = true;
        this.error = '';
        try {
            const datos = await listarExpress({
                origen: this._origen,
                ejecucion: this.ejecucion,
                dias: Number(this.dias),
                solucion: this.solucion,
                responsable: this.responsable
            });
            if (n === this.consulta) {
                // Sin calificación no hay nada que analizar (respuestas vacías del formulario anterior).
                const validas = datos.filter((d) => d.calificacion !== null && d.calificacion !== undefined);
                this.filas = validas;
                // Las listas de solución y especialista se arman con lo que trae la búsqueda sin esos dos filtros.
                if (!this.solucion && !this.responsable) this.todas = validas;
            }
        } catch (e) {
            if (n === this.consulta) this.error = e?.body?.message || 'No se pudo cargar el análisis.';
        } finally {
            if (n === this.consulta) this.cargando = false;
        }
    }

    // ---- Filtros -----------------------------------------------------------------

    get opcionesPeriodo() {
        return PERIODOS.map((p) => ({ ...p, elegida: p.valor === this.dias }));
    }
    get mostrarEjecucion() {
        return this._origen === 'Implementación';
    }
    get opcionesEjecucion() {
        return EJECUCIONES.map((v) => ({ valor: v, elegida: v === this.ejecucion }));
    }
    get opcionesSolucion() {
        const sol = [...new Set(this.todas.map((f) => f.solucion).filter(Boolean))].sort((a, b) => a.localeCompare(b, 'es'));
        return sol.map((v) => ({ valor: v, elegida: v === this.solucion }));
    }
    get opcionesResponsable() {
        const r = [...new Set(this.todas.map((f) => f.responsable).filter(Boolean))].sort((a, b) => a.localeCompare(b, 'es'));
        return r.map((v) => ({ valor: v, elegida: v === this.responsable }));
    }
    cambiarPeriodo(e) {
        this.dias = e.target.value;
        this.cargar();
    }
    cambiarEjecucion(e) {
        this.ejecucion = e.target.value;
        this.cargar();
    }
    cambiarSolucion(e) {
        this.solucion = e.target.value;
        this.cargar();
    }
    cambiarResponsable(e) {
        this.responsable = e.target.value;
        this.cargar();
    }

    // ---- Cifras ------------------------------------------------------------------

    get hayDatos() {
        return this.filas.length > 0;
    }
    get sinDatos() {
        return !this.cargando && !this.error && this.filas.length === 0;
    }
    get total() {
        return this.filas.length;
    }
    get promedio() {
        const v = this.filas.filter((f) => f.calificacion !== null && f.calificacion !== undefined);
        if (!v.length) return '—';
        return (v.reduce((s, f) => s + f.calificacion, 0) / v.length).toFixed(1).replace('.', ',');
    }
    nivel(f) {
        return f.calificacion >= 9 ? 'verde' : f.calificacion >= 7 ? 'amarillo' : 'rojo';
    }
    get semaforo() {
        const total = this.filas.length || 1;
        return [
            { clave: 'verde', etiqueta: 'Satisfechos (9–10)', clase: 'sem sem-verde' },
            { clave: 'amarillo', etiqueta: 'Regulares (7–8)', clase: 'sem sem-amarillo' },
            { clave: 'rojo', etiqueta: 'Por mejorar (1–6)', clase: 'sem sem-rojo' }
        ].map((s) => {
            const n = this.filas.filter((f) => this.nivel(f) === s.clave).length;
            return { ...s, n, pct: Math.round((n / total) * 100) };
        });
    }

    // ---- Aspectos y temas --------------------------------------------------------

    armar(filtro, vacioTexto) {
        const grupo = this.filas.filter(filtro);
        const aspectos = contar(grupo.flatMap((f) => f.aspectos || []));
        const max = aspectos.length ? aspectos[0].n : 1;
        return {
            respuestas: grupo.length,
            vacioTexto,
            hay: aspectos.length > 0,
            aspectos: aspectos.map((a) => ({
                clave: a.clave,
                n: a.n,
                estilo: `width:${Math.round((a.n / max) * 100)}%`,
                temas: contar(grupo.flatMap((f) => (f.temas || []).filter((t) => t.aspecto === a.clave).map((t) => t.tema))).map((t) => ({
                    clave: a.clave + '|' + t.clave,
                    texto: `${t.clave} (${t.n})`
                }))
            }))
        };
    }
    get mejorar() {
        return this.armar((f) => f.calificacion <= 8, 'Nadie con calificación de 1 a 8 eligió aspectos en este período.');
    }
    get destacan() {
        return this.armar((f) => f.calificacion >= 9, 'Nadie con calificación de 9 o 10 eligió aspectos en este período.');
    }
    get tituloMejorar() {
        return `Qué mejorar · calificaron 1–8 (${this.mejorar.respuestas})`;
    }
    get tituloDestacan() {
        return `Qué destaca · calificaron 9–10 (${this.destacan.respuestas})`;
    }

    // ---- Palabras clave ----------------------------------------------------------

    /** Las palabras más repetidas en los comentarios abiertos de las respuestas filtradas (las 15 primeras). */
    get palabrasClave() {
        const cuenta = new Map();
        this.filas.forEach((f) => {
            (f.comentario || '')
                .toLowerCase()
                .normalize('NFC')
                .replace(/[.,;:¡!¿?«»"“”()]/g, ' ')
                .split(/\s+/)
                .forEach((w) => {
                    if (w.length > 3 && !VACIAS.has(w)) cuenta.set(w, (cuenta.get(w) || 0) + 1);
                });
        });
        return [...cuenta.entries()]
            .sort((x, y) => y[1] - x[1] || x[0].localeCompare(y[0], 'es'))
            .slice(0, 15)
            .map(([palabra, n]) => ({ palabra, texto: `${palabra} · ${n}` }));
    }
    get hayPalabras() {
        return this.palabrasClave.length > 0;
    }
}
