@IsTest
private class EncuestaDashboardControllerTest {

    private static Respuesta_Encuesta__c resp(Id encuestaId, String clave, Decimal num, String opcion, String grupo, String comentario) {
        return new Respuesta_Encuesta__c(
            Encuesta__c = encuestaId, Clave_Pregunta__c = clave, Pregunta__c = clave,
            Valor_Numerico__c = num, Opcion__c = opcion, Grupo__c = grupo, Comentario__c = comentario
        );
    }

    @TestSetup
    static void datos() {
        EncuestaTestAcceso.asignar();
        System.runAs(EncuestaTestAcceso.actual()) {
        Account cuenta = new Account(Name = 'PRUEBA Dashboard');
        insert cuenta;
        Opportunity op = new Opportunity(Name = 'Op dashboard', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30));
        insert op;
        Capacitaci_n__c cap = new Capacitaci_n__c(Name = 'Cap dashboard', Oportunidad__c = op.Id, Cuenta_Comercial__c = cuenta.Id);
        insert cap;

        Encuesta__c mes = new Encuesta__c(
            Token__c = 'tok-mes-3', Definicion__c = 'Mes 3', Area_Proceso__c = 'Clientes Felices', Cuenta__c = cuenta.Id,
            Estatus__c = 'Contestada', Puntaje__c = 4,
            Fecha_Envio__c = Datetime.now().addDays(-2), Fecha_Respuesta__c = Datetime.now().addDays(-1)
        );
        Encuesta__c express = new Encuesta__c(
            Token__c = 'tok-express', Definicion__c = 'Satisfacción Capacitación', Area_Proceso__c = 'Centro de Especialidad',
            Cuenta__c = cuenta.Id, Estatus__c = 'Contestada', Puntaje__c = 9, Especialista__c = 'Ana Ruiz', Solucion__c = 'Evou',
            Capacitacion__c = cap.Id, Origen_Objeto__c = 'Capacitaci_n__c', Referencia__c = 'Capacitación de prueba', Numero_Toque__c = 2, Es_Adicional__c = true, Correo_Destinatario__c = 'ana@brivesoluciones.com',
            Fecha_Envio__c = Datetime.now().addDays(-2), Fecha_Respuesta__c = Datetime.now().addDays(-1)
        );
        Encuesta__c vencida = new Encuesta__c(
            Token__c = 'tok-vencida', Definicion__c = 'Mes 6', Area_Proceso__c = 'Clientes Felices', Cuenta__c = cuenta.Id,
            Estatus__c = 'Enviada', Fecha_Envio__c = Datetime.now().addDays(-20), Fecha_Expiracion__c = Datetime.now().addDays(-5)
        );
        insert new List<Encuesta__c>{ mes, express, vencida };

        insert new List<Respuesta_Encuesta__c>{
            resp(mes.Id, 'sesion', 7, null, null, null),
            resp(mes.Id, 'ejecutivo', 8, null, null, null),
            resp(mes.Id, 'objetivos', null, 'Parcialmente', null, null),
            resp(mes.Id, 'nps', 4, null, null, 'Falta seguimiento'),
            resp(mes.Id, 'necesidades_opcion', null, 'Clima', null, null),
            resp(mes.Id, 'siguiente_opcion', null, 'Recibir una propuesta', null, null),
            resp(express.Id, 'especialista', 9, null, null, null),
            resp(express.Id, 'detalles_aspecto', null, 'Contenido', 'Contenido', null),
            resp(express.Id, 'detalles_tema', null, 'Ejemplos', 'Contenido', null)
        };
    }
    }

    private static EncuestaDashboardController.Registro buscar(List<EncuestaDashboardController.Registro> lista, String definicion) {
        for (EncuestaDashboardController.Registro r : lista) {
            if (r.definicion == definicion) {
                return r;
            }
        }
        return null;
    }

    @IsTest
    static void aplanaEncuestasYRespuestas() {
        System.runAs(EncuestaTestAcceso.actual()) {
        List<EncuestaDashboardController.Registro> lista =
            EncuestaDashboardController.getRegistros(Date.today().addDays(-30), Date.today());
        Assert.areEqual(3, lista.size());

        EncuestaDashboardController.Registro mes = buscar(lista, 'Mes 3');
        Assert.areEqual('Mes 3', mes.etapa);
        Assert.areEqual('PRUEBA Dashboard', mes.cuenta);
        Assert.areEqual(7, mes.sesion);
        Assert.areEqual(8, mes.ejecutivo);
        Assert.areEqual('Parcialmente', mes.objetivo);
        Assert.areEqual('Falta seguimiento', mes.comentario);
        Assert.areEqual(new List<String>{ 'Clima' }, mes.necesidades);
        Assert.areEqual(new List<String>{ 'Recibir una propuesta' }, mes.proximosPasos);
        Assert.isTrue(mes.requiereSeguimiento, 'Un detractor contestado requiere seguimiento');

        EncuestaDashboardController.Registro exp = buscar(lista, 'Satisfacción Capacitación');
        Assert.areEqual('Satisfacción', exp.etapa);
        Assert.areEqual(new List<String>{ 'Contenido' }, exp.aspectos);
        Assert.areEqual(1, exp.temas.size());
        Assert.areEqual('Ejemplos', exp.temas[0].tema);
        Assert.areEqual('Contenido', exp.temas[0].aspecto);
        Assert.isFalse(exp.requiereSeguimiento, 'Calificación alta no requiere seguimiento');
        // datos para agrupar a quienes comparten registro
        Assert.isNotNull(exp.origenId, 'Trae el registro de origen');
        Assert.areEqual([SELECT Name FROM Capacitaci_n__c WHERE Id = :exp.origenId].Name, exp.referencia, 'El nombre que se muestra es el vigente del registro, no la copia guardada en la encuesta');
        Assert.areEqual('Capacitaci_n__c', exp.origenObjeto, 'Dice de qué tipo es el registro, para poder abrirlo');
        Assert.areEqual(2, exp.toque);
        Assert.isTrue(exp.adicional);
        Assert.areEqual('ana@brivesoluciones.com', exp.correo);
        Assert.isNull(mes.origenId, 'Sin registro de origen no hay origen');
        Assert.isFalse(mes.adicional);
    }
    }

    @IsTest
    static void lasEncuestasPorDimensionesAportanSusAspectosYLasFechasDelEnvio() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Account cuenta = [SELECT Id FROM Account WHERE Name = 'PRUEBA Dashboard' LIMIT 1];
        Encuesta__c e = new Encuesta__c(
            Token__c = 'tok-dimensiones', Definicion__c = 'Satisfacción Capacitación', Area_Proceso__c = 'Centro de Especialidad', Cuenta__c = cuenta.Id,
            Estatus__c = 'Enviada', Fecha_Envio__c = Datetime.now().addDays(-4), Fecha_Expiracion__c = Datetime.now().addDays(11)
        );
        insert e;
        insert new List<Respuesta_Encuesta__c>{
            resp(e.Id, 'aprendizaje', 6.5, null, null, null),
            resp(e.Id, 'mejora_mejora', null, 'Cumplimiento del objetivo', 'Aprendizaje y aplicación', null),
            resp(e.Id, 'mejora_mejora', null, 'Comprender el tema', 'Aprendizaje y aplicación', null)
        };
        EncuestaDashboardController.Registro dim;
        for (EncuestaDashboardController.Registro r : EncuestaDashboardController.getRegistros(Date.today().addDays(-30), Date.today())) {
            if (r.id == e.Id) {
                dim = r;
            }
        }
        Assert.isNotNull(dim, 'La encuesta aparece en el dashboard');
        Assert.areEqual(new List<String>{ 'Aprendizaje y aplicación' }, dim.aspectos, 'La sección que bajó es el aspecto');
        Assert.areEqual(2, dim.temas.size());
        Set<String> elegidos = new Set<String>();
        for (EncuestaDashboardController.TemaElegido tema : dim.temas) {
            Assert.areEqual('Aprendizaje y aplicación', tema.aspecto);
            elegidos.add(tema.tema);
        }
        Assert.areEqual(new Set<String>{ 'Cumplimiento del objetivo', 'Comprender el tema' }, elegidos, 'El orden no importa');
        Assert.isNotNull(dim.fechaEnvio, 'Trae cuándo se mandó');
        Assert.isNotNull(dim.fechaExpiracion, 'Trae cuándo caduca');
    }
    }

    @IsTest
    static void marcaLasVencidas() {
        System.runAs(EncuestaTestAcceso.actual()) {
        EncuestaDashboardController.Registro v =
            buscar(EncuestaDashboardController.getRegistros(Date.today().addDays(-30), Date.today()), 'Mes 6');
        Assert.areEqual('Vencida', v.estatus);
        Assert.isFalse(v.requiereSeguimiento);
    }
    }

    @IsTest
    static void respetaElRangoDeFechas() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Assert.isTrue(EncuestaDashboardController.getRegistros(Date.today().addDays(-60), Date.today().addDays(-40)).isEmpty());
    }
    }

    @IsTest
    static void rangoInvalidoDaError() {
        System.runAs(EncuestaTestAcceso.actual()) {
        try {
            EncuestaDashboardController.getRegistros(Date.today(), Date.today().addDays(-1));
            Assert.fail('Debía fallar');
        } catch (AuraHandledException e) {
            Assert.isTrue(true);
        }
    }
    }

    @IsTest
    static void detalleTraTodasLasRespuestas() {
        System.runAs(EncuestaTestAcceso.actual()) {
        Encuesta__c mes = [SELECT Id FROM Encuesta__c WHERE Definicion__c = 'Mes 3'];
        EncuestaDashboardController.Detalle d = EncuestaDashboardController.getDetalle(mes.Id);
        Assert.areEqual(6, d.respuestas.size());
        Assert.areEqual('Mes 3', d.registro.etapa);
    }
    }

    @IsTest
    static void detalleSinIdDaError() {
        System.runAs(EncuestaTestAcceso.actual()) {
        try {
            EncuestaDashboardController.getDetalle(null);
            Assert.fail('Debía fallar');
        } catch (AuraHandledException e) {
            Assert.isTrue(true);
        }
    }
    }
}