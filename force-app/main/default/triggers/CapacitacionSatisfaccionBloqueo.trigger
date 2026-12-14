trigger CapacitacionSatisfaccionBloqueo on Capacitaci_n__c (before insert, before update) {
    EncuestaSatisfaccionBloqueo.proteger(Trigger.new, Trigger.oldMap, 'Satisfaccion_capacitacion__c');
}
