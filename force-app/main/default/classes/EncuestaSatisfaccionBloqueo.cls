/**
 * @description Los campos de satisfacción de Capacitación e Implementación los calcula SOLO el sistema (EncuestaSatisfaccion).
 * Esta clase impide que cualquier persona los cambie a mano, por pantalla, importación o API: al guardar el registro, un cambio
 * a esos campos se rechaza, salvo:
 *  - el que hace EncuestaSatisfaccion (marca `permitir`);
 *  - el de quien tenga el permiso personalizado `Editar_Satisfaccion_Manual` (permission set Encuesta_Satisfaccion_Manual,
 *    asignado solo al administrador);
 *  - cualquier cambio si la etiqueta Encuesta_Satisfaccion_Editable = "true" (interruptor general, normalmente "false").
 * Al crear un registro (por ejemplo al clonar) el valor se deja vacío en vez de copiarse, salvo para quien tiene el permiso.
 */
public without sharing class EncuestaSatisfaccionBloqueo {
    /** Solo lo activa EncuestaSatisfaccion mientras guarda el promedio calculado. */
    public static Boolean permitir = false;

    /** Permiso personalizado que deja editar la satisfacción a mano. */
    public static final String PERMISO_MANUAL = 'Editar_Satisfaccion_Manual';

    /** Pruebas: fuerza el campo abierto (true) o cerrado (false); null = lo que diga la etiqueta (en pruebas, cerrado). */
    @TestVisible public static Boolean simularEditable;

    /** Pruebas: simula que el usuario tiene (true) o no (false) el permiso manual; null = el permiso real (en pruebas, sin permiso). */
    @TestVisible public static Boolean simularPermisoManual;

    /** true = el equipo puede capturar la calificación a mano (etiqueta Encuesta_Satisfaccion_Editable = "true"): no se bloquea ninguna edición. */
    public static Boolean editable() {
        if (simularEditable != null) {
            return simularEditable;
        }
        return !Test.isRunningTest() && Label.Encuesta_Satisfaccion_Editable.trim().toLowerCase() == 'true';
    }

    /** true = el usuario que guarda tiene el permiso personalizado Editar_Satisfaccion_Manual. */
    public static Boolean tienePermisoManual() {
        if (simularPermisoManual != null) {
            return simularPermisoManual;
        }
        return !Test.isRunningTest() && FeatureManagement.checkPermission(PERMISO_MANUAL);
    }

    @TestVisible private static final String MENSAJE = 'Este campo lo calcula el sistema con las encuestas contestadas y no se puede editar.';

    public static void proteger(List<SObject> nuevos, Map<Id, SObject> anteriores, String campo) {
        if (permitir || editable() || tienePermisoManual()) {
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