// Versión simulada de lightning/navigation: CurrentPageReference lee el token de ?t= de la URL local,
// igual que lo haría el sitio de Experience Cloud.
export class CurrentPageReference {
    constructor(dataCallback) {
        this.dataCallback = dataCallback;
    }
    connect() {
        this.dataCallback({ state: { t: new URLSearchParams(window.location.search).get('t') } });
    }
    update() {}
    disconnect() {}
}
