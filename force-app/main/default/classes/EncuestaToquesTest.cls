@IsTest
private class EncuestaToquesTest {
    @TestSetup
    static void acceso() {
        EncuestaTestAcceso.asignar();
    }

    private static final Datetime AHORA = Datetime.newInstance(2026, 11, 20, 12, 0, 0);

    private static Encuesta__c enviada(Integer hace, String estatus) {
        EncuestaToques.inicioDiasHabiles = Datetime.newInstance(2000, 1, 1); // las pruebas usan siempre la regla de días hábiles
        return new Encuesta__c(Estatus__c = estatus, Fecha_Envio__c = AHORA.addDays(-hace));
    }

    @IsTest
    static void lasEnviadasAntesDelCambioConservanElCalendarioEnDiasNaturales() {
        List<Encuesta__c> previas = new List<Encuesta__c>{ enviada(2, 'Enviada') }; // primer envío el 18-nov: antes del 20-nov
        EncuestaToques.inicioDiasHabiles = Datetime.newInstance(2026, 11, 20, 0, 0, 0);
        EncuestaToques.Decision d = EncuestaToques.decidir(previas, AHORA);
        Assert.areEqual(AHORA.addDays(-2).addDays(3), d.desde, 'Calendario anterior: 3 días naturales');
        // y las nuevas (primer envío desde el 20-nov) usan días hábiles
        EncuestaToques.Decision nueva = EncuestaToques.decidir(new List<Encuesta__c>{ new Encuesta__c(Estatus__c = 'Enviada', Fecha_Envio__c = AHORA) }, AHORA);
        Assert.areEqual(EncuestaToques.sumarDiasHabiles(AHORA, 3), nueva.desde, 'Calendario nuevo: 3 días hábiles');
    }

    @IsTest
    static void sinHistorialSeMandaElPrimerToque() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaToques.Decision d = EncuestaToques.decidir(null, AHORA);
        Assert.isTrue(d.puede);
        Assert.areEqual(1, d.toque);
        Assert.isNull(d.desde);
        Assert.isFalse(d.termino);
        Assert.isTrue(EncuestaToques.decidir(new List<Encuesta__c>(), AHORA).puede);
    }
    }

    @IsTest
    static void unaEncuestaPendienteNuncaMandadaNoCuentaYSeReutiliza() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Encuesta__c pendiente = new Encuesta__c(Estatus__c = 'Pendiente', Fecha_Expiracion__c = AHORA.addDays(5));
        EncuestaToques.Decision d = EncuestaToques.decidir(new List<Encuesta__c>{ pendiente }, AHORA);
        Assert.isTrue(d.puede);
        Assert.areEqual(1, d.toque, 'No cuenta como toque');
        Assert.isTrue(pendiente === d.pendiente, 'Es la misma encuesta pendiente');
        // vencida: ya no se reutiliza
        pendiente.Fecha_Expiracion__c = AHORA.addDays(-1);
        Assert.isNull(EncuestaToques.decidir(new List<Encuesta__c>{ pendiente }, AHORA).pendiente);
    }
    }

    @IsTest
    static void siYaContestoNoSeLeVuelveAMandar() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaToques.Decision d = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(8, 'Reemplazada'), enviada(2, 'Contestada') }, AHORA);
        Assert.isFalse(d.puede);
        Assert.isTrue(d.termino);
        Assert.areEqual('Ya contestó esta encuesta.', d.motivo);
    }
    }

    @IsTest
    static void elToque2EsperaTresDiasDesdeElPrimerEnvio() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaToques.Decision antes = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(2, 'Enviada') }, AHORA);
        Assert.isFalse(antes.puede);
        Assert.isFalse(antes.termino);
        Assert.areEqual(2, antes.toque);
        Assert.areEqual(EncuestaToques.sumarDiasHabiles(AHORA.addDays(-2), 3), antes.desde, 'Tres días hábiles después del primer envío');
        Assert.isTrue(antes.motivo.contains('toque 1 de 3'), antes.motivo);

        EncuestaToques.Decision llegada = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(3, 'Enviada') }, AHORA);
        Assert.isTrue(llegada.puede, 'A los 3 días ya se puede');
        Assert.areEqual(2, llegada.toque);
    }
    }

    @IsTest
    static void elToque3RespetaElCalendarioYLaSeparacionMinima() {
        System.runAs(EncuestaTestAcceso.actual()) {
        // primero hace 7 días, segundo hace 1: el calendario (día 6) ya lo permite pero falta separación con el último
        EncuestaToques.Decision tarde = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(1, 'Enviada'), enviada(9, 'Reemplazada') }, AHORA);
        Assert.isFalse(tarde.puede);
        Assert.areEqual(3, tarde.toque);
        Assert.areEqual(EncuestaToques.sumarDiasHabiles(AHORA.addDays(-1), 3), tarde.desde, 'Tres días hábiles después del último envío');

        // primero hace 7, segundo hace 3: ya se puede
        EncuestaToques.Decision lista = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(3, 'Enviada'), enviada(9, 'Reemplazada') }, AHORA);
        Assert.isTrue(lista.puede);
        Assert.areEqual(3, lista.toque);

        // primero hace 4, segundo hace 3: calendario (día 6) todavía no
        EncuestaToques.Decision temprano = EncuestaToques.decidir(new List<Encuesta__c>{ enviada(3, 'Enviada'), enviada(4, 'Reemplazada') }, AHORA);
        Assert.isFalse(temprano.puede);
    }
    }

    @IsTest
    static void despuesDeTresToquesYaNoHayMas() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaToques.Decision d = EncuestaToques.decidir(
            new List<Encuesta__c>{ enviada(1, 'Enviada'), enviada(7, 'Reemplazada'), enviada(14, 'Reemplazada') }, AHORA
        );
        Assert.isFalse(d.puede);
        Assert.isTrue(d.termino);
        Assert.areEqual(3, d.toque);
        Assert.isTrue(d.motivo.contains('3 toques'), d.motivo);
    }
    }

    @IsTest
    static void lasLlavesSeparanAlContactoDeLosAdicionales() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Encuesta__c principal = new Encuesta__c();
        Encuesta__c extra = new Encuesta__c(Es_Adicional__c = true, Correo_Destinatario__c = 'Ana@Brivesoluciones.com');
        Assert.areEqual(EncuestaToques.llavePrincipal(), EncuestaToques.llavePersona(principal));
        Assert.areEqual(EncuestaToques.llaveAdicional('ana@brivesoluciones.com'), EncuestaToques.llavePersona(extra), 'Sin importar mayúsculas');
        Assert.areNotEqual(EncuestaToques.llavePersona(principal), EncuestaToques.llavePersona(extra));
    }
    }

    @IsTest
    static void unaEncuestaCaducadaSinContestarNoAdmiteMasToques() {
        System.runAs(EncuestaTestAcceso.actual()) {
        // el toque 1 salió hace 5 días y su plazo ya venció: no se puede mandar el toque 2 aunque ya toque
        Encuesta__c caducada = enviada(5, 'Enviada');
        caducada.Fecha_Expiracion__c = AHORA.addDays(-1);
        EncuestaToques.Decision d = EncuestaToques.decidir(new List<Encuesta__c>{ caducada }, AHORA);
        Assert.isFalse(d.puede);
        Assert.isTrue(d.termino);
        Assert.isTrue(d.motivo.contains('caducó'), d.motivo);
        // si todavía está vigente, el toque 2 sí se puede
        caducada.Fecha_Expiracion__c = AHORA.addDays(10);
        Assert.isTrue(EncuestaToques.decidir(new List<Encuesta__c>{ caducada }, AHORA).puede);
        // con el toque 2 ya mandado y vencido tampoco hay toque 3
        Encuesta__c primero = enviada(8, 'Reemplazada');
        primero.Fecha_Expiracion__c = AHORA.addDays(-3);
        Encuesta__c segundo = enviada(4, 'Enviada');
        segundo.Fecha_Expiracion__c = AHORA.addDays(-1);
        Assert.isFalse(EncuestaToques.decidir(new List<Encuesta__c>{ segundo, primero }, AHORA).puede);
    }
    }
}