/**
 * @description Correo de la encuesta express (Capacitación, Implementación, Proyecto): un solo formato, sencillo, armado aquí.
 * Las plantillas reales de acompañamiento no traen el enlace nuevo y las express no tienen plantilla.
 * El texto es PROVISIONAL (ver docs): pendiente de que lo apruebe el equipo.
 */
public with sharing class EncuestaCorreo {
    public class CorreoException extends Exception {}

    public static final String REMITENTE = 'clientesfelices@brivesoluciones.com';

    /** Solo pruebas: da por enviado el correo sin mandarlo (el envío real depende de la configuración del sandbox). */
    @TestVisible private static Boolean simularEnviado = false;

    /** Qué se está evaluando, en palabras del correo. */
    public static String frase(String tipo) {
        if (tipo == 'Express Capacitación') {
            return 'la capacitación que tomaste';
        }
        if (tipo == 'Express Implementación') {
            return 'la implementación de tu solución';
        }
        if (tipo == 'Express Proyecto') {
            return 'el proyecto que realizamos contigo';
        }
        return 'tu acompañamiento con Brivé (' + tipo + ')';
    }

    /** Nombre deducido del correo (miguel.alvarado@x.com -> Miguel). */
    public static String nombreDeCorreo(String correo) {
        List<String> partes = correo.substringBefore('@').split('[._\\-]+');
        return partes.isEmpty() || String.isBlank(partes[0]) ? '' : partes[0].capitalize();
    }

    public static Id remitenteId() {
        List<OrgWideEmailAddress> remitentes = [SELECT Id FROM OrgWideEmailAddress WHERE Address = :REMITENTE LIMIT 1];
        if (remitentes.isEmpty()) {
            throw new CorreoException('Falta el remitente ' + REMITENTE + ' en este sandbox.');
        }
        return remitentes[0].Id;
    }

    /** @param toque 1 = primer envío; 2 y 3 = recordatorios. */
    public static Messaging.SingleEmailMessage armar(String nombre, String destino, String tipo, Datetime vence, String enlace, Integer toque, Id remitenteId) {
        String saludo = String.isBlank(nombre) ? 'Hola' : 'Hola ' + nombre;
        Boolean recordatorio = toque != null && toque > 1;
        String hasta = vence == null ? '' : 'El enlace está vigente hasta el ' + vence.format('d/M/yyyy') + '.';
        String intro = recordatorio
            ? 'Te escribimos de nuevo por si se te pasó: nos gustaría conocer tu opinión sobre ' + frase(tipo) + '.'
            : 'Nos gustaría conocer tu opinión sobre ' + frase(tipo) + '.';
        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ destino });
        m.setOrgWideEmailAddressId(remitenteId);
        m.setSubject('[Prueba] ' + (recordatorio ? 'Recordatorio: ' : '') + 'Tu opinión sobre ' + frase(tipo));
        m.setPlainTextBody(saludo + ',\n\nEste es un correo de prueba del equipo de Brivé. ' + intro + '\n\nContesta la encuesta en este enlace: '
            + enlace + '\n\n' + hasta + '\n\nGracias por ayudarnos a mejorar.\nEquipo de Brivé');
        m.setHtmlBody('<p>' + saludo.escapeHtml4() + ',</p><p>Este es un correo de <strong>prueba</strong> del equipo de Brivé. ' + intro.escapeHtml4() + '</p>'
            + '<p><a href="' + enlace.escapeHtml4() + '">Contestar la encuesta</a></p>'
            + (String.isBlank(hasta) ? '' : '<p>' + hasta.escapeHtml4() + '</p>')
            + '<p>Gracias por ayudarnos a mejorar.<br/>Equipo de Brivé</p>');
        m.setSaveAsActivity(false);
        return m;
    }

    /** Manda los correos y devuelve, por cada uno, null si salió bien o el motivo si falló (un fallo no detiene a los demás). */
    public static List<String> mandar(List<Messaging.SingleEmailMessage> mensajes) {
        List<String> fallas = new List<String>();
        if (simularEnviado) {
            for (Integer i = 0; i < mensajes.size(); i++) {
                fallas.add(null);
            }
            return fallas;
        }
        for (Messaging.SendEmailResult r : Messaging.sendEmail(mensajes, false)) {
            fallas.add(r.isSuccess() ? null : r.getErrors()[0].getMessage());
        }
        return fallas;
    }

    /** Mensaje para la persona cuando el sandbox no permite mandar correo. */
    public static String explicar(String motivo) {
        return motivo != null && motivo.contains('not enabled')
            ? 'El sandbox no permite enviar correos ahora. Pide que activen "Todo el correo electrónico" en Disponibilidad.'
            : 'No se pudo enviar el correo: ' + motivo;
    }
}
