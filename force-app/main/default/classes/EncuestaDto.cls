/**
 * @description Contrato entre Apex y el LWC `encuestaFormulario`. Cambiar un nombre aquí implica cambiarlo en el LWC.
 */
public with sharing class EncuestaDto {
    public static final String LISTA = 'LISTA';
    public static final String CONTESTADA = 'CONTESTADA';
    public static final String EXPIRADA = 'EXPIRADA';
    /** El enlace fue sustituido por uno más reciente para el mismo cliente y encuesta. */
    public static final String REEMPLAZADA = 'REEMPLAZADA';
    public static final String NO_ENCONTRADA = 'NO_ENCONTRADA';

    /** Lo que el servidor ya sabe del cliente (solo lectura, salvo el nombre). */
    public class Cliente {
        @AuraEnabled public String nombre;
        @AuraEnabled public String empresa;
        @AuraEnabled public String correo;
        @AuraEnabled public String consultor;
        @AuraEnabled public String solucion;
        /** Cómo se llama quien atiende ("Ejecutivo de cuenta" en Clientes Felices, "Especialista" en el Centro de Especialidad). */
        @AuraEnabled public String rolConsultor;
        /** Capacitación, implementación o proyecto sobre el que se contesta (nombre) y cómo se rotula en la bienvenida. */
        @AuraEnabled public String referencia;
        @AuraEnabled public String etiquetaReferencia;
        @AuraEnabled public String tipoServicio;
        @AuraEnabled public String vence;
        @AuraEnabled public List<String> objetivos = new List<String>();
    }

    /** Todo lo que el formulario necesita a partir de un token. */
    public class Vista {
        /** LISTA | CONTESTADA | EXPIRADA | REEMPLAZADA | NO_ENCONTRADA. */
        @AuraEnabled public String estado;
        /** Solo si estado = LISTA: definición lista para `c-encuesta-pasos` ({ titulo, bienvenida, lateral, pantallas }). */
        @AuraEnabled public Map<String, Object> definicion;
        @AuraEnabled public Cliente cliente;
    }

    public class Resultado {
        @AuraEnabled public Boolean exito = false;
        /** Mensaje general (enlace vencido, ya contestada...). */
        @AuraEnabled public String mensaje;
        /** Errores por pregunta: clave -> mensaje. */
        @AuraEnabled public Map<String, String> errores = new Map<String, String>();
    }
}
