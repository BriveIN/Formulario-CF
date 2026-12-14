trigger ImplementacionEnvioAutomatico on Delivery_y_Desarrollo__c (after update) {
    EncuestaAutoEnvio.alActualizar(Trigger.new, Trigger.oldMap);
}
