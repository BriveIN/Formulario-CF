// Preguntas de Mes 3 tal como las devuelve EncuestaService (mismas que customMetadata/Pregunta_Encuesta.M3_*).
export const VISTA_MES_3 = {
    estado: 'LISTA',
    tipo: 'Mes 3',
    preguntas: [
        { codigo: 'M3_Empresa', texto: 'Empresa', tipoRespuesta: 'Texto', obligatoria: true, soloLectura: true, opciones: [], valorInicial: 'Corporativo Acme de México S.A. de C.V.' },
        { codigo: 'M3_Nombre', texto: 'Nombre completo', tipoRespuesta: 'Texto', obligatoria: true, soloLectura: false, opciones: [], valorInicial: 'Ana Sofía Pérez Hernández' },
        { codigo: 'M3_Correo', texto: 'Correo electrónico', tipoRespuesta: 'Correo', obligatoria: true, soloLectura: true, opciones: [], valorInicial: 'ana.sofia.perez.hernandez@corporativoacme.com.mx' },
        { codigo: 'M3_Consultor', texto: '¿Cuál es el nombre de tu consultor de clientes felices?', tipoRespuesta: 'Texto', obligatoria: true, soloLectura: true, opciones: [], valorInicial: 'Luis Raymondi' },
        { codigo: 'M3_Cumple', texto: '¿Se están cumpliendo tus objetivos de compra?', tipoRespuesta: 'Opcion unica', obligatoria: true, soloLectura: false, opciones: ['Sí', 'No'] },
        { codigo: 'M3_Impacto', texto: 'Cuéntanos ¿Cómo ha impactado el uso de nuestras soluciones en tu empresa?', tipoRespuesta: 'Texto largo', obligatoria: false, soloLectura: false, opciones: [], dependeDe: 'M3_Cumple', dependeValor: 'Sí' },
        { codigo: 'M3_Ayuda', texto: '¿En qué podemos ayudarte para que se cumplan?', tipoRespuesta: 'Texto largo', obligatoria: false, soloLectura: false, opciones: [], dependeDe: 'M3_Cumple', dependeValor: 'No' },
        { codigo: 'M3_Mejora', texto: '¿Qué nos recomiendas mejorar, para que tu experiencia sea extraordinaria?', tipoRespuesta: 'Texto largo', obligatoria: false, soloLectura: false, opciones: [] },
        { codigo: 'M3_Recomendacion', texto: '¿Qué probabilidad hay de que nos recomiendes con un amigo o un compañero?', tipoRespuesta: 'Escala', obligatoria: true, soloLectura: false, opciones: [], escalaMin: 1, escalaMax: 10 }
    ]
};
