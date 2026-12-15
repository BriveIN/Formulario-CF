/**
 * @description Correo de los VIERNES a las 9:00 a cada líder con las encuestas del Centro de Especialidad de sus soluciones (no las de
 * Clientes Felices): las contestadas en los últimos 7 días,
 * las que siguen sin contestar y vigentes, y las enviadas esta semana que ya no se pueden contestar.
 *
 * Quién recibe qué sale de la etiqueta Encuesta_Lideres_Resumen: `correo|nombre|soluciones`, un líder por `;`. Cada solución es un texto
 * que debe venir en la "Solución Adquirida" de la encuesta (`entorno` toma toda la familia Entorno+; `evaluatest` también Nuevo,
 * Operativos e I.A.). No entran las cuentas de prueba (Patito). Si un líder no tiene encuestas, no se le manda correo.
 * Van en copia los de la etiqueta Encuesta_Avisos_Copia (no en las pruebas ni en un sandbox).
 * En un sandbox el correo va a la primera dirección de Encuesta_Correos_Sandbox (o a la de Encuesta_Redireccion_Sandbox).
 */
public without sharing class EncuestaResumenLideres implements Schedulable {
    public static final String NOMBRE_TRABAJO = 'Resumen semanal de encuestas para líderes';
    /** Viernes a las 9:00 (hora del usuario que lo programa). */
    public static final String CRON_VIERNES_9AM = '0 0 9 ? * FRI';
    @TestVisible private static final Integer DIAS = 7;
    /** Solo las encuestas del Centro de Especialidad: las de Clientes Felices (Mes 3, 6 y 9) no entran. */
    private static final String AREA = 'Centro de Especialidad';

    /** Solo pruebas: los correos que se armaron. */
    @TestVisible private static final List<Messaging.SingleEmailMessage> correosArmados = new List<Messaging.SingleEmailMessage>();
    /** Solo pruebas: simula que la org es (true) o no (false) un sandbox. */
    @TestVisible private static Boolean simularSandbox;
    /** Solo pruebas: sustituye el valor de la etiqueta. */
    @TestVisible private static String configuracionDePrueba;

    /** Solo pruebas: sustituye las copias (etiqueta Encuesta_Avisos_Copia). */
    @TestVisible private static String copiasDePrueba;

    public class Lider {
        public String correo;
        public String nombre;
        public List<String> soluciones = new List<String>();
    }

    /** Programa el envío de los viernes. Si ya existe, no lo duplica. Devuelve el Id del trabajo. */
    public static Id programar() {
        for (CronTrigger t : [SELECT Id FROM CronTrigger WHERE CronJobDetail.Name = :NOMBRE_TRABAJO AND State != 'DELETED' LIMIT 1]) {
            return t.Id;
        }
        return System.schedule(NOMBRE_TRABAJO, CRON_VIERNES_9AM, new EncuestaResumenLideres());
    }

    public void execute(SchedulableContext contexto) {
        enviar(null);
    }

    /** Manda ahora los resúmenes de todos los líderes a UNA dirección de Brivé, para revisarlos antes de que les lleguen a ellos. */
    public static Integer enviarPrueba(String correo) {
        if (correo == null || !correo.toLowerCase().endsWith('@brivesoluciones.com')) {
            throw new IllegalArgumentException('La prueba solo se manda a una dirección @brivesoluciones.com');
        }
        return enviar(correo);
    }

    @TestVisible
    private static List<Lider> lideres() {
        String texto = configuracionDePrueba != null ? configuracionDePrueba : Label.Encuesta_Lideres_Resumen;
        List<Lider> resultado = new List<Lider>();
        for (String bloque : texto.split(';')) {
            List<String> partes = bloque.split('\\|');
            if (partes.size() != 3 || String.isBlank(partes[0])) {
                continue;
            }
            Lider l = new Lider();
            l.correo = partes[0].trim().toLowerCase();
            l.nombre = partes[1].trim();
            for (String s : partes[2].split(',')) {
                if (String.isNotBlank(s)) {
                    l.soluciones.add(s.trim().toLowerCase());
                }
            }
            resultado.add(l);
        }
        return resultado;
    }

    private static List<String> copias() {
        String texto = copiasDePrueba != null ? copiasDePrueba : Label.Encuesta_Avisos_Copia;
        List<String> correos = new List<String>();
        for (String c : texto.split('[,;\\s]+')) {
            if (c.contains('@')) {
                correos.add(c.toLowerCase());
            }
        }
        return correos;
    }

    private static List<Encuesta__c> delResumen() {
        Datetime ahora = Datetime.now();
        Datetime desde = ahora.addDays(-DIAS);
        return [
            SELECT Solucion__c, Definicion__c, Referencia__c, Capacitacion__c, Implementacion__c, Programa__c, Cuenta__r.Name, Contacto_Nombre__c, Contacto_Correo__c, Correo_Destinatario__c,
                   Especialista__c, Estatus__c, Puntaje__c, Nivel_Satisfaccion__c, Fecha_Envio__c, Fecha_Respuesta__c, Fecha_Expiracion__c, Numero_Toque__c, Es_Adicional__c
            FROM Encuesta__c
            WHERE Area_Proceso__c = :AREA AND Solucion__c != NULL AND (Fecha_Envio__c >= :desde OR Fecha_Respuesta__c >= :desde
                OR (Estatus__c = :EncuestaService.ESTATUS_ENVIADA AND (Fecha_Expiracion__c = NULL OR Fecha_Expiracion__c >= :ahora)))
            WITH SYSTEM_MODE
            ORDER BY Fecha_Expiracion__c NULLS LAST, Cuenta__r.Name
            LIMIT 5000
        ];
    }

    /** La misma persona, para la misma encuesta del mismo registro: así se juntan sus toques. */
    private static String llaveDe(Encuesta__c e) {
        return origenDe(e) + '|' + e.Definicion__c + '|' + EncuestaToques.llavePersona(e);
    }

    /**
     * Cuándo salió cada toque. Cada toque es una encuesta nueva y la anterior queda "Reemplazada", así que se buscan las del mismo
     * registro y persona.
     */
    private static Map<String, Map<Integer, Datetime>> fechasDeToques(List<Encuesta__c> encuestas) {
        Set<Id> origenes = new Set<Id>();
        for (Encuesta__c e : encuestas) {
            if (origenDe(e) != null) {
                origenes.add(origenDe(e));
            }
        }
        Map<String, Map<Integer, Datetime>> resultado = new Map<String, Map<Integer, Datetime>>();
        for (Encuesta__c e : [
            SELECT Definicion__c, Capacitacion__c, Implementacion__c, Programa__c, Correo_Destinatario__c, Es_Adicional__c, Numero_Toque__c, Fecha_Envio__c
            FROM Encuesta__c
            WHERE Fecha_Envio__c != NULL AND (Capacitacion__c IN :origenes OR Implementacion__c IN :origenes OR Programa__c IN :origenes)
            WITH SYSTEM_MODE
            ORDER BY Fecha_Envio__c
        ]) {
            String llave = llaveDe(e);
            if (!resultado.containsKey(llave)) {
                resultado.put(llave, new Map<Integer, Datetime>());
            }
            resultado.get(llave).put(e.Numero_Toque__c == null ? 1 : e.Numero_Toque__c.intValue(), e.Fecha_Envio__c);
        }
        return resultado;
    }

    /** "Toque 1 · 05/12", uno por línea. Sin registro de origen, solo el envío de la propia encuesta. */
    private static List<String> toquesDe(Encuesta__c e, Map<String, Map<Integer, Datetime>> toques) {
        Map<Integer, Datetime> fechas = origenDe(e) == null ? null : toques.get(llaveDe(e));
        if (fechas == null) {
            fechas = new Map<Integer, Datetime>{ (e.Numero_Toque__c == null ? 1 : e.Numero_Toque__c.intValue()) => e.Fecha_Envio__c };
        }
        List<Integer> numeros = new List<Integer>(fechas.keySet());
        numeros.sort();
        List<String> lineas = new List<String>();
        for (Integer n : numeros) {
            lineas.add('Toque ' + n + ' · ' + fecha(fechas.get(n)));
        }
        return lineas;
    }

    private static Boolean esDe(Encuesta__c e, Lider l) {
        if (e.Cuenta__r?.Name != null && e.Cuenta__r.Name.containsIgnoreCase('patito')) {
            return false;
        }
        for (String s : l.soluciones) {
            if (e.Solucion__c.containsIgnoreCase(s)) {
                return true;
            }
        }
        return false;
    }

    private static Integer enviar(String soloA) {
        List<Encuesta__c> encuestas = delResumen();
        Boolean esSandbox = simularSandbox != null ? simularSandbox : [SELECT IsSandbox FROM Organization LIMIT 1].IsSandbox;
        List<String> permitidos = EncuestaCorreo.correosPermitidosEnSandbox();
        Map<String, String> redirecciones = EncuestaCorreo.redireccionesSandbox();
        Id remitente = Test.isRunningTest() ? null : EncuestaCorreo.remitenteId();
        Map<String, Map<Integer, Datetime>> toques = fechasDeToques(encuestas);

        for (Lider l : lideres()) {
            List<Encuesta__c> suyas = new List<Encuesta__c>();
            for (Encuesta__c e : encuestas) {
                if (esDe(e, l)) {
                    suyas.add(e);
                }
            }
            if (suyas.isEmpty()) {
                continue;
            }
            String destino = soloA != null ? soloA : l.correo;
            if (esSandbox && soloA == null) {
                destino = redirecciones.containsKey(l.correo) ? redirecciones.get(l.correo) : (permitidos.isEmpty() ? null : permitidos[0]);
            }
            if (destino != null) {
                Messaging.SingleEmailMessage mensaje = armar(l.nombre, destino, suyas, remitente, toques);
                if (soloA == null && !esSandbox && !copias().isEmpty()) {
                    mensaje.setCcAddresses(copias());
                }
                correosArmados.add(mensaje);
            }
        }
        if (!correosArmados.isEmpty() && !Test.isRunningTest()) {
            for (Messaging.SendEmailResult r : Messaging.sendEmail(correosArmados, false)) {
                if (!r.isSuccess()) {
                    System.debug(LoggingLevel.ERROR, 'No salió un resumen de líderes: ' + r.getErrors()[0].getMessage());
                }
            }
        }
        return correosArmados.size();
    }

    // ---- Armado del correo ----
    private static String fecha(Datetime d) {
        return d == null ? '—' : d.format('dd/MM');
    }

    private static String texto(String s) {
        return String.isBlank(s) ? '—' : s.escapeHtml4();
    }

    private static String enlace(Id registroId) {
        return URL.getOrgDomainUrl().toExternalForm() + '/lightning/r/' + registroId.getSObjectType().getDescribe().getName() + '/' + registroId + '/view';
    }

    /** El registro del que salió la encuesta: capacitación, implementación / proyecto o programa de acompañamiento. */
    private static Id origenDe(Encuesta__c e) {
        if (e.Capacitacion__c != null) {
            return e.Capacitacion__c;
        }
        return e.Implementacion__c != null ? e.Implementacion__c : e.Programa__c;
    }

    private static String vinculo(Id registroId, String etiqueta) {
        return '<a href="' + enlace(registroId).escapeHtml4() + '">' + etiqueta + '</a>';
    }

    private static String contactoDe(Encuesta__c e) {
        if (String.isNotBlank(e.Contacto_Nombre__c)) {
            return e.Contacto_Nombre__c;
        }
        return String.isNotBlank(e.Correo_Destinatario__c) ? e.Correo_Destinatario__c : e.Contacto_Correo__c;
    }

    /** Estilos en el encabezado (con clases) para que el correo no crezca demasiado con muchas encuestas. */
    private static final String CSS =
        'body{margin:0;padding:0;background:#f2f3f4;font-family:\'Circular Std\',\'Avenir Next\',\'Segoe UI\',Arial,sans-serif;color:#2b2f33}table{border-collapse:collapse}a{color:#2b2f33}' +
        '.card{width:100%;max-width:760px;background:#ffffff;border-radius:16px}.head{background:#4b555e;padding:28px 32px;border-radius:16px 16px 0 0}.head h1{margin:14px 0 4px;font-size:24px;color:#ffffff}.head p{margin:0;font-size:14px;color:#d5d9dd}' +
        '.kpi{background:#f6f7f8;border-radius:12px;padding:14px 8px;text-align:center}.kpi b{display:block;font-size:28px;line-height:1.1}.kpi span{font-size:12px;color:#5b6670}' +
        '.sec{padding:26px 32px 0}.sec h2{margin:0;font-size:16px;padding:0 0 8px;border-bottom:3px solid #b2c433}' +
        '.row td{padding:12px 8px 12px 0;border-bottom:1px solid #eceef0;vertical-align:top;font-size:13px;line-height:1.55}.n{font-weight:700;font-size:14px}.s{font-size:12px;color:#6b747d}.s a{color:#6b747d}' +
        '.p{display:inline-block;padding:1px 8px;border-radius:6px;font-size:12px;font-weight:700;white-space:nowrap;margin:0 0 4px}.env{background:#e5f0fb;color:#0b4f8a}.cad{background:#fdefd0;color:#8c4b02}.ven{background:#feded8;color:#ba0517}' +
        '.badge{display:inline-block;min-width:44px;padding:6px 8px;border-radius:10px;text-align:center;font-weight:700;font-size:13px;white-space:nowrap}.ok{background:#e3f3e7;color:#2e844a}.mid{background:#fdefd0;color:#8c4b02}.low{background:#feded8;color:#ba0517}.t1{background:#eef0f2;color:#4b555e}' +
        '@media only screen and (max-width:620px){.sec,.head{padding-left:16px!important;padding-right:16px!important}.row td{display:block;width:100%!important;text-align:left!important;border-bottom:0!important;padding:2px 0!important}.row{display:block;padding:10px 0;border-bottom:1px solid #eceef0}}';

    private static Messaging.SingleEmailMessage armar(String nombre, String destino, List<Encuesta__c> encuestas, Id remitenteId, Map<String, Map<Integer, Datetime>> toques) {
        Datetime ahora = Datetime.now();
        Datetime desde = ahora.addDays(-DIAS);
        List<Encuesta__c> contestadas = new List<Encuesta__c>();
        List<Encuesta__c> pendientes = new List<Encuesta__c>();
        List<Encuesta__c> cerradas = new List<Encuesta__c>();
        Decimal suma = 0;
        Integer conPuntaje = 0;
        for (Encuesta__c e : encuestas) {
            if (e.Fecha_Respuesta__c != null && e.Fecha_Respuesta__c >= desde) {
                contestadas.add(e);
                if (e.Puntaje__c != null) {
                    suma += e.Puntaje__c;
                    conPuntaje++;
                }
            } else if (e.Estatus__c == EncuestaService.ESTATUS_ENVIADA && (e.Fecha_Expiracion__c == null || e.Fecha_Expiracion__c >= ahora)) {
                pendientes.add(e);
            } else {
                cerradas.add(e);
            }
        }
        String promedio = conPuntaje > 0 ? String.valueOf((suma / conPuntaje).setScale(1, System.RoundingMode.HALF_UP)) : '—';
        String resumen = contestadas.size() + ' contestadas esta semana · ' + pendientes.size() + ' sin contestar' +
            (conPuntaje > 0 ? ' · promedio ' + promedio : '');
        String hola = String.isBlank(nombre) ? 'Hola' : 'Hola ' + nombre;
        String semana = 'Semana del ' + desde.format('dd/MM') + ' al ' + ahora.format('dd/MM/yyyy');

        List<String> h = new List<String>();
        h.add('<!DOCTYPE html><html lang="es"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1">');
        h.add('<meta name="color-scheme" content="light only"><title>Resumen semanal de encuestas</title><style>' + CSS + '</style></head><body>');
        h.add('<table width="100%" role="presentation"><tr><td align="center" style="padding:24px 8px"><table class="card" width="760" role="presentation">');
        h.add('<tr><td class="head" bgcolor="#4b555e"><img src="' + EncuestaCorreo.LOGO_URL + '" alt="Brivé" width="101" height="40" style="display:block;margin:0 0 16px">');
        h.add('<b style="color:#b2c433">&#9679;</b> <b style="color:#ffffff">Encuestas de satisfacción</b>');
        h.add('<h1>' + hola.escapeHtml4() + ', este es tu resumen.</h1><p>' + semana + '</p></td></tr>');
        h.add('<tr><td style="padding:18px 27px 0"><table width="100%" role="presentation"><tr>' + indicador(String.valueOf(contestadas.size()), 'contestadas esta semana', '#2e844a') +
            indicador(String.valueOf(pendientes.size()), 'sin contestar', '#8c4b02') + indicador(promedio, 'calificación promedio', '#2b2f33') + '</tr></table></td></tr>');

        List<String> plano = new List<String>{ hola + ',', '', semana, 'Resumen: ' + resumen, '' };
        seccion(h, plano, 'Contestadas esta semana', contestadas, 'contestadas', toques);
        seccion(h, plano, 'Sin contestar y vigentes', pendientes, 'vigentes', toques);
        seccion(h, plano, 'Ya no se pueden contestar', cerradas, 'cerradas', toques);

        String dashboard = URL.getOrgDomainUrl().toExternalForm() + '/lightning/n/Dashboard_Encuestas';
        h.add('<tr><td align="center" style="padding:28px 32px 32px"><a href="' + dashboard.escapeHtml4() + '" style="display:inline-block;background:#b2c433;border-radius:10px;padding:14px 28px;font-weight:700;text-decoration:none">Ver el dashboard de encuestas &rarr;</a></td></tr>');
        h.add('</table></td></tr></table></body></html>');
        plano.add('Dashboard de encuestas: ' + dashboard);

        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ destino });
        if (remitenteId != null) {
            m.setOrgWideEmailAddressId(remitenteId);
        }
        m.setSubject('Encuestas de la semana: ' + resumen);
        m.setPlainTextBody(String.join(plano, '\n'));
        m.setHtmlBody(String.join(h, '\n'));
        m.setSaveAsActivity(false);
        return m;
    }

    private static String indicador(String valor, String etiqueta, String color) {
        return '<td width="33%" style="padding:0 5px"><div class="kpi"><b style="color:' + color + '">' + valor + '</b><span>' + etiqueta + '</span></div></td>';
    }

    /** El envío inicial es el toque 1 (también cuando el campo viene vacío). */
    private static String toqueDe(Encuesta__c e) {
        Integer toque = e.Numero_Toque__c == null ? 1 : e.Numero_Toque__c.intValue();
        return toque + '/' + EncuestaToques.MAX_TOQUES;
    }

    private static void seccion(List<String> h, List<String> plano, String titulo, List<Encuesta__c> filas, String clase, Map<String, Map<Integer, Datetime>> toques) {
        if (filas.isEmpty()) {
            return;
        }
        String encabezado = titulo + ' (' + filas.size() + ')';
        plano.add(encabezado);
        h.add('<tr><td class="sec"><h2>' + encabezado.escapeHtml4() + '</h2><table width="100%">');
        for (Encuesta__c e : filas) {
            Id origen = origenDe(e);
            String registro = origen == null ? '' : '<div>' + vinculo(origen, String.isBlank(e.Referencia__c) ? 'Ver registro' : e.Referencia__c.escapeHtml4()) + '</div>';
            String derecha = '';
            if (clase == 'contestadas') {
                String nivel = e.Nivel_Satisfaccion__c == 'Baja' ? 'low' : (e.Nivel_Satisfaccion__c == 'Media' ? 'mid' : 'ok');
                derecha = '<span class="badge ' + nivel + '">&#9733; ' + (e.Puntaje__c == null ? '—' : String.valueOf(e.Puntaje__c)) + '</span><div class="s">' + fecha(e.Fecha_Respuesta__c) + '</div>';
            } else if (clase == 'vigentes') {
                derecha = '<span class="badge t1">Toque ' + toqueDe(e) + '</span>';
            }
            String envio = e.Fecha_Envio__c == null ? '<span class="p t1">Sin fecha de envío</span>' : '<span class="p env">Enviada ' + fecha(e.Fecha_Envio__c) + '</span>';
            if (clase == 'vigentes') {
                envio = '';
                for (String linea : toquesDe(e, toques)) {
                    envio += (envio == '' ? '' : '<br>') + '<span class="p env">' + linea + '</span>';
                }
            }
            String caduca = '<span class="p ' + (clase == 'cerradas' ? 'ven">Caducó ' : 'cad">Caduca ') + fecha(e.Fecha_Expiracion__c) + '</span>';
            h.add('<tr class="row"><td width="40%"><div class="n">' + texto(e.Cuenta__r?.Name) + '</div>' + registro + '<div class="s">' + texto(contactoDe(e)) + '</div></td>' +
                '<td width="28%"><div>' + vinculo(e.Id, texto(e.Definicion__c)) + '</div><div class="s">' + texto(e.Solucion__c) + '</div><div class="s">' + texto(e.Especialista__c) + '</div></td>' +
                '<td width="19%">' + envio + '<br>' + caduca + '</td><td width="13%" align="right">' + derecha + '</td></tr>');
            plano.add('- ' + (e.Cuenta__r?.Name == null ? 'Sin cuenta' : e.Cuenta__r.Name) + ' · ' + e.Solucion__c + ' · ' + e.Definicion__c +
                ' · enviada ' + fecha(e.Fecha_Envio__c) + ' · caduca ' + fecha(e.Fecha_Expiracion__c) +
                (clase == 'vigentes' ? ' · ' + String.join(toquesDe(e, toques), ', ') : '') +
                (clase == 'contestadas' && e.Puntaje__c != null ? ' · ' + e.Puntaje__c : ''));
            plano.add('  Encuesta: ' + enlace(e.Id) + (origen == null ? '' : ' · Registro: ' + enlace(origen)));
        }
        h.add('</table></td></tr>');
        plano.add('');
    }
}
