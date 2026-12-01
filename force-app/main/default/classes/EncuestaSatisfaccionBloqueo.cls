/**
 * @description Los campos de satisfacción de Capacitación e Implementación los calcula SOLO el sistema (EncuestaSatisfaccion).
 * Esta clase impide que cualquier persona los cambie a mano, incluso un administrador, por pantalla, importación o API: al
 * guardar el registro, un cambio a esos campos se rechaza, salvo el que hace EncuestaSatisfaccion (marca `permitir`).
 * Al crear un registro (por ejemplo al clonar) el valor se deja vacío en vez de copiarse.
 */
public without sharing class EncuestaSatisfaccionBloqueo {
    /** Solo lo activa EncuestaSatisfaccion mientras guarda el promedio calculado. */
    public static Boolean permitir = false;

    /** Pruebas: fuerza el campo abierto (true) o cerrado (false); null = lo que diga la etiqueta (en pruebas, cerrado). */
    @TestVisible public static Boolean simularEditable;

    /** true = el equipo puede capturar la calificación a mano (etiqueta Encuesta_Satisfaccion_Editable = "true"): no se bloquea ninguna edición. */
    public static Boolean editable() {
        if (simularEditable != null) {
            return simularEditable;
        }
        return !Test.isRunningTest() && Label.Encuesta_Satisfaccion_Editable.trim().toLowerCase() == 'true';
    }

    @TestVisible private static final String MENSAJE = 'Este campo lo calcula el sistema con las encuestas contestadas y no se puede editar.';

    public static void proteger(List<SObject> nuevos, Map<Id, SObject> anteriores, String campo) {
        if (permitir || editable()) {
            return;
        }
        for (SObject n : nuevos) {
            if (anteriores == null) {
                n.put(campo, null);
            } else if (n.get(campo) != anteriores.get(n.Id).get(campo)) {
                n.addError(campo, MENSAJE);
            }
        }
    }
}