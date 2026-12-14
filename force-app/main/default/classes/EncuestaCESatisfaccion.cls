/**
 * @description Satisfacción de un registro (capacitación o implementación) a partir de sus encuestas contestadas.
 *
 * Regla (promedio de promedios):
 *  1. Por encuesta contestada: promedio de sus preguntas de escala (las del tipo; ver `ESCALAS`).
 *  2. Por registro: promedio de esos promedios, así cada asistente pesa igual aunque haya dejado preguntas vacías.
 *  3. Se guarda como porcentaje (escala x 10): 9.0 de 10 = 90 %.
 *     - Capacitación: `Capacitaci_n__c.Satisfaccion_capacitacion__c` (porcentaje sin decimales).
 *     - Implementación o proyecto: `Delivery_y_Desarrollo__c.Satisfacion_del_Cliente__c` (número con 2 decimales).
 *
 * Solo cuentan las encuestas en estatus Contestada: las reemplazadas, caducadas y sin responder no entran. Se recalcula
 * desde `EncuestaCETrigger` cada vez que una encuesta se contesta o deja de estar contestada, tomando todas las encuestas del
 * registro (no suma sobre el valor anterior), así un cambio de estatus nunca desajusta el dato. Si un registro se queda sin
 * encuestas contestadas no se borra su valor: puede haber uno capturado a mano.
 *
 * Todo corre en SYSTEM_MODE: lo dispara el cambio de una encuesta (el cliente la contesta como invitado, o lo hace un flow).
 */
public inherited sharing class EncuestaCESatisfaccion {
    /** Preguntas de escala que entran al promedio de cada tipo de encuesta. */
    @TestVisible
    private static final Map<String, List<String>> ESCALAS = new Map<String, List<String>>{
        EncuestaCEService.TIPO_EXPRESS_CAP => new List<String>{ 'Calificacion_Express__c' },
        EncuestaCEService.TIPO_EXPRESS_IMPL => new List<String>{ 'Calificacion_Express__c' },
        EncuestaCEService.TIPO_EXPRESS_PROY => new List<String>{ 'Calificacion_Express__c' }
    };

    /**
     * @description Promedio de las preguntas de escala de una encuesta, sin redondear. El cero cuenta como valor.
     * @param e Encuesta con sus campos de calificación cargados.
     * @return El promedio, o null si no tiene ninguna calificación.
     */
    public static Decimal indicadorExacto(Encuesta_CE__c e) {
        Decimal suma = 0;
        Integer n = 0;
        for (String campo : ESCALAS.containsKey(e.Tipo__c) ? ESCALAS.get(e.Tipo__c) : new List<String>()) {
            Object v = e.get(campo);
            if (v != null) {
                suma += Decimal.valueOf(String.valueOf(v));
                n++;
            }
        }
        return n == 0 ? null : suma / n;
    }

    /** Campos de calificación de todos los tipos, para consultarlos. */
    public static Set<String> camposDeEscala() {
        Set<String> campos = new Set<String>();
        for (List<String> lista : ESCALAS.values()) {
            campos.addAll(lista);
        }
        return campos;
    }

    /**
     * @description Promedio de promedios de un conjunto de encuestas, en porcentaje (escala x 10), sin redondear.
     * @param encuestas Encuestas contestadas del mismo registro.
     * @return El porcentaje, o null si ninguna tiene calificaciones.
     */
    public static Decimal porcentajeDe(List<Encuesta_CE__c> encuestas) {
        Decimal suma = 0;
        Integer n = 0;
        for (Encuesta_CE__c e : encuestas) {
            Decimal v = indicadorExacto(e);
            if (v != null) {
                suma += v;
                n++;
            }
        }
        return n == 0 ? null : suma / n * 10;
    }

    /**
     * @description Punto de entrada del trigger: detecta los registros cuyas encuestas contestadas cambiaron y los recalcula.
     * @param actuales Encuestas tras el cambio (en un borrado, las borradas).
     * @param anteriores Encuestas antes del cambio por Id, o null si no aplica (alta o borrado).
     */
    public static void alCambiar(List<Encuesta_CE__c> actuales, Map<Id, Encuesta_CE__c> anteriores) {
        Set<Id> capacitaciones = new Set<Id>();
        Set<Id> implementaciones = new Set<Id>();
        for (Encuesta_CE__c e : actuales) {
            Encuesta_CE__c antes = anteriores == null ? null : anteriores.get(e.Id);
            if (e.Estatus__c != EncuestaCEService.ESTATUS_CONTESTADA && antes?.Estatus__c != EncuestaCEService.ESTATUS_CONTESTADA) {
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
        List<String> campos = new List<String>(camposDeEscala());
        List<Encuesta_CE__c> contestadas = (List<Encuesta_CE__c>) Database.queryWithBinds(
            'SELECT Id, Tipo__c, Capacitacion__c, Implementacion__c, ' + String.join(campos, ', ') + ' FROM Encuesta_CE__c ' +
            'WHERE Estatus__c = :contestada AND (Capacitacion__c IN :caps OR Implementacion__c IN :imps)',
            new Map<String, Object>{ 'contestada' => EncuestaCEService.ESTATUS_CONTESTADA, 'caps' => capacitaciones, 'imps' => implementaciones },
            AccessLevel.SYSTEM_MODE
        );
        Map<Id, List<Encuesta_CE__c>> porRegistro = new Map<Id, List<Encuesta_CE__c>>();
        for (Encuesta_CE__c e : contestadas) {
            Id registro = e.Capacitacion__c != null ? e.Capacitacion__c : e.Implementacion__c;
            if (!porRegistro.containsKey(registro)) {
                porRegistro.put(registro, new List<Encuesta_CE__c>());
            }
            porRegistro.get(registro).add(e);
        }

        List<Capacitaci_n__c> capsActualizar = new List<Capacitaci_n__c>();
        List<Delivery_y_Desarrollo__c> impsActualizar = new List<Delivery_y_Desarrollo__c>();
        for (Id registro : porRegistro.keySet()) {
            Decimal porcentaje = porcentajeDe(porRegistro.get(registro));
            if (porcentaje == null) {
                continue;
            }
            if (capacitaciones.contains(registro)) {
                capsActualizar.add(new Capacitaci_n__c(Id = registro, Satisfaccion_capacitacion__c = porcentaje.setScale(0, RoundingMode.HALF_UP)));
            } else if (implementaciones.contains(registro)) {
                impsActualizar.add(new Delivery_y_Desarrollo__c(Id = registro, Satisfacion_del_Cliente__c = porcentaje.setScale(2, RoundingMode.HALF_UP)));
            }
        }
        guardar(capsActualizar);
        guardar(impsActualizar);
    }

    /**
     * @description Recalcula todos los registros que tienen encuestas contestadas. Sirve para llenar de una vez los que
     * se contestaron antes de existir el cálculo. Sobrescribe el valor que tengan. Se corre por Apex anónimo:
     * `EncuestaCESatisfaccion.recalcularTodo();`
     */
    public static void recalcularTodo() {
        Set<Id> capacitaciones = new Set<Id>();
        Set<Id> implementaciones = new Set<Id>();
        for (Encuesta_CE__c e : [
            SELECT Capacitacion__c, Implementacion__c FROM Encuesta_CE__c
            WHERE Estatus__c = :EncuestaCEService.ESTATUS_CONTESTADA AND (Capacitacion__c != NULL OR Implementacion__c != NULL)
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