package careloop.relay.feed;

import java.nio.charset.StandardCharsets;
import java.time.LocalDate;
import java.util.Base64;

/** Opaque paging position: the last notice already returned (date and NID), base64 encoded. */
public record Cursor(LocalDate lastUpdated, String nid) {

    public static Cursor of(Notice n) {
        return new Cursor(n.lastUpdated(), n.nid());
    }

    public String encode() {
        String raw = lastUpdated + "|" + nid;
        return Base64.getUrlEncoder().withoutPadding().encodeToString(raw.getBytes(StandardCharsets.UTF_8));
    }

    public static Cursor decode(String value) {
        try {
            String raw = new String(Base64.getUrlDecoder().decode(value), StandardCharsets.UTF_8);
            String[] parts = raw.split("\\|", 2);
            if (parts.length != 2 || parts[1].isBlank()) {
                throw new IllegalArgumentException("Bad cursor");
            }
            return new Cursor(LocalDate.parse(parts[0]), parts[1]);
        } catch (RuntimeException e) {
            throw new IllegalArgumentException("Bad cursor", e);
        }
    }

    /** True when {@code n} comes after this position in the serving order. */
    public boolean isBefore(Notice n) {
        int byDate = lastUpdated.compareTo(n.lastUpdated());
        return byDate < 0 || (byDate == 0 && nid.compareTo(n.nid()) < 0);
    }
}
