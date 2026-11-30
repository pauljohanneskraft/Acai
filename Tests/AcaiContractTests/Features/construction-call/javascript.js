export class Song {
    constructor(id) {}
}

export class Factory {
    make() {
        new Song(1);
        return 0;
    }
}
