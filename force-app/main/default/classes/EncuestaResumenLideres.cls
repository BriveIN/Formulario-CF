/**
 * @description Correo de los VIERNES a las 9:00 a cada líder con las encuestas de sus soluciones: las contestadas en los últimos 7 días,
 * las que siguen sin contestar y vigentes, y las enviadas esta semana que ya no se pueden contestar.
 *
 * Quién recibe qué sale de la etiqueta Encuesta_Lideres_Resumen: `correo|nombre|soluciones`, un líder por `;`. Cada solución es un texto
 * que debe venir en la "Solución Adquirida" de la encuesta (`entorno` toma toda la familia Entorno+; `evaluatest` también Nuevo,
 * Operativos e I.A.). No entran las cuentas de prueba (Patito). Si un líder no tiene encuestas, no se le manda correo.
 * En un sandbox el correo va a la primera dirección de Encuesta_Correos_Sandbox (o a la de Encuesta_Redireccion_Sandbox).
 */
public without sharing class EncuestaResumenLideres implements Schedulable {
    public static final String NOMBRE_TRABAJO = 'Resumen semanal de encuestas para líderes';
    /** Viernes a las 9:00 (hora del usuario que lo programa). */
    public static final String CRON_VIERNES_9AM = '0 0 9 ? * FRI';
    @TestVisible private static final Integer DIAS = 7;

    /** Solo pruebas: los correos que se armaron. */
    @TestVisible private static final List<Messaging.SingleEmailMessage> correosArmados = new List<Messaging.SingleEmailMessage>();
    /** Solo pruebas: simula que la org es (true) o no (false) un sandbox. */
    @TestVisible private static Boolean simularSandbox;
    /** Solo pruebas: sustituye el valor de la etiqueta. */
    @TestVisible private static String configuracionDePrueba;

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

    private static List<Encuesta__c> delResumen() {
        Datetime ahora = Datetime.now();
        Datetime desde = ahora.addDays(-DIAS);
        return [
            SELECT Solucion__c, Definicion__c, Referencia__c, Capacitacion__c, Implementacion__c, Programa__c, Cuenta__r.Name, Contacto_Nombre__c, Contacto_Correo__c, Correo_Destinatario__c,
                   Especialista__c, Estatus__c, Puntaje__c, Nivel_Satisfaccion__c, Fecha_Envio__c, Fecha_Respuesta__c, Fecha_Expiracion__c, Numero_Toque__c
            FROM Encuesta__c
            WHERE Solucion__c != NULL AND (Fecha_Envio__c >= :desde OR Fecha_Respuesta__c >= :desde
                OR (Estatus__c = :EncuestaService.ESTATUS_ENVIADA AND (Fecha_Expiracion__c = NULL OR Fecha_Expiracion__c >= :ahora)))
            WITH SYSTEM_MODE
            ORDER BY Solucion__c, Cuenta__r.Name, Fecha_Envio__c
            LIMIT 5000
        ];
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
                correosArmados.add(armar(l.nombre, destino, suyas, remitente));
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
        return '<a href="' + enlace(registroId).escapeHtml4() + '" style="color:#2b2f33;text-decoration:underline;">' + etiqueta + '</a>';
    }

    private static String contactoDe(Encuesta__c e) {
        if (String.isNotBlank(e.Contacto_Nombre__c)) {
            return e.Contacto_Nombre__c;
        }
        return String.isNotBlank(e.Correo_Destinatario__c) ? e.Correo_Destinatario__c : e.Contacto_Correo__c;
    }

    private static Messaging.SingleEmailMessage armar(String nombre, String destino, List<Encuesta__c> encuestas, Id remitenteId) {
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
        String resumen = contestadas.size() + ' contestadas esta semana · ' + pendientes.size() + ' sin contestar' +
            (conPuntaje > 0 ? ' · promedio ' + (suma / conPuntaje).setScale(1, System.RoundingMode.HALF_UP) : '');
        String fuente = EncuestaCorreo.FUENTE;
        String hola = String.isBlank(nombre) ? 'Hola' : 'Hola ' + nombre;

        List<String> h = new List<String>();
        h.add('<!DOCTYPE html><html lang="es"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1">');
        h.add('<meta name="color-scheme" content="light only"><title>Resumen semanal de encuestas</title></head>');
        h.add('<body bgcolor="#f7f7f7" style="margin:0;padding:0;background-color:#f7f7f7;' + fuente + 'color:#2b2f33;">');
        h.add('<table role="presentation" width="100%" cellspacing="0" cellpadding="0" bgcolor="#f7f7f7"><tr><td align="center" style="padding:24px 8px;">');
        h.add('<table role="presentation" width="1000" cellspacing="0" cellpadding="0" style="width:100%;max-width:1000px;background-color:#ffffff;border:1px solid #e3e5e7;border-radius:20px;">');
        h.add('<tr><td bgcolor="#5b6670" style="background-color:#5b6670;padding:28px 32px;border-radius:20px 20px 0 0;">');
        h.add('<img src="' + EncuestaCorreo.LOGO_URL + '" alt="Brivé" width="101" height="40" style="display:block;width:101px;height:40px;margin:0 0 18px;">');
        h.add('<h1 style="margin:0;font-size:24px;line-height:1.2;font-weight:700;color:#ffffff;">Encuestas de tus soluciones.</h1></td></tr>');
        h.add('<tr><td style="padding:24px 32px 8px;font-size:16px;line-height:1.6;">');
        h.add('<p style="margin:0 0 8px;font-size:18px;font-weight:700;">' + hola.escapeHtml4() + ',</p>');
        h.add('<p style="margin:0;">Resumen al ' + ahora.format('dd/MM/yyyy') + ': <b>' + resumen.escapeHtml4() + '</b></p></td></tr>');

        List<String> plano = new List<String>{ hola + ',', '', 'Resumen: ' + resumen, '' };
        seccion(h, plano, 'Contestadas esta semana', contestadas, 'contestadas');
        seccion(h, plano, 'Sin contestar y vigentes', pendientes, 'vigentes');
        seccion(h, plano, 'Enviadas esta semana que ya no se pueden contestar', cerradas, 'cerradas');

        String dashboard = URL.getOrgDomainUrl().toExternalForm() + '/lightning/n/Dashboard_Encuestas';
        h.add('<tr><td style="padding:20px 32px 28px;"><a href="' + dashboard.escapeHtml4() + '" style="display:inline-block;padding:14px 28px;background-color:#b2c433;border-radius:10px;font-size:16px;font-weight:700;color:#2b2f33;text-decoration:none;">Ver el dashboard de encuestas &rarr;</a></td></tr>');
        h.add('</table><p style="margin:16px 0 0;font-size:12px;color:#5b6670;">Brivé · Se envía cada viernes</p></td></tr></table></body></html>');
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

    /** Fecha con fondo de color para que salte a la vista. */
    private static String resaltada(Datetime d, String fondo, String color) {
        if (d == null) {
            return '—';
        }
        return '<span style="display:inline-block;padding:2px 8px;border-radius:6px;font-weight:700;white-space:nowrap;background:' + fondo +
            ';color:' + color + ';">' + fecha(d) + '</span>';
    }

    /** El envío inicial es el toque 1 (también cuando el campo viene vacío). */
    private static String toqueDe(Encuesta__c e) {
        Integer toque = e.Numero_Toque__c == null ? 1 : e.Numero_Toque__c.intValue();
        return toque + ' de ' + EncuestaToques.MAX_TOQUES;
    }

    private static void seccion(List<String> h, List<String> plano, String titulo, List<Encuesta__c> filas, String clase) {
        if (filas.isEmpty()) {
            return;
        }
        String encabezado = titulo + ' (' + filas.size() + ')';
        plano.add(encabezado);
        h.add('<tr><td style="padding:16px 32px 0;"><h2 style="margin:0 0 8px;font-size:17px;">' + encabezado.escapeHtml4() + '</h2>');
        h.add('<table width="100%" cellspacing="0" cellpadding="5" style="border-collapse:collapse;font-size:12px;line-height:1.4;">');
        String extra = clase == 'contestadas' ? '<th>Contestada</th><th>Calificación</th>' : (clase == 'vigentes' ? '<th>Toque</th>' : '');
        h.add('<tr style="background:#f4f7e1;text-align:left;"><th>Cuenta</th><th>Registro</th><th>Solución</th><th>Encuesta</th><th>Contacto</th><th>Especialista</th><th>Enviada</th><th>Caduca</th>' + extra + '</tr>');
        for (Encuesta__c e : filas) {
            Id origen = origenDe(e);
            String registro = origen == null ? '—' : vinculo(origen, String.isBlank(e.Referencia__c) ? 'Ver registro' : e.Referencia__c.escapeHtml4());
            String celdas = '<td>' + resaltada(e.Fecha_Envio__c, '#e5f0fb', '#0b4f8a') + '</td><td>' +
                (clase == 'cerradas' ? resaltada(e.Fecha_Expiracion__c, '#feded8', '#ba0517') : resaltada(e.Fecha_Expiracion__c, '#fdefd0', '#8c4b02')) + '</td>';
            if (clase == 'contestadas') {
                String color = e.Nivel_Satisfaccion__c == 'Baja' ? '#ba0517' : (e.Nivel_Satisfaccion__c == 'Media' ? '#8c4b02' : '#2e844a');
                celdas += '<td>' + fecha(e.Fecha_Respuesta__c) + '</td><td>' + (e.Puntaje__c == null ? '—' : '<b style="color:' + color + ';">' + e.Puntaje__c + '</b>') + '</td>';
            } else if (clase == 'vigentes') {
                celdas += '<td style="font-weight:700;white-space:nowrap;">' + toqueDe(e) + '</td>';
            }
            h.add('<tr style="border-top:1px solid #e3e5e7;"><td>' + texto(e.Cuenta__r?.Name) + '</td><td>' + registro + '</td><td>' +
                texto(e.Solucion__c) + '</td><td>' + vinculo(e.Id, texto(e.Definicion__c)) + '</td><td>' + texto(contactoDe(e)) + '</td><td>' + texto(e.Especialista__c) + '</td>' + celdas + '</tr>');
            plano.add('- ' + (e.Cuenta__r?.Name == null ? 'Sin cuenta' : e.Cuenta__r.Name) + ' · ' + e.Solucion__c + ' · ' + e.Definicion__c +
                ' · enviada ' + fecha(e.Fecha_Envio__c) + ' · caduca ' + fecha(e.Fecha_Expiracion__c) +
                (clase == 'vigentes' ? ' · toque ' + toqueDe(e) : '') +
                (clase == 'contestadas' && e.Puntaje__c != null ? ' · ' + e.Puntaje__c : ''));
            plano.add('  Encuesta: ' + enlace(e.Id) + (origen == null ? '' : ' · Registro: ' + enlace(origen)));
        }
        h.add('</table></td></tr>');
        plano.add('');
    }
}
