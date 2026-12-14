/**
 * @description Pruebas de EncuestaService y EncuestaController.
 *
 * Usan las preguntas reales de Mes 3 (custom metadata desplegado), así que también sirven de
 * alarma si alguien rompe la configuración de preguntas.
 */
@IsTest
private class EncuestaServiceTest {
    private static final String RESPUESTA_OK_SI = 'Sí';

    /** Crea una encuesta de Mes 3 lista para contestar y devuelve su token. */
    private static Encuesta_Calidad__c crearEncuesta(Datetime expiracion, String estatus) {
        Encuesta_Calidad__c e = new Encuesta_Calidad__c(
            Token__c = EncuestaService.generarToken(),
            Tipo__c = 'Mes 3',
            Estatus__c = estatus,
            Empresa__c = 'Acme SA',
            Nombre_Completo__c = 'Ana Pérez',
            Correo__c = 'ana@acme.test',
            Consultor_Nombre__c = 'Luis Raymondi',
            Fecha_Expiracion__c = expiracion
        );
        insert e;
        return e;
    }

    /** Crea cuenta, contacto, oportunidad y programa de acompañamiento (Oportunidad__c es obligatoria). */
    private static Programa_de_Acompa_amiento__c crearPrograma(String nombreCuenta, String email) {
        Account cuenta = new Account(Name = nombreCuenta);
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = email, AccountId = cuenta.Id);
        insert contacto;
        Opportunity oportunidad = new Opportunity(
            Name = 'Oportunidad ' + nombreCuenta, AccountId = cuenta.Id,
            StageName = 'Prospecting', CloseDate = Date.today().addDays(30)
        );
        insert oportunidad;
        Programa_de_Acompa_amiento__c programa = new Programa_de_Acompa_amiento__c(
            Name = 'Programa ' + nombreCuenta, Oportunidad__c = oportunidad.Id,
            CuentaAsociada__c = cuenta.Id, Contacto__c = contacto.Id
        );
        insert programa;
        return programa;
    }

    private static Map<String, Object> respuestasBase(String cumple) {
        return new Map<String, Object>{
            'M3_Nombre' => 'Ana Pérez',
            'M3_Cumple' => cumple,
            'M3_Recomendacion' => 9
        };
    }

    @IsTest
    static void generarTokenDevuelve64HexDistintos() {
        String a = EncuestaService.generarToken();
        String b = EncuestaService.generarToken();
        Assert.areEqual(64, a.length(), 'El token debe tener 64 caracteres');
        Assert.isTrue(Pattern.matches('[0-9a-f]{64}', a), 'El token debe ser hexadecimal');
        Assert.areNotEqual(a, b, 'Dos tokens no deben coincidir');
    }

    @IsTest
    static void obtenerVistaPrecargaDatosYPreguntas() {
        Encuesta_Calidad__c e = crearEncuesta(Datetime.now().addDays(5), 'Enviada');
        EncuestaDto.Vista vista = EncuestaController.obtenerEncuesta(e.Token__c);

        Assert.areEqual(EncuestaDto.LISTA, vista.estado);
        Assert.areEqual('Mes 3', vista.tipo);
        Assert.areEqual(9, vista.preguntas.size(), 'Mes 3 tiene 9 preguntas configuradas');
        EncuestaDto.Pregunta empresa = vista.preguntas[0];
        Assert.areEqual('M3_Empresa', empresa.codigo);
        Assert.areEqual('Acme SA', empresa.valorInicial, 'La empresa viene precargada');
        Assert.isTrue(empresa.soloLectura);
        EncuestaDto.Pregunta cumple = vista.preguntas[4];
        Assert.areEqual(new List<String>{ 'Sí', 'No' }, cumple.opciones, 'Las opciones salen del picklist');
    }

    @IsTest
    static void tokenInvalidoNoRevelaNada() {
        Assert.areEqual(EncuestaDto.NO_ENCONTRADA, EncuestaController.obtenerEncuesta(null).estado);
        Assert.areEqual(EncuestaDto.NO_ENCONTRADA, EncuestaController.obtenerEncuesta('corto').estado);
        Assert.areEqual(EncuestaDto.NO_ENCONTRADA, EncuestaController.obtenerEncuesta(EncuestaService.generarToken()).estado);
    }

    @IsTest
    static void enlaceVencidoSeReportaComoExpirado() {
        Encuesta_Calidad__c e = crearEncuesta(Datetime.now().addDays(-1), 'Enviada');
        Assert.areEqual(EncuestaDto.EXPIRADA, EncuestaController.obtenerEncuesta(e.Token__c).estado);
        EncuestaDto.Resultado r = EncuestaController.enviarRespuestas(e.Token__c, respuestasBase(RESPUESTA_OK_SI));
        Assert.isFalse(r.exito, 'No se puede contestar un enlace vencido');
    }

    @IsTest
    static void contestarConSiGuardaImpactoYIgnoraAyuda() {
        Encuesta_Calidad__c e = crearEncuesta(Datetime.now().addDays(5), 'Enviada');
        Map<String, Object> resp = respuestasBase(RESPUESTA_OK_SI);
        resp.put('M3_Impacto', 'Nos ahorró tiempo');
        resp.put('M3_Ayuda', 'Esto debe ignorarse'); // oculta cuando Cumple = Sí
        resp.put('M3_Mejora', 'Más reportes');

        EncuestaDto.Resultado r = EncuestaController.enviarRespuestas(e.Token__c, resp);

        Assert.isTrue(r.exito, 'Errores: ' + r.errores);
        Encuesta_Calidad__c guardada = [
            SELECT Estatus__c, Fecha_Respuesta__c, Cumple_Objetivos__c, Impacto__c, Ayuda_Requerida__c,
                   Mejora__c, Recomendacion__c, Categoria_NPS__c
            FROM Encuesta_Calidad__c WHERE Id = :e.Id
        ];
        Assert.areEqual('Contestada', guardada.Estatus__c);
        Assert.isNotNull(guardada.Fecha_Respuesta__c);
        Assert.areEqual('Nos ahorró tiempo', guardada.Impacto__c);
        Assert.isNull(guardada.Ayuda_Requerida__c, 'La pregunta oculta no se guarda');
        Assert.areEqual(9, guardada.Recomendacion__c);
        Assert.areEqual('Promotor', guardada.Categoria_NPS__c);
    }

    @IsTest
    static void unaEncuestaSinContestarNoTieneCategoriaNps() {
        // Regresión: la fórmula trataba el vacío como 0 y marcaba "Detractor" a toda encuesta pendiente.
        Encuesta_Calidad__c e = crearEncuesta(Datetime.now().addDays(5), 'Enviada');
        Assert.isNull([SELECT Categoria_NPS__c FROM Encuesta_Calidad__c WHERE Id = :e.Id].Categoria_NPS__c,
            'Sin respuesta no debe ser Promotor, Pasivo ni Detractor');
    }

    @IsTest
    static void contestarConNoGuardaAyudaYIgnoraImpacto() {
        Encuesta_Calidad__c e = crearEncuesta(Datetime.now().addDays(5), 'Enviada');
        Map<String, Object> resp = respuestasBase('No');
        resp.put('M3_Impacto', 'Debe ignorarse');
        resp.put('M3_Ayuda', 'Necesito capacitación');
        resp.put('M3_Recomendacion', 4);

        Assert.isTrue(EncuestaController.enviarRespuestas(e.Token__c, resp).exito);
        Encuesta_Calidad__c g = [SELECT Impacto__c, Ayuda_Requerida__c, Categoria_NPS__c FROM Encuesta_Calidad__c WHERE Id = :e.Id];
        Assert.isNull(g.Impacto__c);
        Assert.areEqual('Necesito capacitación', g.Ayuda_Requerida__c);
        Assert.areEqual('Detractor', g.Categoria_NPS__c);
    }

    @IsTest
    static void faltanObligatoriasNoGuardaNada() {
        Encuesta_Calidad__c e = crearEncuesta(Datetime.now().addDays(5), 'Enviada');
        EncuestaDto.Resultado r = EncuestaController.enviarRespuestas(e.Token__c, new Map<String, Object>{ 'M3_Nombre' => 'Ana' });

        Assert.isFalse(r.exito);
        Assert.isTrue(r.errores.containsKey('M3_Cumple'));
        Assert.isTrue(r.errores.containsKey('M3_Recomendacion'));
        Assert.areEqual('Enviada', [SELECT Estatus__c FROM Encuesta_Calidad__c WHERE Id = :e.Id].Estatus__c);
    }

    @IsTest
    static void escalaYOpcionesFueraDeRangoSeRechazan() {
        Encuesta_Calidad__c e = crearEncuesta(Datetime.now().addDays(5), 'Enviada');
        Map<String, Object> resp = respuestasBase('Quizás');
        resp.put('M3_Recomendacion', 11);

        EncuestaDto.Resultado r = EncuestaController.enviarRespuestas(e.Token__c, resp);

        Assert.isFalse(r.exito);
        Assert.isTrue(r.errores.containsKey('M3_Cumple'), 'Opción que no está en el picklist');
        Assert.isTrue(r.errores.containsKey('M3_Recomendacion'), 'Fuera de la escala 1-10');
    }

    @IsTest
    static void datosPrecargadosDeSoloLecturaNoSePuedenAlterar() {
        Encuesta_Calidad__c e = crearEncuesta(Datetime.now().addDays(5), 'Enviada');
        Map<String, Object> resp = respuestasBase(RESPUESTA_OK_SI);
        resp.put('M3_Empresa', 'Otra empresa');
        resp.put('M3_Correo', 'otro@correo.test');

        Assert.isTrue(EncuestaController.enviarRespuestas(e.Token__c, resp).exito);
        Encuesta_Calidad__c g = [SELECT Empresa__c, Correo__c FROM Encuesta_Calidad__c WHERE Id = :e.Id];
        Assert.areEqual('Acme SA', g.Empresa__c);
        Assert.areEqual('ana@acme.test', g.Correo__c);
    }

    @IsTest
    static void unEnlaceSoloSePuedeContestarUnaVez() {
        Encuesta_Calidad__c e = crearEncuesta(Datetime.now().addDays(5), 'Enviada');
        Assert.isTrue(EncuestaController.enviarRespuestas(e.Token__c, respuestasBase(RESPUESTA_OK_SI)).exito);

        EncuestaDto.Resultado segunda = EncuestaController.enviarRespuestas(e.Token__c, respuestasBase('No'));

        Assert.isFalse(segunda.exito);
        Assert.areEqual(EncuestaDto.CONTESTADA, EncuestaController.obtenerEncuesta(e.Token__c).estado);
        Assert.areEqual('Sí', [SELECT Cumple_Objetivos__c FROM Encuesta_Calidad__c WHERE Id = :e.Id].Cumple_Objetivos__c,
            'La segunda respuesta no debe sobrescribir la primera');
    }

    @IsTest
    static void crearParaProgramaPrecargaDesdeElPrograma() {
        Programa_de_Acompa_amiento__c programa = crearPrograma('Acme SA', 'ana@acme.test');

        Encuesta_Calidad__c e = EncuestaService.crearParaPrograma(programa.Id, 'Mes 3', null);

        Encuesta_Calidad__c g = [
            SELECT Token__c, Estatus__c, Empresa__c, Nombre_Completo__c, Correo__c, Fecha_Expiracion__c, Programa__c
            FROM Encuesta_Calidad__c WHERE Id = :e.Id
        ];
        Assert.areEqual(64, g.Token__c.length());
        Assert.areEqual('Pendiente', g.Estatus__c);
        Assert.areEqual('Acme SA', g.Empresa__c);
        Assert.areEqual('Ana Pérez', g.Nombre_Completo__c);
        Assert.areEqual('ana@acme.test', g.Correo__c);
        Assert.areEqual(programa.Id, g.Programa__c);
        Assert.isTrue(g.Fecha_Expiracion__c > Datetime.now().addDays(29));
    }

    @IsTest
    static void crearParaProgramaSinCorreoFalla() {
        Programa_de_Acompa_amiento__c programa = crearPrograma('Sin correo SA', null);
        try {
            EncuestaService.crearParaPrograma(programa.Id, 'Mes 3', null);
            Assert.fail('Debió lanzar EncuestaException');
        } catch (EncuestaService.EncuestaException ex) {
            Assert.isTrue(ex.getMessage().contains('correo'));
        }
    }
}
