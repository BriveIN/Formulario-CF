/**
 * Lógica pura de las encuestas express (sin DOM ni Apex): estados del enlace, estatus, caducidad, toques y satisfacción.
 */

export const ESTADO = {
    CARGANDO: 'CARGANDO',
    LISTA: 'LISTA',
    CONTESTADA: 'CONTESTADA',
    EXPIRADA: 'EXPIRADA',
    REEMPLAZADA: 'REEMPLAZADA',
    NO_ENCONTRADA: 'NO_ENCONTRADA',
    ERROR: 'ERROR',
    ENVIADA: 'ENVIADA'
};

/** Texto de introducción de las encuestas que lo llevan (Evaluatest IA no tiene). */
export const ESTATUS = [
    { valor: 'Pendiente', etiqueta: 'Pendiente' },
    { valor: 'Enviada', etiqueta: 'Enviada' },
    { valor: 'Sin respuesta', etiqueta: 'Sin respuesta - hacer seguimiento' },
    { valor: 'Contestada', etiqueta: 'Completada' },
    { valor: 'Expirada', etiqueta: 'Caducada' },
    { valor: 'Reemplazada', etiqueta: 'Reemplazada' }
];

/** Etiqueta con la que se muestra un estatus ("Contestada" -> "Completada"). */
export function etiquetaEstatus(valor) {
    const estatus = ESTATUS.find((e) => e.valor === valor);
    return estatus ? estatus.etiqueta : valor || '';
}

/** Clases CSS de la insignia de un estatus: "Sin respuesta" -> "estatus estatus-sin-respuesta". */
export function claseEstatus(valor) {
    return `estatus estatus-${(valor || '').toLowerCase().replace(/\s+/g, '-')}`;
}

/** Área que envía la encuesta: va de subtítulo en el encabezado. */
const MS_POR_DIA = 24 * 60 * 60 * 1000;
const FORMATO_FECHA_CADUCIDAD = new Intl.DateTimeFormat('es-MX', { day: '2-digit', month: 'short', year: 'numeric' });

/**
 * Cuánto falta para que caduque una encuesta enviada y sin contestar, o cuándo caducó.
 * Solo aplica a Enviada y Sin respuesta (vigentes) y a Expirada; el resto no lleva texto.
 * @returns {{ texto: string, pronto: boolean }} `pronto` = quedan 3 días o menos (o ya venció sin que el proceso la marcara).
 */
export function caducidadDe(estatus, fechaExpiracion, ahora = Date.now()) {
    if (!fechaExpiracion) {
        return { texto: '', pronto: false };
    }
    const fecha = FORMATO_FECHA_CADUCIDAD.format(new Date(fechaExpiracion));
    if (estatus === 'Expirada') {
        return { texto: `Caducó el ${fecha}`, pronto: false };
    }
    if (estatus !== 'Enviada' && estatus !== 'Sin respuesta') {
        return { texto: '', pronto: false };
    }
    const dias = Math.ceil((new Date(fechaExpiracion).getTime() - ahora) / MS_POR_DIA);
    if (dias < 0) {
        return { texto: `Venció el ${fecha}`, pronto: true };
    }
    const cuando = dias === 0 ? 'Caduca hoy' : dias === 1 ? 'Caduca mañana' : `Caduca en ${dias} días`;
    return { texto: `${cuando} (${fecha})`, pronto: dias <= 3 };
}


/**
 * Texto de en qué toque va una encuesta enviada. Para las contestadas dice en cuál contestó.
 * @param {{ estatus: string, toque?: number }} f Fila del panel o del recuadro.
 * @returns {string} Vacío si la encuesta no tiene número de toque.
 */
export function textoToque(f) {
    if (!f || !f.toque) {
        return '';
    }
    return f.estatus === 'Contestada' ? `Contestó en el toque ${f.toque} de 3` : `Toque ${f.toque} de 3`;
}

/**
 * Qué sigue si la persona no contesta: cuándo toca el siguiente toque, si ya se puede, o que ya no hay más.
 * @param {{ proximoToque?: number, proximoToqueDesde?: string, proximoToqueListo?: boolean, sinMasToques?: boolean }} f
 * @returns {{ texto: string, listo: boolean }}
 */
export function siguienteToqueDe(f) {
    if (!f) {
        return { texto: '', listo: false };
    }
    if (f.sinMasToques) {
        return { texto: 'Último toque: no habrá más envíos', listo: false };
    }
    if (!f.proximoToque) {
        return { texto: '', listo: false };
    }
    if (f.proximoToqueListo) {
        return { texto: `Ya se puede enviar el toque ${f.proximoToque}`, listo: true };
    }
    const desde = f.proximoToqueDesde ? FORMATO_FECHA_CADUCIDAD.format(new Date(f.proximoToqueDesde)) : '';
    return { texto: `El toque ${f.proximoToque} se habilita el ${desde}`.trim(), listo: false };
}

/** Satisfacción con un decimal ("9.0") o raya si no hay (el 0 sí es un valor). */
export function textoSatisfaccion(valor) {
    return valor === null || valor === undefined ? '—' : Number(valor).toFixed(1);
}

/**
 * Nivel para colorear: bueno desde 8, regular desde 6, bajo debajo de 6; sin dato no lleva color.
 * Siempre va acompañado del número, nunca solo color.
 */
export function nivelSatisfaccion(valor, tipo) {
    if (valor === null || valor === undefined) {
        return 'sin-dato';
    }
    // Encuestas express: 9–10 verde, 7–8 amarillo, 1–6 rojo.
    if (String(tipo || '').startsWith('Express')) {
        return valor >= 9 ? 'bueno' : valor >= 7 ? 'regular' : 'bajo';
    }
    if (valor >= 8) {
        return 'bueno';
    }
    return valor >= 6 ? 'regular' : 'bajo';
}

/**
 * Resumen de un conjunto de encuestas (filas de `EncuestaCEPanelController`). Es la ÚNICA regla de las cifras: la usan los
 * grupos del panel de detalles y el bloque de la cuenta, para que nunca se descuadren.
 *  - total: todas las filas recibidas.
 *  - contestadas: las de estatus "Contestada".
 *  - promedio: media de la satisfacción de las contestadas que tienen calificación (null si ninguna).
 */
export function resumenDe(filas, tipo) {
    const contestadas = filas.filter((f) => f.estatus === 'Contestada');
    const valores = contestadas.filter((f) => f.satisfaccion !== null && f.satisfaccion !== undefined).map((f) => f.satisfaccion);
    const promedio = valores.length ? valores.reduce((a, b) => a + b, 0) / valores.length : null;
    return {
        total: filas.length,
        contestadas: contestadas.length,
        sinContestar: filas.length - contestadas.length,
        promedio,
        promedioTexto: textoSatisfaccion(promedio),
        nivel: nivelSatisfaccion(promedio, tipo)
    };
}

/**
 * Resumen por tipo de encuesta (Capacitación Entorno+, Evaluatest IA, Evou, Proyecto...), con la misma regla de `resumenDe`.
 * Los tipos con más encuestas van primero; a igualdad, por nombre.
 */
export function resumenPorTipo(filas) {
    const porTipo = new Map();
    filas.forEach((f) => {
        const tipo = f.tipo || 'Sin tipo';
        if (!porTipo.has(tipo)) {
            porTipo.set(tipo, []);
        }
        porTipo.get(tipo).push(f);
    });
    return [...porTipo.entries()]
        .map(([tipo, items]) => ({ tipo, ...resumenDe(items, tipo) }))
        .sort((a, b) => b.total - a.total || a.tipo.localeCompare(b.tipo, 'es'));
}