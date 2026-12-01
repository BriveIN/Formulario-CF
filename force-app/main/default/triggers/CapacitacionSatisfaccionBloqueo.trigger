trigger CapacitacionSatisfaccionBloqueo on Capacitaci_n__c (before insert, before update) {
    EncuestaSatisfaccionBloqueo.proteger(Trigger.new, Trigger.oldMap, 'Satisfacci_n_Capacitaci_n__c');
}