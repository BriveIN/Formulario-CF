// Simula el servidor: ?t=listo acepta; cualquier otra cosa rechaza con error de la pregunta de objetivos.
export default async function enviarRespuestas({ respuestas }) {
    await new Promise((r) => setTimeout(r, 400));
    console.log('Envío simulado:', respuestas);
    return { exito: true, errores: {} };
}
