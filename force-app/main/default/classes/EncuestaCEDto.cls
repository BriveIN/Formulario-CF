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
        /** Preguntas activas en orden. Solo si estado = LISTA. */
        @AuraEnabled public List<Pregunta> preguntas = new List<Pregunta>();
    }

    /**
     * @description Una pregunta lista para renderizar, con su valor precargado si lo hay.
     */
    public class Pregunta {
        /** Identificador estable (DeveloperName del custom metadata). Es la llave de las respuestas. */
        @AuraEnabled public String codigo;
        @AuraEnabled public String texto;
        /** Texto | Texto largo | Correo | Opcion unica | Opcion multiple | Escala. */
        @AuraEnabled public String tipoRespuesta;
        @AuraEnabled public Boolean obligatoria;
        @AuraEnabled public Boolean soloLectura;
        /** Código de la pregunta que condiciona la visibilidad de esta (o null). */
        @AuraEnabled public String dependeDe;
        @AuraEnabled public String dependeValor;
        /** Opciones permitidas (solo opción única/múltiple). */
        @AuraEnabled public List<String> opciones = new List<String>();
        @AuraEnabled public Integer escalaMin;
        @AuraEnabled public Integer escalaMax;
        /** Valor ya guardado en el registro (datos precargados). */
        @AuraEnabled public String valorInicial;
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
