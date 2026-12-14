/**
 * @description Pruebas de EncuestaCEEnviarRegistroController (recuadro de la página de Capacitación, solo sandbox).
 * La lógica de "qué encuesta corresponde" se prueba con capacitaciones en memoria: la real exige una oportunidad y
 * dispara flows al insertarse. El envío de punta a punta usa una capacitación guardada.
 */
@IsTest
private class EncuestaCEEnviarRegistroControllerTest {
    private static Capacitaci_n__c capacitacion(String solucion) {
        return new Capacitaci_n__c(
            Name = 'Capacitación Acme',
            Soluci_n_Adquirida__c = solucion,
            Responsable_de_la_Capacitaci_n__c = 'Lizbeth Hernández',
            Tipo_de_sesion__c = 'Online',
            Contacto__r = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = 'ana@acme.test')
        );
    }

    /** Capacitación real: la oportunidad es obligatoria. */
    private static Capacitaci_n__c capacitacionGuardada(String solucion) {
        return capacitacionGuardada(solucion, '');
    }

    /** El sufijo distingue cuenta y contacto cuando una prueba guarda varias (las reglas de duplicados del org lo exigen). */
    private static Capacitaci_n__c capacitacionGuardada(String solucion, String sufijo) {
        Account cuenta = new Account(Name = 'Acme SA ' + sufijo);
        insert cuenta;
        Contact contacto = new Contact(
            FirstName = 'Ana' + sufijo, LastName = 'Pérez' + sufijo, Email = 'ana' + sufijo + '@acme.test', AccountId = cuenta.Id
        );
        insert contacto;
        Opportunity oportunidad = new Opportunity(
            Name = 'Oportunidad Acme', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30)
        );
        insert oportunidad;
        Capacitaci_n__c cap = new Capacitaci_n__c(
            Name = 'Capacitación Acme', Oportunidad__c = oportunidad.Id, Contacto__c = contacto.Id, Cuenta_Comercial__c = cuenta.Id,
            Soluci_n_Adquirida__c = solucion, Responsable_de_la_Capacitaci_n__c = 'Lizbeth Hernández', Tipo_de_sesion__c = 'Online'
        );
        insert cap;
        return cap;
    }

    // ---- Qué encuesta corresponde -----------------------------------------------------

    @IsTest
    static void cualquierSolucionEntornoLlevaLaEncuestaDeEntornoConDatosDeLaCapacitacion() {
        for (String solucion : new List<String>{ 'Entorno+', 'Entorno+ Clima', 'Entorno+ NOM035', 'Entorno+ NOM037', 'Exprésate24h' }) {
            EncuestaCEEnviarRegistroController.Contexto c = EncuestaCEEnviarRegistroController.contextoDe(capacitacion(solucion));

            Assert.areEqual('Express Capacitación', c.tipoEncuesta, solucion);
            Assert.isTrue(c.detalle.contains('Especialista: Lizbeth Hernández'), c.detalle);
            Assert.isTrue(c.detalle.contains('Tipo de sesión: Online'), c.detalle);
            Assert.areEqual('ana@acme.test', c.correo);
            Assert.isNull(c.mensaje);
        }
    }

    @IsTest
    static void cualquierSolucionEvaluatestLlevaLaEncuestaDeEvaluatest() {
        for (String solucion : new List<String>{ 'Evaluatest Clásico', 'Evaluatest I.A.', 'Evaluatest Operativos' }) {
            EncuestaCEEnviarRegistroController.Contexto c = EncuestaCEEnviarRegistroController.contextoDe(capacitacion(solucion));

            Assert.areEqual('Express Capacitación', c.tipoEncuesta, solucion);
            Assert.isNull(c.mensaje);
            Assert.isTrue(c.detalle.contains('Especialista: Lizbeth Hernández'), c.detalle);
        }
    }

    @IsTest
    static void todaSolucionLlevaLaEncuestaExpressYMuestraSuSolucion() {
        for (String solucion : new List<String>{ 'Etegrity', 'Suite Brivé', 'Bundle Evaluatest y Entorno+', 'Evou', 'Entorno+' }) {
            EncuestaCEEnviarRegistroController.Contexto c = EncuestaCEEnviarRegistroController.contextoDe(capacitacion(solucion));
            Assert.areEqual('Express Capacitación', c.tipoEncuesta, solucion);
            Assert.isNull(c.mensaje, solucion);
        }
        EncuestaCEEnviarRegistroController.Contexto sinSolucion = EncuestaCEEnviarRegistroController.contextoDe(capacitacion(null));
        Assert.areEqual('Express Capacitación', sinSolucion.tipoEncuesta);
    }

    @IsTest
    static void unaCapacitacionSinContactoNoRompeElContexto() {
        EncuestaCEEnviarRegistroController.Contexto c = EncuestaCEEnviarRegistroController.contextoDe(
            new Capacitaci_n__c(Name = 'Sin contacto', Soluci_n_Adquirida__c = 'Entorno+')
        );

        Assert.isNull(c.contacto);
        Assert.isNull(c.correo);
    }

    private static Delivery_y_Desarrollo__c implementacion(String solucion, String tipo) {
        return new Delivery_y_Desarrollo__c(
            Name = 'Implementación Acme',
            Soluci_n_adquirida__c = solucion,
            Tipo_de_Ejecucion__c = tipo,
            Responsable_de_la_Implementaci_n__c = 'Paola Zetina',
            Contacto__r = new Contact(FirstName = 'Ana', LastName = 'Pérez', Email = 'ana@acme.test')
        );
    }

    @IsTest
    static void cualquierImplementacionOProyectoLlevaLaEncuestaDeProyecto() {
        for (String solucion : new List<String>{ 'Evaluatest', 'Entorno+', 'Evou', 'Etegrity', 'Suite Brivé', null }) {
            for (String tipo : new List<String>{ 'Implementación', 'Proyecto' }) {
                EncuestaCEEnviarRegistroController.Contexto c = EncuestaCEEnviarRegistroController.contextoDeImplementacion(
                    implementacion(solucion, tipo)
                );

                Assert.areEqual('Proyecto' == tipo ? 'Express Proyecto' : 'Express Implementación', c.tipoEncuesta, solucion + ' / ' + tipo);
                Assert.isNull(c.mensaje);
                Assert.areEqual('ana@acme.test', c.correo);
                Assert.isTrue(c.detalle.contains('Proyecto: Implementación Acme'), c.detalle);
                Assert.isTrue(c.detalle.contains('Tipo: ' + tipo), c.detalle);
                Assert.isTrue(c.detalle.contains('Responsable: Paola Zetina'), c.detalle);
            }
        }
    }

    @IsTest
    static void unaImplementacionSinDatosOpcionalesNoRompeElDetalle() {
        EncuestaCEEnviarRegistroController.Contexto c = EncuestaCEEnviarRegistroController.contextoDeImplementacion(
            new Delivery_y_Desarrollo__c(Name = 'Solo nombre')
        );

        Assert.areEqual('Express Implementación', c.tipoEncuesta);
        Assert.areEqual('Proyecto: Solo nombre', c.detalle);
        Assert.isNull(c.contacto);
    }

    /** Implementación real: la oportunidad es obligatoria. */
    private static Delivery_y_Desarrollo__c implementacionGuardada(String solucion, String tipo) {
        Account cuenta = new Account(Name = 'Beta SA');
        insert cuenta;
        Contact contacto = new Contact(FirstName = 'Beto', LastName = 'Ruiz', Email = 'beto@beta.test', AccountId = cuenta.Id);
        insert contacto;
        Opportunity oportunidad = new Opportunity(
            Name = 'Oportunidad Beta', AccountId = cuenta.Id, StageName = 'Prospecting', CloseDate = Date.today().addDays(30)
        );
        insert oportunidad;
        Delivery_y_Desarrollo__c d = new Delivery_y_Desarrollo__c(
            Name = 'Implementación Beta', Oportunidad__c = oportunidad.Id, Contacto__c = contacto.Id, Cuenta_Comercial__c = cuenta.Id,
            Soluci_n_adquirida__c = solucion, Tipo_de_Ejecucion__c = tipo, Responsable_de_la_Implementaci_n__c = 'Paola Zetina'
        );
        insert d;
        return d;
    }

    @IsTest
    static void enviarUnaImplementacionCreaLaEncuestaDeProyectoConSuNombreYSuHistorial() {
        Delivery_y_Desarrollo__c d = implementacionGuardada('Evaluatest', 'Proyecto');

        EncuestaCEEnviarRegistroController.Contexto antes = EncuestaCEEnviarRegistroController.obtenerContexto(d.Id);
        Assert.areEqual('Express Proyecto', antes.tipoEncuesta);
        Assert.areEqual('beto@beta.test', antes.correo);
        Assert.isTrue(antes.enviadas.isEmpty());

        EncuestaCEEnviarRegistroController.Resultado r = EncuestaCEEnviarRegistroController.enviar(d.Id, 'beto@brivesoluciones.com');

        Assert.areEqual('Express Proyecto', r.tipoEncuesta);
        Assert.isTrue(Pattern.matches('https://.+/encuestasce/\\?t=[0-9a-f]{64}', r.enlace));
        Encuesta_CE__c e = [
            SELECT Tipo__c, Estatus__c, Implementacion__c, Capacitacion__c, Referencia__c, Correo__c, Responsable__c, Empresa__c
            FROM Encuesta_CE__c
        ];
        Assert.areEqual(d.Id, e.Implementacion__c);
        Assert.isNull(e.Capacitacion__c);
        Assert.areEqual('Enviada', e.Estatus__c);
        Assert.isNotNull(e.Referencia__c, 'El proyecto se precarga con el nombre de la implementación');
        Assert.areEqual('beto@beta.test', e.Correo__c);
        Assert.areEqual('Paola Zetina', e.Responsable__c, 'El responsable queda como especialista de registro interno');
        Assert.areEqual('Beta SA', e.Empresa__c);
        Assert.areEqual(1, EncuestaCEEnviarRegistroController.obtenerContexto(d.Id).enviadas.size());

        try {
            EncuestaCEEnviarRegistroController.enviar(d.Id, 'beto@brivesoluciones.com');
            Assert.fail('Debió bloquear el reenvío');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('Ya se le envió'), ex.getMessage());
        }
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c], 'Mientras la encuesta esté vigente no se manda otra');
    }

    @IsTest
    static void elHistorialDeCadaRegistroNoSeMezcla() {
        Capacitaci_n__c cap = capacitacionGuardada('Entorno+', 'cap');
        Delivery_y_Desarrollo__c d = implementacionGuardada('Evaluatest', 'Implementación');
        EncuestaCEEnviarRegistroController.enviar(cap.Id, 'ana@brivesoluciones.com');
        EncuestaCEEnviarRegistroController.enviar(d.Id, 'beto@brivesoluciones.com');

        Assert.areEqual(1, EncuestaCEEnviarRegistroController.obtenerContexto(cap.Id).enviadas.size());
        Assert.areEqual('Express Capacitación', EncuestaCEEnviarRegistroController.obtenerContexto(cap.Id).enviadas[0].tipo);
        Assert.areEqual(1, EncuestaCEEnviarRegistroController.obtenerContexto(d.Id).enviadas.size());
        Assert.isTrue(EncuestaCEEnviarRegistroController.obtenerContexto(d.Id).enviadas[0].tipo.startsWith('Express'));
    }

    // ---- Envío --------------------------------------------------------------------------

    @IsTest
    static void enviarSeNiegaAEnviarAProduccionYACorreosAjenos() {
        // Las dos validaciones corren antes de leer la capacitación, así que no hace falta un registro real.
        EncuestaCEEnviarController.simularProduccion = true;
        try {
            EncuestaCEEnviarRegistroController.enviar(null, 'ana@brivesoluciones.com');
            Assert.fail('Debió negarse');
        } catch (AuraHandledException e) {
            Assert.areEqual('Esta herramienta solo funciona en un sandbox.', e.getMessage());
        }
        EncuestaCEEnviarController.simularProduccion = false;
        try {
            EncuestaCEEnviarRegistroController.enviar(null, 'alguien@gmail.com');
            Assert.fail('Debió negarse');
        } catch (AuraHandledException e) {
            Assert.isTrue(e.getMessage().startsWith('Solo se puede enviar a correos de:'));
        }
        Assert.areEqual(0, [SELECT COUNT() FROM Encuesta_CE__c]);
    }

    @IsTest
    static void enviarEntornoCreaLaEncuestaConEspecialistaYTipoDeSesionPeroSinTema() {
        Capacitaci_n__c cap = capacitacionGuardada('Entorno+ NOM035');

        EncuestaCEEnviarRegistroController.Contexto antes = EncuestaCEEnviarRegistroController.obtenerContexto(cap.Id);
        Assert.areEqual('Express Capacitación', antes.tipoEncuesta);
        Assert.areEqual('Ana Pérez', antes.contacto);
        Assert.areEqual('ana@acme.test', antes.correo);
        Assert.isTrue(antes.enviadas.isEmpty());

        EncuestaCEEnviarRegistroController.Resultado r = EncuestaCEEnviarRegistroController.enviar(cap.Id, ' Ana.Perez@BriveSoluciones.com ');

        Assert.areEqual('ana.perez@brivesoluciones.com', r.correo);
        Assert.isTrue(Pattern.matches('https://.+/encuestasce/\\?t=[0-9a-f]{64}', r.enlace));
        Encuesta_CE__c e = [
            SELECT Tipo__c, Estatus__c, Capacitacion__c, Responsable__c, Tipo_Servicio__c, Correo__c
            FROM Encuesta_CE__c
        ];
        Assert.areEqual(cap.Id, e.Capacitacion__c);
        Assert.areEqual('Enviada', e.Estatus__c);
        Assert.areEqual('Lizbeth Hernández', e.Responsable__c);
        Assert.areEqual('Online', e.Tipo_Servicio__c);
        Assert.areEqual('ana@acme.test', e.Correo__c, 'La encuesta guarda el correo del contacto, aunque se mande a otro buzón');
        Assert.areEqual(1, EncuestaCEEnviarRegistroController.obtenerContexto(cap.Id).enviadas.size());

        try {
            EncuestaCEEnviarRegistroController.enviar(cap.Id, 'ana.perez@brivesoluciones.com');
            Assert.fail('Debió bloquear el reenvío');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('Ya se le envió'), ex.getMessage());
        }
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c], 'Mientras la encuesta esté vigente no se manda otra');
    }

    @IsTest
    static void enviarEvaluatestCreaLaEncuestaSinPedirNadaMas() {
        for (String solucion : new List<String>{ 'Evaluatest I.A.', 'Evaluatest Operativos' }) {
            Capacitaci_n__c cap = capacitacionGuardada(solucion, solucion.deleteWhitespace().remove('.'));

            EncuestaCEEnviarRegistroController.Resultado r = EncuestaCEEnviarRegistroController.enviar(cap.Id, 'ana@brivesoluciones.com');

            Assert.areEqual('Express Capacitación', r.tipoEncuesta, solucion);
            Encuesta_CE__c e = [
                SELECT Tipo__c, Responsable__c, Estatus__c FROM Encuesta_CE__c WHERE Capacitacion__c = :cap.Id
            ];
            Assert.areEqual('Enviada', e.Estatus__c);
        }
    }

    @IsTest
    static void etegrityTambienRecibeLaEncuestaExpress() {
        Capacitaci_n__c cap = capacitacionGuardada('Etegrity');
        EncuestaCEEnviarRegistroController.Resultado r = EncuestaCEEnviarRegistroController.enviar(cap.Id, 'ana@brivesoluciones.com');
        Assert.areEqual('Express Capacitación', r.tipoEncuesta);
        Assert.areEqual('Etegrity', [SELECT Solucion_Servicio__c FROM Encuesta_CE__c WHERE Capacitacion__c = :cap.Id].Solucion_Servicio__c);
    }

    // ---- Estatus visible y filtrable en el registro ---------------------------------------

    private static Encuesta_CE__c ultimaDe(Id registroId) {
        String campo = registroId.getSObjectType() == Capacitaci_n__c.SObjectType ? 'Capacitacion__c' : 'Implementacion__c';
        return (Encuesta_CE__c) Database.query('SELECT Id, Estatus__c FROM Encuesta_CE__c WHERE ' + campo + ' = :registroId LIMIT 1');
    }

    @IsTest
    static void laCapacitacionMuestraYPermiteFiltrarElEstatusDeSuEncuesta() {
        Capacitaci_n__c cap = capacitacionGuardada('Entorno+');
        Capacitaci_n__c sinEnviar = [SELECT Ultima_Encuesta__c, Estatus_Encuesta__c FROM Capacitaci_n__c WHERE Id = :cap.Id];
        Assert.isNull(sinEnviar.Ultima_Encuesta__c);
        Assert.areEqual('Sin encuesta', sinEnviar.Estatus_Encuesta__c);

        EncuestaCEEnviarRegistroController.enviar(cap.Id, 'ana@brivesoluciones.com');

        Encuesta_CE__c e = ultimaDe(cap.Id);
        Capacitaci_n__c enviada = [
            SELECT Ultima_Encuesta__c, Estatus_Encuesta__c, Tipo_Encuesta_CE__c, Fecha_Envio_Encuesta__c, Fecha_Respuesta_Encuesta__c
            FROM Capacitaci_n__c WHERE Id = :cap.Id
        ];
        Assert.areEqual(e.Id, enviada.Ultima_Encuesta__c);
        Assert.areEqual('Enviada', enviada.Estatus_Encuesta__c);
        Assert.areEqual('Express Capacitación', enviada.Tipo_Encuesta_CE__c);
        Assert.isNotNull(enviada.Fecha_Envio_Encuesta__c);
        Assert.isNull(enviada.Fecha_Respuesta_Encuesta__c);

        // Los cambios de estatus de la encuesta se reflejan solos en el registro (son fórmulas) y se pueden filtrar
        Map<String, String> etiquetas = new Map<String, String>{
            'Sin respuesta' => 'Sin respuesta - hacer seguimiento', 'Contestada' => 'Completada', 'Expirada' => 'Caducada'
        };
        for (String estatus : etiquetas.keySet()) {
            e.Estatus__c = estatus;
            update e;
            String etiqueta = etiquetas.get(estatus);
            Assert.areEqual(etiqueta, [SELECT Estatus_Encuesta__c FROM Capacitaci_n__c WHERE Id = :cap.Id].Estatus_Encuesta__c, estatus);
            Assert.areEqual(1, [SELECT COUNT() FROM Capacitaci_n__c WHERE Estatus_Encuesta__c = :etiqueta], 'Se puede filtrar por ' + etiqueta);
        }
    }

    @IsTest
    static void laImplementacionMuestraYPermiteFiltrarElEstatusDeSuEncuesta() {
        Delivery_y_Desarrollo__c d = implementacionGuardada('Evaluatest', 'Proyecto');
        Assert.areEqual('Sin encuesta', [SELECT Estatus_Encuesta__c FROM Delivery_y_Desarrollo__c WHERE Id = :d.Id].Estatus_Encuesta__c);

        EncuestaCEEnviarRegistroController.enviar(d.Id, 'beto@brivesoluciones.com');

        Encuesta_CE__c e = ultimaDe(d.Id);
        Delivery_y_Desarrollo__c enviada = [
            SELECT Ultima_Encuesta__c, Estatus_Encuesta__c, Tipo_Encuesta_CE__c FROM Delivery_y_Desarrollo__c WHERE Id = :d.Id
        ];
        Assert.areEqual(e.Id, enviada.Ultima_Encuesta__c);
        Assert.areEqual('Enviada', enviada.Estatus_Encuesta__c);
        Assert.areEqual('Express Proyecto', enviada.Tipo_Encuesta_CE__c);

        e.Estatus__c = 'Sin respuesta';
        update e;
        Assert.areEqual(1, [SELECT COUNT() FROM Delivery_y_Desarrollo__c WHERE Estatus_Encuesta__c = 'Sin respuesta - hacer seguimiento']);
        Assert.areEqual(0, [SELECT COUNT() FROM Delivery_y_Desarrollo__c WHERE Estatus_Encuesta__c = 'Completada']);
    }

    @IsTest
    static void volverAMandarNoCambiaLaUltimaEncuestaDelRegistro() {
        Capacitaci_n__c cap = capacitacionGuardada('Evaluatest I.A.');
        EncuestaCEEnviarRegistroController.enviar(cap.Id, 'ana@brivesoluciones.com');
        Id primera = [SELECT Ultima_Encuesta__c FROM Capacitaci_n__c WHERE Id = :cap.Id].Ultima_Encuesta__c;

        try {
            EncuestaCEEnviarRegistroController.enviar(cap.Id, 'ana@brivesoluciones.com');
            Assert.fail('Debió bloquear el reenvío');
        } catch (AuraHandledException ex) {
            Assert.isTrue(ex.getMessage().contains('Ya se le envió'), ex.getMessage());
        }

        Assert.areEqual(primera, [SELECT Ultima_Encuesta__c FROM Capacitaci_n__c WHERE Id = :cap.Id].Ultima_Encuesta__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Encuesta_CE__c]);
    }

    @IsTest
    static void sincronizarLlenaLosRegistrosQueYaTenianEncuestas() {
        Capacitaci_n__c cap = capacitacionGuardada('Entorno+');
        Delivery_y_Desarrollo__c d = implementacionGuardada('Evaluatest', 'Implementación');
        Encuesta_CE__c vieja = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = 'Express Capacitación', Estatus__c = 'Reemplazada', Capacitacion__c = cap.Id,
            Correo__c = 'ana@acme.test', Empresa__c = 'Acme SA', Nombre_Completo__c = 'Ana'
        );
        Encuesta_CE__c vigente = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = 'Express Capacitación', Estatus__c = 'Enviada', Capacitacion__c = cap.Id,
            Correo__c = 'ana@acme.test', Empresa__c = 'Acme SA', Nombre_Completo__c = 'Ana'
        );
        Encuesta_CE__c deProyecto = new Encuesta_CE__c(
            Token__c = EncuestaCEService.generarToken(), Tipo__c = 'Express Proyecto', Estatus__c = 'Contestada', Implementacion__c = d.Id,
            Correo__c = 'beto@beta.test', Empresa__c = 'Beta SA', Nombre_Completo__c = 'Beto'
        );
        insert new List<Encuesta_CE__c>{ vieja, vigente, deProyecto };
        Assert.isNull([SELECT Ultima_Encuesta__c FROM Capacitaci_n__c WHERE Id = :cap.Id].Ultima_Encuesta__c);

        Assert.areEqual(2, EncuestaCEService.sincronizarUltimasEncuestas());

        Assert.areEqual(vigente.Id, [SELECT Ultima_Encuesta__c FROM Capacitaci_n__c WHERE Id = :cap.Id].Ultima_Encuesta__c, 'Ignora la reemplazada');
        Assert.areEqual('Completada', [SELECT Estatus_Encuesta__c FROM Delivery_y_Desarrollo__c WHERE Id = :d.Id].Estatus_Encuesta__c);
    }
}