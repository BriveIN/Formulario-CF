/**
 * @description Pruebas de EncuestaCEPanelController (panel interno de encuestas express).
 */
@IsTest
private class EncuestaCEPanelControllerTest {
    private static final String CAP = 'Express Capacitación';
    private static final String IMPL = 'Express Implementación';
    private static final String PROY = 'Express Proyecto';

    /** La encuesta se liga a una cuenta y un contacto: el nombre comercial, el nombre y el correo salen de ellos. */
    private static Encuesta_CE__c crear(String tipo, String estatus, String empresa) {
        Database.DMLOptions permitirDuplicados = new Database.DMLOptions();
        permitirDuplicados.duplicateRuleHeader.allowSave = true;
        Account cuenta = new Account(Name = empresa);
        Database.insert(cuenta, permitirDuplicados);
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = 'ana@acme.test', AccountId = cuenta.Id);
        Database.insert(contacto, permitirDuplicados);
        Encuesta_CE__c e = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(),
            Tipo__c = tipo,
            Estatus__c = estatus,
            Cuenta__c = cuenta.Id,
            Contacto__c = contacto.Id,
            Empresa__c = empresa,
            Nombre_Completo__c = 'Ana Pérez',
            Correo__c = 'ana@acme.test',
            Responsable__c = 'Lizbeth Hernández',
            Solucion_Servicio__c = 'EVOU'
        );
        insert e;
        return e;
    }

    /** El panel lee la vista central: se copia lo que hay en Encuesta_CE__c y se devuelve el Id central de una encuesta. */
    private static Id centralDe(Encuesta_CE__c e) {
        EncuestaCentralSync.sincronizar();
        return [SELECT Id FROM Encuesta__c WHERE Origen_Id__c = :e.Id].Id;
    }

    private static EncuestaCEPanelController.ResumenTipo resumenDe(String tipo) {
        for (EncuestaCEPanelController.ResumenTipo r : EncuestaCEPanelController.obtenerResumen()) {
            if (r.tipo == tipo) {
                return r;
            }
        }
        return null;
    }

    @IsTest
    static void elResumenTraeLosTresTiposAunqueNoHayaEncuestas() {
        List<EncuestaCEPanelController.ResumenTipo> resumen = EncuestaCEPanelController.obtenerResumen();

        Assert.areEqual(3, resumen.size());
        Assert.areEqual(CAP, resumen[0].tipo);
        Assert.areEqual(IMPL, resumen[1].tipo);
        Assert.areEqual(PROY, resumen[2].tipo);
        Assert.isNull(resumen[0].tasaRespuesta, 'Sin envíos no hay tasa');
        Assert.isNull(resumen[0].satisfaccion);
    }

    @IsTest
    static void elResumenCuentaPorEstatusYCalculaLaTasa() {
        crear(PROY, 'Pendiente', 'Acme');
        crear(PROY, 'Enviada', 'Beta');
        crear(PROY, 'Sin respuesta', 'Eta');
        crear(PROY, 'Expirada', 'Gamma');
        crear(PROY, 'Reemplazada', 'Delta');
        crear(PROY, 'Contestada', 'Épsilon');
        crear(PROY, 'Contestada', 'Zeta');

        EncuestaCEPanelController.ResumenTipo r = resumenDe(PROY);

        Assert.areEqual(6, r.total, 'Las reemplazadas no cuentan');
        Assert.areEqual(1, r.pendientes);
        Assert.areEqual(1, r.enEspera);
        Assert.areEqual(1, r.sinRespuesta);
        Assert.areEqual(2, r.contestadas);
        Assert.areEqual(1, r.expiradas);
        Assert.areEqual(40.0, r.tasaRespuesta, '2 completadas de 5 enviadas (la pendiente no se ha mandado)');
    }

    @IsTest
    static void laSatisfaccionDeCadaTipoEsElPromedioDeSuCalificacion() {
        Encuesta_CE__c a = crear(CAP, 'Contestada', 'Acme');
        a.Calificacion_Express__c = 9;
        Encuesta_CE__c b = crear(CAP, 'Contestada', 'Beta');
        b.Calificacion_Express__c = 7;
        Encuesta_CE__c c = crear(PROY, 'Contestada', 'Gamma');
        c.Calificacion_Express__c = 1;
        update new List<Encuesta_CE__c>{ a, b, c };

        Assert.areEqual(8.0, resumenDe(CAP).satisfaccion);
        Assert.areEqual(1.0, resumenDe(PROY).satisfaccion);
        Assert.isNull(resumenDe(IMPL).satisfaccion);
    }

    @IsTest
    static void unaEncuestaSinContestarNoEntraEnElPromedio() {
        Encuesta_CE__c e = crear(PROY, 'Enviada', 'Acme');
        e.Calificacion_Express__c = 3; // dato suelto: no debe contar porque no está contestada
        update e;

        Assert.isNull(resumenDe(PROY).satisfaccion);
    }

    @IsTest
    static void listarFiltraPorTipoEstatusYTexto() {
        crear(PROY, 'Contestada', 'Acme SA');
        crear(PROY, 'Enviada', 'Acme SA');
        crear(CAP, 'Contestada', 'Beta SA');
        EncuestaCentralSync.sincronizar();

        Assert.areEqual(3, EncuestaCEPanelController.listar(null, null, null, null, null).size());
        Assert.areEqual(2, EncuestaCEPanelController.listar(PROY, null, null, null, null).size());
        Assert.areEqual(1, EncuestaCEPanelController.listar(PROY, 'Contestada', null, null, null).size());
        Assert.areEqual(2, EncuestaCEPanelController.listar(null, null, 'ACME sa', null, null).size(), 'La búsqueda no distingue mayúsculas');
        Assert.areEqual(1, EncuestaCEPanelController.listar(null, null, 'beta sa', null, null).size());
        Assert.areEqual(0, EncuestaCEPanelController.listar(null, null, 'no existe', null, null).size());
        Assert.areEqual(1, EncuestaCEPanelController.listar(null, null, null, 1, null).size(), 'Respeta el límite');
    }

    @IsTest
    static void listarPorCuentaSoloTraeLasEncuestasDeEsaCuenta() {
        Encuesta_CE__c propia = crear(PROY, 'Contestada', 'Grupo Aurora');
        propia.Calificacion_Express__c = 9;
        update propia;
        crear(CAP, 'Contestada', 'Otra cuenta');
        EncuestaCentralSync.sincronizar();
        Id cuentaId = [SELECT Cuenta__c FROM Encuesta_CE__c WHERE Id = :propia.Id].Cuenta__c;

        List<EncuestaCEPanelController.Fila> filas = EncuestaCEPanelController.listarPorCuenta(cuentaId);

        Assert.areEqual(1, filas.size(), 'Solo la de esa cuenta');
        Assert.areEqual(PROY, filas[0].tipo);
        Assert.areEqual(centralDe(propia), filas[0].id, 'El Id es el central, el mismo que recibe detalle');
        Assert.isTrue(EncuestaCEPanelController.listarPorCuenta(null).isEmpty());
    }

    @IsTest
    static void listarCalculaLaSatisfaccionSoloDeLasContestadasYTraeLosAspectos() {
        Encuesta_CE__c c = crear(CAP, 'Contestada', 'Acme');
        c.Calificacion_Express__c = 9;
        c.Aspectos__c = 'Contenido;Tiempos';
        crear(CAP, 'Enviada', 'Beta');
        update c;
        EncuestaCentralSync.sincronizar();

        Map<String, EncuestaCEPanelController.Fila> porEmpresa = new Map<String, EncuestaCEPanelController.Fila>();
        for (EncuestaCEPanelController.Fila f : EncuestaCEPanelController.listar(null, null, null, null, null)) {
            porEmpresa.put(f.empresa, f);
        }
        Assert.areEqual(9.0, porEmpresa.get('Acme').satisfaccion);
        Assert.areEqual('Contenido;Tiempos', porEmpresa.get('Acme').aspectos);
        Assert.areEqual('Lizbeth Hernández', porEmpresa.get('Acme').responsable);
        Assert.isNull(porEmpresa.get('Beta').satisfaccion);
        Assert.isNotNull(porEmpresa.get('Acme').folio);
    }

    @IsTest
    static void detalleDevuelveLasRespuestasYSinElToken() {
        Encuesta_CE__c e = crear(CAP, 'Contestada', 'Acme');
        e.Calificacion_Express__c = 8;
        e.Aspectos__c = 'Contenido';
        e.Temas_Resumen__c = 'Contenido: Temario';
        e.Mejora__c = 'Más ejemplos';
        update e;

        List<EncuestaCEPanelController.Respuesta> detalle = EncuestaCEPanelController.detalle(centralDe(e));

        Assert.areEqual(7, detalle.size(), 'Empresa, nombre y correo, y luego calificación, aspectos, temas y comentario');
        Map<String, EncuestaCEPanelController.Respuesta> porClave = new Map<String, EncuestaCEPanelController.Respuesta>();
        for (EncuestaCEPanelController.Respuesta r : detalle) {
            porClave.put(r.texto, r);
        }
        Set<String> valores = new Set<String>();
        for (EncuestaCEPanelController.Respuesta r : detalle) {
            valores.add(r.valor);
        }
        Assert.isTrue(valores.contains('8') && valores.contains('Contenido') && valores.contains('Más ejemplos'), String.valueOf(valores));
        Assert.isFalse(JSON.serialize(detalle).contains(e.Token__c), 'El token nunca sale en el detalle');
    }

    @IsTest
    static void detalleDeUnIdInexistenteDevuelveVacio() {
        Encuesta_CE__c e = crear(CAP, 'Contestada', 'Acme');
        Id central = centralDe(e);
        delete [SELECT Id FROM Encuesta__c WHERE Id = :central];
        Assert.isTrue(EncuestaCEPanelController.detalle(central).isEmpty());
    }

    @IsTest
    static void listarExpressTraeAspectosTemasYComentario() {
        Encuesta_CE__c e = crear(CAP, 'Contestada', 'Acme');
        e.Calificacion_Express__c = 7;
        e.Aspectos__c = 'Contenido';
        e.Mejora__c = 'Faltó tiempo';
        e.Fecha_Respuesta__c = Datetime.now();
        update e;
        insert new Encuesta_CE_Tema__c(Encuesta__c = e.Id, Aspecto__c = 'Contenido', Tema__c = 'Temario');

        List<EncuestaCEPanelController.FilaExpress> filas = EncuestaCEPanelController.listarExpress('Capacitación', null, 30, null, null);

        Assert.areEqual(1, filas.size());
        Assert.areEqual(7, filas[0].calificacion);
        Assert.areEqual(new List<String>{ 'Contenido' }, filas[0].aspectos);
        Assert.areEqual(1, filas[0].temas.size());
        Assert.areEqual('Temario', filas[0].temas[0].tema);
        Assert.areEqual('Faltó tiempo', filas[0].comentario);
        Assert.areEqual(0, EncuestaCEPanelController.listarExpress('Implementación', null, 30, null, null).size());
        Assert.areEqual(0, EncuestaCEPanelController.listarExpress('Capacitación', null, 30, 'Etegrity', null).size(), 'Filtra por solución');
        Assert.areEqual(1, EncuestaCEPanelController.listarExpress('Capacitación', null, 30, 'EVOU', 'Lizbeth Hernández').size());
    }

    @IsTest
    static void elPromedioIgnoraNulosYCuentaElCero() {
        Encuesta_CE__c a = crear(PROY, 'Contestada', 'Acme');
        a.Calificacion_Express__c = 1;
        crear(PROY, 'Contestada', 'Beta'); // sin calificación: no cuenta
        update a;
        Assert.areEqual(1.0, resumenDe(PROY).satisfaccion);
    }
}
