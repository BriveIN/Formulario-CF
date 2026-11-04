/**
 * Mantiene la satisfacción de la capacitación o implementación de una encuesta cuando esta se contesta o deja de estar
 * contestada. La lógica vive en `EncuestaSatisfaccion`.
 */
trigger EncuestaTrigger on Encuesta__c (after insert, after update, after delete) {
    EncuestaSatisfaccion.alCambiar(Trigger.isDelete ? Trigger.old : Trigger.new, Trigger.isUpdate ? Trigger.oldMap : null);
}
