@IsTest
private class EncuestaResumenLideresTest {
    private static final String CONFIG = 'liz@brivesoluciones.com|Liz|entorno; pao@brivesoluciones.com|Paola|evou,evaluatest';

    private static Encuesta__c encuesta(String token, String solucion, Id cuentaId, String estatus, Integer diasEnvio, Integer diasVence) {
        return new Encuesta__c(
            Token__c = token, Definicion__c = 'Satisfacción Implementación', Area_Proceso__c = 'Centro de Especialidad', Cuenta__c = cuentaId, Solucion__c = solucion,
            Estatus__c = estatus, Fecha_Envio__c = Datetime.now().addDays(diasEnvio), Fecha_Expiracion__c = Datetime.now().addDays(diasVence),
            Fecha_Respuesta__c = estatus == 'Contestada' ? Datetime.now().addDays(-1) : null, Puntaje__c = estatus == 'Contestada' ? 9 : null
        );
    }

    @TestSetup
    static void datos() {
        Account cuenta = new Account(Name = 'Cuenta Resumen');
        Account patito = new Account(Name = 'Patito Pruebas');
        insert new List<Account>{ cuenta, patito };
        Encuesta__c felices = encuesta('r-6', 'Entorno+ Felices', cuenta.Id, 'Enviada', -1, 5);
        felices.Definicion__c = 'Mes 3';
        felices.Area_Proceso__c = 'Clientes Felices';
        insert felices;
        insert new List<Encuesta__c>{
            encuesta('r-1', 'Entorno+ NOM035', cuenta.Id, 'Contestada', -3, 10),
            encuesta('r-2', 'Nuevo Evaluatest', cuenta.Id, 'Enviada', -30, 5),
            encuesta('r-3', 'Evou', cuenta.Id, 'Enviada', -2, -1),
            encuesta('r-4', 'Evou', cuenta.Id, 'Enviada', -40, -20),
            encuesta('r-5', 'Entorno+', patito.Id, 'Enviada', -1, 5)
        };
    }

    @IsTest
    static void cadaLiderRecibeSoloSusSoluciones() {
        EncuestaResumenLideres.configuracionDePrueba = CONFIG;
        EncuestaResumenLideres.simularSandbox = false;
        EncuestaResumenLideres.copiasDePrueba = 'uno@brivesoluciones.com, dos@brivesoluciones.com';
        Test.startTest();
        new EncuestaResumenLideres().execute(null);
        Test.stopTest();

        Assert.areEqual(2, EncuestaResumenLideres.correosArmados.size());
        Messaging.SingleEmailMessage liz = EncuestaResumenLideres.correosArmados[0];
        Messaging.SingleEmailMessage pao = EncuestaResumenLideres.correosArmados[1];
        Assert.areEqual('liz@brivesoluciones.com', liz.getToAddresses()[0]);
        Assert.areEqual(new List<String>{ 'uno@brivesoluciones.com', 'dos@brivesoluciones.com' }, liz.getCcAddresses(), 'Van en copia');
        Assert.isTrue(liz.getHtmlBody().contains('Entorno+ NOM035'));
        Assert.isTrue(liz.getHtmlBody().contains('Semana del ' + Datetime.now().addDays(-7).format('dd/MM') + ' al ' + Datetime.now().format('dd/MM/yyyy')), 'Dice de qué día a qué día es');
        Encuesta__c una = [SELECT Id FROM Encuesta__c WHERE Token__c = 'r-1'];
        Assert.isTrue(liz.getHtmlBody().contains('/lightning/r/Encuesta__c/' + una.Id + '/view'), 'Cada fila enlaza a su encuesta');
        Assert.isFalse(liz.getHtmlBody().contains('Patito'), 'Las cuentas de prueba no entran');
        Assert.isFalse(liz.getHtmlBody().contains('Evou'));
        Assert.isFalse(liz.getHtmlBody().contains('Entorno+ Felices'), 'Las de Clientes Felices no entran');
        Assert.isTrue(pao.getHtmlBody().contains('Nuevo Evaluatest'), 'La pendiente vigente entra aunque sea vieja');
        Assert.isTrue(pao.getSubject().contains('0 contestadas esta semana · 1 sin contestar'), pao.getSubject());
        Assert.isTrue(pao.getHtmlBody().contains('Ya no se pueden contestar (1)'), 'Solo la caducada de esta semana');
        Assert.isTrue(pao.getHtmlBody().contains('Toque 1/' + EncuestaToques.MAX_TOQUES), 'Las vigentes dicen en qué toque van');
    }

    @IsTest
    static void lasPendientesDicenCuandoSalioCadaToque() {
        Account cuenta = [SELECT Id FROM Account WHERE Name = 'Cuenta Resumen'];
        Opportunity op = new Opportunity(Name = 'Op resumen', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today());
        insert op;
        Capacitaci_n__c cap = new Capacitaci_n__c(Name = 'Cap resumen', Oportunidad__c = op.Id, Cuenta_Comercial__c = cuenta.Id);
        insert cap;
        Encuesta__c primera = encuesta('t-1', 'Evou', cuenta.Id, 'Reemplazada', -6, 1);
        Encuesta__c segunda = encuesta('t-2', 'Evou', cuenta.Id, 'Enviada', -2, 9);
        primera.Numero_Toque__c = 1;
        segunda.Numero_Toque__c = 2;
        for (Encuesta__c e : new List<Encuesta__c>{ primera, segunda }) {
            e.Capacitacion__c = cap.Id;
            e.Correo_Destinatario__c = 'cliente@empresa.test';
        }
        insert new List<Encuesta__c>{ primera, segunda };

        EncuestaResumenLideres.configuracionDePrueba = CONFIG;
        EncuestaResumenLideres.simularSandbox = false;
        new EncuestaResumenLideres().execute(null);

        String plano = EncuestaResumenLideres.correosArmados[1].getPlainTextBody();
        Assert.isTrue(plano.contains('Toque 1 · ' + primera.Fecha_Envio__c.format('dd/MM') + ', Toque 2 · ' + segunda.Fecha_Envio__c.format('dd/MM')), plano);
    }

    @IsTest
    static void enSandboxNoLlegaALosLideres() {
        EncuestaResumenLideres.configuracionDePrueba = CONFIG;
        EncuestaResumenLideres.simularSandbox = true;
        Test.startTest();
        new EncuestaResumenLideres().execute(null);
        Test.stopTest();
        for (Messaging.SingleEmailMessage m : EncuestaResumenLideres.correosArmados) {
            Assert.isFalse(m.getToAddresses()[0].startsWith('liz@') || m.getToAddresses()[0].startsWith('pao@'));
        }
    }

    @IsTest
    static void laPruebaVaSoloAUnaDireccionDeBrive() {
        EncuestaResumenLideres.configuracionDePrueba = CONFIG;
        EncuestaResumenLideres.copiasDePrueba = 'uno@brivesoluciones.com';
        EncuestaResumenLideres.enviarPrueba('revisa@brivesoluciones.com');
        Assert.isTrue(EncuestaResumenLideres.correosArmados[0].getCcAddresses() == null || EncuestaResumenLideres.correosArmados[0].getCcAddresses().isEmpty(), 'La prueba no lleva copia');
        Assert.areEqual('revisa@brivesoluciones.com', EncuestaResumenLideres.correosArmados[1].getToAddresses()[0]);
        try {
            EncuestaResumenLideres.enviarPrueba('alguien@cliente.com');
            Assert.fail('Debió rechazar la dirección externa');
        } catch (IllegalArgumentException e) {
            Assert.isTrue(e.getMessage().contains('brivesoluciones'));
        }
    }

    @IsTest
    static void seProgramaUnaSolaVezLosViernes() {
        Test.startTest();
        Id uno = EncuestaResumenLideres.programar();
        Assert.areEqual(uno, EncuestaResumenLideres.programar());
        Assert.areEqual(EncuestaResumenLideres.CRON_VIERNES_9AM, [SELECT CronExpression FROM CronTrigger WHERE Id = :uno].CronExpression);
        Test.stopTest();
    }

    @IsTest
    static void laEtiquetaTraeALosTresLideres() {
        Assert.areEqual(3, EncuestaResumenLideres.lideres().size());
    }
}
