/**
 * @description Satisfacción de una capacitación o implementación a partir de sus encuestas contestadas (las de satisfacción del
 * Centro de Especialidad). Es lo que leen reportes del negocio como "Proyectos finalizados - Satisfacción".
 *
 * Regla (promedio de promedios):
 *  1. Por encuesta contestada: su `Puntaje__c` (el índice de satisfacción de 0 a 10).
 *  2. Por registro: promedio de esos puntajes, así cada asistente pesa igual. Cambia conforme contestan más personas.
 *  3. Se guarda de 0 a 10 con un decimal (9.0 = 9.0), sin convertir a porcentaje.
 *     - Capacitación: `Capacitaci_n__c.Satisfacci_n_Capacitaci_n__c`.
 *     - Implementación o proyecto: `Delivery_y_Desarrollo__c.Satisfacion_del_Cliente__c`.
 *     Los dos son de solo lectura en el registro: los calcula el sistema.
 *
 * Solo cuentan las encuestas en estatus Contestada y con puntaje: las reemplazadas, caducadas y sin responder no entran. Los
 * programas (Mes 3, 6 y 9) no tienen capacitación ni implementación y se ignoran. Se recalcula desde `EncuestaTrigger` cada
 * vez que una encuesta se contesta, deja de estarlo o se borra, tomando TODAS las encuestas del registro (no suma sobre el
 * valor anterior), así un cambio de estatus nunca desajusta el dato. Si un registro se queda sin encuestas contestadas no se
 * borra su valor: puede haber uno capturado a mano.
 *
 * Todo va en SYSTEM_MODE (lo dispara el cliente al contestar como invitado) y un registro que no se pueda guardar (regla de
 * validación, por ejemplo) nunca tira la respuesta del cliente.
 */
public inherited sharing class EncuestaSatisfaccion {
    /**
     * @description Punto de entrada del trigger: detecta los registros cuyas encuestas contestadas cambiaron y los recalcula.
     * @param actuales Encuestas tras el cambio (en un borrado, las borradas).
     * @param anteriores Encuestas antes del cambio por Id, o null si no aplica (alta o borrado).
     */
    public static void alCambiar(List<Encuesta__c> actuales, Map<Id, Encuesta__c> anteriores) {
        Set<Id> capacitaciones = new Set<Id>();
        Set<Id> implementaciones = new Set<Id>();
        for (Encuesta__c e : actuales) {
            Encuesta__c antes = anteriores == null ? null : anteriores.get(e.Id);
            if (e.Estatus__c != EncuestaService.ESTATUS_CONTESTADA && antes?.Estatus__c != EncuestaService.ESTATUS_CONTESTADA) {
                continue;
            }
            capacitaciones.add(e.Capacitacion__c);
            implementaciones.add(e.Implementacion__c);
            if (antes != null) { // también el registro del que pudo salir
                capacitaciones.add(antes.Capacitacion__c);
                implementaciones.add(antes.Implementacion__c);
            }
        }
        recalcular(capacitaciones, implementaciones);
    }

    /**
     * @description Recalcula la satisfacción de las capacitaciones e implementaciones indicadas.
     * @param capacitaciones Ids de `Capacitaci_n__c` (se ignoran los nulos).
     * @param implementaciones Ids de `Delivery_y_Desarrollo__c` (se ignoran los nulos).
     */
    public static void recalcular(Set<Id> capacitaciones, Set<Id> implementaciones) {
        capacitaciones.remove(null);
        implementaciones.remove(null);
        if (capacitaciones.isEmpty() && implementaciones.isEmpty()) {
            return;
        }
        List<Encuesta__c> contestadas = (List<Encuesta__c>) Database.queryWithBinds(
            'SELECT Id, Capacitacion__c, Implementacion__c, Puntaje__c FROM Encuesta__c ' +
            'WHERE Estatus__c = :contestada AND Puntaje__c != NULL AND (Capacitacion__c IN :caps OR Implementacion__c IN :imps)',
            new Map<String, Object>{ 'contestada' => EncuestaService.ESTATUS_CONTESTADA, 'caps' => capacitaciones, 'imps' => implementaciones },
            AccessLevel.SYSTEM_MODE
        );
        Map<Id, List<Decimal>> puntajesPorRegistro = new Map<Id, List<Decimal>>();
        for (Encuesta__c e : contestadas) {
            Id registro = e.Capacitacion__c != null ? e.Capacitacion__c : e.Implementacion__c;
            if (!puntajesPorRegistro.containsKey(registro)) {
                puntajesPorRegistro.put(registro, new List<Decimal>());
            }
            puntajesPorRegistro.get(registro).add(e.Puntaje__c);
        }

        List<Capacitaci_n__c> capsActualizar = new List<Capacitaci_n__c>();
        List<Delivery_y_Desarrollo__c> impsActualizar = new List<Delivery_y_Desarrollo__c>();
        for (Id registro : puntajesPorRegistro.keySet()) {
            Decimal indice = promedioDe(puntajesPorRegistro.get(registro)).setScale(1, RoundingMode.HALF_UP);
            if (capacitaciones.contains(registro)) {
                capsActualizar.add(new Capacitaci_n__c(Id = registro, Satisfacci_n_Capacitaci_n__c = indice));
            } else if (implementaciones.contains(registro)) {
                impsActualizar.add(new Delivery_y_Desarrollo__c(Id = registro, Satisfacion_del_Cliente__c = indice));
            }
        }
        guardar(capsActualizar);
        guardar(impsActualizar);
    }

    /** Promedio de los puntajes de las encuestas de un registro (de 0 a 10), sin redondear. */
    @TestVisible
    private static Decimal promedioDe(List<Decimal> puntajes) {
        Decimal suma = 0;
        for (Decimal p : puntajes) {
            suma += p;
        }
        return suma / puntajes.size();
    }

    /**
     * @description Recalcula todos los registros que tienen encuestas contestadas. Sirve para llenar de una vez los que se
     * contestaron antes de existir el trigger. Sobrescribe el valor que tengan. Por Apex anónimo: `EncuestaSatisfaccion.recalcularTodo();`
     */
    public static void recalcularTodo() {
        Set<Id> capacitaciones = new Set<Id>();
        Set<Id> implementaciones = new Set<Id>();
        for (Encuesta__c e : [
            SELECT Capacitacion__c, Implementacion__c FROM Encuesta__c
            WHERE Estatus__c = :EncuestaService.ESTATUS_CONTESTADA AND (Capacitacion__c != NULL OR Implementacion__c != NULL)
            WITH SYSTEM_MODE LIMIT 10000
        ]) {
            capacitaciones.add(e.Capacitacion__c);
            implementaciones.add(e.Implementacion__c);
        }
        recalcular(capacitaciones, implementaciones);
    }

    /** El registro puede tener reglas que impidan guardarlo: eso nunca debe tirar la respuesta del cliente. */
    private static void guardar(List<SObject> registros) {
        if (registros.isEmpty()) {
            return;
        }
        EncuestaSatisfaccionBloqueo.permitir = true; // es el único que puede escribir estos campos
        try {
            for (Database.SaveResult r : Database.update(registros, false, AccessLevel.SYSTEM_MODE)) {
                if (!r.isSuccess()) {
                    System.debug(LoggingLevel.WARN, 'No se pudo guardar la satisfacción del registro: ' + r.getErrors()[0].getMessage());
                }
            }
        } finally {
            EncuestaSatisfaccionBloqueo.permitir = false;
        }
    }

    /**
     * true = la capacitación o implementación tiene la calificación CAPTURADA A MANO (encuesta fuera de Salesforce): su campo de satisfacción
     * trae valor pero no hay ninguna encuesta contestada en el sistema. A esos registros no se les manda encuesta, para no duplicar a quien ya contestó.
     */
    /** Pruebas: ids (separados por coma) que se tratan como "sin envío"; null = lo que diga la etiqueta Encuesta_Registros_Sin_Envio. */
    @TestVisible private static String simularSinEnvio;

    /** true = el registro está en la lista de la etiqueta Encuesta_Registros_Sin_Envio: su calificación la captura el equipo a mano y no se le manda encuesta. */
    public static Boolean registroSinEnvio(Id registroId) {
        if (registroId == null) {
            return false;
        }
        String lista = simularSinEnvio != null ? simularSinEnvio : (Test.isRunningTest() ? '' : Label.Encuesta_Registros_Sin_Envio);
        String clave = String.valueOf(registroId).left(15);
        for (String token : lista.split('[,;\\s]+')) {
            if (String.isNotBlank(token) && token.trim().left(15) == clave) {
                return true;
            }
        }
        return false;
    }

    public static Boolean calificacionCapturadaAMano(Id registroId) {
        if (registroId == null) {
            return false;
        }
        if (registroSinEnvio(registroId)) {
            return true;
        }
        String objeto = registroId.getSObjectType().getDescribe().getName();
        Boolean esCapacitacion = objeto == 'Capacitaci_n__c';
        String campo = esCapacitacion ? 'Satisfacci_n_Capacitaci_n__c' : 'Satisfacion_del_Cliente__c';
        String campoOrigen = esCapacitacion ? 'Capacitacion__c' : 'Implementacion__c';
        List<SObject> filas = Database.queryWithBinds('SELECT ' + campo + ' FROM ' + objeto + ' WHERE Id = :id', new Map<String, Object>{ 'id' => registroId }, AccessLevel.SYSTEM_MODE);
        if (filas.isEmpty() || filas[0].get(campo) == null) {
            return false;
        }
        Integer contestadas = Database.countQueryWithBinds(
            'SELECT COUNT() FROM Encuesta__c WHERE ' + campoOrigen + ' = :id AND Estatus__c = \'Contestada\'',
            new Map<String, Object>{ 'id' => registroId }, AccessLevel.SYSTEM_MODE
        );
        return contestadas == 0;
    }
}