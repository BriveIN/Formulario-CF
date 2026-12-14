/**
 * @description Pruebas de las encuestas express (propuesta 2): catálogo de aspectos y temas, vista del formulario, guardado con
 * sus reglas y satisfacción. Las encuestas se insertan directo para no depender de capacitaciones ni implementaciones.
 */
@IsTest
private class EncuestaCEExpressTest {
    private static Encuesta_CE__c encuesta(String tipo, String solucion) {
        Encuesta_CE__c e = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(),
            Tipo__c = tipo,
            Estatus__c = EncuestaCEService.ESTATUS_ENVIADA,
            Fecha_Envio__c = Datetime.now(),
            Fecha_Expiracion__c = Datetime.now().addDays(10),
            Nombre_Completo__c = 'Ana Pérez',
            Correo__c = 'ana@acme.test',
            Empresa__c = 'Acme',
            Referencia__c = 'Diseño de perfiles',
            Responsable__c = 'Rafael Chang',
            Solucion_Servicio__c = solucion
        );
        insert e;
        return e;
    }

    private static Map<String, List<String>> temasPorAspecto(String tipo, String solucion) {
        Map<String, List<String>> mapa = new Map<String, List<String>>();
        for (EncuestaCEDto.Aspecto a : EncuestaCEService.catalogoExpress(tipo, solucion)) {
            mapa.put(a.nombre, a.temas);
        }
        return mapa;
    }

    private static Map<String, Object> respuestaValida() {
        return new Map<String, Object>{
            'calificacion' => 8,
            'aspectos' => new List<Object>{ 'Contenido', 'Tiempos' },
            'temas' => new Map<String, Object>{
                'Contenido' => new List<Object>{ 'Ejemplos prácticos', 'Material visual' },
                'Tiempos' => new List<Object>{ 'Duración' }
            },
            'comentario' => 'Faltaron más ejemplos.'
        };
    }

    // ---- Catálogo ---------------------------------------------------------------------

    @IsTest
    static void capacitacionTieneCuatroAspectosConSusTemas() {
        Map<String, List<String>> m = temasPorAspecto(EncuestaCEService.TIPO_EXPRESS_CAP, 'Evaluatest IA');
        Assert.areEqual(new Set<String>{ 'Especialista', 'Contenido', 'Aprendizaje', 'Tiempos' }, m.keySet());
        Assert.areEqual(5, m.get('Especialista').size());
        Assert.areEqual(6, m.get('Contenido').size());
        Assert.areEqual(new List<String>{ 'Duración', 'Puntualidad' }, m.get('Tiempos'));
    }

    @IsTest
    static void aprendizajeCambiaSegunLaSolucion() {
        List<String> eva = temasPorAspecto(EncuestaCEService.TIPO_EXPRESS_CAP, 'Evaluatest IA').get('Aprendizaje');
        List<String> evou = temasPorAspecto(EncuestaCEService.TIPO_EXPRESS_CAP, 'EVOU').get('Aprendizaje');
        List<String> otra = temasPorAspecto(EncuestaCEService.TIPO_EXPRESS_CAP, 'Suite Brivé').get('Aprendizaje');
        Assert.isTrue(eva.contains('Técnica STAR') && !eva.contains('Diseñar perfiles'));
        Assert.isTrue(evou.contains('Diseñar perfiles') && !evou.contains('Técnica STAR'));
        Assert.areEqual(new List<String>{ 'Comprender el tema', 'Aplicarlo' }, otra, 'Una solución sin temas propios usa los generales');
        Assert.areEqual(new List<String>{ 'Comprender el tema', 'Aplicarlo' }, temasPorAspecto(EncuestaCEService.TIPO_EXPRESS_CAP, 'Etegrity').get('Aprendizaje'));
    }

    @IsTest
    static void implementacionYProyectoCambianSusTemas() {
        Map<String, List<String>> impl = temasPorAspecto(EncuestaCEService.TIPO_EXPRESS_IMPL, null);
        Map<String, List<String>> proy = temasPorAspecto(EncuestaCEService.TIPO_EXPRESS_PROY, null);
        Assert.areEqual(new Set<String>{ 'Objetivos', 'Asesoría', 'Seguimiento', 'Entregables' }, impl.keySet());
        Assert.areEqual(impl.keySet(), proy.keySet(), 'Los aspectos son los mismos');
        Assert.isTrue(impl.get('Entregables').contains('Reportes individuales'));
        Assert.isTrue(proy.get('Entregables').contains('Análisis de resultados'));
        Assert.isTrue(impl.get('Objetivos').contains('Plataforma configurada') && proy.get('Objetivos').contains('Resultados'));
    }

    @IsTest
    static void normalizaLasSoluciones() {
        Assert.areEqual('Entorno+', EncuestaCEService.solucionNormalizada('Entorno+ Clima'));
        Assert.areEqual('Evaluatest IA', EncuestaCEService.solucionNormalizada('Evaluatest I.A.'));
        Assert.areEqual('EVOU', EncuestaCEService.solucionNormalizada('Evou'));
        Assert.areEqual('Etegrity', EncuestaCEService.solucionNormalizada('Etegrity operativos'));
        Assert.isNull(EncuestaCEService.solucionNormalizada(null));
    }

    // ---- Vista ------------------------------------------------------------------------

    @IsTest
    static void laVistaTraeLosDatosYElCatalogo() {
        Encuesta_CE__c e = encuesta(EncuestaCEService.TIPO_EXPRESS_PROY, 'Entorno+');
        EncuestaCEDto.Vista v = EncuestaCEService.obtenerVista(e.Token__c);

        Assert.areEqual('LISTA', v.estado);
        Assert.areEqual('Implementación', v.express.servicio);
        Assert.areEqual('Proyecto', v.express.ejecucion);
        Assert.areEqual('Rafael Chang', v.express.responsable);
        Assert.areEqual('Diseño de perfiles', v.express.referencia);
        Assert.areEqual(4, v.express.aspectos.size());
        Assert.areEqual('Objetivos', v.express.aspectos[0].nombre);
    }

    // ---- Guardado ---------------------------------------------------------------------

    @IsTest
    static void guardaLaRespuestaYUnRegistroPorTema() {
        Encuesta_CE__c e = encuesta(EncuestaCEService.TIPO_EXPRESS_CAP, 'Evaluatest IA');
        Test.startTest();
        EncuestaCEDto.Resultado r = EncuestaCEController.enviarExpress(e.Token__c, respuestaValida());
        Test.stopTest();

        Assert.isTrue(r.exito, String.valueOf(r.errores) + r.mensaje);
        Encuesta_CE__c g = [
            SELECT Estatus__c, Calificacion_Express__c, Aspectos__c, Temas_Resumen__c, Mejora__c, Fecha_Respuesta__c FROM Encuesta_CE__c WHERE Id = :e.Id
        ];
        Assert.areEqual('Contestada', g.Estatus__c);
        Assert.areEqual(8, g.Calificacion_Express__c);
        Assert.isTrue(g.Aspectos__c.contains('Contenido') && g.Aspectos__c.contains('Tiempos'));
        Assert.areEqual('Contenido: Ejemplos prácticos, Material visual · Tiempos: Duración', g.Temas_Resumen__c);
        Assert.areEqual('Faltaron más ejemplos.', g.Mejora__c);
        Assert.isNotNull(g.Fecha_Respuesta__c);
        Assert.areEqual(3, [SELECT COUNT() FROM Encuesta_CE_Tema__c WHERE Encuesta__c = :e.Id]);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE_Tema__c WHERE Encuesta__c = :e.Id AND Aspecto__c = 'Tiempos' AND Tema__c = 'Duración']);

    }

    @IsTest
    static void permiteResponderSoloConLaCalificacion() {
        Encuesta_CE__c e = encuesta(EncuestaCEService.TIPO_EXPRESS_IMPL, 'EVOU');
        EncuestaCEDto.Resultado r = EncuestaCEService.guardarExpress(e.Token__c, new Map<String, Object>{ 'calificacion' => '10' });

        Assert.isTrue(r.exito);
        Encuesta_CE__c g = [SELECT Calificacion_Express__c, Aspectos__c, Mejora__c FROM Encuesta_CE__c WHERE Id = :e.Id];
        Assert.areEqual(10, g.Calificacion_Express__c);
        Assert.isNull(g.Aspectos__c);
        Assert.isNull(g.Mejora__c);
    }

    @IsTest
    static void guardaElNombreCorregido() {
        Encuesta_CE__c e = encuesta(EncuestaCEService.TIPO_EXPRESS_CAP, 'EVOU');
        Map<String, Object> datos = new Map<String, Object>{ 'calificacion' => 9, 'nombre' => '  Ana Sofía Pérez  ' };
        Assert.isTrue(EncuestaCEService.guardarExpress(e.Token__c, datos).exito);
        Assert.areEqual('Ana Sofía Pérez', [SELECT Nombre_Completo__c FROM Encuesta_CE__c WHERE Id = :e.Id].Nombre_Completo__c);
    }

    @IsTest
    static void rechazaLoQueNoEstaEnElCatalogoYNoGuardaNada() {
        Encuesta_CE__c e = encuesta(EncuestaCEService.TIPO_EXPRESS_CAP, 'Evaluatest IA');
        List<Map<String, Object>> malos = new List<Map<String, Object>>{
            new Map<String, Object>{ 'calificacion' => 11 },
            new Map<String, Object>{ 'calificacion' => 0 },
            new Map<String, Object>{ 'calificacion' => 7.5 },
            new Map<String, Object>{ 'aspectos' => new List<Object>{ 'Contenido' } },
            new Map<String, Object>{ 'calificacion' => 8, 'aspectos' => new List<Object>{ 'Inventado' } },
            new Map<String, Object>{ 'calificacion' => 8, 'aspectos' => new List<Object>{ 'Contenido' }, 'temas' => new Map<String, Object>{ 'Contenido' => new List<Object>{ 'Tono de voz' } } },
            new Map<String, Object>{ 'calificacion' => 8, 'aspectos' => new List<Object>{ 'Contenido' }, 'temas' => new Map<String, Object>{ 'Tiempos' => new List<Object>{ 'Duración' } } },
            new Map<String, Object>{ 'calificacion' => 8, 'aspectos' => new List<Object>{ 'Contenido' }, 'temas' => new Map<String, Object>{ 'Contenido' => new List<Object>{ 'Temario', 'Estructura', 'Material visual' } } },
            new Map<String, Object>{ 'calificacion' => 8, 'comentario' => 'x'.repeat(3001) },
            new Map<String, Object>{ 'calificacion' => 8, 'aspectos' => new List<Object>{ 'Aprendizaje' }, 'temas' => new Map<String, Object>{ 'Aprendizaje' => new List<Object>{ 'Diseñar perfiles' } } }
        };
        for (Map<String, Object> datos : malos) {
            EncuestaCEDto.Resultado r = EncuestaCEService.guardarExpress(e.Token__c, datos);
            Assert.isFalse(r.exito, String.valueOf(datos));
            Assert.isFalse(r.errores.isEmpty(), String.valueOf(datos));
        }
        Assert.areEqual('Enviada', [SELECT Estatus__c FROM Encuesta_CE__c WHERE Id = :e.Id].Estatus__c, 'Nada se guardó');
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta_CE_Tema__c]);
    }

    @IsTest
    static void unEnlaceSoloSeContestaUnaVez() {
        Encuesta_CE__c e = encuesta(EncuestaCEService.TIPO_EXPRESS_CAP, 'Evaluatest IA');
        Assert.isTrue(EncuestaCEService.guardarExpress(e.Token__c, respuestaValida()).exito);

        EncuestaCEDto.Resultado otra = EncuestaCEService.guardarExpress(e.Token__c, respuestaValida());
        Assert.isFalse(otra.exito);
        Assert.isTrue(otra.mensaje.contains('ya fue contestada'), otra.mensaje);
        Assert.areEqual(3, [SELECT COUNT() FROM Encuesta_CE_Tema__c], 'No se duplican los temas');
        Assert.areEqual('CONTESTADA', EncuestaCEService.obtenerVista(e.Token__c).estado);
    }

    @IsTest
    static void unEnlaceVencidoOInexistenteNoGuarda() {
        Encuesta_CE__c e = encuesta(EncuestaCEService.TIPO_EXPRESS_CAP, 'Evaluatest IA');
        e.Fecha_Expiracion__c = Datetime.now().addDays(-1);
        update e;
        Assert.isFalse(EncuestaCEService.guardarExpress(e.Token__c, respuestaValida()).exito);
        Assert.isFalse(EncuestaCEService.guardarExpress('x'.repeat(64), respuestaValida()).exito);
        Assert.isFalse(EncuestaCEService.guardarExpress(null, respuestaValida()).exito);
    }

    @IsTest
    static void laCalificacionEsElIndicadorDeSatisfaccion() {
        for (String tipo : new List<String>{ EncuestaCEService.TIPO_EXPRESS_CAP, EncuestaCEService.TIPO_EXPRESS_IMPL, EncuestaCEService.TIPO_EXPRESS_PROY }) {
            Encuesta_CE__c e = new Encuesta_CE__c(Tipo__c = tipo, Calificacion_Express__c = 8);
            Assert.areEqual(8, EncuestaCESatisfaccion.indicadorExacto(e), tipo);
        }
        Assert.isTrue(EncuestaCESatisfaccion.camposDeEscala().contains('Calificacion_Express__c'));
    }

    // ---- Precarga desde el registro ----------------------------------------------------

    @IsTest
    static void laCapacitacionPrecargaResponsableTipoDeSesionYSolucion() {
        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, EncuestaCEService.TIPO_EXPRESS_CAP, null, null);
        EncuestaCEService.precargar(s, new Capacitaci_n__c(
            Name = 'Capacitación Acme', Soluci_n_Adquirida__c = 'Etegrity', Responsable_de_la_Capacitaci_n__c = 'Lizbeth Hernández', Tipo_de_sesion__c = 'Online'
        ));
        Assert.isNull(s.error);
        Assert.areEqual('Lizbeth Hernández', s.especialista);
        Assert.areEqual('Online', s.tipoSesion);
        Assert.areEqual('Etegrity', s.solucion, 'Etegrity también lleva encuesta');
        Assert.areEqual('Capacitación Acme', s.referencia);
    }

    @IsTest
    static void laImplementacionPrecargaSuSolucion() {
        for (String tipo : new List<String>{ EncuestaCEService.TIPO_EXPRESS_IMPL, EncuestaCEService.TIPO_EXPRESS_PROY }) {
            EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, tipo, null, null);
            EncuestaCEService.precargarImplementacion(s, new Delivery_y_Desarrollo__c(Name = 'Proyecto Acme', Soluci_n_adquirida__c = 'Evou', Responsable_de_la_Implementaci_n__c = 'Paola Zetina'));
            Assert.isNull(s.error, tipo);
            Assert.areEqual('Paola Zetina', s.consultor);
            Assert.areEqual('Evou', s.solucion);
        }
    }

    @IsTest
    static void unAsistenteAdicionalDebePonerSuNombreYCargo() {
        Encuesta_CE__c e = encuesta(EncuestaCEService.TIPO_EXPRESS_CAP, 'EVOU');
        e.Es_Asistente_Adicional__c = true;
        update e;
        Assert.isTrue(EncuestaCEService.obtenerVista(e.Token__c).express.adicional);

        EncuestaCEDto.Resultado sinDatos = EncuestaCEService.guardarExpress(e.Token__c, new Map<String, Object>{ 'calificacion' => 9 });
        Assert.isFalse(sinDatos.exito);
        Assert.isTrue(sinDatos.errores.containsKey('nombre') && sinDatos.errores.containsKey('cargo'));
        Assert.areEqual('Enviada', [SELECT Estatus__c FROM Encuesta_CE__c WHERE Id = :e.Id].Estatus__c, 'No se guarda nada');

        EncuestaCEDto.Resultado ok = EncuestaCEService.guardarExpress(e.Token__c, new Map<String, Object>{
            'calificacion' => 9, 'nombre' => '  Beto Pérez  ', 'cargo' => 'Analista de RH'
        });
        Assert.isTrue(ok.exito, String.valueOf(ok.errores));
        Encuesta_CE__c g = [SELECT Nombre_Completo__c, Cargo__c FROM Encuesta_CE__c WHERE Id = :e.Id];
        Assert.areEqual('Beto Pérez', g.Nombre_Completo__c);
        Assert.areEqual('Analista de RH', g.Cargo__c);
    }

    @IsTest
    static void elContactoPrincipalNoNecesitaPonerNombreNiCargo() {
        Encuesta_CE__c e = encuesta(EncuestaCEService.TIPO_EXPRESS_CAP, 'EVOU');
        Assert.isFalse(EncuestaCEService.obtenerVista(e.Token__c).express.adicional);
        Assert.isTrue(EncuestaCEService.guardarExpress(e.Token__c, new Map<String, Object>{ 'calificacion' => 9 }).exito);
    }
}
