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
    return item.proximoToqueListo ? `Toque ${item.proximoToque}: ya se puede` : `Toque ${item.proximoToque}: desde ${fechaCorta(item.proximoToqueDesde)}`;
}

/** Misma escala y colores que el dashboard: menos de 6 baja, 6 a 7.9 media, 8 o más alta. */
export function colorCalificacion(valor) {
    if (valor === null || valor === undefined) return COLOR_NEUTRO;
    if (valor < 6) return COLOR_BAJO;
    return valor < 8 ? COLOR_MEDIO : COLOR_ALTO;
}

const SUFIJOS_DERIVADOS = ['_opcion', '_aspecto', '_tema'];

/**
 * Ordena las respuestas de una encuesta para leerlas: una línea por pregunta (sin las filas auxiliares que solo
 * existen para poder contar) y los temas agrupados por aspecto.
 */
export function armarRespuestas(filas) {
    const items = filas
        .filter((r) => !SUFIJOS_DERIVADOS.some((sufijo) => (r.clave || '').endsWith(sufijo)))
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
    return { items, temas };
}
