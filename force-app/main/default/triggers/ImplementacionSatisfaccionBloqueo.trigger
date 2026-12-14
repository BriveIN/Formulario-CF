trigger ImplementacionSatisfaccionBloqueo on Delivery_y_Desarrollo__c (before insert, before update) {
    EncuestaSatisfaccionBloqueo.proteger(Trigger.new, Trigger.oldMap, 'Satisfacion_del_Cliente__c');
}
