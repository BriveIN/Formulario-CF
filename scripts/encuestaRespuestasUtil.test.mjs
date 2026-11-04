// Pruebas del historial de envíos y la ventana "Ver respuestas". Ejecutar: node --test scripts/
import test from 'node:test';
import assert from 'node:assert/strict';
import {
    agruparHistorial, armarRespuestas, claveDeGrupo, colorCalificacion, fechaCorta, lineaContexto, lineaFechas, textoSiguiente, textoToque
} from '../force-app/main/default/lwc/encuestaRespuestasUtil/encuestaRespuestasUtil.js';

const medioDia = (anio, mes, dia) => new Date(anio, mes - 1, dia, 12).toISOString();

test('las fechas salen como "03 nov 2026" y lo vacío o inválido da texto vacío', () => {
    assert.equal(fechaCorta(medioDia(2026, 11, 3)), '03 nov 2026');
    assert.equal(fechaCorta(medioDia(2026, 1, 15)), '15 ene 2026');
    assert.equal(fechaCorta(null), '');
    assert.equal(fechaCorta('no es fecha'), '');
});

test('cada estatus cae en su grupo y lo pendiente cuenta como enviada', () => {
    assert.equal(claveDeGrupo('Contestada'), 'Contestada');
    assert.equal(claveDeGrupo('Vencida'), 'Vencida');
    assert.equal(claveDeGrupo('Expirada'), 'Vencida');
    assert.equal(claveDeGrupo('Enviada'), 'Enviada');
    assert.equal(claveDeGrupo('Pendiente'), 'Enviada');
});

test('el historial se reparte por estado, en orden, y omite los grupos vacíos', () => {
    const items = [{ id: 'a', estatus: 'Enviada' }, { id: 'b', estatus: 'Contestada' }, { id: 'c', estatus: 'Contestada' }];
    const grupos = agruparHistorial(items);
    assert.deepEqual(grupos.map((g) => [g.etiqueta, g.total]), [['Completada', 2], ['Enviada', 1]]);
    assert.deepEqual(grupos[0].items.map((i) => i.id), ['b', 'c']);
    assert.deepEqual(agruparHistorial([]), []);
});

test('el texto del toque distingue a quien contestó', () => {
    assert.equal(textoToque({ estatus: 'Contestada', toque: 1 }), 'Contestó en el toque 1 de 3');
    assert.equal(textoToque({ estatus: 'Contestada' }), 'Contestó');
    assert.equal(textoToque({ estatus: 'Enviada', toque: 2 }), 'Toque 2 de 3');
    assert.equal(textoToque({ estatus: 'Enviada' }), '');
});

test('las líneas de contexto y fechas omitan lo que no hay', () => {
    assert.equal(lineaContexto({ correo: 'a@x.com', cuenta: 'Acme', referencia: 'Cap 1' }), 'a@x.com · Acme · Cap 1');
    assert.equal(lineaContexto({ correo: 'a@x.com' }), 'a@x.com');
    const contestada = { estatus: 'Contestada', fechaEnvio: medioDia(2026, 11, 3), fechaRespuesta: medioDia(2026, 11, 4) };
    assert.equal(lineaFechas(contestada), 'enviada 03 nov 2026 · contestada 04 nov 2026');
    const pendiente = { estatus: 'Enviada', fechaEnvio: medioDia(2026, 11, 3), fechaExpiracion: medioDia(2026, 11, 18) };
    assert.equal(lineaFechas(pendiente), 'enviada 03 nov 2026 · vence 18 nov 2026');
    assert.equal(lineaFechas({ ...pendiente, estatus: 'Vencida' }), 'enviada 03 nov 2026 · venció 18 nov 2026');
});

test('qué sigue: el siguiente toque, "ya se puede" o sin más toques', () => {
    assert.equal(textoSiguiente({ estatus: 'Contestada' }), '');
    assert.equal(textoSiguiente({ estatus: 'Enviada', sinMasToques: true }), 'Sin más toques');
    assert.equal(textoSiguiente({ estatus: 'Enviada', proximoToque: 2, proximoToqueListo: true }), 'Toque 2: ya se puede');
    assert.equal(textoSiguiente({ estatus: 'Enviada', proximoToque: 2, proximoToqueListo: false, proximoToqueDesde: medioDia(2026, 11, 9) }), 'Toque 2: desde 09 nov 2026');
    assert.equal(textoSiguiente({ estatus: 'Enviada' }), '');
});

test('los colores de la calificación siguen las zonas 1 a 10', () => {
    assert.equal(colorCalificacion(5), '#c8452f');
    assert.equal(colorCalificacion(6), '#d9902b');
    assert.equal(colorCalificacion(7.9), '#d9902b');
    assert.equal(colorCalificacion(8), '#2f8f4e');
    assert.equal(colorCalificacion(null), '#8a939b');
});

test('arma las respuestas sin filas auxiliares y agrupa temas por aspecto', () => {
    const { items, temas } = armarRespuestas([
        { clave: 'especialista', pregunta: 'Calificación', valorNumerico: 7 },
        { clave: 'detalles', pregunta: 'Cuéntanos más', comentario: 'Todo bien' },
        { clave: 'detalles_aspecto', opcion: 'Contenido', grupo: 'Contenido' },
        { clave: 'detalles_tema', opcion: 'Temario', grupo: 'Contenido' },
        { clave: 'detalles_tema', opcion: 'Estructura', grupo: 'Contenido' },
        { clave: 'detalles_aspecto', opcion: 'Tiempos', grupo: 'Tiempos' }
    ]);
    assert.deepEqual(items.map((i) => i.pregunta), ['Calificación', 'Cuéntanos más']);
    assert.equal(items[0].valor, '7/10');
    assert.equal(items[1].comentario, 'Todo bien');
    assert.deepEqual(temas, [
        { key: 'Contenido', aspecto: 'Contenido', temas: 'Temario, Estructura' },
        { key: 'Tiempos', aspecto: 'Tiempos', temas: '' }
    ]);
});
