/**
 * @description Punto de entrada Apex del LWC `encuestaCeFormulario`. Solo expone dos operaciones
 * y delega toda la lógica en `EncuestaCEService`.
 *
 * Seguridad (leer antes de modificar):
 *  - Es `without sharing` a propósito: el cliente entra como guest user, que no tiene acceso
 *    al objeto. El único "permiso" es conocer el token (256 bits, un solo uso, con vencimiento).
 *  - Por eso este controlador NUNCA debe aceptar un Id de registro ni devolver datos
 *    que no sean los de la encuesta del token. Cualquier método nuevo debe seguir esa regla.
 *  - Al guest user se le da acceso a esta clase desde el perfil del sitio (ver docs/arquitectura.md).
 *
 * @see EncuestaCEService lógica de negocio
 */
public without sharing class EncuestaCEController {
    /**
     * @description Devuelve lo necesario para pintar el formulario de un enlace.
     * @param token Parámetro `t` de la URL.
     * @return Vista con estado (LISTA, CONTESTADA, EXPIRADA, NO_ENCONTRADA) y preguntas.
     */
    @AuraEnabled
    public static EncuestaCEDto.Vista obtenerEncuesta(String token) {
        return EncuestaCEService.obtenerVista(token);
    }

    /**
     * @description Valida y guarda la respuesta de una encuesta express (calificación del 1 al 10, aspectos, temas y comentario).
     * @param token Parámetro `t` de la URL.
     * @param datos calificacion, aspectos, temas (aspecto -> lista), comentario y nombre.
     * @return Resultado con éxito o con los errores a mostrar.
     */
    @AuraEnabled
    public static EncuestaCEDto.Resultado enviarExpress(String token, Map<String, Object> datos) {
        return EncuestaCEService.guardarExpress(token, datos);
    }
}
