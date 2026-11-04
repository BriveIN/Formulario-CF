/**
 * @description Acción invocable para el flow que manda los correos de seguimiento (Mes 3, 6 y 9).
 * Va justo ANTES del Email Alert: crea (o reutiliza) la encuesta del programa, la marca Enviada y deja el enlace en
 * `Programa_de_Acompa_amiento__c.Enlace_Encuesta__c`. Es en bloque y un programa con problemas no tira a los demás.
 */
public inherited sharing class EncuestaFlowAction {
    public class Solicitud {
        @InvocableVariable(label='Id del programa de acompañamiento' required=true)
        public Id programaId;
        @InvocableVariable(label='Encuesta (Mes 3, Mes 6 o Mes 9)' required=true)
        public String tipo;
    }

    public class Respuesta {
        @InvocableVariable(label='Se creó el enlace') public Boolean exito = false;
        @InvocableVariable(label='Enlace de la encuesta') public String enlace;
        @InvocableVariable(label='Motivo del error') public String error;
    }

    @InvocableMethod(label='Crear encuesta de calidad y enlace' category='Encuestas de calidad'
        description='Crea la encuesta (con token) del programa y guarda el enlace en Enlace_Encuesta__c. Colocar antes del Email Alert.')
    public static List<Respuesta> crear(List<Solicitud> solicitudes) {
        return procesar(solicitudes, false);
    }

    /** @param forzarNueva true = nunca reutilizar la vigente (herramienta de pruebas). */
    public static List<Respuesta> procesar(List<Solicitud> solicitudes, Boolean forzarNueva) {
        Map<String, Set<Id>> porTipo = new Map<String, Set<Id>>();
        for (Solicitud s : solicitudes) {
            if (!porTipo.containsKey(s.tipo)) {
                porTipo.put(s.tipo, new Set<Id>());
            }
            porTipo.get(s.tipo).add(s.programaId);
        }
        Map<String, EncuestaService.ResultadoCreacion> resultadoPorTipo = new Map<String, EncuestaService.ResultadoCreacion>();
        List<Encuesta__c> aEnviar = new List<Encuesta__c>();
        Map<Id, Programa_de_Acompa_amiento__c> programas = new Map<Id, Programa_de_Acompa_amiento__c>();
        Map<String, String> enlacePorTipoYPrograma = new Map<String, String>();

        for (String tipo : porTipo.keySet()) {
            EncuestaService.ResultadoCreacion r = EncuestaService.obtenerOCrearParaProgramas(porTipo.get(tipo), tipo, null, forzarNueva);
            resultadoPorTipo.put(tipo, r);
            for (Id programaId : r.encuestas.keySet()) {
                Encuesta__c e = r.encuestas.get(programaId);
                if (e.Estatus__c == EncuestaService.ESTATUS_PENDIENTE) { // la fecha del primer envío se conserva
                    aEnviar.add(new Encuesta__c(Id = e.Id, Estatus__c = EncuestaService.ESTATUS_ENVIADA, Fecha_Envio__c = Datetime.now()));
                }
                String enlace = EncuestaService.urlEncuesta(e.Token__c);
                enlacePorTipoYPrograma.put(tipo + '|' + programaId, enlace);
                programas.put(programaId, new Programa_de_Acompa_amiento__c(Id = programaId, Enlace_Encuesta__c = enlace));
            }
        }
        if (!aEnviar.isEmpty()) {
            Database.update(aEnviar, AccessLevel.SYSTEM_MODE);
        }
        if (!programas.isEmpty()) {
            Database.update(programas.values(), AccessLevel.SYSTEM_MODE);
        }
        List<Respuesta> salida = new List<Respuesta>();
        for (Solicitud s : solicitudes) {
            Respuesta resp = new Respuesta();
            String enlace = enlacePorTipoYPrograma.get(s.tipo + '|' + s.programaId);
            if (enlace != null) {
                resp.exito = true;
                resp.enlace = enlace;
            } else {
                resp.error = resultadoPorTipo.get(s.tipo).errores.get(s.programaId);
            }
            salida.add(resp);
        }
        return salida;
    }
}
