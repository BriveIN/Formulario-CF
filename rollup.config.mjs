import path from 'node:path';
import lwc from '@lwc/rollup-plugin';
import alias from '@rollup/plugin-alias';
import replace from '@rollup/plugin-replace';
import resolve from '@rollup/plugin-node-resolve';
import serve from 'rollup-plugin-serve';
import livereload from 'rollup-plugin-livereload';

// Visor local: los LWC reales de force-app con Apex y navegación simulados (preview/mocks y preview/stubs).
const enModoDev = !!process.env.ROLLUP_WATCH;
const ruta = (p) => path.resolve(import.meta.dirname, p);
const lwcDir = 'force-app/main/default/lwc';

export default {
    input: ruta('preview/main.js'),
    output: { file: ruta('preview/dist/main.js'), format: 'esm', sourcemap: true },
    plugins: [
        alias({
            entries: [
                // cada método de Apex tiene su simulación en preview/mocks/apex/<método>.js
                { find: /^@salesforce\/apex\/EncuestaController\.(\w+)$/, replacement: `${ruta('preview/mocks/apex')}/$1.js` },
                { find: /^@salesforce\/resourceUrl\/.+$/, replacement: ruta('preview/mocks/recurso.js') }
            ]
        }),
        replace({ preventAssignment: true, 'process.env.NODE_ENV': JSON.stringify('development') }),
        resolve(),
        lwc({
            rootDir: ruta('preview'),
            modules: [
                { name: 'c/encuestaFormulario', path: ruta(`${lwcDir}/encuestaFormulario/encuestaFormulario.js`) },
                { name: 'c/encuestaPregunta', path: ruta(`${lwcDir}/encuestaPregunta/encuestaPregunta.js`) },
                { name: 'c/encuestaUtil', path: ruta(`${lwcDir}/encuestaUtil/encuestaUtil.js`) },
                { name: 'c/encuestaPasos', path: ruta(`${lwcDir}/encuestaPasos/encuestaPasos.js`) },
                { name: 'c/encuestaPasosUtil', path: ruta(`${lwcDir}/encuestaPasosUtil/encuestaPasosUtil.js`) },
                { name: 'c/encuestaEstrellas', path: ruta(`${lwcDir}/encuestaEstrellas/encuestaEstrellas.js`) },
                { name: 'c/encuestaFrases', path: ruta(`${lwcDir}/encuestaFrases/encuestaFrases.js`) },
                { dir: ruta('preview/stubs') }
            ]
        }),
        enModoDev && serve({ contentBase: ruta('preview'), port: 3001, host: 'localhost' }),
        enModoDev && livereload({ watch: ruta('preview/dist'), verbose: false })
    ]
};
