/**
 * @description Pruebas de EncuestaFlowAction (la acción que el flow del correo invoca antes del Email Alert).
 */
@IsTest
private class EncuestaFlowActionTest {
    /** Crea cuenta, contacto, oportunidad y programa de acompañamiento (Oportunidad__c es obligatoria). */
    private static Programa_de_Acompa_amiento__c crearPrograma(String nombre, String correoContacto) {
        Account cuenta = new Account(Name = nombre);
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = correoContacto, AccountId = cuenta.Id);
        insert contacto;
        Opportunity oportunidad = new Opportunity(
            Name = 'Oportunidad ' + nombre, AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30)
        );
        insert oportunidad;
        Programa_de_Acompa_amiento__c programa = new Programa_de_Acompa_amiento__c(
            Name = 'Programa ' + nombre, Oportunidad__c = oportunidad.Id, CuentaAsociada__c = cuenta.Id, Contacto__c = contacto.Id
        );
        insert programa;
        return programa;
    }

    private static EncuestaFlowAction.Solicitud solicitud(Id programaId, String tipo) {
        EncuestaFlowAction.Solicitud s = new EncuestaFlowAction.Solicitud();
        s.programaId = programaId;
        s.tipo = tipo;
        return s;
    }

    @IsTest
    static void creaLaEncuestaYGuardaElEnlaceEnElPrograma() {
        Programa_de_Acompa_amiento__c programa = crearPrograma('Acme', 'ana@acme.test');

        List<EncuestaFlowAction.Respuesta> r = EncuestaFlowAction.crear(new List<EncuestaFlowAction.Solicitud>{ solicitud(programa.Id, 'Mes 3') });

        Assert.isTrue(r[0].exito, 'Error: ' + r[0].error);
        Assert.isTrue(Pattern.matches('https://.+/encuestas/\\?t=[0-9a-f]{64}', r[0].enlace), 'Enlace inesperado: ' + r[0].enlace);
        Assert.areEqual(r[0].enlace, [SELECT Enlace_Encuesta__c FROM Programa_de_Acompa_amiento__c WHERE Id = :programa.Id].Enlace_Encuesta__c);

        Encuesta_Calidad__c encuesta = [SELECT Token__c, Estatus__c, Fecha_Envio__c, Tipo__c, Correo__c FROM Encuesta_Calidad__c WHERE Programa__c = :programa.Id];
        Assert.isTrue(r[0].enlace.endsWith(encuesta.Token__c), 'El enlace lleva el token de la encuesta');
        Assert.areEqual('Enviada', encuesta.Estatus__c);
        Assert.isNotNull(encuesta.Fecha_Envio__c);
        Assert.areEqual('Mes 3', encuesta.Tipo__c);
        Assert.areEqual('ana@acme.test', encuesta.Correo__c);
    }

    @IsTest
    static void siElFlowCorreDosVecesNoDuplicaNiCambiaElEnlace() {
        Programa_de_Acompa_amiento__c programa = crearPrograma('Acme', 'ana@acme.test');
        List<EncuestaFlowAction.Solicitud> entrada = new List<EncuestaFlowAction.Solicitud>{ solicitud(programa.Id, 'Mes 3') };

        String primero = EncuestaFlowAction.crear(entrada)[0].enlace;
        String segundo = EncuestaFlowAction.crear(entrada)[0].enlace;

        Assert.areEqual(primero, segundo, 'El enlace debe ser el mismo');
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_Calidad__c WHERE Programa__c = :programa.Id]);
    }

    @IsTest
    static void alReutilizarSeConservaLaFechaDelPrimerEnvio() {
        Programa_de_Acompa_amiento__c programa = crearPrograma('Acme', 'ana@acme.test');
        List<EncuestaFlowAction.Solicitud> entrada = new List<EncuestaFlowAction.Solicitud>{ solicitud(programa.Id, 'Mes 3') };
        EncuestaFlowAction.crear(entrada);
        Encuesta_Calidad__c encuesta = [SELECT Id FROM Encuesta_Calidad__c WHERE Programa__c = :programa.Id];
        Datetime primerEnvio = Datetime.now().addDays(-2);
        encuesta.Fecha_Envio__c = primerEnvio;
        update encuesta;

        EncuestaFlowAction.crear(entrada); // el flow corre otra vez

        Assert.areEqual(primerEnvio, [SELECT Fecha_Envio__c FROM Encuesta_Calidad__c WHERE Id = :encuesta.Id].Fecha_Envio__c,
            'No se debe pisar la fecha del primer envío');
    }

    @IsTest
    static void forzarNuevaCreaOtroRegistroSinTocarElAnterior() {
        Programa_de_Acompa_amiento__c programa = crearPrograma('Acme', 'ana@acme.test');
        List<EncuestaFlowAction.Solicitud> entrada = new List<EncuestaFlowAction.Solicitud>{ solicitud(programa.Id, 'Mes 3') };
        String primero = EncuestaFlowAction.procesar(entrada, true)[0].enlace;
        String segundo = EncuestaFlowAction.procesar(entrada, true)[0].enlace;

        Assert.areNotEqual(primero, segundo);
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta_Calidad__c WHERE Programa__c = :programa.Id]);
        Assert.areEqual(segundo, [SELECT Enlace_Encuesta__c FROM Programa_de_Acompa_amiento__c WHERE Id = :programa.Id].Enlace_Encuesta__c,
            'El programa apunta al enlace más reciente');
    }

    @IsTest
    static void alMandarUnEnlaceNuevoElAnteriorQuedaReemplazadoYNoSePuedeUsar() {
        Programa_de_Acompa_amiento__c programa = crearPrograma('Acme', 'ana@acme.test');
        List<EncuestaFlowAction.Solicitud> entrada = new List<EncuestaFlowAction.Solicitud>{ solicitud(programa.Id, 'Mes 3') };
        String viejo = EncuestaFlowAction.procesar(entrada, true)[0].enlace;
        String nuevo = EncuestaFlowAction.procesar(entrada, true)[0].enlace;
        String tokenViejo = viejo.substringAfter('?t=');
        String tokenNuevo = nuevo.substringAfter('?t=');

        Assert.areEqual('Reemplazada', [SELECT Estatus__c FROM Encuesta_Calidad__c WHERE Token__c = :tokenViejo].Estatus__c);
        Assert.areEqual('Enviada', [SELECT Estatus__c FROM Encuesta_Calidad__c WHERE Token__c = :tokenNuevo].Estatus__c);
        Assert.areEqual(EncuestaDto.REEMPLAZADA, EncuestaController.obtenerEncuesta(tokenViejo).estado);
        Assert.areEqual(EncuestaDto.LISTA, EncuestaController.obtenerEncuesta(tokenNuevo).estado);

        EncuestaDto.Resultado r = EncuestaController.enviarRespuestas(tokenViejo, new Map<String, Object>{
            'M3_Nombre' => 'Ana', 'M3_Cumple' => 'Sí', 'M3_Recomendacion' => 9
        });
        Assert.isFalse(r.exito, 'Un enlace reemplazado no acepta respuestas');
        Assert.isTrue(r.mensaje.contains('reemplazado'), 'Mensaje: ' + r.mensaje);
        Assert.areEqual('Reemplazada', [SELECT Estatus__c FROM Encuesta_Calidad__c WHERE Token__c = :tokenViejo].Estatus__c);
    }

    @IsTest
    static void alReemplazarNoSeTocanLasContestadasNiOtroTipoDeEncuesta() {
        Programa_de_Acompa_amiento__c programa = crearPrograma('Acme', 'ana@acme.test');
        EncuestaFlowAction.procesar(new List<EncuestaFlowAction.Solicitud>{ solicitud(programa.Id, 'Mes 3') }, true);
        EncuestaFlowAction.procesar(new List<EncuestaFlowAction.Solicitud>{ solicitud(programa.Id, 'Mes 6') }, true);
        Encuesta_Calidad__c mes3 = [SELECT Id FROM Encuesta_Calidad__c WHERE Programa__c = :programa.Id AND Tipo__c = 'Mes 3'];
        mes3.Estatus__c = 'Contestada';
        update mes3;

        EncuestaFlowAction.procesar(new List<EncuestaFlowAction.Solicitud>{ solicitud(programa.Id, 'Mes 3') }, true);

        Assert.areEqual('Contestada', [SELECT Estatus__c FROM Encuesta_Calidad__c WHERE Id = :mes3.Id].Estatus__c, 'Una contestada no se reemplaza');
        Assert.areEqual('Enviada', [SELECT Estatus__c FROM Encuesta_Calidad__c WHERE Programa__c = :programa.Id AND Tipo__c = 'Mes 6'].Estatus__c,
            'Un envío de Mes 3 no afecta al de Mes 6');
    }

    @IsTest
    static void unaEncuestaContestadaNoSeReutiliza() {
        Programa_de_Acompa_amiento__c programa = crearPrograma('Acme', 'ana@acme.test');
        List<EncuestaFlowAction.Solicitud> entrada = new List<EncuestaFlowAction.Solicitud>{ solicitud(programa.Id, 'Mes 3') };
        String primero = EncuestaFlowAction.crear(entrada)[0].enlace;
        Encuesta_Calidad__c contestada = [SELECT Id FROM Encuesta_Calidad__c WHERE Programa__c = :programa.Id];
        contestada.Estatus__c = 'Contestada';
        update contestada;

        String segundo = EncuestaFlowAction.crear(entrada)[0].enlace;

        Assert.areNotEqual(primero, segundo, 'Tras contestar, un nuevo envío genera otro enlace');
        Assert.areEqual(2, [SELECT COUNT() FROM Encuesta_Calidad__c WHERE Programa__c = :programa.Id]);
    }

    @IsTest
    static void unProgramaSinCorreoNoDetieneALosDemas() {
        Programa_de_Acompa_amiento__c bueno = crearPrograma('Bueno', 'ok@acme.test');
        Programa_de_Acompa_amiento__c sinCorreo = crearPrograma('Sin correo', null);

        List<EncuestaFlowAction.Respuesta> r = EncuestaFlowAction.crear(new List<EncuestaFlowAction.Solicitud>{
            solicitud(sinCorreo.Id, 'Mes 3'), solicitud(bueno.Id, 'Mes 3')
        });

        Assert.isFalse(r[0].exito);
        Assert.isTrue(r[0].error.contains('correo'), 'Motivo: ' + r[0].error);
        Assert.isNull(r[0].enlace);
        Assert.isTrue(r[1].exito, 'El programa válido sí se procesa');
        Assert.isNull([SELECT Enlace_Encuesta__c FROM Programa_de_Acompa_amiento__c WHERE Id = :sinCorreo.Id].Enlace_Encuesta__c);
    }

    @IsTest
    static void aceptaTiposMezclados() {
        Programa_de_Acompa_amiento__c a = crearPrograma('A', 'a@acme.test');
        Programa_de_Acompa_amiento__c b = crearPrograma('B', 'b@acme.test');

        List<EncuestaFlowAction.Respuesta> r = EncuestaFlowAction.crear(new List<EncuestaFlowAction.Solicitud>{
            solicitud(a.Id, 'Mes 3'), solicitud(b.Id, 'Mes 6')
        });

        Assert.isTrue(r[0].exito && r[1].exito);
        Assert.areEqual('Mes 3', [SELECT Tipo__c FROM Encuesta_Calidad__c WHERE Programa__c = :a.Id].Tipo__c);
        Assert.areEqual('Mes 6', [SELECT Tipo__c FROM Encuesta_Calidad__c WHERE Programa__c = :b.Id].Tipo__c);
    }
}
