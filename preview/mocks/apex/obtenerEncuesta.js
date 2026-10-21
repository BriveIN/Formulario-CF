import { VISTA_MES_3 } from '../datos.js';

// Escenarios por token (?t=): listo | contestada | expirada | reemplazada | noencontrada | error | lento
export default async function obtenerEncuesta({ token }) {
    if (token === 'lento') await new Promise((r) => setTimeout(r, 60000));
    if (token === 'error') throw new Error('Simulado');
    if (token === 'contestada') return { estado: 'CONTESTADA', preguntas: [] };
    if (token === 'reemplazada') return { estado: 'REEMPLAZADA', preguntas: [] };
    if (token === 'expirada') return { estado: 'EXPIRADA', preguntas: [] };
    if (token === 'listo') return structuredClone(VISTA_MES_3);
    return { estado: 'NO_ENCONTRADA', preguntas: [] };
}
