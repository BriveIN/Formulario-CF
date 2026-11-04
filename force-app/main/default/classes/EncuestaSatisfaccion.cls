/**
 * @description Satisfacción de una capacitación o implementación a partir de sus encuestas contestadas (las express del
 * Centro de Especialidad). Es lo que leen reportes del negocio como "Proyectos finalizados - Satisfacción".
 *
 * Regla (promedio de promedios):
 *  1. Por encuesta contestada: su `Puntaje__c` (en las express, la calificación del especialista de 1 a 10).
 *  2. Por registro: promedio de esos puntajes, así cada asistente pesa igual.
 *  3. Se guarda como porcentaje (escala x 10): 9.0 de 10 = 90 %.
 *     - Capacitación: `Capacitaci_n__c.Satisfaccion_capacitacion__c` (sin decimales).
 *     - Implementación o proyecto: `Delivery_y_Desarrollo__c.Satisfacion_del_Cliente__c` (2 decimales).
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
    /** Escala de 1 a 10 -> porcentaje. */
    @TestVisible private static final Integer FACTOR_PORCENTAJE = 10;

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
            Decimal porcentaje = porcentajeDe(puntajesPorRegistro.get(registro));
            if (capacitaciones.contains(registro)) {
                capsActualizar.add(new Capacitaci_n__c(Id = registro, Satisfaccion_capacitacion__c = porcentaje.setScale(0, RoundingMode.HALF_UP)));
            } else if (implementaciones.contains(registro)) {
                impsActualizar.add(new Delivery_y_Desarrollo__c(Id = registro, Satisfacion_del_Cliente__c = porcentaje.setScale(2, RoundingMode.HALF_UP)));
            }
        }
        guardar(capsActualizar);
        guardar(impsActualizar);
    }

    /** Promedio de los puntajes de las encuestas de un registro, en porcentaje y sin redondear. */
    @TestVisible
    private static Decimal porcentajeDe(List<Decimal> puntajes) {
        Decimal suma = 0;
        for (Decimal p : puntajes) {
            suma += p;
        }
        return suma / puntajes.size() * FACTOR_PORCENTAJE;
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
        for (Database.SaveResult r : Database.update(registros, false, AccessLevel.SYSTEM_MODE)) {
            if (!r.isSuccess()) {
                System.debug(LoggingLevel.WARN, 'No se pudo guardar la satisfacción del registro: ' + r.getErrors()[0].getMessage());
            }
        }
    }
}
