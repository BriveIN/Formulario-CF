/** Lógica pura del historial de envíos y de la ventana "Ver respuestas" (sin Salesforce, para poder probarla con Node). */

export const MAX_TOQUES = 3;
export const COLOR_ALTO = '#2f8f4e';
export const COLOR_MEDIO = '#d9902b';
export const COLOR_BAJO = '#c8452f';
export const COLOR_NEUTRO = '#8a939b';

const MESES = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];

/** Estados en que se reparte el historial, en el orden en que se muestran. */
export const GRUPOS = [
    { clave: 'Contestada', etiqueta: 'Completada', color: COLOR_ALTO },
    { clave: 'Enviada', etiqueta: 'Enviada', color: '#5b6670' },
    { clave: 'Vencida', etiqueta: 'Vencida', color: '#a36d32' }
];

/** "03 nov 2026"; vacío si no hay fecha. */
export function fechaCorta(valor) {
    if (!valor) return '';
    const d = new Date(valor);
    if (Number.isNaN(d.getTime())) return '';
    return `${String(d.getDate()).padStart(2, '0')} ${MESES[d.getMonth()]} ${d.getFullYear()}`;
}

/** En qué grupo cae un estatus: Contestada, Vencida o Enviada (incluye lo pendiente de enviar). */
export function claveDeGrupo(estatus) {
    if (estatus === 'Contestada') return 'Contestada';
    if (estatus === 'Vencida' || estatus === 'Expirada') return 'Vencida';
    return 'Enviada';
}

/** Reparte el historial por estado; solo devuelve los grupos que tienen algo. */
export function agruparHistorial(items) {
    return GRUPOS.map((g) => {
        const delGrupo = items.filter((i) => claveDeGrupo(i.estatus) === g.clave);
        return { ...g, total: delGrupo.length, items: delGrupo };
    }).filter((g) => g.total > 0);
}

/** "Contestó en el toque 1 de 3" / "Toque 2 de 3" (vacío si no se sabe). */
export function textoToque(item) {
    if (item.estatus === 'Contestada') return item.toque ? `Contestó en el toque ${item.toque} de ${MAX_TOQUES}` : 'Contestó';
    return item.toque ? `Toque ${item.toque} de ${MAX_TOQUES}` : '';
}

/** Correo, cuenta y nombre del registro, separados por " · ". */
export function lineaContexto(item) {
    return [item.correo, item.cuenta, item.referencia].filter(Boolean).join(' · ');
}

/** "enviada 03 nov 2026 · contestada 03 nov 2026" o, si no ha contestado, "enviada … · vence …". */
export function lineaFechas(item) {
    const partes = [];
    if (item.fechaEnvio) partes.push(`enviada ${fechaCorta(item.fechaEnvio)}`);
    if (item.estatus === 'Contestada') {
        if (item.fechaRespuesta) partes.push(`contestada ${fechaCorta(item.fechaRespuesta)}`);
    } else if (item.fechaExpiracion) {
        partes.push(`${item.estatus === 'Vencida' ? 'venció' : 'vence'} ${fechaCorta(item.fechaExpiracion)}`);
    }
    return partes.join(' · ');
}

/** Qué sigue para quien no ha contestado: "Toque 2: desde 09 nov 2026", "Toque 2: ya se puede" o "Sin más toques". */
export function textoSiguiente(item) {
    if (item.estatus === 'Contestada') return '';
    if (item.sinMasToques) return 'Sin más toques';
    if (!item.proximoToque) return '';
    return item.proximoToqueListo ? `Siguiente: toque ${item.proximoToque}, ya se puede` : `Siguiente: toque ${item.proximoToque} el ${fechaCorta(item.proximoToqueDesde)}`;
}

/** Misma escala y colores que el dashboard: menos de 6 baja, 6 a 7.9 media, 8 o más alta. */
export function colorCalificacion(valor) {
    if (valor === null || valor === undefined) return COLOR_NEUTRO;
    if (valor < 6) return COLOR_BAJO;
    return valor < 8 ? COLOR_MEDIO : COLOR_ALTO;
}

const SUFIJOS_DERIVADOS = ['_opcion', '_aspecto', '_tema', '_pregunta', '_mejora'];

/** Redondea a un decimal y quita el ".0" ("9.5", "9"). */
function textoNota(valor) {
    return String(Math.round(valor * 10) / 10);
}

/**
 * Ordena las respuestas de una encuesta para leerlas: una línea por pregunta (sin las filas auxiliares que solo
 * existen para poder contar), los temas agrupados por aspecto y, en las encuestas por dimensiones, cada sección con
 * sus preguntas y los aspectos a mejorar de las secciones que quedaron por debajo del umbral.
 */
export function armarRespuestas(filas) {
    // Secciones (encuestas por dimensiones): las filas "<clave>_pregunta" se agrupan por su sección, en el orden en que llegan.
    const secciones = [];
    const porClave = new Map();
    filas.forEach((r) => {
        const clave = r.clave || '';
        if (!clave.endsWith('_pregunta')) return;
        const base = clave.slice(0, -'_pregunta'.length);
        if (!porClave.has(base)) {
            const s = { key: base, base, nombre: r.grupo || base, notas: [], preguntas: [], comentario: '' };
            porClave.set(base, s);
            secciones.push(s);
        }
        const s = porClave.get(base);
        const esNumero = r.valorNumerico !== null && r.valorNumerico !== undefined;
        if (esNumero) s.notas.push(r.valorNumerico);
        s.preguntas.push({
            key: `${base}-${s.preguntas.length}`,
            texto: r.pregunta || '',
            valor: esNumero ? String(r.valorNumerico) : r.opcion || r.valorTexto || ''
        });
    });
    // El comentario de una sección (por ejemplo el del cierre) vive en la fila de la sección, no en sus preguntas.
    filas.forEach((r) => {
        if (!porClave.has(r.clave)) return;
        const s = porClave.get(r.clave);
        if (r.comentario) s.comentario = r.comentario;
        if (r.valorNumerico !== null && r.valorNumerico !== undefined) s.promedioFila = r.valorNumerico;
    });
    const secciones2 = secciones.map((s) => {
        // Solo las secciones que entran al índice traen promedio en su fila (el cierre y la asistencia no).
        const promedio = s.promedioFila === undefined ? null : s.promedioFila;
        return {
            key: s.key,
            nombre: s.nombre,
            promedio: promedio === null ? '' : `${textoNota(promedio)}/10`,
            calificacion: promedio,
            preguntas: s.preguntas,
            comentario: s.comentario
        };
    });

    // Aspectos a mejorar: filas "<clave>_mejora" agrupadas por sección (Grupo__c).
    const mejoras = new Map();
    filas.forEach((r) => {
        if ((r.clave || '').endsWith('_mejora') && r.grupo && r.opcion) {
            if (!mejoras.has(r.grupo)) mejoras.set(r.grupo, []);
            mejoras.get(r.grupo).push(r.opcion);
        }
    });
    const aMejorar = Array.from(mejoras, ([seccion, lista]) => ({ key: seccion, seccion, aspectos: lista.join(', ') }));

    const filasDeSeccion = new Set(secciones.map((s) => s.base));
    const filasDeMejora = new Set(
        filas.filter((r) => (r.clave || '').endsWith('_mejora')).map((r) => r.clave.slice(0, -'_mejora'.length))
    );
    const items = filas
        .filter((r) => !SUFIJOS_DERIVADOS.some((sufijo) => (r.clave || '').endsWith(sufijo)))
        .filter((r) => !filasDeSeccion.has(r.clave) && !filasDeMejora.has(r.clave))
        .map((r, i) => ({
            key: `r${i}`,
            pregunta: r.pregunta || r.clave,
            valor: r.valorNumerico !== null && r.valorNumerico !== undefined ? `${r.valorNumerico}/10` : r.valorTexto || '',
            frases: r.frases || '',
            comentario: r.comentario || ''
        }))
        .filter((i) => i.valor || i.frases || i.comentario);

    const porAspecto = new Map();
    filas.forEach((r) => {
        if ((r.clave || '').endsWith('_aspecto') && r.opcion && !porAspecto.has(r.opcion)) porAspecto.set(r.opcion, []);
    });
    filas.forEach((r) => {
        if ((r.clave || '').endsWith('_tema') && r.grupo) {
            if (!porAspecto.has(r.grupo)) porAspecto.set(r.grupo, []);
            porAspecto.get(r.grupo).push(r.opcion);
        }
    });
    const temas = Array.from(porAspecto, ([aspecto, lista]) => ({ key: aspecto, aspecto, temas: lista.join(', ') }));
    return { items, temas, secciones: secciones2, mejoras: aMejorar };
}
