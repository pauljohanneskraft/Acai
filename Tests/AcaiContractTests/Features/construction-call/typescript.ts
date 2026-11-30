export class Song {
    public constructor(id: number) {}
}

export class Factory {
    public make(): number {
        new Song(1);
        return 0;
    }
}
