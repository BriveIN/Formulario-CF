/**
 * @description Pruebas de EncuestaCEEstatusJob: seguimiento a los 3 días hábiles y caducidad a los 15 días naturales.
 * Todas usan fechas fijas (el lunes 19 de octubre de 2026 a las 10:00) para no depender del día en que corren.
 */
@IsTest
private class EncuestaCEEstatusJobTest {
    private static final Datetime LUNES = Datetime.newInstance(Date.newInstance(2026, 10, 19), Time.newInstance(10, 0, 0, 0));

    private static Encuesta_CE__c crear(String estatus, Datetime envio) {
        Encuesta_CE__c e = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(),
            Tipo__c = 'Express Proyecto',
            Estatus__c = estatus,
            Empresa__c = 'Acme SA',
            Nombre_Completo__c = 'Ana Pérez',
            Correo__c = 'ana@acme.test',
            Fecha_Envio__c = envio
        );
        insert e;
        return e;
    }

    private static String estatusDe(Encuesta_CE__c e) {
        return [SELECT Estatus__c FROM Encuesta_CE__c WHERE Id = :e.Id].Estatus__c;
    }

    @IsTest
    static void losDiasHabilesNoCuentanSabadoNiDomingo() {
        // lunes + 3 hábiles = jueves; viernes, sábado y domingo + 3 = miércoles
        Assert.areEqual(LUNES.addDays(3), EncuestaCEEstatusJob.sumarDiasHabiles(LUNES, 3), 'Lunes -> jueves');
        Assert.areEqual(LUNES.addDays(4).addDays(5), EncuestaCEEstatusJob.sumarDiasHabiles(LUNES.addDays(4), 3), 'Viernes -> miércoles');
        Assert.areEqual(LUNES.addDays(5).addDays(4), EncuestaCEEstatusJob.sumarDiasHabiles(LUNES.addDays(5), 3), 'Sábado -> miércoles');
        Assert.areEqual(LUNES.addDays(6).addDays(3), EncuestaCEEstatusJob.sumarDiasHabiles(LUNES.addDays(6), 3), 'Domingo -> miércoles');
        Assert.areEqual(LUNES, EncuestaCEEstatusJob.sumarDiasHabiles(LUNES, 0));
    }

    @IsTest
    static void aLos3DiasHabilesSinContestarPasaASeguimiento() {
        Encuesta_CE__c e = crear('Enviada', LUNES);

        EncuestaCEEstatusJob.Resultado antes = EncuestaCEEstatusJob.actualizarEstados(LUNES.addDays(3).addMinutes(-1));
        Assert.areEqual(0, antes.aSeguimiento, 'Todavía no se cumplen los 3 días hábiles (jueves 10:00)');
        Assert.areEqual('Enviada', estatusDe(e));

        EncuestaCEEstatusJob.Resultado r = EncuestaCEEstatusJob.actualizarEstados(LUNES.addDays(3));
        Assert.areEqual(1, r.aSeguimiento);
        Assert.areEqual(0, r.caducadas);
        Assert.areEqual('Sin respuesta', estatusDe(e));
    }

    @IsTest
    static void elFinDeSemanaNoCuentaParaElSeguimiento() {
        Encuesta_CE__c e = crear('Enviada', LUNES.addDays(4)); // enviada el viernes

        // sábado, domingo y lunes no cuentan como 3 días naturales de espera
        EncuestaCEEstatusJob.actualizarEstados(LUNES.addDays(7));
        Assert.areEqual('Enviada', estatusDe(e), 'El viernes + 3 días naturales es el lunes, pero faltan hábiles');

        EncuestaCEEstatusJob.actualizarEstados(LUNES.addDays(9)); // miércoles 10:00 = viernes + 3 hábiles
        Assert.areEqual('Sin respuesta', estatusDe(e));
    }

    @IsTest
    static void aLos15DiasNaturalesCaducaSeaCualSeaSuEstatusPrevio() {
        Encuesta_CE__c enviada = crear('Enviada', LUNES);
        Encuesta_CE__c seguimiento = crear('Sin respuesta', LUNES);

        EncuestaCEEstatusJob.Resultado antes = EncuestaCEEstatusJob.actualizarEstados(LUNES.addDays(15).addMinutes(-1));
        Assert.areEqual(0, antes.caducadas, 'A los 14 días y 23:59 todavía no');
        Assert.areEqual('Sin respuesta', estatusDe(enviada), 'Pero la enviada ya pasó por seguimiento');
        Assert.areEqual('Sin respuesta', estatusDe(seguimiento));

        EncuestaCEEstatusJob.Resultado r = EncuestaCEEstatusJob.actualizarEstados(LUNES.addDays(15));
        Assert.areEqual(2, r.caducadas);
        Assert.areEqual('Expirada', estatusDe(enviada), 'La etiqueta de este valor es Caducada');
        Assert.areEqual('Expirada', estatusDe(seguimiento));
    }

    @IsTest
    static void unaEnviadaMuyViejaCaducaDeUnaVezSinPasarPorSeguimiento() {
        Encuesta_CE__c e = crear('Enviada', LUNES);

        EncuestaCEEstatusJob.Resultado r = EncuestaCEEstatusJob.actualizarEstados(LUNES.addDays(40));

        Assert.areEqual(1, r.caducadas);
        Assert.areEqual(0, r.aSeguimiento);
        Assert.areEqual('Expirada', estatusDe(e));
    }

    @IsTest
    static void lasQueNoEstanEnEsperaNoSeTocan() {
        Encuesta_CE__c contestada = crear('Contestada', LUNES);
        Encuesta_CE__c reemplazada = crear('Reemplazada', LUNES);
        Encuesta_CE__c pendiente = crear('Pendiente', null);
        Encuesta_CE__c pendienteConFecha = crear('Pendiente', LUNES);

        EncuestaCEEstatusJob.Resultado r = EncuestaCEEstatusJob.actualizarEstados(LUNES.addDays(60));

        Assert.areEqual(0, r.aSeguimiento + r.caducadas);
        Assert.areEqual('Contestada', estatusDe(contestada));
        Assert.areEqual('Reemplazada', estatusDe(reemplazada));
        Assert.areEqual('Pendiente', estatusDe(pendiente));
        Assert.areEqual('Pendiente', estatusDe(pendienteConFecha));
    }

    @IsTest
    static void unaEnSeguimientoNoSeVuelveATocarAntesDeCaducar() {
        Encuesta_CE__c e = crear('Sin respuesta', LUNES);

        EncuestaCEEstatusJob.Resultado r = EncuestaCEEstatusJob.actualizarEstados(LUNES.addDays(10));

        Assert.areEqual(0, r.aSeguimiento + r.caducadas);
        Assert.areEqual('Sin respuesta', estatusDe(e));
    }

    @IsTest
    static void elProcesoProgramadoSePuedeProgramarYCorreSinErrores() {
        Test.startTest();
        Id trabajo = EncuestaCEEstatusJob.programar();
        Test.stopTest();

        CronTrigger ct = [SELECT CronExpression, CronJobDetail.Name FROM CronTrigger WHERE Id = :trabajo];
        Assert.areEqual(EncuestaCEEstatusJob.CRON_CADA_HORA, ct.CronExpression);
        Assert.areEqual(EncuestaCEEstatusJob.NOMBRE_TRABAJO, ct.CronJobDetail.Name);
    }
}