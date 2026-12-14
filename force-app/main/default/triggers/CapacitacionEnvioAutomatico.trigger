trigger CapacitacionEnvioAutomatico on Capacitaci_n__c (after update) {
    EncuestaAutoEnvio.alActualizar(Trigger.new, Trigger.oldMap);
}
