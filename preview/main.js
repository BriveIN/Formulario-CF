import { createElement } from 'lwc';
import EncuestaFormulario from 'c/encuestaFormulario';

document.querySelector('#app').appendChild(createElement('c-encuesta-formulario', { is: EncuestaFormulario }));
