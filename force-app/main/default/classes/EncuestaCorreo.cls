/**
 * @description Correo de la encuesta de satisfacción (Capacitación, Implementación, Proyecto): un solo formato, sencillo, armado aquí.
 * Las plantillas reales de acompañamiento no traen el enlace nuevo y las de satisfacción no tienen plantilla.
 * Misma estética que los correos del programa de acompañamiento; cambia el titular y el texto por tipo de encuesta y por toque.
 */
public with sharing class EncuestaCorreo {
    public class CorreoException extends Exception {}

    public static final String REMITENTE = 'clientesfelices@brivesoluciones.com';

    /** Solo pruebas: da por enviado el correo sin mandarlo (el envío real depende de la configuración del sandbox). */
    @TestVisible private static Boolean simularEnviado = false;

    /** Qué se está evaluando, en palabras del correo. */
    public static String frase(String tipo) {
        if (tipo == 'Satisfacción Capacitación') {
            return 'la capacitación que tomaste';
        }
        if (tipo == 'Satisfacción Implementación') {
            return 'la implementación de tu solución';
        }
        if (tipo == 'Satisfacción Proyecto') {
            return 'el proyecto que realizamos contigo';
        }
        return 'tu acompañamiento con Brivé (' + tipo + ')';
    }

    public static Id remitenteId() {
        List<OrgWideEmailAddress> remitentes = [SELECT Id FROM OrgWideEmailAddress WHERE Address = :REMITENTE LIMIT 1];
        if (remitentes.isEmpty()) {
            throw new CorreoException('Falta el remitente ' + REMITENTE + ' en este sandbox.');
        }
        return remitentes[0].Id;
    }

    // ---- Plantilla (misma estética que los correos del programa de acompañamiento) ------------------------

    /** Logo de Brivé (documento público de la organización). En producción se cambia por el de esa org. */
    @TestVisible public static final String LOGO_URL = 'https://brive.my.salesforce.com/servlet/servlet.ImageServer?id=015PX00000DFDosYAH&amp;oid=00Do0000000bkKZEAY';
    public static final String FUENTE = 'font-family:\'Circular Std\',\'Avenir Next\',Avenir,\'Segoe UI\',\'Helvetica Neue\',Arial,sans-serif;';

    /** Pie de página: redes y teléfonos (igual que el de los correos del programa de acompañamiento). */
    private static final String PIE =
        '<table role="presentation" cellspacing="0" cellpadding="0" align="center"><tr>'
        + '<td style="padding:0 8px;"><a href="https://www.linkedin.com/company/brive-soluciones/"><img src="https://image.s4.exct.net/lib/fe911573736c007d7d/m/2/df45eec7-2b51-455c-a5e1-9098496d6013.png" alt="LinkedIn" width="24" height="24" style="display:block;border:0;"></a></td>'
        + '<td style="padding:0 8px;"><a href="https://www.facebook.com/BriveOficial"><img src="https://image.s4.exct.net/lib/fe911573736c007d7d/m/2/1a560d12-c8d7-40cb-9e90-9df36933fdfa.png" alt="Facebook" width="24" height="24" style="display:block;border:0;"></a></td>'
        + '<td style="padding:0 8px;"><a href="https://www.youtube.com/@BriveSoluciones"><img src="https://image.s4.exct.net/lib/fe911573736c007d7d/m/2/287abafd-6473-47a9-b05b-30526dc265fd.png" alt="YouTube" width="24" height="24" style="display:block;border:0;"></a></td>'
        + '</tr></table>'
        + '<p style="margin:14px 0 0;">S&iacute;guenos en <a href="https://www.brivesoluciones.com" style="color:#5b6670;font-weight:700;">brivesoluciones.com</a></p>'
        + '<p style="margin:10px 0 0;font-size:12px;">M&eacute;xico +52 55 4161 6880 &middot; Colombia +57 601 756 4127 &middot; Chile +56 2 2958 9806 &middot; Argentina +54 11 5273 4058<br>'
        + 'Guatemala +502 2315 4253 &middot; El Salvador +503 2113 0831 &middot; Panam&aacute; +507 836 7784 &middot; Puerto Rico +1 787 945 0578<br>'
        + 'Rep. Dominicana +1 829 946 6355 &middot; WhatsApp Internacional +52 55 5385 8580</p>';

    /** Etiqueta pequeña del encabezado según la encuesta. */
    @TestVisible
    private static String etiqueta(String tipo) {
        if (tipo == 'Satisfacción Capacitación') {
            return 'Satisfacción · Capacitación';
        }
        if (tipo == 'Satisfacción Implementación') {
            return 'Satisfacción · Implementación';
        }
        if (tipo == 'Satisfacción Proyecto') {
            return 'Satisfacción · Proyecto';
        }
        return 'Programa de acompañamiento';
    }

    /** Titular grande del correo según la encuesta. */
    @TestVisible
    private static String titular(String tipo) {
        if (tipo == 'Satisfacción Capacitación') {
            return 'Cuéntanos cómo te fue en tu capacitación.';
        }
        if (tipo == 'Satisfacción Implementación') {
            return 'Cuéntanos cómo te fue con tu implementación.';
        }
        if (tipo == 'Satisfacción Proyecto') {
            return 'Cuéntanos cómo te fue con tu proyecto.';
        }
        return 'Cuéntanos cómo te fue.';
    }

    /** Saludo: con el nombre si se conoce; si no (asistente adicional sin nombre), uno genérico. */
    @TestVisible
    private static String saludo(String nombre) {
        return String.isBlank(nombre) ? 'Hola, estimado(a) cliente' : 'Hola ' + nombre.trim();
    }

    /** @param nombre Primer nombre de a quién se le escribe; vacío si no se conoce. @param toque No cambia el correo: se manda siempre el mismo en cualquier toque. */
    public static Messaging.SingleEmailMessage armar(String nombre, String destino, String tipo, Datetime vence, String enlace, Integer toque, Id remitenteId) {
        String hola = saludo(nombre);
        String queSeEvalua = frase(tipo);
        String intro = 'Nos gustaría conocer tu opinión sobre ' + queSeEvalua + '.';
        String cuerpo = 'Tómate un momento para contestar unas preguntas: tus respuestas nos ayudan a mejorar.';
        String vigencia = vence == null ? '' : ' Está vigente hasta el ' + vence.format('d/M/yyyy') + '.';
        String asunto = 'Tu opinión sobre ' + queSeEvalua;
        String url = enlace.escapeHtml4();

        List<String> h = new List<String>();
        h.add('<!DOCTYPE html><html lang="es"><head><meta charset="UTF-8"><meta name="viewport" content="width=device-width, initial-scale=1">');
        h.add('<meta name="color-scheme" content="light only"><meta name="supported-color-schemes" content="light only"><title>' + asunto.escapeHtml4() + '</title>');
        h.add('<style>body{margin:0!important;padding:0!important;-webkit-text-size-adjust:100%;-ms-text-size-adjust:100%;}table{border-collapse:collapse;}img{border:0;outline:none;}'
            + '@media only screen and (max-width:620px){.wrap{width:100%!important;}.pad{padding-left:24px!important;padding-right:24px!important;}.h1{font-size:26px!important;}.btn a{display:block!important;}}</style></head>');
        h.add('<body bgcolor="#f7f7f7" style="margin:0;padding:0;background-color:#f7f7f7;' + FUENTE + 'color:#2b2f33;">');
        h.add('<div style="display:none;max-height:0;overflow:hidden;opacity:0;">' + intro.escapeHtml4() + '</div>');
        h.add('<table role="presentation" width="100%" cellspacing="0" cellpadding="0" bgcolor="#f7f7f7"><tr><td align="center" style="padding:24px 12px;">');
        h.add('<table role="presentation" class="wrap" width="600" cellspacing="0" cellpadding="0" style="width:600px;max-width:600px;">');
        h.add('<tr><td bgcolor="#ffffff" style="background-color:#ffffff;border:1px solid #e3e5e7;border-radius:20px;overflow:hidden;">');
        h.add('<table role="presentation" width="100%" cellspacing="0" cellpadding="0">');
        // Encabezado
        h.add('<tr><td class="pad" bgcolor="#5b6670" style="background-color:#5b6670;background-image:radial-gradient(circle at 100% 0%,rgba(178,196,51,0.22),rgba(178,196,51,0) 38%),linear-gradient(165deg,#5b6670 0%,#4b555e 100%);padding:36px 40px 40px;border-radius:20px 20px 0 0;">');
        h.add('<table role="presentation" width="100%" cellspacing="0" cellpadding="0" style="margin:0 0 28px;"><tr>');
        h.add('<td valign="middle" style="' + FUENTE + 'font-size:13px;font-weight:700;color:#ffffff;"><span style="color:#b2c433;font-size:15px;">&#9679;</span>&nbsp; ' + etiqueta(tipo).escapeHtml4() + '</td>');
        h.add('<td align="right" valign="middle" width="125"><img src="' + LOGO_URL + '" alt="Brivé" width="101" height="40" style="display:block;width:101px;height:40px;" align="right"></td>');
        h.add('</tr></table>');
        h.add('<table role="presentation" cellspacing="0" cellpadding="0"><tr><td width="52" height="52" align="center" valign="middle" bgcolor="#b2c433" style="background-color:#b2c433;border-radius:16px 16px 16px 5px;font-size:24px;line-height:52px;color:#2b2f33;">&#9733;</td></tr></table>');
        h.add('<h1 class="h1" style="margin:24px 0 0;' + FUENTE + 'font-size:32px;line-height:1.15;font-weight:700;color:#ffffff;">' + titular(tipo).escapeHtml4() + '</h1>');
        h.add('</td></tr>');
        // Texto
        h.add('<tr><td class="pad" style="padding:36px 40px 8px;' + FUENTE + 'font-size:16px;line-height:1.65;color:#2b2f33;">');
        h.add('<p style="margin:0 0 16px;font-size:18px;font-weight:700;">' + hola.escapeHtml4() + ',</p>');
        h.add('<p style="margin:0 0 16px;">' + intro.escapeHtml4() + '</p>');
        h.add('<p style="margin:0;">' + cuerpo.escapeHtml4() + '</p>');
        h.add('</td></tr>');
        // Botón
        h.add('<tr><td class="pad btn" align="left" style="padding:24px 40px 12px;">');
        h.add('<table role="presentation" cellspacing="0" cellpadding="0"><tr><td align="center" bgcolor="#b2c433" style="background-color:#b2c433;border-radius:10px;"><a href="' + url + '" target="_blank" style="display:inline-block;padding:14px 28px;' + FUENTE + 'font-size:16px;font-weight:700;color:#2b2f33;text-decoration:none;border-radius:10px;">Contestar la encuesta &rarr;</a></td></tr></table>');
        h.add('</td></tr>');
        // Nota del enlace
        h.add('<tr><td class="pad" style="padding:8px 40px 36px;' + FUENTE + 'font-size:13px;line-height:1.6;color:#5b6670;">');
        h.add('Son solo unas preguntas. El enlace es personal y de un solo uso.' + vigencia.escapeHtml4() + '<br>');
        h.add('Si el bot&oacute;n no funciona, copia este enlace: <a href="' + url + '" style="color:#5b6670;word-break:break-all;">' + url + '</a>');
        h.add('</td></tr>');
        // Agradecimiento
        h.add('<tr><td class="pad" bgcolor="#f4f7e1" style="background-color:#f4f7e1;border-left:3px solid #b2c433;padding:18px 40px;' + FUENTE + 'font-size:14px;line-height:1.6;color:#2b2f33;">');
        h.add('Tus comentarios son muy valiosos: nos ayudan a mejorar y a que tu experiencia sea extraordinaria. &iexcl;Gracias!');
        h.add('</td></tr></table></td></tr>');
        // Pie
        h.add('<tr><td align="center" style="padding:24px 12px 8px;' + FUENTE + 'font-size:13px;line-height:1.7;color:#5b6670;">' + PIE + '</td></tr>');
        h.add('</table></td></tr></table></body></html>');

        Messaging.SingleEmailMessage m = new Messaging.SingleEmailMessage();
        m.setToAddresses(new List<String>{ destino });
        m.setOrgWideEmailAddressId(remitenteId);
        m.setSubject(asunto);
        m.setPlainTextBody(hola + ',\n\n' + intro + '\n\n' + cuerpo + '\n\nContesta la encuesta en este enlace: ' + enlace + '\n\n'
            + 'Es personal y de un solo uso.' + vigencia + '\n\nTus comentarios son muy valiosos: nos ayudan a mejorar y a que tu experiencia sea extraordinaria. ¡Gracias!\nEquipo de Brivé');
        m.setHtmlBody(String.join(h, '\n'));
        m.setSaveAsActivity(false);
        return m;
    }
    /** Solo pruebas: null = lo real; true/false = simula que la org es (o no) un sandbox para el candado de correos. */
    @TestVisible private static Boolean simularSandboxDelCandado;

    /** Las direcciones a las que se puede mandar en un sandbox (etiqueta Encuesta_Correos_Sandbox, separadas por coma), en minúsculas. */
    public static List<String> correosPermitidosEnSandbox() {
        List<String> salida = new List<String>();
        for (String c : Label.Encuesta_Correos_Sandbox.split('[,;\\s]+')) {
            if (String.isNotBlank(c)) {
                salida.add(c.trim().toLowerCase());
            }
        }
        return salida;
    }

    /** Direcciones a las que pueden llegar las ENCUESTAS en un sandbox (etiqueta Encuesta_Correos_Encuestas_Sandbox): las de los avisos más las de quienes participan en las pruebas. */
    public static List<String> correosPermitidosEncuestasEnSandbox() {
        List<String> salida = new List<String>();
        for (String c : Label.Encuesta_Correos_Encuestas_Sandbox.split('[,;\\s]+')) {
            if (String.isNotBlank(c)) {
                salida.add(c.trim().toLowerCase());
            }
        }
        return salida;
    }

    /** "origen=destino; origen2=destino2" -> mapa (en minúsculas). */
    @TestVisible
    private static Map<String, String> parsearRedirecciones(String texto) {
        Map<String, String> salida = new Map<String, String>();
        for (String par : (texto == null ? '' : texto).split('[,;]+')) {
            List<String> partes = par.split('=');
            if (partes.size() == 2 && String.isNotBlank(partes[0]) && String.isNotBlank(partes[1])) {
                salida.put(partes[0].trim().toLowerCase(), partes[1].trim().toLowerCase());
            }
        }
        return salida;
    }

    /** En un sandbox, a qué dirección permitida se redirige el aviso de un usuario (etiqueta Encuesta_Redireccion_Sandbox). */
    public static Map<String, String> redireccionesSandbox() {
        return parsearRedirecciones(Label.Encuesta_Redireccion_Sandbox);
    }

    /**
     * Manda los correos y devuelve, por cada uno, null si salió bien o el motivo si falló (un fallo no detiene a los demás).
     * CANDADO: en un sandbox solo sale a las direcciones de correosPermitidosEncuestasEnSandbox(); a cualquier otra no se le manda nada y el motivo
     * dice que se bloqueó (así la encuesta queda sin enviar y se puede reintentar cuando se abra a más personas).
     */
    public static List<String> mandar(List<Messaging.SingleEmailMessage> mensajes) {
        List<String> fallas = new List<String>();
        if (simularEnviado) {
            for (Integer i = 0; i < mensajes.size(); i++) {
                fallas.add(null);
            }
            return fallas;
        }
        Boolean esSandbox = simularSandboxDelCandado != null ? simularSandboxDelCandado : [SELECT IsSandbox FROM Organization LIMIT 1].IsSandbox;
        List<String> permitidos = correosPermitidosEncuestasEnSandbox(); // los avisos siguen usando solo correosPermitidosEnSandbox() (EncuestaToquesAutomaticos)
        List<Messaging.SingleEmailMessage> aMandar = new List<Messaging.SingleEmailMessage>();
        List<Integer> posiciones = new List<Integer>();
        for (Integer i = 0; i < mensajes.size(); i++) {
            Boolean bloqueado = false;
            if (esSandbox) {
                for (String a : new List<String>(mensajes[i].getToAddresses() == null ? new List<String>() : mensajes[i].getToAddresses())) {
                    bloqueado = bloqueado || !permitidos.contains(a.trim().toLowerCase());
                }
            }
            if (bloqueado) {
                fallas.add('Bloqueado en sandbox: por ahora solo se manda a ' + String.join(permitidos, ', ') + '.');
            } else {
                fallas.add(null);
                aMandar.add(mensajes[i]);
                posiciones.add(i);
            }
        }
        if (!aMandar.isEmpty()) {
            List<Messaging.SendEmailResult> resultados = Messaging.sendEmail(aMandar, false);
            for (Integer j = 0; j < resultados.size(); j++) {
                if (!resultados[j].isSuccess()) {
                    fallas[posiciones[j]] = resultados[j].getErrors()[0].getMessage();
                }
            }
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