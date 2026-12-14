/**
 * @description Pruebas de EncuestaCEPanelController (panel interno de encuestas).
 */
@IsTest
private class EncuestaCEPanelControllerTest {
    private static final String ENTORNO = 'Capacitación Entorno+';
    private static final String EVALUATEST = 'Evaluatest IA';
    private static final String PROYECTO = 'Proyecto';

    private static Encuesta_CE__c crear(String tipo, String estatus, String empresa) {
        Encuesta_CE__c e = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(),
            Tipo__c = tipo,
            Estatus__c = estatus,
            Empresa__c = empresa,
            Nombre_Completo__c = 'Ana Pérez',
            Correo__c = 'ana@acme.test'
        );
        insert e;
        return e;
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
        Assert.areEqual(ENTORNO, resumen[0].tipo);
        Assert.areEqual(EVALUATEST, resumen[1].tipo);
        Assert.areEqual(PROYECTO, resumen[2].tipo);
        Assert.areEqual(0, resumen[0].total);
        Assert.isNull(resumen[0].tasaRespuesta, 'Sin envíos no hay tasa');
        Assert.isNull(resumen[0].satisfaccion);
    }

    @IsTest
    static void elResumenCuentaPorEstatusYCalculaLaTasa() {
        crear(PROYECTO, 'Pendiente', 'Acme');
        crear(PROYECTO, 'Enviada', 'Beta');
        crear(PROYECTO, 'Sin respuesta', 'Eta');
        crear(PROYECTO, 'Expirada', 'Gamma');
        crear(PROYECTO, 'Reemplazada', 'Delta');
        crear(PROYECTO, 'Contestada', 'Épsilon');
        crear(PROYECTO, 'Contestada', 'Zeta');

        EncuestaCEPanelController.ResumenTipo r = resumenDe(PROYECTO);

        Assert.areEqual(6, r.total, 'Las reemplazadas no cuentan');
        Assert.areEqual(1, r.pendientes);
        Assert.areEqual(1, r.enEspera);
        Assert.areEqual(1, r.sinRespuesta);
        Assert.areEqual(2, r.contestadas);
        Assert.areEqual(1, r.expiradas);
        Assert.areEqual(40.0, r.tasaRespuesta, '2 completadas de 5 enviadas (la pendiente no se ha mandado)');
    }

    @IsTest
    static void laSatisfaccionDeCadaTipoSalePromediandoSusPreguntas() {
        Encuesta_CE__c ent = crear(ENTORNO, 'Contestada', 'Acme');
        ent.Info_Suficiente__c = 9;
        ent.Recursos_Visuales__c = 8;
        ent.Claridad_Explicacion__c = 10;
        Encuesta_CE__c eva = crear(EVALUATEST, 'Contestada', 'Beta');
        eva.Calificacion_Contenido__c = 7;
        eva.Desempeno_Especialista__c = 9;
        Encuesta_CE__c pry = crear(PROYECTO, 'Contestada', 'Gamma');
        pry.Satisfaccion_General__c = 0;
        update new List<Encuesta_CE__c>{ ent, eva, pry };

        Assert.areEqual(9.0, resumenDe(ENTORNO).satisfaccion);
        Assert.areEqual(8.0, resumenDe(EVALUATEST).satisfaccion);
        Assert.areEqual(0.0, resumenDe(PROYECTO).satisfaccion, 'El 0 es una calificación y no cuenta como vacío');
    }

    @IsTest
    static void unaEncuestaSinContestarNoEntraEnElPromedio() {
        Encuesta_CE__c e = crear(PROYECTO, 'Enviada', 'Acme');
        e.Satisfaccion_General__c = 3; // dato suelto: no debe contar porque no está contestada
        update e;

        Assert.isNull(resumenDe(PROYECTO).satisfaccion);
    }

    @IsTest
    static void listarFiltraPorTipoEstatusYTexto() {
        crear(PROYECTO, 'Contestada', 'Acme SA');
        crear(PROYECTO, 'Enviada', 'Acme SA');
        crear(ENTORNO, 'Contestada', 'Beta SA');

        Assert.areEqual(3, EncuestaCEPanelController.listar(null, null, null, null).size());
        Assert.areEqual(2, EncuestaCEPanelController.listar(PROYECTO, null, null, null).size());
        Assert.areEqual(1, EncuestaCEPanelController.listar(PROYECTO, 'Contestada', null, null).size());
        Assert.areEqual(2, EncuestaCEPanelController.listar(null, null, 'ACME sa', null).size(), 'La búsqueda no distingue mayúsculas');
        Assert.areEqual(1, EncuestaCEPanelController.listar(null, null, 'beta sa', null).size());
        Assert.areEqual(0, EncuestaCEPanelController.listar(null, null, 'no existe', null).size());
        Assert.areEqual(1, EncuestaCEPanelController.listar(null, null, null, 1).size(), 'Respeta el límite');
    }

    @IsTest
    static void listarCalculaLaSatisfaccionSoloDeLasContestadas() {
        Encuesta_CE__c c = crear(ENTORNO, 'Contestada', 'Acme');
        c.Info_Suficiente__c = 10;
        c.Recursos_Visuales__c = 8;
        crear(ENTORNO, 'Enviada', 'Beta');
        update c;

        Map<String, EncuestaCEPanelController.Fila> porEmpresa = new Map<String, EncuestaCEPanelController.Fila>();
        for (EncuestaCEPanelController.Fila f : EncuestaCEPanelController.listar(null, null, null, null)) {
            porEmpresa.put(f.empresa, f);
        }
        Assert.areEqual(9.0, porEmpresa.get('Acme').satisfaccion, 'Promedia solo las preguntas contestadas');
        Assert.isNull(porEmpresa.get('Beta').satisfaccion);
        Assert.isNotNull(porEmpresa.get('Acme').folio);
    }

    @IsTest
    static void detalleDevuelveLasPreguntasConSuRespuestaYSinElToken() {
        Encuesta_CE__c e = crear(PROYECTO, 'Contestada', 'Acme');
        e.Solucion_Calificada__c = 'Evaluatest';
        e.Cumplimiento_Objetivos__c = 0;
        e.Satisfaccion_General__c = 9;
        update e;

        List<EncuestaCEPanelController.Respuesta> detalle = EncuestaCEPanelController.detalle(e.Id);

        Assert.areEqual(14, detalle.size(), 'Todas las preguntas del tipo, también las sin respuesta');
        Map<String, EncuestaCEPanelController.Respuesta> porTexto = new Map<String, EncuestaCEPanelController.Respuesta>();
        for (EncuestaCEPanelController.Respuesta r : detalle) {
            porTexto.put(r.texto, r);
            Assert.isTrue(r.valor == null || !r.valor.contains(e.Token__c), 'El token no debe salir nunca');
        }
        Assert.areEqual('Evaluatest', porTexto.get('Solución que calificas').valor);
        Assert.areEqual('0', porTexto.get('¿Se cumplieron los objetivos y alcance que nos compartiste para este proyecto?').valor);
        Assert.areEqual('Acme', porTexto.get('Empresa').valor);
        Assert.isNull(porTexto.get('¿Cómo describirías tu experiencia respecto a los resultados del proyecto?').valor);
        Assert.areEqual('Escala', porTexto.get('¿Cuál es tu satisfacción general con el proyecto?').tipoRespuesta);
        Assert.areEqual(10, porTexto.get('¿Cuál es tu satisfacción general con el proyecto?').escalaMax);
    }

    @IsTest
    static void detalleMuestraLasOpcionesMultiplesSeparadasPorComas() {
        Encuesta_CE__c e = crear(EVALUATEST, 'Contestada', 'Acme');
        e.Mejoras_Contenido__c = 'Temario;Actividades';
        update e;

        String valor;
        for (EncuestaCEPanelController.Respuesta r : EncuestaCEPanelController.detalle(e.Id)) {
            if (r.tipoRespuesta == 'Opcion multiple' && r.valor != null) {
                valor = r.valor;
            }
        }
        Assert.areEqual('Temario, Actividades', valor);
    }

    @IsTest
    static void detalleDeUnIdInexistenteDevuelveVacio() {
        Encuesta_CE__c e = crear(PROYECTO, 'Enviada', 'Acme');
        delete e;
        Assert.isTrue(EncuestaCEPanelController.detalle(e.Id).isEmpty());
    }

    @IsTest
    static void elPromedioIgnoraNulosYCuentaElCero() {
        Assert.isNull(EncuestaCEPanelController.promedio(new List<Object>{ null, null }));
        Assert.areEqual(5.0, EncuestaCEPanelController.promedio(new List<Object>{ 10, 0, null }));
        Assert.areEqual(8.3, EncuestaCEPanelController.promedio(new List<Object>{ 8, 8, 9 }), 'Redondea a un decimal');
    }
}
