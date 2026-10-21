/**
 * @description Punto de entrada Apex del LWC `encuestaFormulario`. Solo expone dos operaciones
 * y delega toda la lógica en `EncuestaService`.
 *
 * Seguridad (leer antes de modificar):
 *  - Es `without sharing` a propósito: el cliente entra como guest user, que no tiene acceso
 *    al objeto. El único "permiso" es conocer el token (256 bits, un solo uso, con vencimiento).
 *  - Por eso este controlador NUNCA debe aceptar un Id de registro ni devolver datos
 *    que no sean los de la encuesta del token. Cualquier método nuevo debe seguir esa regla.
 *  - Al guest user se le da acceso a esta clase desde el perfil del sitio (ver docs/arquitectura.md).
 *
 * @see EncuestaService lógica de negocio
 */
public without sharing class EncuestaController {
    /**
     * @description Devuelve lo necesario para pintar el formulario de un enlace.
     * @param token Parámetro `t` de la URL.
     * @return Vista con estado (LISTA, CONTESTADA, EXPIRADA, NO_ENCONTRADA) y preguntas.
     */
    @AuraEnabled
    public static EncuestaDto.Vista obtenerEncuesta(String token) {
        return EncuestaService.obtenerVista(token);
    }

    /**
     * @description Valida y guarda las respuestas del cliente.
     * @param token Parámetro `t` de la URL.
     * @param respuestas Mapa código de pregunta -> valor.
     * @return Resultado con éxito o con los errores a mostrar.
     */
    @AuraEnabled
    public static EncuestaDto.Resultado enviarRespuestas(String token, Map<String, Object> respuestas) {
        return EncuestaService.guardarRespuestas(token, respuestas);
    }
}
