// Definición de ejemplo del rediseño por pantallas (las frases salen del glosario en analisis_encuestas/salida).
// Forma documentada en force-app/main/default/lwc/encuestaPasosUtil/encuestaPasosUtil.js.
//
// Frases atómicas: cada burbuja dice una sola cosa, corta y en lenguaje del cliente ("Comunicación clara", no "La comunicación
// es clara y directa"). Cuando una frase original decía dos cosas se separó en dos burbujas.
// En "Ejecutivo" aparecen poco a poco: 3 al inicio y 2 más por cada una que el cliente elige.

// Lo que el servidor ya sabe del cliente (solo lectura, salvo el nombre). `solucion` y `vence` son opcionales.
export const CLIENTE = {
    nombre: 'Ana Pérez',
    empresa: 'Acme Logística',
    correo: 'ana.perez@acme.test',
    consultor: 'María Fernanda López',
    solucion: 'Brivé Gestión',
    // Sale de Programa_de_Acompa_amiento__c.ObjetivosCompra__c (lista de selección múltiple, valores separados por ';').
    // Si el programa no lo tiene lleno, la pantalla de objetivos simplemente no muestra el recordatorio.
    objetivos: ['Reducir la rotación temprana'],
    vence: '28 de noviembre de 2026'
};

export const DEFINICION = {
    titulo: 'Encuesta de experiencia',
    // Panel lateral (en celular se reduce a una franja)
    lateral: {
        kicker: 'Hablemos de lo que sigue',
        titulo: 'Tu voz nos ayuda a avanzar.',
        descripcion: 'Queremos acompañarte mejor, y todo empieza por escucharte.',
        pie: 'Una encuesta breve, una conversación valiosa.'
    },
    pantallas: [
        {
            codigo: 'objetivos',
            tipo: 'OPCIONES',
            etiqueta: 'Objetivos',
            mostrarObjetivos: true,
            titulo: 'Objetivos compartidos',
            pregunta: '¿Logramos juntos lo que nos propusimos al inicio del programa?',
            obligatoria: true,
            comentario: true,
            opciones: ['Sí', 'Parcialmente', 'No'],
            detalles: { Sí: 'Lo logramos', Parcialmente: 'En parte', No: 'Aún no' },
            ayudaFrases: 'Puedes elegir más de una opción.',
            tituloFrases: {
                Sí: '¿Qué salió bien?',
                Parcialmente: '¿Qué lo dificultó?',
                No: '¿Qué lo dificultó?'
            },
            frases: {
                Sí: [
                    'Resolvió lo que compramos',
                    'Adopción del equipo',
                    'Resultados medibles',
                    'Resultados sostenidos',
                    'Proceso mejorado',
                    'Cumplido a tiempo',
                    'Cumplido como se acordó'
                ],
                Parcialmente: [
                    'Implementación incompleta',
                    'Alcance distinto al esperado',
                    'Cambios internos',
                    'No se adaptó a nuestro proceso',
                    'Faltó acompañamiento'
                ],
                No: [
                    'Implementación incompleta',
                    'Alcance distinto al esperado',
                    'Cambios internos',
                    'No se adaptó a nuestro proceso',
                    'Faltó acompañamiento'
                ]
            }
        },
        {
            codigo: 'ejecutivo',
            tipo: 'ESTRELLAS',
            etiqueta: 'Acompañamiento',
            titulo: 'Tu ejecutivo de cuenta',
            pregunta: 'A lo largo de este programa, ¿cómo evaluarías el acompañamiento de tu ejecutivo?',
            obligatoria: true,
            comentario: true,
            inicial: 3,
            paso: 2,
            extremos: ['Necesita mejorar', 'Superó mis expectativas'],
            tituloFrases: {
                POSITIVO: '¿Qué hizo la diferencia?',
                MEJORA: '¿Qué no funcionó?'
            },
            frases: {
                POSITIVO: [
                    'Siempre disponible',
                    'Conoce nuestra cuenta',
                    'Proactivo',
                    'Trae oportunidades nuevas',
                    'Comunicación clara',
                    'Respuesta rápida',
                    'Amable',
                    'Atención de calidad'
                ],
                MEJORA: [
                    'Poca presencia',
                    'Poco seguimiento',
                    'No conoce nuestras necesidades',
                    'Poca proactividad',
                    'Cambios de ejecutivo',
                    'Comunicación inconsistente',
                    'Respuesta lenta',
                    'Difícil de contactar',
                    'Pocas opciones comerciales'
                ]
            }
        },
        {
            codigo: 'siguiente',
            tipo: 'MULTIPLE',
            etiqueta: 'Lo que sigue',
            titulo: '¿Qué te gustaría lograr con Brivé el próximo año?',
            pregunta: '¿Qué te gustaría lograr con Brivé el próximo año?',
            descripcion: 'Selecciona las opciones que mejor describan tus prioridades.',
            tituloFrasesFijo: '¿Qué tienes en mente?',
            ayudaFrases: 'Selecciona todos los que apliquen.',
            columnas: 2,
            obligatoria: true,
            comentario: true,
            excluyente: 'Aún no lo definimos',
            opciones: [
                'Profundizar en lo que ya tenemos',
                'Llevar Brivé a más áreas',
                'Explorar soluciones nuevas',
                'Capacitar a más personas',
                'Recibir una propuesta',
                'Aún no lo definimos'
            ]
        },
        {
            codigo: 'nps',
            tipo: 'ESTRELLAS',
            etiqueta: 'Recomendación',
            titulo: '¿Qué probabilidad hay de que nos recomiendes con un amigo o colega?',
            pregunta: '¿Qué probabilidad hay de que nos recomiendes con un amigo o colega?',
            obligatoria: true,
            extremos: ['Nada probable', 'Muy probable'],
            nota: 'Gracias por ayudarnos a entender qué tan valiosa ha sido tu experiencia.'
        }
    ]
};
