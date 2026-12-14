/**
 * @description Pruebas de EncuestaPruebaController (herramienta de sandbox para mandar encuestas de prueba).
 * Solo corren en un sandbox: la clase se niega a funcionar en producción, y esta carpeta no se despliega allá.
 */
@IsTest
private class EncuestaPruebaControllerTest {
    private static String mensajeDe(String correo) {
        try {
            EncuestaPruebaController.enviarPrueba(correo);
        } catch (AuraHandledException e) {
            return e.getMessage();
        }
        return null;
    }

    @IsTest
    static void rechazaUnDominioNoPermitido() {
        String m = mensajeDe('alguien@gmail.com');
        Assert.isNotNull(m, 'Debió rechazarlo');
        Assert.isTrue(m.contains('brivesoluciones.com'), 'Mensaje: ' + m);
        Assert.areEqual(0, Limits.getEmailInvocations(), 'No debe mandar correo');
    }

    @IsTest
    static void rechazaUnCorreoInvalidoOVacio() {
        Assert.isTrue(mensajeDe('no-es-un-correo').contains('válido'));
        Assert.isTrue(mensajeDe('').contains('válido'));
        Assert.isTrue(mensajeDe(null).contains('válido'));
    }

    @IsTest
    static void seNiegaAFuncionarEnProduccion() {
        EncuestaPruebaController.simularProduccion = true;
        Assert.isTrue(mensajeDe('ana.perez@brivesoluciones.com').contains('sandbox'));
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta_Calidad__c], 'No debe crear nada');
    }

    @IsTest
    static void enviaYCreaLosDatosDePrueba() {
        EncuestaPruebaController.Resultado r = EncuestaPruebaController.enviarPrueba('  Ana.Perez.Lopez@BriveSoluciones.com ');

        Assert.areEqual('ana.perez.lopez@brivesoluciones.com', r.correo, 'Se normaliza a minúsculas y sin espacios');
        Assert.isTrue(Pattern.matches('https://.+/encuestas/\\?t=[0-9a-f]{64}', r.enlace), 'Enlace: ' + r.enlace);
        Assert.areEqual(1, Limits.getEmailInvocations(), 'Debe mandar un correo');

        Contact c = [SELECT FirstName, LastName, Email FROM Contact WHERE Email = 'ana.perez.lopez@brivesoluciones.com'];
        Assert.areEqual('Ana', c.FirstName);
        Assert.areEqual('Perez Lopez', c.LastName, 'El apellido se deduce del resto del correo');
        Encuesta_Calidad__c e = [SELECT Estatus__c, Tipo__c FROM Encuesta_Calidad__c WHERE Contacto__c = :c.Id];
        Assert.areEqual('Enviada', e.Estatus__c);
        Assert.areEqual('Mes 3', e.Tipo__c);
    }

    @IsTest
    static void cadaEnvioAlMismoCorreoCreaSuPropioRegistroYEnlace() {
        String primero = EncuestaPruebaController.enviarPrueba('ana.perez@brivesoluciones.com').enlace;
        String segundo = EncuestaPruebaController.enviarPrueba('ana.perez@brivesoluciones.com').enlace;

        Assert.areNotEqual(primero, segundo, 'Cada envío trae su propio enlace');
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta_Calidad__c], 'Queda un registro por envío');
        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'ana.perez@brivesoluciones.com'], 'El contacto se reutiliza');
        Assert.areEqual(1, [SELECT COUNT() FROM Programa_de_Acompa_amiento__c WHERE Name LIKE 'PRUEBA Encuestas%'], 'El programa se reutiliza');
        Assert.areEqual(2, Limits.getEmailInvocations(), 'Y sale un correo por envío');
        Assert.areEqual('Reemplazada', [SELECT Estatus__c FROM Encuesta_Calidad__c WHERE Token__c = :primero.substringAfter('?t=')].Estatus__c,
            'El enlace anterior deja de servir');
        Assert.areEqual('Enviada', [SELECT Estatus__c FROM Encuesta_Calidad__c WHERE Token__c = :segundo.substringAfter('?t=')].Estatus__c);
    }

    @IsTest
    static void reutilizaUnContactoDePruebaDeOtraCuentaYNoChocaConLosDuplicados() {
        // Regresión: un contacto con ese correo en otra cuenta de prueba hacía fallar el insert (regla de duplicados).
        Account otra = new Account(Name = 'PRUEBA Encuestas - otra');
        insert otra;
        Contact previo = new Contact(FirstName = 'Ana', LastName = 'Previa', Email = 'ana.previa@brivesoluciones.com', AccountId = otra.Id);
        insert previo;

        EncuestaPruebaController.enviarPrueba('ana.previa@brivesoluciones.com');

        Assert.areEqual(1, [SELECT COUNT() FROM Contact WHERE Email = 'ana.previa@brivesoluciones.com'], 'Reutiliza el de prueba');
    }

    @IsTest
    static void uncorreoSinPuntosUsaApellidoPrueba() {
        EncuestaPruebaController.enviarPrueba('miguel@brivesoluciones.com');
        Contact c = [SELECT FirstName, LastName FROM Contact WHERE Email = 'miguel@brivesoluciones.com'];
        Assert.areEqual('Miguel', c.FirstName);
        Assert.areEqual('Prueba', c.LastName);
    }
}
