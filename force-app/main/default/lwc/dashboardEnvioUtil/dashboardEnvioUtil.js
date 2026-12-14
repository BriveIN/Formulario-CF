/** Utilidades puras del apartado "Enviar encuestas" (sin Salesforce). La validación definitiva la hace el servidor. */

const FORMATO_CORREO = /^[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}$/;

export function dominioDe(correo) {
    return String(correo).split('@')[1] || '';
}

/**
 * Separa un texto pegado (por comas, punto y coma, espacios o saltos de línea) en correos únicos en minúsculas.
 * Devuelve los que tienen formato de correo y los que no.
 */
export function parsearCorreos(texto) {
    const vistos = new Set();
    const validos = [];
    const invalidos = [];
    String(texto || '')
        .split(/[\s,;]+/)
        .map((c) => c.trim().toLowerCase())
        .filter(Boolean)
        .forEach((c) => {
            if (vistos.has(c)) return;
            vistos.add(c);
            (FORMATO_CORREO.test(c) ? validos : invalidos).push(c);
        });
    return { validos, invalidos };
}

/** Parte los correos entre los de un dominio permitido y los que no. */
export function clasificarPorDominio(correos, dominiosPermitidos) {
    const permitidos = [];
    const rechazados = [];
    correos.forEach((c) => (dominiosPermitidos.includes(dominioDe(c)) ? permitidos : rechazados).push(c));
    return { permitidos, rechazados };
}

export function totalEnvios(cantidadTipos, cantidadCorreos) {
    return cantidadTipos * cantidadCorreos;
}

/** "1 encuesta", "3 encuestas". */
export function plural(cantidad, singular, pluralTexto) {
    return `${cantidad} ${cantidad === 1 ? singular : pluralTexto}`;
}