public class Song {
    public Song(int id) {}
}

public class Factory {
    public int make() {
        new Song(1);
        return 0;
    }
}
