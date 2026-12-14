/**
 * @description Pruebas de EncuestaCEService y EncuestaCEController en lo que no es propio del formulario express
 * (eso está en EncuestaCEExpressTest): tokens, enlaces vencidos, creación de la encuesta y reenvíos.
 */
@IsTest
private class EncuestaCEServiceTest {
    private static final String CAP = 'Express Capacitación';
    private static final String PROY = 'Express Proyecto';

    private static Encuesta_CE__c crearEncuesta(String tipo, Datetime expiracion, String estatus) {
        Encuesta_CE__c e = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(),
            Tipo__c = tipo,
            Estatus__c = estatus,
            Empresa__c = 'Acme SA',
            Nombre_Completo__c = 'Ana Pérez',
            Correo__c = 'ana@acme.test',
            Referencia__c = 'Proyecto Alfa',
            Responsable__c = 'Alin Reyes',
            Solucion_Servicio__c = 'EVOU',
            Fecha_Expiracion__c = expiracion
        );
        insert e;
        return e;
    }

    @IsTest
    static void generarTokenDevuelve64HexDistintos() {
        String a = EncuestaCEService.generarToken();
        String b = EncuestaCEService.generarToken();
        Assert.areEqual(64, a.length(), 'El token debe tener 64 caracteres');
        Assert.isTrue(Pattern.matches('[0-9a-f]{64}', a), 'El token debe ser hexadecimal');
        Assert.areNotEqual(a, b, 'Dos tokens no deben coincidir');
    }

    @IsTest
    static void tokenInvalidoNoRevelaNada() {
        Assert.areEqual(EncuestaCEDto.NO_ENCONTRADA, EncuestaCEController.obtenerEncuesta(null).estado);
        Assert.areEqual(EncuestaCEDto.NO_ENCONTRADA, EncuestaCEController.obtenerEncuesta('corto').estado);
        Assert.areEqual(EncuestaCEDto.NO_ENCONTRADA, EncuestaCEController.obtenerEncuesta(EncuestaCEService.generarToken()).estado);
    }

    @IsTest
    static void enlaceVencidoSeReportaComoExpirado() {
        Encuesta_CE__c e = crearEncuesta(CAP, Datetime.now().addDays(-1), 'Enviada');
        Assert.areEqual(EncuestaCEDto.EXPIRADA, EncuestaCEController.obtenerEncuesta(e.Token__c).estado);
        Assert.isFalse(EncuestaCEController.enviarExpress(e.Token__c, new Map<String, Object>{ 'calificacion' => 9 }).exito, 'No se puede contestar un enlace vencido');
    }

    @IsTest
    static void unaEncuestaSinRespuestaSigueSiendoContestable() {
        Encuesta_CE__c e = crearEncuesta(CAP, Datetime.now().addDays(5), 'Sin respuesta');
        Assert.areEqual(EncuestaCEDto.LISTA, EncuestaCEController.obtenerEncuesta(e.Token__c).estado);
        Assert.isTrue(EncuestaCEController.enviarExpress(e.Token__c, new Map<String, Object>{ 'calificacion' => 9 }).exito);
        Assert.areEqual('Contestada', [SELECT Estatus__c FROM Encuesta_CE__c WHERE Id = :e.Id].Estatus__c);
    }

    @IsTest
    static void crearPrecargaDesdeElContactoYGuardaResponsableYSolucion() {
        Account cuenta = new Account(Name = 'Acme SA');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = 'ana@acme.test', AccountId = cuenta.Id);
        insert contacto;
        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(contacto.Id, CAP, 'Sesión 1', 'Luis Raymondi');
        s.solucion = 'Evaluatest I.A.';

        Encuesta_CE__c e = EncuestaCEService.crear(s, null);

        Encuesta_CE__c g = [SELECT Empresa__c, Nombre_Completo__c, Correo__c, Responsable__c, Solucion_Servicio__c, Estatus__c, Token__c FROM Encuesta_CE__c WHERE Id = :e.Id];
        Assert.areEqual('Acme SA', g.Empresa__c);
        Assert.areEqual('Ana Pérez', g.Nombre_Completo__c);
        Assert.areEqual('ana@acme.test', g.Correo__c);
        Assert.areEqual('Luis Raymondi', g.Responsable__c);
        Assert.areEqual('Evaluatest IA', g.Solucion_Servicio__c);
        Assert.areEqual(64, g.Token__c.length());
    }

    @IsTest
    static void unTipoDeEncuestaQueNoEsExpressSeRechaza() {
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = 'ana@acme.test');
        insert contacto;
        try {
            EncuestaCEService.crear(new EncuestaCEService.Solicitud(contacto.Id, 'Evou', null, null), null);
            Assert.fail('Debió lanzar EncuestaException');
        } catch (EncuestaCEService.EncuestaException ex) {
            Assert.isTrue(ex.getMessage().contains('Tipo de encuesta no válido'));
        }
    }

    @IsTest
    static void volverAMandarUnaEncuestaSinRespuestaVigenteSeBloqueaYNoReiniciaElPlazo() {
        Account cuenta = new Account(Name = 'Acme SA');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = 'ana@acme.test', AccountId = cuenta.Id);
        insert contacto;
        Datetime primerEnvio = Datetime.now().addDays(-2);
        Encuesta_CE__c original = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = PROY, Estatus__c = 'Sin respuesta', Contacto__c = contacto.Id,
            Referencia__c = 'Proyecto Alfa', Correo__c = 'ana@acme.test', Fecha_Envio__c = primerEnvio,
            Fecha_Expiracion__c = primerEnvio.addDays(15)
        );
        insert original;

        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(contacto.Id, PROY, 'Proyecto Alfa', null);
        EncuestaCEService.ResultadoCreacion r = EncuestaCEService.obtenerOCrear(new List<EncuestaCEService.Solicitud>{ s }, null, false);

        Assert.isNull(r.encuestas.get(s.llave()), 'No se manda otra mientras la anterior siga vigente');
        Assert.isTrue(r.errores.get(s.llave()).contains('Ya se le envió'), r.errores.get(s.llave()));
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c]);
        Encuesta_CE__c g = [SELECT Estatus__c, Fecha_Envio__c FROM Encuesta_CE__c WHERE Id = :original.Id];
        Assert.areEqual('Sin respuesta', g.Estatus__c, 'Mandar otra vez el enlace no reinicia el plazo');
        Assert.areEqual(primerEnvio, g.Fecha_Envio__c, 'Sigue contando desde el primer envío');
    }

    @IsTest
    static void crearSinCorreoFalla() {
        Contact contacto = new Contact(FirstName = 'Sin', LastName = 'Correo');
        insert contacto;
        try {
            EncuestaCEService.crear(new EncuestaCEService.Solicitud(contacto.Id, CAP, null, null), null);
            Assert.fail('Debió lanzar EncuestaException');
        } catch (EncuestaCEService.EncuestaException ex) {
            Assert.isTrue(ex.getMessage().contains('correo'));
        }
    }
}
