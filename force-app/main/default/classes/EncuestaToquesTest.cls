@IsTest
private class EncuestaToquesTest {
    private static final Datetime AHORA = Datetime.newInstance(2026, 11, 20, 12, 0, 0);

    private static Encuesta__c enviada(Integer hace, String estatus) {
        return new Encuesta__c(Estatus__c = estatus, Fecha_Envio__c = AHORA.addDays(-hace));
    }

    @IsTest
    static void sinHistorialSeMandaElPrimerToque() {
        EncuestaToques.Decision d = EncuestaToques.decidir(null, AHORA);
        Assert.isTrue(d.puede);
        Assert.areEqual(1, d.toque);
        Assert.isNull(d.desde);
        Assert.isFalse(d.termino);
        Assert.isTrue(EncuestaToques.decidir(new List<Encuesta__c>(), AHORA).puede);
    }

    @IsTest
    static void unaEncuestaPendienteNuncaMandadaNoCuentaYSeReutiliza() {
        Encuesta__c pendiente = new Encuesta__c(Estatus__c = 'Pendiente', Fecha_Expiracion__c = AHORA.addDays(5));
        EncuestaToques.Decision d = EncuestaToques.decidir(new List<Encuesta__c>{ pendiente }, AHORA);
        Assert.isTrue(d.puede);
        Assert.areEqual(1, d.toque, 'No cuenta como toque');
        Assert.isTrue(pendiente === d.pendiente, 'Es la misma encuesta pendiente');
        // vencida: ya no se reutiliza
        pendiente.Fecha_Expiracion__c = AHORA.addDays(-1);
        Assert.isNull(EncuestaToques.decidir(new List<Encuesta__c>{ pendiente }, AHORA).pendiente);
    }

    @IsTest
    static void siYaContestoNoSeLeVuelveAMandar() {
        EncuestaToques.Decision d = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(8, 'Reemplazada'), enviada(2, 'Contestada') }, AHORA);
        Assert.isFalse(d.puede);
        Assert.isTrue(d.termino);
        Assert.areEqual('Ya contestó esta encuesta.', d.motivo);
    }

    @IsTest
    static void elToque2EsperaCincoDiasDesdeElPrimerEnvio() {
        EncuestaToques.Decision antes = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(2, 'Enviada') }, AHORA);
        Assert.isFalse(antes.puede);
        Assert.isFalse(antes.termino);
        Assert.areEqual(2, antes.toque);
        Assert.areEqual(AHORA.addDays(-2).addDays(5), antes.desde);
        Assert.isTrue(antes.motivo.contains('toque 1 de 3'), antes.motivo);

        EncuestaToques.Decision llegada = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(5, 'Enviada') }, AHORA);
        Assert.isTrue(llegada.puede, 'A los 5 días ya se puede');
        Assert.areEqual(2, llegada.toque);
    }

    @IsTest
    static void elToque3RespetaElCalendarioYLaSeparacionMinima() {
        // primero hace 12 días, segundo hace 3: el calendario ya lo permite pero falta separación con el último
        EncuestaToques.Decision tarde = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(3, 'Enviada'), enviada(12, 'Reemplazada') }, AHORA);
        Assert.isFalse(tarde.puede);
        Assert.areEqual(3, tarde.toque);
        Assert.areEqual(AHORA.addDays(-3).addDays(5), tarde.desde, 'Cinco días después del último envío');

        // primero hace 12, segundo hace 6: ya se puede
        EncuestaToques.Decision lista = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(6, 'Enviada'), enviada(12, 'Reemplazada') }, AHORA);
        Assert.isTrue(lista.puede);
        Assert.areEqual(3, lista.toque);

        // primero hace 7, segundo hace 6: calendario (día 10) todavía no
        EncuestaToques.Decision temprano = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(6, 'Enviada'), enviada(7, 'Reemplazada') }, AHORA);
        Assert.isFalse(temprano.puede);
    }

    @IsTest
    static void despuesDeTresToquesYaNoHayMas() {
        EncuestaToques.Decision d = EncuestaToques.decidir(
            new List<Encuesta__c>{ enviada(1, 'Enviada'), enviada(7, 'Reemplazada'), enviada(14, 'Reemplazada') }, AHORA
        );
        Assert.isFalse(d.puede);
        Assert.isTrue(d.termino);
        Assert.areEqual(3, d.toque);
        Assert.isTrue(d.motivo.contains('3 toques'), d.motivo);
    }

    @IsTest
    static void lasLlavesSeparanAlContactoDeLosAdicionales() {
        Encuesta__c principal = new Encuesta__c();
        Encuesta__c extra = new Encuesta__c(Es_Adicional__c = true, Correo_Destinatario__c = 'Ana@Brivesoluciones.com');
        Assert.areEqual(EncuestaToques.llavePrincipal(), EncuestaToques.llavePersona(principal));
        Assert.areEqual(EncuestaToques.llaveAdicional('ana@brivesoluciones.com'), EncuestaToques.llavePersona(extra), 'Sin importar mayúsculas');
        Assert.areNotEqual(EncuestaToques.llavePersona(principal), EncuestaToques.llavePersona(extra));
    }
}
