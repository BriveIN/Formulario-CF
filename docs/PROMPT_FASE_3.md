# Prompt de arranque: Fase 3 (reportes y dashboards) en un chat limpio

> Copia desde "Contexto" hasta el final en un chat nuevo de Claude Code abierto en
> `/Users/marcosoto/Documents/trabajo/proyectos/encuestas/encuestas_cf`. Lee también `README.md` y `docs/arquitectura.md` (trae los diagramas del modelo y los flujos).

---

## Contexto

Trabajo en Brivé con Salesforce (CLI `sf`). Orgs conectadas: `bi-tests` (sandbox, donde hoy viven las encuestas y sus reportes), `EvaTest` (sandbox, donde se organiza y valida
antes de pasar a producción), `Brive` (producción) y `devapex`. **No tocar `Brive` (producción) ni `bi-tests` sin que yo lo pida (en bi-tests solo se puede LEER). Todo se despliega solo en `EvaTest`.**

Este proyecto (`encuestas_cf`, repo `BriveIN/Formulario-CF`, rama `main`) contiene **únicamente las encuestas** a clientes: un solo formulario público (Experience Cloud, LWC), mismo diseño para todas,
y dos objetos que guardan los datos (`Encuesta__c`, `Respuesta_Encuesta__c`); las preguntas son metadata. Agregar una encuesta o pregunta = metadata, no código.

Responde en español. Sé directo; si hay una decisión mía, pregúntame solo lo necesario.

## Encuestas (6) y estado

| Encuesta | `Definicion__c` | Origen | Estado en EvaTest |
|---|---|---|---|
| Mes 3, Mes 6, Mes 9 (Programa de acompañamiento, Clientes Felices) | `Mes 3`, `Mes 6`, `Mes 9` | `Programa_de_Acompa_amiento__c` | Hecho (preguntas aún en validación) |
| Capacitación, Implementación, Proyecto (express, Centro de Especialidad) | `Express Capacitación`, `Express Implementación`, `Express Proyecto` | `Capacitaci_n__c`, `Delivery_y_Desarrollo__c` | **Hecho en la Fase 2**: contestadas de punta a punta como anónimo |

Fases 1 y 2 cerradas y subidas a `origin/main` (commit `a16849e`, más el de la satisfacción en el negocio). 36 pruebas de Apex (36/36; `EncuestaService` 96 %, `EncuestaSatisfaccion` 100 %) y 13 de la lógica del front (`npm test`).

**Importante: todos los datos que hay en `bi-tests` (encuestas, respuestas, reportes de prueba y los registros de satisfacción) son de prueba y se van a borrar.** No hay histórico que migrar ni valores que proteger; los reportes y el dashboard de bi-tests solo sirven como referencia de diseño.

## Modelo (leer `docs/arquitectura.md`, trae el diagrama de campos)

- `Encuesta__c`: una encuesta enviada **a una persona** (token, `Definicion__c` = nombre de la encuesta, `Estatus__c`, fechas, lookups Cuenta/Contacto/Programa/Capacitacion/Implementacion, `Especialista__c`, `Solucion__c`, `Referencia__c`, `Tipo_Servicio__c`, `Puntaje__c`, `Categoria__c` NPS, `Area_Proceso__c`). Fórmulas útiles ya existentes: `Nivel_Satisfaccion__c`, `Mes_Envio__c`, `Dias_Para_Contestar__c`, `Dias_Desde_Envio__c`, `Nombre_Comercial_de_la_Cuenta__c`.
- `Respuesta_Encuesta__c` (master-detail): una fila por pregunta contestada (`Clave_Pregunta__c`, `Pregunta__c`, `Valor_Numerico__c`, `Valor_Texto__c`, `Frases__c`, `Comentario__c`) y, en la pantalla `TEMAS`, una fila por aspecto y por tema elegido (`Grupo__c`, `Opcion__c`, texto corto agrupable).
- Claves de pregunta (`Clave_Pregunta__c`, se repiten entre encuestas): Mes 3 = `objetivos`, `sesion`, `ejecutivo`, `nps`; Mes 6 = `sesion`, `ejecutivo`, `necesidades`, `nps`; Mes 9 = `objetivos`, `siguiente`, `ejecutivo`, `nps`; express = `especialista` (1-10), `detalles` (aspectos, comentario), `detalles_aspecto` y `detalles_tema` (una fila por elección). Las MULTIPLE de Mes 6/9 agregan `<clave>_opcion` (p. ej. `necesidades_opcion`).
- **Escala única 1 a 10** en todas las encuestas (no existe el 0). **Qué mide `Puntaje__c`:** en Mes 3/6/9 es solo el NPS (1-10); en las express es la calificación del especialista (1-10). No hay NPS (`Categoria__c`) en las express. NPS: 9-10 Promotor, 7-8 Pasivo, 1-6 Detractor. Las express se mandan a **varios asistentes del mismo registro**: cada uno es su propia `Encuesta__c`, y el promedio por capacitación/proyecto sale de agrupar por `Capacitacion__c`/`Implementacion__c`.
- Los textos largos (`Valor_Texto__c`, `Frases__c`, `Comentario__c`) **no se pueden agrupar ni contar en reportes**; por eso toda opción elegida va también en `Opcion__c` (texto corto): en las preguntas OPCIONES (Sí/Parcialmente/No de `objetivos`) en la misma fila; en las MULTIPLE (`necesidades`, `siguiente`) una fila `<clave>_opcion` por opción; en `TEMAS`, `detalles_aspecto`/`detalles_tema` con el aspecto en `Grupo__c`.

## Lo que NO existe todavía (afecta a los dashboards)

- **No hay job de estatus** (en bi-tests era `EncuestaCEEstatusJob`): ninguna encuesta pasa sola a `Sin respuesta` ni a `Expirada`. Una vencida deja de servir al abrir el enlace, pero su `Estatus__c` guardado sigue en `Enviada`. Para tasas de respuesta hay que decidir: implementar el job, o un campo fórmula (p. ej. vencida = `Fecha_Expiracion__c < NOW()` y estatus `Enviada`).
- **No hay toques ni asistentes adicionales** (`Numero_Toque__c` y `Es_Adicional__c` existen vacíos).
- **Satisfacción en el negocio: ya implementada.** `EncuestaTrigger` + `EncuestaSatisfaccion` escriben el porcentaje (promedio de promedios del `Puntaje__c` × 10) en `Capacitaci_n__c.Satisfaccion_capacitacion__c` y `Delivery_y_Desarrollo__c.Satisfacion_del_Cliente__c` al contestar una express. Esos campos pueden usarse en reportes/dashboards del negocio; ver `docs/arquitectura.md → Satisfacción en el negocio`.
- **No hay flows de envío ni plantillas de correo** nuevos; no se han tocado los de bi-tests.
- En **EvaTest no hay tipos de reporte** (`ReportType`) ni reportes ni dashboards de las encuestas; solo 6 encuestas de prueba (Mes 3, 6 y 9, y una por cada express).

## Referencia: lo que ya existe en bi-tests (solo lectura)

Dashboard `Encuestas centralizadas` (carpeta `Encuestas centralizadas`, Id `01ZOt000006J9aPMAS`) sobre la capa central vieja (`Encuesta__c` de bi-tests, mismo nombre de objeto que aquí). Tipos de reporte personalizados: `Encuestas_Central` (Encuestas) y `Respuestas_Central` (Encuestas con sus respuestas). Reportes:

| Reporte | Tipo | Formato | Agrupa por | Medida |
|---|---|---|---|---|
| 1. Resumen por tipo de encuesta | Encuestas | Resumen | `Area_Proceso__c`, `Definicion__c` | prom/máx/mín `Puntaje__c`, prom `Dias_Para_Contestar__c`, conteo |
| 2. Tasa de respuesta (tipo por estatus) | Encuestas | Matriz | `Definicion__c` × `Estatus__c` | conteo |
| 3. Satisfacción por especialista | Encuestas | Resumen | `Especialista__c`, `Definicion__c` | prom/máx/mín `Puntaje__c` (solo Contestada) |
| 4. Satisfacción por solución | Encuestas | Resumen | `Solucion__c`, `Definicion__c` | prom `Puntaje__c` (solo Contestada) |
| 5. Satisfacción por cuenta | Encuestas | Resumen | `Cuenta__c`, `Definicion__c` | prom `Puntaje__c` (solo Contestada) |
| 6. Encuestas por mes de envío | Encuestas | Resumen | `Mes_Envio__c`, `Estatus__c` | prom `Puntaje__c`, conteo |
| 7. Pendientes de seguimiento | Encuestas | Tabular | (filtra `Enviada`,`Sin respuesta`) | |
| 8. Todas las encuestas (detalle) | Encuestas | Tabular | | |
| 9. Calificación promedio por pregunta | Respuestas | Resumen | `Definicion__c`, `Pregunta__c` | prom/máx/mín `Valor_Numerico__c` |
| 10. Comentarios y respuestas abiertas | Respuestas | Tabular | (filtra `Valor_Texto__c` no vacío) | |

Hay además reportes viejos (2016-2025) y dashboards de 2023 sobre las encuestas anteriores (`Clientes felices 2023`) que **no** son de este proyecto. Los reportes de proyectos finalizados leen `Delivery_y_Desarrollo__c.Satisfacion_del_Cliente__c`, que ahora llena el trigger de las encuestas nuevas.

## Decisiones mías pendientes (pregúntame antes de decidir por mí)

1. Estatus por tiempo: ¿job (como en bi-tests: "Sin respuesta" a los 3 días hábiles, caducar a los 15 días) o fórmula?

Ya resueltas: las opciones elegidas se pueden contar (`Opcion__c`), la satisfacción en el negocio se implementó (trigger) y **no se migran los históricos de bi-tests** (son de prueba y se borran).

## Fase 3: qué quiero y cómo empezar

**Objetivo:** primero **reportes estándar** (registros) sobre `Encuesta__c`/`Respuesta_Encuesta__c`, y después dashboards. Un panel a medida (LWC) solo si los dashboards no alcanzan. No copiar el panel viejo (~3,150 líneas atadas a `Encuesta_CE__c`).

Pasos propuestos:

1. **Definir las métricas conmigo** antes de construir: NPS (% promotores − % detractores), satisfacción promedio por especialista/solución/cuenta, tasa de respuesta (contestadas / enviadas, sin contar `Reemplazada`), tiempo de respuesta, temas y aspectos más elegidos en las express, y qué se muestra para Clientes Felices vs Centro de Especialidad. Tener en cuenta que `Puntaje__c` no es comparable entre áreas (NPS vs calificación del especialista).
2. **Tipos de reporte en EvaTest:** crear (como metadata versionada en el repo) uno de Encuestas, otro de Encuestas con Respuestas, y evaluar uno de Encuestas con Capacitación/Implementación/Programa. Reutilizar los nombres de bi-tests si conviene.
3. **Reportes:** portar la lista de arriba a EvaTest sobre el modelo nuevo (retrieve de bi-tests a carpeta temporal fuera de `force-app` para tomarlos de base, deploy solo a EvaTest) y agregar los nuevos: aspectos/temas más elegidos (`detalles_aspecto`/`detalles_tema` agrupando `Grupo__c`/`Opcion__c`), promedio por capacitación/proyecto con varios asistentes, comentarios por encuesta.
4. **Dashboard(s)** en una carpeta propia (Clientes Felices y Centro de Especialidad, o uno general con filtros); definir antes dónde se verán y quién tiene acceso (permission set `Encuesta_Calidad_Interno` da lectura de campos).
5. **Datos de prueba:** hoy hay 6 encuestas; para ver los dashboards con sentido hará falta generar más en EvaTest (cuenta "PRUEBA Encuestas EvaTest", registros `PRUEBA …`; contestar por Apex o con enlaces reales).
6. Solo cuando yo lo diga: retirar y borrar los datos de prueba en bi-tests (`Encuesta_Calidad__c`, `Encuesta_CE__c`, `EncuestaCentralSync`); flows de envío y plantillas; paso a producción.
7. **Documentar** en `README.md`/`docs/arquitectura.md` (los diagramas están en `docs/diagramas/*.mmd`, se renderizan con mermaid-cli y Chrome; `rsvg-convert` NO sirve para estos SVG).

## Cosas aprendidas que no son obvias (leer antes de tocar)

- **Permisos de campo:** los campos nuevos no se ven (ni en pruebas de Apex) sin asignar `Encuesta_Calidad_Interno` al usuario: `sf org assign permset -o EvaTest -n Encuesta_Calidad_Interno`. Si agregas campos u objetos, actualiza ese permission set.
- **Perfil del invitado del sitio:** el sitio crea su propio perfil (`Encuestas de calidad Perfil1…`) y el acceso a `EncuestaController` debe estar en **ese**. En EvaTest ya está. Las pruebas de Apex corren como admin y no cubren al invitado: probar abriendo el enlace sin sesión.
- **Respuestas como JSON en texto:** `EncuestaController.enviarRespuestas(token, respuestasJson, nombre)` recibe un `String`; no volver a un mapa anidado.
- **SOQL dinámico y dry-run:** un `--dry-run` no ve campos/objetos nuevos en SOQL dinámico; las pruebas solo pasan tras un despliegue real.
- **Todo acceso del camino público en `SYSTEM_MODE`**; el único control es el token (256 bits). Nunca aceptar un Id de registro.
- **`Origen_Id__c` en `Encuesta__c` es ÚNICO** (llave de la sincronización legacy): no llenarlo con el Id del registro de origen.
- **Texto largo no agrupa en reportes:** usar `Grupo__c`/`Opcion__c` o un campo de texto corto/fórmula.
- **Datos de prueba de Capacitación/Delivery:** exigen `Oportunidad__c`; `Name` lo reescribe la org (no asumir el nombre); `Soluci_n_Adquirida__c` es una lista restringida (Evaluatest I.A., Evou, Entorno+ Clima, Etegrity...).
- **Publicar el sitio:** los cambios del LWC solo llegan a clientes al republicar; `sf community publish` falla con esta versión de la CLI:
  `sf api request rest -o EvaTest -X POST "/services/data/v62.0/connect/communities/0DBOv000000NuJFOA0/publish" -b '{}'` y esperar 1-2 minutos.
- **Despliegue habitual:** `sf project deploy start -o EvaTest -d force-app/main/default/objects -d force-app/main/default/customMetadata -d force-app/main/default/classes -d force-app/main/default/lwc -d force-app/main/default/permissionsets`; pruebas: `sf apex run test -o EvaTest -n EncuestaServiceTest -r human -c -w 10`.
- **Convenciones del modelo:** una pregunta = un registro de `Encuesta_Pregunta__mdt`; `Clave__c` es la llave de reporte y no se renombra con respuestas existentes; los valores de `opciones` se guardan como texto, tampoco se renombran.
- **Enlaces de prueba:** `https://brive--evatest.sandbox.my.site.com/encuestas/?t=<token>` (el token sale de `Encuesta__c.Token__c`). Crear una encuesta express de prueba sin correo: `EncuestaService.obtenerOCrearParaRegistros(new Set<Id>{ <Id> }, 'Express Capacitación', null, false)`.
- `sandbox-only/` (herramienta "Enviar encuesta de prueba", manda correo real) está actualizada al modelo viejo de Fase 1 y **no está desplegada en EvaTest**; no desplegarla sin avisarme.
- No hacer commit ni push sin que yo lo pida.

## Pendientes menores (no bloquean la Fase 3)

- Las preguntas de Mes 3/6/9 y los aspectos/temas de las express siguen en validación; se editan en metadata.
- El prefijo del sitio aparece como `encuestasvforcesite` en la org; verificar el enlace final antes de producción.
- El prototipo local (`preview/`, `npm run dev`) no incluye aún la pantalla `TEMAS`.
