# Cambios en este proyecto hechos para el dashboard de análisis

> El dashboard vive en el proyecto hermano `../dashboard_encuestas` (guía en su `docs/GUIA_DASHBOARD.md`).
> Todo esto se desplegó **solo a EvaTest**. Sin commit ni push.

## Campos nuevos en `Encuesta__c` (fórmulas)

> Se probó un campo `NPS_Valor__c` (+100/0/−100) y se **eliminó**: todo el dashboard usa la escala de 1 a 10 (recomendación y calificación) y no el NPS clásico.
| Campo | Qué es |
|---|---|
| `Contestada__c` | 1 contestada, 0 no, vacío si Reemplazada. Su promedio es la tasa de respuesta. |
| `Vencida__c` | Casilla: `Enviada` con `Fecha_Expiracion__c` ya pasada. |
| `Estatus_Efectivo__c` | `Estatus__c`, pero "Vencida" cuando corresponde. Sirve en reportes; no se puede agrupar en SOQL. |

Decisión: el estatus por tiempo se resuelve con fórmula, **no con job**. Agregados a `Encuesta_Calidad_Interno` (solo lectura).

## Diseños y páginas
- Diseños de página de `Encuesta__c` y `Respuesta_Encuesta__c` (antes solo mostraban campos del sistema) y diseño compacto `Encuesta_Compacta`. El token no se muestra.
- Página de registro `Encuesta_Pagina_de_registro` con formularios dinámicos (solo escritorio): muestra los campos según el área y el tipo de encuesta, para no enseñar campos vacíos que no corresponden (Servicio solo en Centro de Especialidad; Capacitación o Implementación según la definición). Activada como vista por defecto en `Encuesta__c.object-meta.xml`.

- Página de registro `Respuesta_Encuesta_Pagina_de_registro` (formularios dinámicos, solo escritorio) para `Respuesta_Encuesta__c`: Valor numérico, Opción elegida y Grupo aparecen **solo si la respuesta los tiene** (según el tipo de pregunta se llena uno u otro). Valor de texto, Frases y Comentario quedan siempre visibles porque son de texto largo y Salesforce no admite reglas de visibilidad sobre ese tipo. Activada como vista por defecto en `Respuesta_Encuesta__c.object-meta.xml`.

Notas técnicas de las reglas de visibilidad: en texto, "no está vacío" se escribe `NE` sin `rightValue`; en campos numéricos no existe ese caso y se usa `GT 0` (las calificaciones van de 1 a 10); los operadores que acepta el metadato son `EQUAL`, `NE`, `GT`, `GE`, `LT`, `LE`, `CONTAINS` (no `GREATER_THAN`).

## Toques y envío desde Capacitación e Implementación (2026-11-04)
Campo nuevo `Encuesta__c.Correo_Destinatario__c`; `EncuestaService.crearParaPersona`; clases `EncuestaToques`, `EncuestaCorreo`, `EncuestaRegistroController` (con sus pruebas); LWC `encuestaEnviarRegistro`; permiso `Enviar_Encuestas_Registro` y permission set `Encuesta_Calidad_Envio_Registro`; recuadro agregado a las páginas de Capacitación e Implementación. Detalle en `arquitectura.md → Envío desde Capacitación e Implementación`.

## Pendiente de documentar en `arquitectura.md`
Estos cambios aún no están integrados a `docs/arquitectura.md`; este archivo es el registro mientras tanto.
