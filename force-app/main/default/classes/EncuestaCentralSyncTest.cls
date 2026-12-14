@IsTest
private class EncuestaCentralSyncTest {
    @IsTest
    static void copiaLaEncuestaExpressConSuPuntajeYSusRespuestas() {
        insert new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = 'Express Capacitación', Estatus__c = 'Contestada', Correo__c = 'prueba@brivesoluciones.com',
            Empresa__c = 'Acme', Nombre_Completo__c = 'Prueba', Calificacion_Express__c = 9, Aspectos__c = 'Contenido;Tiempos',
            Temas_Resumen__c = 'Contenido: Temario', Mejora__c = 'Más ejemplos', Responsable__c = 'Lizbeth Hernández'
        );

        Test.startTest();
        Integer total = EncuestaCentralSync.sincronizar();
        Integer repetido = EncuestaCentralSync.sincronizar(); // idempotente
        Test.stopTest();

        Assert.areEqual(1, total);
        Assert.areEqual(1, repetido);
        List<Encuesta__c> centrales = [SELECT Puntaje__c, Area_Proceso__c, Definicion__c, Especialista__c FROM Encuesta__c];
        Assert.areEqual(1, centrales.size(), 'Sin duplicados');
        Assert.areEqual(9.0, centrales[0].Puntaje__c, 'La calificación es el puntaje');
        Assert.areEqual('Centro de Especialidad', centrales[0].Area_Proceso__c);
        Assert.areEqual('Lizbeth Hernández', centrales[0].Especialista__c);
        Assert.areEqual(4, [SELECT COUNT() FROM Respuesta_Encuesta__c], 'Una fila por pregunta contestada, sin repetirse');
    }
}
