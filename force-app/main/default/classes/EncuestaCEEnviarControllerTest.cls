/**
 * @description Pruebas de EncuestaCEEnviarController (herramienta de envío de pruebas, solo sandbox).
 */
@IsTest
private class EncuestaCEEnviarControllerTest {
    private static final String CAP = 'Express Capacitación';
    private static final String IMPL = 'Express Implementación';
    private static final String PROY = 'Express Proyecto';

    private static String mensajeDe(String tipo, String correo) {
        try {
            EncuestaCEEnviarController.enviarPrueba(tipo, correo);
        } catch (AuraHandledException e) {
            return e.getMessage();
        }
        return null;
    }

    @IsTest
    static void cadaTipoCreaSuEncuestaNuevaConSuEnlace() {
        for (String tipo : new List<String>{ CAP, IMPL, PROY }) {
            EncuestaCEEnviarController.Resultado r = EncuestaCEEnviarController.enviarPrueba(tipo, '  Ana.Perez@BriveSoluciones.com ');

            Assert.areEqual('ana.perez@brivesoluciones.com', r.correo, 'El correo se normaliza');
            Assert.isTrue(Pattern.matches('https://.+/encuestasce/\\?t=[0-9a-f]{64}', r.enlace), 'Enlace inesperado: ' + r.enlace);
            Encuesta_CE__c e = [
                SELECT Tipo__c, Estatus__c, Correo__c, Nombre_Completo__c, Referencia__c FROM Encuesta_CE__c
                WHERE Tipo__c = :tipo ORDER BY CreatedDate DESC LIMIT 1
            ];
            Assert.areEqual('Enviada', e.Estatus__c, tipo);
            Assert.areEqual('ana.perez@brivesoluciones.com', e.Correo__c);
            Assert.areEqual('Ana Perez', e.Nombre_Completo__c, 'El nombre sale del correo');
            Assert.isTrue(e.Referencia__c.startsWith('Prueba'), 'La referencia marca la encuesta como de prueba');
        }
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'ana.perez@brivesoluciones.com'], 'Reutiliza el contacto de prueba');
        Assert.areEqual(3, [SELECT COUNT() FROM Encuesta_CE__c]);
    }

    @IsTest
    static void mandarDosVecesDejaDosEncuestasIndependientes() {
        EncuestaCEEnviarController.Resultado a = EncuestaCEEnviarController.enviarPrueba(PROY, 'luis@brivesoluciones.com');
        EncuestaCEEnviarController.Resultado b = EncuestaCEEnviarController.enviarPrueba(PROY, 'luis@brivesoluciones.com');

        Assert.areNotEqual(a.enlace, b.enlace);
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta_CE__c WHERE Tipo__c = :PROY]);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c WHERE Estatus__c = 'Reemplazada'], 'La anterior sin contestar queda reemplazada');
    }

    @IsTest
    static void unTipoQueNoExisteSeRechaza() {
        Assert.areEqual('Elige la encuesta que quieres enviar.', mensajeDe(null, 'ana@brivesoluciones.com'));
        Assert.areEqual('Elige la encuesta que quieres enviar.', mensajeDe('Mes 3', 'ana@brivesoluciones.com'));
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta_CE__c]);
    }

    @IsTest
    static void soloAceptaCorreosValidosDeLosDominiosPermitidos() {
        Assert.areEqual('Escribe un correo electrónico válido.', mensajeDe(PROY, 'no-es-correo'));
        Assert.areEqual('Escribe un correo electrónico válido.', mensajeDe(PROY, ''));
        Assert.areEqual('Escribe un correo electrónico válido.', mensajeDe(PROY, null));
        Assert.isTrue(mensajeDe(PROY, 'alguien@gmail.com').startsWith('Solo se puede enviar a correos de:'));
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta_CE__c], 'No se crea nada si el correo no pasa');
        Assert.areEqual(0, [SELECT COUNT() FROM Contact WHERE Email = 'alguien@gmail.com']);
    }

    @IsTest
    static void seNiegaACorrerEnProduccion() {
        EncuestaCEEnviarController.simularProduccion = true;
        Assert.areEqual('Esta herramienta solo funciona en un sandbox.', mensajeDe(PROY, 'ana@brivesoluciones.com'));
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta_CE__c]);
    }
}