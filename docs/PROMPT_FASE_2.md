# Prompt de arranque: Fase 2 (encuestas express) en un chat limpio

> Copia desde "Contexto" hasta el final en un chat nuevo de Claude Code abierto en
> `/Users/marcosoto/Documents/trabajo/proyectos/encuestas/encuestas_cf`. Lee también `README.md` y `docs/arquitectura.md`.

---

## Contexto

Trabajo en Brivé con Salesforce (CLI `sf`). Orgs conectadas: `bi-tests` (sandbox, donde hoy viven las encuestas), `EvaTest` (sandbox, donde se organiza y valida
antes de pasar a producción), `Brive` (producción) y `devapex`. **No tocar `Brive` (producción) ni `bi-tests` sin que yo lo pida. Todo se despliega solo en `EvaTest`.**

Este proyecto (`encuestas_cf`) debe contener **únicamente las encuestas** a clientes. Objetivo: un solo proyecto, un solo formulario público (Experience Cloud, LWC),
mismo diseño para todas, y dos objetos para guardar los datos, con las preguntas como metadata (agregar una encuesta o pregunta = metadata, no código).

Responde en español. Sé directo; si hay una decisión mía, pregúntame solo lo necesario.

## Encuestas del alcance (6)

| Encuesta | Origen | Estado |
|---|---|---|
| Mes 3, Mes 6, Mes 9 (Programa de acompañamiento, Clientes Felices) | `Programa_de_Acompa_amiento__c` | **Hecho en EvaTest** (preguntas aún en validación) |
| Proyecto, Capacitación, Implementación ("express", Centro de Especialidad) | `Delivery_y_Desarrollo__c`, `Capacitaci_n__c` | **Fase 2 (por hacer)** |

## Modelo (ya implementado y desplegado en EvaTest)

- `Encuesta__c`: una encuesta enviada (token, datos precargados, estatus, fechas, lookups Cuenta/Contacto/Programa/Implementacion/Capacitacion, `Puntaje__c`, `Categoria__c` NPS, `Nombre_Respondiente__c`, `Objetivos_Compra__c`...).
- `Respuesta_Encuesta__c` (master-detail): una fila por pregunta contestada: `Clave_Pregunta__c`, `Pregunta__c`, `Valor_Numerico__c`, `Valor_Texto__c`, `Frases__c`, `Comentario__c`.
- `Encuesta_Definicion__mdt` (una por encuesta: bienvenida, panel lateral, vigencia, área, origen) y `Encuesta_Pregunta__mdt` (una por pantalla: `Definicion__c` = DeveloperName, `Clave__c`, `Tipo__c` OPCIONES/ESTRELLAS/MULTIPLE, `Orden__c`, `Obligatoria__c`, `Entra_En_Puntaje__c`, `Es_Nps__c`, `Config__c` = JSON de la pantalla).
- Apex: `EncuestaService` (crear/reutilizar/reemplazar, vista, validar y guardar, todo en `SYSTEM_MODE`), `EncuestaController` (`without sharing`, única puerta pública; **recibe las respuestas como JSON en texto**), `EncuestaDto`, `EncuestaFlowAction`, `EncuestaServiceTest` (14 pruebas, 100%).
- LWC: `encuestaFormulario` (contenedor único: token en `?t=`, Apex, avisos) → `encuestaPasos` (+ `encuestaEstrellas`, `encuestaFrases`, `encuestaPasosUtil`). Diseño del artifact aprobado: tarjeta de altura fija con scroll interno, comentario plegable, marca Obligatoria/Opcional, validación al "Continuar".
- Sitio `Encuestas de calidad` (LWR) publicado en EvaTest; permission set `Encuesta_Calidad_Interno` (lectura).

## Lo que ya se hizo (pasos cumplidos)

1. Diagnóstico: en bi-tests había 3 generaciones: `Encuesta_Calidad__c` (Mes 3/6, ancho, este repo), `Encuesta_CE__c` (express, ancho, solo existía en la org) y una capa de reporte
   (`Encuesta__c` + `Respuesta_Encuesta__c` + `Definicion_Encuesta_Central__mdt` / `Pregunta_Central__mdt`) llenada por `EncuestaCentralSync` copiando desde las anchas.
2. Decisión mía: **capturar directo en los 2 objetos** y retirar los objetos anchos y el sync. Un solo proyecto.
3. Fase 1 completa en EvaTest: modelo, catálogo Mes 3/6/9 (del artifact `https://claude.ai/artifact/D13xTFkd899dNMEoo8CTqW`), servicio, formulario único, sitio, pruebas.
4. Probado como cliente anónimo: Mes 3 contestada de punta a punta (puntaje, categoría y filas correctas).
5. Del repo se eliminó lo legacy (`Encuesta_Calidad__c`, `Pregunta_Encuesta__mdt`, formulario viejo); sigue en el git (commit `a636682`). Hay cambios sin commitear.

## Dónde estamos

Fase 1 cerrada en EvaTest. **Empieza la Fase 2: migrar las encuestas express (Proyecto, Capacitación, Implementación) al modelo único.**
Decidí no tocar los flows de envío hasta tener bien el modelo y la funcionalidad (no crear el flow de Mes 9 ni cambiar los existentes todavía).

## Lo que falta

- **Fase 2 (siguiente):** express al modelo único (detalle abajo).
- **Fase 3:** dashboards sobre `Encuesta__c`/`Respuesta_Encuesta__c`; retirar en bi-tests `Encuesta_Calidad__c`, `Encuesta_CE__c` y `EncuestaCentralSync`; migrar datos históricos si se necesitan.
- **Después, cuando yo lo diga:** flows de envío y plantillas de correo (Mes 3/6/9 y express), validación final de preguntas, paso a producción.

## Fase 2: qué quiero y cómo empezar

**Problema:** el código express de bi-tests son ~5,000 líneas de Apex y 9 LWC, y la idea es que este proyecto solo tenga encuestas. **Primero analiza qué de eso es realmente "encuesta" y qué no**, antes de migrar nada.

Código a analizar (solo existe en bi-tests; recuperarlo a una carpeta temporal, **no dentro de `force-app`**):

```bash
mkdir -p /tmp/ce_retrieve && cd /tmp/ce_retrieve
echo '{"packageDirectories":[{"path":"force-app","default":true}],"sourceApiVersion":"68.0"}' > sfdx-project.json && mkdir force-app
sf project retrieve start -o bi-tests -m "ApexClass:EncuestaCE*" -m "LightningComponentBundle:encuestaCe*" \
   -m "CustomObject:Encuesta_CE__c" -m "CustomObject:Aspecto_Encuesta_CE__c" -m "CustomObject:Encuesta_CE_Tema__c" -m "CustomObject:Tema_Encuesta_CE__c"
```

Tamaños de referencia (líneas): `EncuestaCEService` 1060, `EncuestaCEPanelController` 598, `EncuestaCEEnviarRegistroController` 404, `EncuestaCEEnviarController` 213,
`EncuestaCESatisfaccion` 168, `EncuestaCEFlowAction` 138, `EncuestaCEEstatusJob` 102, `EncuestaCEDto` 64, `EncuestaCEController` 34, más ~1,900 líneas de pruebas.
LWC: `encuestaCeFormulario`, `encuestaCeExpress`, `encuestaCeRespuestaExpress`, `encuestaCeAviso`, `encuestaCeCuenta`, `encuestaCeEnviarRegistro`, `encuestaCePanel`, `encuestaCeExpressAnalisis`, `encuestaCeUtil`.

Lo que ya sé de las express (de `Pregunta_Central__mdt` en bi-tests): las tres tienen 4 preguntas: calificación 1-10 del especialista ("¿Qué tan satisfecho estás con tu especialista en esta capacitación / implementación / este proyecto?"),
aspectos elegidos, temas elegidos y comentario opcional; área "Centro de Especialidad"; el especialista sale de `Responsable__c`. `Encuesta_CE__c` además maneja toques (`Numero_Toque__c`), asistentes adicionales
(`Es_Asistente_Adicional__c`) y registros de capacitación/implementación como origen. Los aspectos y temas salen de objetos propios (`Aspecto_Encuesta_CE__c`, `Tema_Encuesta_CE__c`).

**Pasos propuestos para la Fase 2:**

1. **Inventario y clasificación** del código express, pieza por pieza, en tres grupos: (a) *encuesta* (se migra: captura, preguntas, estatus, vigencia, toques, adicionales),
   (b) *envío/orquestación* (qué crea la encuesta y cuándo: flow action, job de estatus, envío manual/masivo; decidir qué cuenta como "encuesta" y qué es de otro proyecto),
   (c) *panel/analítica* (`EncuestaCEPanelController`, `encuestaCePanel`, `encuestaCeExpressAnalisis`: probablemente es dashboard/reporte y no pertenece aquí, ir a Fase 3 o a otro proyecto).
   Me presentas el inventario con una recomendación y yo decido antes de escribir código.
2. **Modelar** las 3 definiciones express como metadata (`Encuesta_Definicion__mdt` + `Encuesta_Pregunta__mdt`) y ver qué necesita el modelo para soportarlas:
   origen Capacitación/Implementación (ya existen los lookups en `Encuesta__c`), toques y adicionales (`Numero_Toque__c`, `Es_Adicional__c` ya existen), y las listas dinámicas de aspectos/temas (hoy objetos propios; evaluar si caben en `Config__c`
   o necesitan un tipo de pregunta nuevo, p. ej. opciones que vienen de una consulta).
3. **Extender `EncuestaService`** solo con lo indispensable (crear desde Capacitación/Implementación, toques/adicionales), sin duplicar lógica; reutilizar el formulario único (`encuestaFormulario`/`encuestaPasos`); si hace falta un tipo de pantalla nuevo, agregarlo con su prueba.
4. **Desplegar y probar en EvaTest** (pruebas de Apex + recorrido como anónimo con un enlace real), con datos de prueba.
5. **Documentar** en `README.md` y `docs/arquitectura.md`, y dejar la lista de lo que quedó fuera (panel, analítica) con su destino.

## Cosas aprendidas que no son obvias (leer antes de tocar)

- **Permisos de campo:** los campos nuevos no se ven (ni en pruebas de Apex) sin asignar `Encuesta_Calidad_Interno` al usuario: `sf org assign permset -o EvaTest -n Encuesta_Calidad_Interno`. Si agregas campos u objetos, actualiza ese permission set.
- **Perfil del invitado del sitio:** el sitio crea su propio perfil (`Encuestas de calidad Perfil1…`, con sufijo numérico) y el acceso a `EncuestaController` debe estar en **ese**; el perfil versionado en `profiles/` es otro. En EvaTest ya se dio acceso con un `SetupEntityAccess`. En otra org hay que repetirlo.
- **Respuestas como JSON en texto:** `EncuestaController.enviarRespuestas(token, respuestasJson, nombre)` recibe un `String`. Un `Map<String,Object>` anidado desde Aura no se leía bien (todo salía "obligatoria"). No volver a un mapa.
- **SOQL dinámico y dry-run:** un `--dry-run` no ve campos/objetos nuevos en SOQL dinámico; las pruebas solo pasan tras un despliegue real.
- **Todo acceso del camino público en `SYSTEM_MODE`** y el único control es el token (256 bits). Nunca aceptar un Id de registro. Las pruebas de Apex corren como admin y **no** cubren al invitado: probar abriendo el enlace sin sesión.
- **Publicar el sitio:** los cambios del LWC solo llegan a clientes al republicar. `sf community publish` falla con esta versión de la CLI; usar
  `sf api request rest -o EvaTest -X POST "/services/data/v62.0/connect/communities/0DBOv000000NuJFOA0/publish" -b '{}'` (Id de red de `Encuestas de calidad` en EvaTest) y esperar 1-2 minutos.
- **Despliegue habitual:** `sf project deploy start -o EvaTest -d force-app/main/default/objects -d force-app/main/default/customMetadata -d force-app/main/default/classes -d force-app/main/default/lwc -d force-app/main/default/permissionsets`; pruebas: `sf apex run test -o EvaTest -n EncuestaServiceTest -r human -c -w 10`.
- **Convenciones del modelo:** una pregunta = un registro de `Encuesta_Pregunta__mdt`; `Clave__c` es la llave de reporte (se repite entre encuestas: `nps`, `ejecutivo`, `sesion`) y no se renombra con respuestas existentes; los valores de `opciones` se guardan como texto, tampoco se renombran. NPS: 9-10 Promotor, 7-8 Pasivo, 1-6 Detractor; solo las preguntas con `Entra_En_Puntaje__c` promedian en `Puntaje__c`.
- **Diseño:** identidad Brivé en `docs/Paleta/marca.py`; el prototipo local está en `preview/` (`npm run dev`). La referencia visual aprobada es el artifact de arriba.
- **Datos de prueba en EvaTest:** cuenta "PRUEBA Encuestas EvaTest" con un programa; enlaces de ejemplo `https://brive--evatest.sandbox.my.site.com/encuestas/?t=<token>` (los tokens se leen de `Encuesta__c.Token__c`).
- `sandbox-only/` (herramienta "Enviar encuesta de prueba", manda correo real) está actualizada al modelo nuevo pero **no está desplegada en EvaTest**; no desplegarla sin avisarme.

## Pendientes menores (no bloquean la Fase 2)

- Las preguntas de Mes 3/6/9 siguen en validación; el texto/orden/opciones se editan en metadata.
- El prefijo del sitio aparece como `encuestasvforcesite` en la org; verificar el enlace final antes de producción.
- Falta commitear los cambios del repo (no hacerlo sin que yo lo pida).
