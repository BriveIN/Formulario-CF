/**
 * @description Punto de entrada Apex del LWC `encuestaFormulario`. Solo dos operaciones; toda la lógica está en `EncuestaService`.
 *
 * Seguridad: `without sharing` a propósito (el cliente entra como guest user, sin acceso al objeto). El único "permiso"
 * es el token (256 bits, un solo uso, con vencimiento). NUNCA aceptar un Id de registro ni devolver datos que no sean
 * los de la encuesta del token.
 */
public without sharing class EncuestaController {
    @AuraEnabled
    public static EncuestaDto.Vista obtenerEncuesta(String token) {
        return EncuestaService.obtenerVista(token);
    }

    /**
     * @param respuestasJson JSON con el mapa clave de pregunta -> { valor | puntaje | valores, frases?, comentario? }.
     * Va como texto a propósito: un Map<String, Object> anidado llega de Aura en formas que no siempre se pueden
     * leer como Map (las respuestas "desaparecían" y todo salía obligatorio). Un JSON en texto se lee igual siempre.
     * @param nombre Nombre del cliente si lo corrigió (opcional).
     */
    @AuraEnabled
    public static EncuestaDto.Resultado enviarRespuestas(String token, String respuestasJson, String nombre) {
        Map<String, Object> respuestas = new Map<String, Object>();
        if (String.isNotBlank(respuestasJson)) {
            try {
                respuestas = (Map<String, Object>) JSON.deserializeUntyped(respuestasJson);
            } catch (Exception e) {
                EncuestaDto.Resultado r = new EncuestaDto.Resultado();
                r.mensaje = 'No pudimos leer tus respuestas. Intenta de nuevo.';
                return r;
            }
        }
        return EncuestaService.guardarRespuestas(token, respuestas, nombre);
    }
}
