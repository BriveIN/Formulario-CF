/**
 * @description Pruebas de EncuestaCEService y EncuestaCEController.
 *
 * Usan las preguntas reales (custom metadata desplegado), así que también sirven de alarma si alguien
 * rompe la configuración de preguntas de alguna de las tres encuestas.
 */
@IsTest
private class EncuestaCEServiceTest {
    private static final String ENTORNO = 'Capacitación Entorno+';
    private static final String EVALUATEST = 'Evaluatest IA';
    private static final String PROYECTO = 'Proyecto';

    private static Encuesta_CE__c crearEncuesta(String tipo, Datetime expiracion, String estatus) {
        Encuesta_CE__c e = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(),
            Tipo__c = tipo,
            Estatus__c = estatus,
            Empresa__c = 'Acme SA',
            Nombre_Completo__c = 'Ana Pérez',
            Correo__c = 'ana@acme.test',
            Referencia__c = 'Proyecto Alfa',
            Fecha_Expiracion__c = expiracion
        );
        if (tipo == ENTORNO) {
            // En producción esto se copia de Capacitaci_n__c al crear la encuesta (EncuestaCEService.precargar); el tema lo contesta el cliente
            e.Especialista_Entorno__c = 'Alin Reyes';
            e.Tipo_Servicio__c = 'Online';
        }
        insert e;
        return e;
    }

    private static Encuesta_CE__c vigente(String tipo) {
        return crearEncuesta(tipo, Datetime.now().addDays(5), 'Enviada');
    }

    private static Map<String, Object> respuestasEntorno() {
        return new Map<String, Object>{
            'ENT_Nombre' => 'Ana Pérez',
            'ENT_Cargo' => 'Gerente de RH',
            'ENT_Puntual' => 'Sí',
            'ENT_Tema' => 'NOM 035',
            'ENT_Informacion' => 9,
            'ENT_Visuales' => 8,
            'ENT_Claridad' => 10,
            'ENT_Comentarios' => 'Muy buena sesión'
        };
    }

    private static Map<String, Object> respuestasEvaluatest() {
        return new Map<String, Object>{
            'EVA_Nombre' => 'Ana Pérez',
            'EVA_Puntual' => 'Sí',
            'EVA_TodaSesion' => 'No',
            'EVA_Especialista' => 'Rafael Chang',
            'EVA_Sesion' => 'Diseño de perfiles',
            'EVA_Perfil' => 'Sí',
            'EVA_Contenido' => 7,
            'EVA_MejoraContenido' => new List<Object>{ 'Temario', 'Actividades' },
            'EVA_Desempeno' => 9
        };
    }

    private static Map<String, Object> respuestasProyecto() {
        return new Map<String, Object>{
            'PRY_Nombre' => 'Ana Pérez',
            'PRY_Proyecto' => 'Proyecto Alfa',
            'PRY_Solucion' => 'Evaluatest',
            'PRY_Especialista' => 'Paola Morales',
            'PRY_Objetivos' => 0,
            'PRY_Asesoria' => 8,
            'PRY_Seguimiento' => 9,
            'PRY_Entregables' => 10,
            'PRY_Satisfaccion' => 9,
            'PRY_Volveria' => 'Sí'
        };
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
    static void cadaTipoTraeSusPreguntasConDatosPrecargados() {
        Map<String, Integer> esperado = new Map<String, Integer>{ ENTORNO => 12, EVALUATEST => 14, PROYECTO => 14 };
        for (String tipo : esperado.keySet()) {
            EncuestaCEDto.Vista vista = EncuestaCEController.obtenerEncuesta(vigente(tipo).Token__c);
            Assert.areEqual(EncuestaCEDto.LISTA, vista.estado, tipo);
            Assert.areEqual(tipo, vista.tipo);
            Assert.areEqual(esperado.get(tipo), vista.preguntas.size(), 'Preguntas configuradas de ' + tipo);
            Boolean hayEmpresa = false;
            for (EncuestaCEDto.Pregunta p : vista.preguntas) {
                if (p.tipoRespuesta == 'Texto' && p.valorInicial == 'Acme SA') {
                    hayEmpresa = true;
                    Assert.isTrue(p.soloLectura, 'La empresa precargada no se edita');
                }
            }
            Assert.isTrue(hayEmpresa, 'La empresa viene precargada en ' + tipo);
        }
    }

    @IsTest
    static void lasOpcionesSalenDelPicklist() {
        Map<String, List<String>> esperado = new Map<String, List<String>>{
            'PRY_Solucion' => new List<String>{ 'Evaluatest', 'Modelo de Competencias', 'Entorno+', 'Evou', 'Etegrity' },
            'ENT_Tema' => new List<String>{
                'NOM 035', 'Compromiso y clima', 'NOM 037', 'Happiness', 'Exprésate 24h | Canal de comunicación', 'Uso de las plataformas'
            }
        };
        for (String tipo : new List<String>{ PROYECTO, ENTORNO }) {
            for (EncuestaCEDto.Pregunta p : EncuestaCEController.obtenerEncuesta(vigente(tipo).Token__c).preguntas) {
                if (esperado.containsKey(p.codigo)) {
                    Assert.areEqual(esperado.get(p.codigo), p.opciones, p.codigo);
                    esperado.remove(p.codigo);
                }
            }
        }
        Assert.isTrue(esperado.isEmpty(), 'Faltan preguntas con opciones: ' + esperado.keySet());
    }

    @IsTest
    static void cadaEncuestaTieneLaEscalaDeSuDocumento() {
        Map<String, Integer> minimos = new Map<String, Integer>{
            'ENT_Claridad' => 1, 'EVA_Contenido' => 1, 'PRY_Objetivos' => 0
        };
        for (String tipo : new List<String>{ ENTORNO, EVALUATEST, PROYECTO }) {
            for (EncuestaCEDto.Pregunta p : EncuestaCEController.obtenerEncuesta(vigente(tipo).Token__c).preguntas) {
                if (p.tipoRespuesta == 'Escala') {
                    Assert.areEqual(10, p.escalaMax, p.codigo);
                }
                if (minimos.containsKey(p.codigo)) {
                    Assert.areEqual(minimos.get(p.codigo), p.escalaMin, p.codigo);
                }
            }
        }
    }

    @IsTest
    static void tokenInvalidoNoRevelaNada() {
        Assert.areEqual(EncuestaCEDto.NO_ENCONTRADA, EncuestaCEController.obtenerEncuesta(null).estado);
        Assert.areEqual(EncuestaCEDto.NO_ENCONTRADA, EncuestaCEController.obtenerEncuesta('corto').estado);
        Assert.areEqual(EncuestaCEDto.NO_ENCONTRADA, EncuestaCEController.obtenerEncuesta(EncuestaCEService.generarToken()).estado);
    }

    @IsTest
    static void enlaceVencidoSeReportaComoExpirado() {
        Encuesta_CE__c e = crearEncuesta(ENTORNO, Datetime.now().addDays(-1), 'Enviada');
        Assert.areEqual(EncuestaCEDto.EXPIRADA, EncuestaCEController.obtenerEncuesta(e.Token__c).estado);
        Assert.isFalse(EncuestaCEController.enviarRespuestas(e.Token__c, respuestasEntorno()).exito, 'No se puede contestar un enlace vencido');
    }

    @IsTest
    static void contestarEntornoGuardaTodo() {
        Encuesta_CE__c e = vigente(ENTORNO);

        EncuestaCEDto.Resultado r = EncuestaCEController.enviarRespuestas(e.Token__c, respuestasEntorno());

        Assert.isTrue(r.exito, 'Errores: ' + r.errores);
        Encuesta_CE__c g = [
            SELECT Estatus__c, Fecha_Respuesta__c, Cargo__c, Asistio_Puntual__c, Especialista_Entorno__c, Tipo_Servicio__c,
                   Tema_Sesion__c, Info_Suficiente__c, Recursos_Visuales__c, Claridad_Explicacion__c, Mejora__c
            FROM Encuesta_CE__c WHERE Id = :e.Id
        ];
        Assert.areEqual('Contestada', g.Estatus__c);
        Assert.isNotNull(g.Fecha_Respuesta__c);
        Assert.areEqual('Gerente de RH', g.Cargo__c);
        Assert.areEqual('Sí', g.Asistio_Puntual__c);
        Assert.areEqual('Alin Reyes', g.Especialista_Entorno__c, 'Lo copiado de la capacitación se conserva');
        Assert.areEqual('Online', g.Tipo_Servicio__c);
        Assert.areEqual('NOM 035', g.Tema_Sesion__c);
        Assert.areEqual(9, g.Info_Suficiente__c);
        Assert.areEqual(8, g.Recursos_Visuales__c);
        Assert.areEqual(10, g.Claridad_Explicacion__c);
        Assert.areEqual('Muy buena sesión', g.Mejora__c);
    }

    @IsTest
    static void contestarEvaluatestGuardaLaOpcionMultiple() {
        Encuesta_CE__c e = vigente(EVALUATEST);

        EncuestaCEDto.Resultado r = EncuestaCEController.enviarRespuestas(e.Token__c, respuestasEvaluatest());

        Assert.isTrue(r.exito, 'Errores: ' + r.errores);
        Encuesta_CE__c g = [
            SELECT Presente_Toda_Sesion__c, Especialista_Evaluatest__c, Sesion_Evaluatest__c, Puede_Cargar_Perfil__c,
                   Calificacion_Contenido__c, Mejoras_Contenido__c, Aspectos_Reforzar__c, Desempeno_Especialista__c
            FROM Encuesta_CE__c WHERE Id = :e.Id
        ];
        Assert.areEqual('No', g.Presente_Toda_Sesion__c);
        Assert.areEqual('Rafael Chang', g.Especialista_Evaluatest__c);
        Assert.areEqual('Diseño de perfiles', g.Sesion_Evaluatest__c);
        Assert.areEqual(7, g.Calificacion_Contenido__c);
        Assert.areEqual('Temario;Actividades', g.Mejoras_Contenido__c);
        Assert.isNull(g.Aspectos_Reforzar__c, 'Las opcionales sin respuesta quedan vacías');
        Assert.areEqual(9, g.Desempeno_Especialista__c);
    }

    @IsTest
    static void contestarProyectoAceptaElCeroEnLaEscala() {
        Encuesta_CE__c e = vigente(PROYECTO);

        EncuestaCEDto.Resultado r = EncuestaCEController.enviarRespuestas(e.Token__c, respuestasProyecto());

        Assert.isTrue(r.exito, 'Errores: ' + r.errores);
        Encuesta_CE__c g = [
            SELECT Referencia__c, Solucion_Calificada__c, Especialista_Proyecto__c, Cumplimiento_Objetivos__c,
                   Asesoria_Especialista__c, Seguimiento_Especialista__c, Calidad_Entregables__c, Satisfaccion_General__c,
                   Volveria_Elegir__c
            FROM Encuesta_CE__c WHERE Id = :e.Id
        ];
        Assert.areEqual('Evaluatest', g.Solucion_Calificada__c);
        Assert.areEqual('Paola Morales', g.Especialista_Proyecto__c);
        Assert.areEqual(0, g.Cumplimiento_Objetivos__c, 'El 0 es una respuesta válida y no cuenta como vacío');
        Assert.areEqual(8, g.Asesoria_Especialista__c);
        Assert.areEqual(9, g.Seguimiento_Especialista__c);
        Assert.areEqual(10, g.Calidad_Entregables__c);
        Assert.areEqual(9, g.Satisfaccion_General__c);
        Assert.areEqual('Sí', g.Volveria_Elegir__c);
    }

    @IsTest
    static void elProyectoEsEditableYSeGuarda() {
        Encuesta_CE__c e = vigente(PROYECTO);
        Map<String, Object> resp = respuestasProyecto();
        resp.put('PRY_Proyecto', 'Proyecto Beta');

        Assert.isTrue(EncuestaCEController.enviarRespuestas(e.Token__c, resp).exito);
        Assert.areEqual('Proyecto Beta', [SELECT Referencia__c FROM Encuesta_CE__c WHERE Id = :e.Id].Referencia__c);
    }

    @IsTest
    static void faltanObligatoriasNoGuardaNada() {
        Encuesta_CE__c e = vigente(PROYECTO);
        EncuestaCEDto.Resultado r = EncuestaCEController.enviarRespuestas(e.Token__c, new Map<String, Object>{ 'PRY_Nombre' => 'Ana' });

        Assert.isFalse(r.exito);
        Assert.isTrue(r.errores.containsKey('PRY_Solucion'));
        Assert.isTrue(r.errores.containsKey('PRY_Objetivos'));
        Assert.isTrue(r.errores.containsKey('PRY_Volveria'));
        Assert.isFalse(r.errores.containsKey('PRY_Experiencia'), 'El texto abierto es opcional');
        Assert.areEqual('Enviada', [SELECT Estatus__c FROM Encuesta_CE__c WHERE Id = :e.Id].Estatus__c);
    }

    @IsTest
    static void escalasYOpcionesFueraDeRangoSeRechazan() {
        Encuesta_CE__c e = vigente(EVALUATEST);
        Map<String, Object> resp = respuestasEvaluatest();
        resp.put('EVA_Contenido', 0); // en Evaluatest la escala empieza en 1
        resp.put('EVA_Desempeno', 11);
        resp.put('EVA_Especialista', 'Alguien que no está');
        resp.put('EVA_MejoraContenido', new List<Object>{ 'Temario', 'Inventada' });

        EncuestaCEDto.Resultado r = EncuestaCEController.enviarRespuestas(e.Token__c, resp);

        Assert.isFalse(r.exito);
        Assert.isTrue(r.errores.containsKey('EVA_Contenido'), 'Menor al mínimo de la escala');
        Assert.isTrue(r.errores.containsKey('EVA_Desempeno'), 'Mayor al máximo de la escala');
        Assert.isTrue(r.errores.containsKey('EVA_Especialista'), 'Opción que no está en el picklist');
        Assert.isTrue(r.errores.containsKey('EVA_MejoraContenido'), 'Una opción múltiple inválida invalida todo');
    }

    @IsTest
    static void datosPrecargadosDeSoloLecturaNoSePuedenAlterar() {
        Encuesta_CE__c e = vigente(ENTORNO);
        Map<String, Object> resp = respuestasEntorno();
        resp.put('ENT_Empresa', 'Otra empresa');
        resp.put('ENT_Correo', 'otro@correo.test');
        resp.put('ENT_Especialista', 'Otra persona'); // también viene de la capacitación: solo lectura

        Assert.isTrue(EncuestaCEController.enviarRespuestas(e.Token__c, resp).exito);
        Encuesta_CE__c g = [SELECT Empresa__c, Correo__c FROM Encuesta_CE__c WHERE Id = :e.Id];
        Assert.areEqual('Acme SA', g.Empresa__c);
        Assert.areEqual('ana@acme.test', g.Correo__c);
        Assert.areEqual('Alin Reyes', [SELECT Especialista_Entorno__c FROM Encuesta_CE__c WHERE Id = :e.Id].Especialista_Entorno__c);
    }

    @IsTest
    static void unEnlaceSoloSePuedeContestarUnaVez() {
        Encuesta_CE__c e = vigente(ENTORNO);
        Assert.isTrue(EncuestaCEController.enviarRespuestas(e.Token__c, respuestasEntorno()).exito);

        Map<String, Object> otra = respuestasEntorno();
        otra.put('ENT_Cargo', 'Otro cargo');
        EncuestaCEDto.Resultado segunda = EncuestaCEController.enviarRespuestas(e.Token__c, otra);

        Assert.isFalse(segunda.exito);
        Assert.areEqual(EncuestaCEDto.CONTESTADA, EncuestaCEController.obtenerEncuesta(e.Token__c).estado);
        Assert.areEqual('Gerente de RH', [SELECT Cargo__c FROM Encuesta_CE__c WHERE Id = :e.Id].Cargo__c,
            'La segunda respuesta no debe sobrescribir la primera');
    }

    @IsTest
    static void crearPrecargaDesdeElContacto() {
        Account cuenta = new Account(Name = 'Acme SA');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = 'ana@acme.test', AccountId = cuenta.Id);
        insert contacto;

        Encuesta_CE__c e = EncuestaCEService.crear(
            new EncuestaCEService.Solicitud(contacto.Id, PROYECTO, 'Proyecto Alfa', 'Paola Morales'), null
        );

        Encuesta_CE__c g = [
            SELECT Token__c, Estatus__c, Empresa__c, Nombre_Completo__c, Correo__c, Cuenta__c, Referencia__c,
                   Consultor_Nombre__c, Fecha_Expiracion__c
            FROM Encuesta_CE__c WHERE Id = :e.Id
        ];
        Assert.areEqual(64, g.Token__c.length());
        Assert.areEqual('Pendiente', g.Estatus__c);
        Assert.areEqual('Acme SA', g.Empresa__c);
        Assert.areEqual('Ana Pérez', g.Nombre_Completo__c);
        Assert.areEqual('ana@acme.test', g.Correo__c);
        Assert.areEqual(cuenta.Id, g.Cuenta__c);
        Assert.areEqual('Proyecto Alfa', g.Referencia__c);
        Assert.areEqual('Paola Morales', g.Consultor_Nombre__c);
        Assert.isTrue(g.Fecha_Expiracion__c > Datetime.now().addDays(14), 'El enlace dura 15 días');
        Assert.isTrue(g.Fecha_Expiracion__c < Datetime.now().addDays(16));
    }

    private static Capacitaci_n__c capacitacion(String solucion) {
        // En memoria: la capacitación real exige una oportunidad y no hace falta insertarla para probar el mapeo
        return new Capacitaci_n__c(
            Name = 'Capacitación Acme',
            Soluci_n_Adquirida__c = solucion,
            Responsable_de_la_Capacitaci_n__c = 'Lizbeth Hernández',
            Tipo_de_sesion__c = 'Online'
        );
    }

    @IsTest
    static void precargarCopiaResponsableYTipoDeSesion() {
        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, ENTORNO, null, null);

        EncuestaCEService.precargar(s, capacitacion('Entorno+ NOM035'));

        Assert.isNull(s.error);
        Assert.areEqual('Lizbeth Hernández', s.especialista);
        Assert.areEqual('Online', s.tipoSesion);
        Assert.areEqual('Capacitación Acme', s.referencia, 'La referencia es el nombre de la capacitación');
    }

    @IsTest
    static void precargarRechazaSolucionesQueNoSonDeLaFamiliaEntorno() {
        for (String solucion : new List<String>{ 'Evaluatest I.A.', 'Etegrity', 'Evou', 'Suite Brivé', null }) {
            EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, ENTORNO, null, null);
            EncuestaCEService.precargar(s, capacitacion(solucion));
            Assert.isNotNull(s.error, 'No debió aceptar ' + solucion);
            Assert.isNull(s.especialista, 'No se copia nada de otra solución');
        }
    }

    @IsTest
    static void laFamiliaEntornoIncluyeEntornoYExpresate() {
        for (String solucion : new List<String>{ 'Entorno+', 'Entorno+ Clima', 'Entorno+ Clima y NOM035', 'Entorno+ NOM035',
                                                 'Entorno+ NOM037', 'Entorno+ Felicidad Laboral', 'Exprésate24h' }) {
            Assert.isTrue(EncuestaCEService.esFamiliaEntorno(solucion), solucion);
        }
        Assert.isFalse(EncuestaCEService.esFamiliaEntorno('Evaluatest Clásico'));
    }

    private static Delivery_y_Desarrollo__c implementacion() {
        // En memoria: la implementación real exige una oportunidad
        return new Delivery_y_Desarrollo__c(Name = 'Implementación Acme', Responsable_de_la_Implementaci_n__c = 'Paola Zetina');
    }

    @IsTest
    static void precargarImplementacionUsaSuNombreYGuardaAlResponsable() {
        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, PROYECTO, null, null);

        EncuestaCEService.precargarImplementacion(s, implementacion());

        Assert.isNull(s.error);
        Assert.areEqual('Implementación Acme', s.referencia);
        Assert.areEqual('Paola Zetina', s.consultor);
    }

    @IsTest
    static void precargarImplementacionRespetaLoQueYaVieneDelFlow() {
        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, PROYECTO, 'Mi proyecto', 'Otra persona');

        EncuestaCEService.precargarImplementacion(s, implementacion());

        Assert.areEqual('Mi proyecto', s.referencia);
        Assert.areEqual('Otra persona', s.consultor);
    }

    @IsTest
    static void precargarImplementacionSoloAplicaALaEncuestaDeProyecto() {
        for (String tipo : new List<String>{ ENTORNO, EVALUATEST }) {
            EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, tipo, null, null);
            EncuestaCEService.precargarImplementacion(s, implementacion());
            Assert.isNotNull(s.error, tipo);
        }
        EncuestaCEService.Solicitud sinRegistro = new EncuestaCEService.Solicitud(null, PROYECTO, null, null);
        EncuestaCEService.precargarImplementacion(sinRegistro, null);
        Assert.isNotNull(sinRegistro.error);
    }

    @IsTest
    static void precargarNoAplicaAProyecto() {
        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, PROYECTO, null, null);
        EncuestaCEService.precargar(s, capacitacion('Entorno+'));
        Assert.isNotNull(s.error);
    }

    @IsTest
    static void precargarEvaluatestNoCopiaEspecialistaNiTipoDeSesion() {
        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, EVALUATEST, null, null);

        EncuestaCEService.precargar(s, capacitacion('Evaluatest I.A.'));

        Assert.isNull(s.error);
        Assert.isNull(s.especialista, 'En Evaluatest el especialista lo elige el cliente');
        Assert.isNull(s.tipoSesion);
        Assert.areEqual('Capacitación Acme', s.referencia);
    }

    @IsTest
    static void laFamiliaEvaluatestIncluyeTodasSusSoluciones() {
        for (String solucion : new List<String>{ 'Evaluatest Clásico', 'Evaluatest I.A.', 'Evaluatest Operativos' }) {
            Assert.isTrue(EncuestaCEService.esFamiliaEvaluatest(solucion), solucion);
            EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, EVALUATEST, null, null);
            EncuestaCEService.precargar(s, capacitacion(solucion));
            Assert.isNull(s.error, 'Debió aceptar ' + solucion + ': ' + s.error);
        }
        Assert.isFalse(EncuestaCEService.esFamiliaEvaluatest('Bundle Evaluatest y Entorno+'), 'El bundle no empieza con Evaluatest');
        Assert.isFalse(EncuestaCEService.esFamiliaEvaluatest(null));
    }

    @IsTest
    static void precargarEvaluatestRechazaOtrasSoluciones() {
        for (String solucion : new List<String>{ 'Entorno+', 'Etegrity', 'Evou', 'Bundle Evaluatest y Entorno+' }) {
            EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(null, EVALUATEST, null, null);
            EncuestaCEService.precargar(s, capacitacion(solucion));
            Assert.isNotNull(s.error, 'No debió aceptar ' + solucion);
        }
    }

    @IsTest
    static void crearEncuestaDeEntornoDesdeUnaCapacitacionSinContactoExplicito() {
        Account cuenta = new Account(Name = 'Acme SA');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = 'ana@acme.test', AccountId = cuenta.Id);
        insert contacto;
        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(contacto.Id, ENTORNO, null, null);
        // Se simula lo que dejaría resolverCapacitaciones, sin insertar una capacitación real
        EncuestaCEService.precargar(s, capacitacion('Entorno+ NOM037'));
        Assert.isNull(s.error);

        Encuesta_CE__c e = EncuestaCEService.obtenerOCrear(new List<EncuestaCEService.Solicitud>{ s }, null, false)
            .encuestas.get(s.llave());

        Encuesta_CE__c g = [
            SELECT Especialista_Entorno__c, Tipo_Servicio__c, Tema_Sesion__c, Consultor_Nombre__c, Referencia__c, Empresa__c
            FROM Encuesta_CE__c WHERE Id = :e.Id
        ];
        Assert.areEqual('Lizbeth Hernández', g.Especialista_Entorno__c);
        Assert.areEqual('Online', g.Tipo_Servicio__c);
        Assert.areEqual('Lizbeth Hernández', g.Consultor_Nombre__c, 'Sin consultor explícito se usa el responsable');
        Assert.isNull(g.Tema_Sesion__c, 'El tema lo contesta el cliente en la encuesta');
        Assert.areEqual('Capacitación Acme', g.Referencia__c);
        Assert.areEqual('Acme SA', g.Empresa__c);
    }

    @IsTest
    static void unaEncuestaSinRespuestaSigueSiendoContestable() {
        Encuesta_CE__c e = crearEncuesta(PROYECTO, Datetime.now().addDays(5), 'Sin respuesta');

        Assert.areEqual(EncuestaCEDto.LISTA, EncuestaCEController.obtenerEncuesta(e.Token__c).estado, 'El enlace sigue funcionando');
        Assert.isTrue(EncuestaCEController.enviarRespuestas(e.Token__c, respuestasProyecto()).exito);
        Assert.areEqual('Contestada', [SELECT Estatus__c FROM Encuesta_CE__c WHERE Id = :e.Id].Estatus__c, 'Se ve como Completada');
    }

    @IsTest
    static void unaEncuestaCaducadaYaNoSePuedeContestar() {
        Encuesta_CE__c e = crearEncuesta(PROYECTO, Datetime.now().addDays(5), 'Expirada');

        Assert.areEqual(EncuestaCEDto.EXPIRADA, EncuestaCEController.obtenerEncuesta(e.Token__c).estado);
        Assert.isFalse(EncuestaCEController.enviarRespuestas(e.Token__c, respuestasProyecto()).exito);
        Assert.areEqual('Expirada', [SELECT Estatus__c FROM Encuesta_CE__c WHERE Id = :e.Id].Estatus__c);
    }

    @IsTest
    static void volverAMandarUnaEncuestaSinRespuestaReutilizaSuEnlaceYNoReiniciaElPlazo() {
        Account cuenta = new Account(Name = 'Acme SA');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = 'ana@acme.test', AccountId = cuenta.Id);
        insert contacto;
        Datetime primerEnvio = Datetime.now().addDays(-5);
        Encuesta_CE__c original = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = PROYECTO, Estatus__c = 'Sin respuesta', Contacto__c = contacto.Id,
            Referencia__c = 'Proyecto Alfa', Correo__c = 'ana@acme.test', Fecha_Envio__c = primerEnvio,
            Fecha_Expiracion__c = primerEnvio.addDays(15)
        );
        insert original;

        EncuestaCEService.Solicitud s = new EncuestaCEService.Solicitud(contacto.Id, PROYECTO, 'Proyecto Alfa', null);
        EncuestaCEService.ResultadoCreacion r = EncuestaCEService.obtenerOCrear(new List<EncuestaCEService.Solicitud>{ s }, null, false);

        Assert.areEqual(original.Id, r.encuestas.get(s.llave()).Id, 'Reutiliza la encuesta en seguimiento');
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
            EncuestaCEService.crear(new EncuestaCEService.Solicitud(contacto.Id, ENTORNO, null, null), null);
            Assert.fail('Debió lanzar EncuestaException');
        } catch (EncuestaCEService.EncuestaException ex) {
            Assert.isTrue(ex.getMessage().contains('correo'));
        }
    }
}
