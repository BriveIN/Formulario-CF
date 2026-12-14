/**
 * @description Acción invocable para el flow programado "Envió de Programa de Acompañamiento Mes 3 6 y 9".
 *
 * Se coloca justo ANTES del Email Alert (PA_Mes_3 / PA_Mes_6). Por cada programa:
 *  1. Crea la encuesta con su token y los datos precargados (o reutiliza la vigente si el flow corre dos veces).
 *  2. La marca como Enviada.
 *  3. Escribe el enlace en `Programa_de_Acompa_amiento__c.Enlace_Encuesta__c`, que la plantilla usa como botón.
 *
 * Diseño:
 *  - Es en bloque: el flow puede pasar muchos programas a la vez.
 *  - Nunca lanza excepción por un programa con problemas (sin contacto o sin correo): lo devuelve con `exito = false`
 *    para que el flow decida, y no tira el envío de los demás clientes.
 *  - Todo el DML va en SYSTEM_MODE: lo ejecuta un flow programado, sin un usuario con permisos sobre la encuesta.
 *
 * Efecto secundario conocido: al actualizar el programa se ejecuta el flow `Actualizar_Tarea` (RecordAfterSave).
 * Solo actúa si el programa ya está en cierta etapa con comentarios de seguimiento y entonces vuelve a marcar
 * como completada una tarea que ya lo estaba; es inocuo.
 *
 * @see EncuestaService.obtenerOCrearParaProgramas
 */
public inherited sharing class EncuestaFlowAction {
    /** Entrada: un programa y el tipo de encuesta que le toca. */
    public class Solicitud {
        @InvocableVariable(label='Id del programa de acompañamiento' required=true)
        public Id programaId;

        @InvocableVariable(label='Tipo de encuesta (Mes 3 o Mes 6)' required=true)
        public String tipo;
    }

    /** Salida: el enlace generado o el motivo por el que no se pudo. */
    public class Respuesta {
        @InvocableVariable(label='Se creó el enlace')
        public Boolean exito = false;

        @InvocableVariable(label='Enlace de la encuesta')
        public String enlace;

        @InvocableVariable(label='Motivo del error')
        public String error;
    }

    /**
     * @description Crea o reutiliza la encuesta de cada programa y guarda su enlace en el programa.
     * @param solicitudes Programas con su tipo de encuesta.
     * @return Una respuesta por solicitud, en el mismo orden.
     */
    @InvocableMethod(
        label='Crear encuesta de calidad y enlace'
        description='Crea la encuesta (con token) del programa y guarda el enlace en Enlace_Encuesta__c. Colocar antes del Email Alert.'
        category='Encuestas de calidad'
    )
    public static List<Respuesta> crear(List<Solicitud> solicitudes) {
        return procesar(solicitudes, false);
    }

    /**
     * @description Lógica de `crear`, con la opción de generar siempre una encuesta nueva.
     * @param solicitudes Programas con su tipo de encuesta.
     * @param forzarNueva true = no reutilizar la vigente (lo usa la herramienta de pruebas, donde cada envío es
     * independiente). El flow real pasa por `crear`, que siempre es false.
     * @return Una respuesta por solicitud, en el mismo orden.
     */
    public static List<Respuesta> procesar(List<Solicitud> solicitudes, Boolean forzarNueva) {
        // Agrupar por tipo: cada tipo es una consulta en bloque.
        Map<String, Set<Id>> programasPorTipo = new Map<String, Set<Id>>();
        for (Solicitud s : solicitudes) {
            if (!programasPorTipo.containsKey(s.tipo)) {
                programasPorTipo.put(s.tipo, new Set<Id>());
            }
            programasPorTipo.get(s.tipo).add(s.programaId);
        }

        Map<String, EncuestaService.ResultadoCreacion> resultadoPorTipo = new Map<String, EncuestaService.ResultadoCreacion>();
        List<Encuesta_Calidad__c> aMarcarEnviadas = new List<Encuesta_Calidad__c>();
        Map<Id, Programa_de_Acompa_amiento__c> programasAActualizar = new Map<Id, Programa_de_Acompa_amiento__c>();

        for (String tipo : programasPorTipo.keySet()) {
            EncuestaService.ResultadoCreacion r = EncuestaService.obtenerOCrearParaProgramas(programasPorTipo.get(tipo), tipo, null, forzarNueva);
            resultadoPorTipo.put(tipo, r);
            for (Id programaId : r.encuestas.keySet()) {
                Encuesta_Calidad__c e = r.encuestas.get(programaId);
                // Solo la primera vez: si la encuesta ya estaba Enviada (el flow corrió otra vez), la fecha del
                // primer envío se conserva.
                if (e.Estatus__c == EncuestaService.ESTATUS_PENDIENTE) {
                    aMarcarEnviadas.add(new Encuesta_Calidad__c(
                        Id = e.Id, Estatus__c = EncuestaService.ESTATUS_ENVIADA, Fecha_Envio__c = Datetime.now()
                    ));
                }
                programasAActualizar.put(programaId, new Programa_de_Acompa_amiento__c(
                    Id = programaId, Enlace_Encuesta__c = EncuestaService.urlEncuesta(e.Token__c)
                ));
            }
        }
        if (!aMarcarEnviadas.isEmpty()) {
            Database.update(aMarcarEnviadas, AccessLevel.SYSTEM_MODE);
        }
        if (!programasAActualizar.isEmpty()) {
            Database.update(programasAActualizar.values(), AccessLevel.SYSTEM_MODE);
        }

        List<Respuesta> respuestas = new List<Respuesta>();
        for (Solicitud s : solicitudes) {
            EncuestaService.ResultadoCreacion r = resultadoPorTipo.get(s.tipo);
            Respuesta resp = new Respuesta();
            if (programasAActualizar.containsKey(s.programaId)) {
                resp.exito = true;
                resp.enlace = programasAActualizar.get(s.programaId).Enlace_Encuesta__c;
            } else {
                resp.error = r.errores.get(s.programaId);
            }
            respuestas.add(resp);
        }
        return respuestas;
    }
}
