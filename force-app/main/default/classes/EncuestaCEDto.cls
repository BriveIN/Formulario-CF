/**
 * @description Objetos de transferencia (DTO) entre Apex y el LWC `encuestaCeFormulario`.
 *
 * Se mantienen separados de la lógica para que el contrato con el front-end viva en un solo lugar.
 * Cambiar un nombre de propiedad aquí implica cambiarlo también en `encuestaCeFormulario.js`.
 */
public with sharing class EncuestaCEDto {
    /** Estados posibles de un enlace. El LWC decide qué pantalla mostrar según este valor. */
    public static final String LISTA = 'LISTA';
    public static final String CONTESTADA = 'CONTESTADA';
    public static final String EXPIRADA = 'EXPIRADA';
    /** El enlace fue sustituido por uno más reciente para el mismo cliente y mes. */
    public static final String REEMPLAZADA = 'REEMPLAZADA';
    public static final String NO_ENCONTRADA = 'NO_ENCONTRADA';

    /**
     * @description Todo lo que el formulario necesita para pintarse a partir de un token.
     */
    public class Vista {
        /** Uno de LISTA | CONTESTADA | EXPIRADA | REEMPLAZADA | NO_ENCONTRADA. */
        @AuraEnabled public String estado;
        /** Tipo de encuesta (Solución, Capacitación o Proyecto e implementación). Solo si estado = LISTA. */
        @AuraEnabled public String tipo;
        /** Solo en las encuestas express: datos del servicio y catálogo de aspectos y temas. */
        @AuraEnabled public Express express;
    }

    /** Lo que el formulario express necesita: el servicio al que corresponde y lo que el cliente puede elegir. */
    public class Express {
        /** "Capacitación" o "Implementación". */
        @AuraEnabled public String servicio;
        /** "Implementación" o "Proyecto" en las del lado de implementaciones; null en capacitaciones. */
        @AuraEnabled public String ejecucion;
        @AuraEnabled public String responsable;
        @AuraEnabled public String solucion;
        /** Sesión o curso (capacitación) o nombre del proyecto. */
        @AuraEnabled public String referencia;
        @AuraEnabled public String tipoServicio;
        @AuraEnabled public String nombre;
        @AuraEnabled public String empresa;
        @AuraEnabled public String cargo;
        @AuraEnabled public String correo;
        /** true = asistente adicional (no es el contacto del registro): debe poner su nombre y cargo al contestar. */
        @AuraEnabled public Boolean adicional;
        /** Hasta cuándo se puede contestar. */
        @AuraEnabled public Datetime vence;
        @AuraEnabled public List<Aspecto> aspectos = new List<Aspecto>();
    }

    public class Aspecto {
        @AuraEnabled public String nombre;
        @AuraEnabled public List<String> temas = new List<String>();
    }

    /**
     * @description Resultado de enviar respuestas.
     */
    public class Resultado {
        @AuraEnabled public Boolean exito = false;
        /** Mensaje general (enlace vencido, ya contestada...). */
        @AuraEnabled public String mensaje;
        /** Errores por pregunta: código de pregunta -> mensaje. */
        @AuraEnabled public Map<String, String> errores = new Map<String, String>();
    }
}